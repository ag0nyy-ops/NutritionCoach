import Foundation
import Network
import CryptoKit
import Security

// The network side: Bonjour to find the other device on the same Wi-Fi, TLS with a pre-shared key so nobody else on the network can
// read or write the data, and length-prefixed JSON frames.
//
// Two keys are involved. Pairing uses a key derived from the 6-digit code the iPhone shows; that connection carries one message, the
// long-term key (32 random bytes made on the iPhone). Every later connection uses the long-term key. A device without it fails the TLS
// handshake and never gets a byte of data.

enum SyncTransport {
    /// TLS 1.2 PSK parameters (the scheme Apple's TicTacToe Network.framework sample uses), keepalive on, peer-to-peer allowed.
    static func parameters(key: Data, identity: String) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let keyData = key.withUnsafeBytes { DispatchData(bytes: $0) }
        let idData = Data(identity.utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(tls.securityProtocolOptions, keyData as __DispatchData, idData as __DispatchData)
        sec_protocol_options_append_tls_ciphersuite(tls.securityProtocolOptions, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        let p = NWParameters(tls: tls, tcp: tcp)
        p.includePeerToPeer = true
        return p
    }

    /// The pairing key: HMAC-SHA256 of the app id, keyed by the code. Only lives while the pairing screen is open.
    static func pairingKey(code: String, app: String) -> Data {
        let mac = HMAC<SHA256>.authenticationCode(for: Data("PeerSync pairing \(app)".utf8), using: SymmetricKey(data: Data(code.utf8)))
        return Data(mac)
    }

    static func randomKey() -> Data {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
    }
}

/// One connection, framed: 4-byte big-endian length, then a JSON `SyncMessage`. Callbacks arrive on the main actor.
final class PeerConnection: @unchecked Sendable {
    enum Event: Sendable { case ready, message(SyncMessage), closed(String?) }

    static let maxFrame = 64 * 1024 * 1024

    let id = UUID()
    let connection: NWConnection
    private let queue = DispatchQueue(label: "PeerSync.connection")
    private let onEvent: @Sendable @MainActor (PeerConnection, Event) -> Void
    private var finished = false

    init(_ connection: NWConnection, onEvent: @escaping @Sendable @MainActor (PeerConnection, Event) -> Void) {
        self.connection = connection
        self.onEvent = onEvent
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready: self.emit(.ready); self.receiveHeader()
            case .failed(let e): self.finish("\(e)")
            case .waiting(let e): self.finish("\(e)")        // a refused or unreachable peer: let the browser find it again
            case .cancelled: self.finish(nil)
            default: break
            }
        }
        connection.start(queue: queue)
    }

    func cancel() { connection.cancel() }

    func send(_ m: SyncMessage) {
        guard let body = try? m.encoded() else { return }
        var len = UInt32(body.count).bigEndian
        var frame = Data(bytes: &len, count: 4)
        frame.append(body)
        connection.send(content: frame, completion: .contentProcessed { [weak self] error in
            if let error { self?.finish("send: \(error)") }
        })
    }

    private func emit(_ e: Event) {
        let handler = onEvent
        Task { @MainActor in handler(self, e) }
    }

    private func finish(_ reason: String?) {
        queue.async { [weak self] in
            guard let self, !self.finished else { return }
            self.finished = true
            self.connection.cancel()
            self.emit(.closed(reason))
        }
    }

    private func receiveHeader() {
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let error { self.finish("\(error)"); return }
            guard let data, data.count == 4 else { if isComplete { self.finish(nil) }; return }
            let len = Int(data.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.bigEndian)
            guard len > 0, len <= Self.maxFrame else { self.finish("bad frame length \(len)"); return }
            self.receiveBody(len)
        }
    }

    private func receiveBody(_ length: Int) {
        connection.receive(minimumIncompleteLength: length, maximumLength: length) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let error { self.finish("\(error)"); return }
            guard let data, data.count == length else { if isComplete { self.finish(nil) }; return }
            guard let m = try? SyncMessage.decode(data) else { self.finish("unreadable message"); return }
            self.emit(.message(m))
            self.receiveHeader()
        }
    }
}

/// The iPhone side: advertises a Bonjour service and hands every authenticated connection to `onConnection`.
final class SyncListener: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "PeerSync.listener")

    init(serviceType: String, name: String, parameters: NWParameters,
         onConnection: @escaping @Sendable (NWConnection) -> Void,
         onState: @escaping @Sendable @MainActor (String) -> Void) throws {
        listener = try NWListener(using: parameters)
        listener.service = NWListener.Service(name: name, type: serviceType)
        listener.newConnectionHandler = { onConnection($0) }
        listener.stateUpdateHandler = { state in
            let text: String
            switch state {
            case .ready: text = "ready"
            case .failed(let e): text = "failed: \(e)"
            case .waiting(let e): text = "waiting: \(e)"
            case .cancelled: text = "stopped"
            default: return
            }
            Task { @MainActor in onState(text) }
        }
    }

    func start() { listener.start(queue: queue) }
    func cancel() { listener.cancel() }
}

/// The Mac side: watches for the iPhone's Bonjour service and reports what it finds.
final class SyncBrowser: @unchecked Sendable {
    private let browser: NWBrowser
    private let queue = DispatchQueue(label: "PeerSync.browser")

    init(serviceType: String, onResults: @escaping @Sendable @MainActor ([NWEndpoint]) -> Void) {
        let p = NWParameters()
        p.includePeerToPeer = true
        browser = NWBrowser(for: .bonjour(type: serviceType, domain: nil), using: p)
        browser.browseResultsChangedHandler = { results, _ in
            let endpoints = results.map(\.endpoint)
            Task { @MainActor in onResults(endpoints) }
        }
    }

    func start() { browser.start(queue: queue) }
    func cancel() { browser.cancel() }
}
