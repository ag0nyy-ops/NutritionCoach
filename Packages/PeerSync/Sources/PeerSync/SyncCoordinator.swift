import Foundation
import Network
import Observation
#if canImport(AppKit)
import AppKit
#endif

/// What an app hands the coordinator: every synced record as key -> canonical JSON, and a way to apply records from the other device.
/// Both calls happen on the main actor, next to the app's SwiftData context.
@MainActor
public protocol SyncStore: AnyObject {
    func syncItems() throws -> [String: Data]
    func applySync(upserts: [SyncItem], deletes: [String]) throws
}

public struct SyncConfig {
    /// "nutrition" / "liquid".
    public var app: String
    /// Bonjour type of the sync service, e.g. "_nutritionsync._tcp". Must be listed in NSBonjourServices on both devices.
    public var serviceType: String
    /// Bonjour type used only while pairing, e.g. "_nutritionpair._tcp". Also in NSBonjourServices.
    public var pairServiceType: String
    public var defaults: UserDefaults

    public init(app: String, serviceType: String, pairServiceType: String, defaults: UserDefaults = .standard) {
        self.app = app
        self.serviceType = serviceType
        self.pairServiceType = pairServiceType
        self.defaults = defaults
    }
}

/// Runs sync for one app. The iPhone is the host (it advertises while the app is open), the Mac is the client (it finds the iPhone,
/// connects and drives every round). Rounds run when either side saves, when the connection opens and once a minute.
@MainActor
@Observable
public final class SyncCoordinator {
    public enum Role: Sendable { case host, client }

    public enum Status: Equatable, Sendable {
        case notPaired
        case off
        case waiting            // host: open and advertising; client: looking for the iPhone
        case connecting
        case syncing
        case synced
        case failed(String)

        public var text: String {
            switch self {
            case .notPaired: "Not paired"
            case .off: "Off"
            case .waiting: "Looking for the other device"
            case .connecting: "Connecting"
            case .syncing: "Syncing"
            case .synced: "Up to date"
            case .failed(let m): "Problem: \(m)"
            }
        }
    }

    public let role: Role
    public private(set) var status: Status = .off
    public private(set) var lastSync: Date?
    public private(set) var peerName: String?
    /// Host only: the 6-digit code shown while pairing is open.
    public private(set) var pairingCode: String?
    /// Records that changed in the last round, for the status line.
    public private(set) var lastChangeCount = 0

    public var isPaired: Bool { key != nil }

    private let config: SyncConfig
    private let store: SyncStore?

    private var listener: SyncListener?
    private var pairListener: SyncListener?
    private var browser: SyncBrowser?
    private var connections: [UUID: PeerConnection] = [:]
    private var pairConnection: PeerConnection?
    private var client: PeerConnection?
    private var clientReady = false
    private var lastEndpoints: [NWEndpoint] = []

    // Client round state.
    private var roundPlan: SyncPlan?
    private var roundRunning = false
    private var roundPending = false
    private var scheduled: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var ignoreLocalUntil = Date.distantPast
    private var running = false
    /// Client: a pair(code:) attempt is in progress (an old key may still be stored while re-pairing).
    private var pairing = false

    public init(role: Role, config: SyncConfig, store: SyncStore) {
        self.role = role
        self.config = config
        self.store = store
        lastSync = config.defaults.object(forKey: k("lastSync")) as? Date
        peerName = config.defaults.string(forKey: k("peerName"))
        status = isPaired ? .off : .notPaired
    }

    // MARK: Lifecycle

    /// Host: call when the app comes to the foreground. Client: call once at launch.
    public func start() {
        running = true
        guard let key else { status = .notPaired; return }
        let params = SyncTransport.parameters(key: key, identity: config.app)
        switch role {
        case .host:
            guard listener == nil else { return }
            do {
                let l = try SyncListener(serviceType: config.serviceType, name: Self.deviceName, parameters: params,
                                         onConnection: { [weak self] nw in Task { @MainActor in self?.accept(nw) } },
                                         onState: { [weak self] s in self?.listenerState(s) })
                listener = l
                l.start()
                status = .waiting
            } catch {
                status = .failed("couldn't open the sync service")
            }
        case .client:
            guard browser == nil else { return }
            let b = SyncBrowser(serviceType: config.serviceType) { [weak self] endpoints in self?.found(endpoints) }
            browser = b
            b.start()
            status = .waiting
            timer?.cancel()
            timer = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    guard let self else { return }
                    if self.client == nil { self.found(self.lastEndpoints) } else { self.requestRound() }
                }
            }
        }
    }

    /// Host: call when the app goes to the background (iOS would suspend the listener anyway).
    public func stop() {
        running = false
        listener?.cancel(); listener = nil
        browser?.cancel(); browser = nil
        for c in connections.values { c.cancel() }
        connections = [:]
        client?.cancel(); client = nil; clientReady = false
        timer?.cancel(); timer = nil
        scheduled?.cancel(); scheduled = nil
        roundRunning = false; roundPlan = nil
        endPairing()
        status = isPaired ? .off : .notPaired
    }

    /// Call after the app's own store saved. Host: tells the Mac to sync. Client: runs a round.
    public func localChanged() {
        guard Date() >= ignoreLocalUntil else { return }   // our own apply just saved
        switch role {
        case .host: for c in connections.values { c.send(.changed) }
        case .client: schedule(after: 1.5)
        }
    }

    /// Client: run a round now (the Sync button).
    public func syncNow() { requestRound() }

    /// Forget the other device on this side. Pair again to sync.
    public func unpair() {
        stop()
        config.defaults.removeObject(forKey: k("key"))
        config.defaults.removeObject(forKey: k("peerName"))
        config.defaults.removeObject(forKey: k("peerID"))
        peerName = nil
        status = .notPaired
    }

    // MARK: Pairing

    /// Host: show a code and accept one pairing connection while it's shown.
    public func beginPairing() {
        endPairing()
        let code = String(format: "%06d", Int.random(in: 0...999_999))
        pairingCode = code
        let params = SyncTransport.parameters(key: SyncTransport.pairingKey(code: code, app: config.app), identity: config.app + "-pair")
        do {
            let l = try SyncListener(serviceType: config.pairServiceType, name: Self.deviceName, parameters: params,
                                     onConnection: { [weak self] nw in Task { @MainActor in self?.acceptPairing(nw) } },
                                     onState: { _ in })
            pairListener = l
            l.start()
        } catch {
            pairingCode = nil
            status = .failed("couldn't open pairing")
        }
    }

    public func endPairing() {
        pairListener?.cancel(); pairListener = nil
        pairConnection?.cancel(); pairConnection = nil
        pairingCode = nil
    }

    /// Client: pair with the iPhone showing `code`.
    public func pair(code: String) {
        let digits = code.filter(\.isNumber)
        guard digits.count == 6 else { status = .failed("the code has 6 digits"); return }
        stop()
        running = true
        pairing = true
        status = .connecting
        let pairKey = SyncTransport.pairingKey(code: digits, app: config.app), identity = config.app + "-pair"
        let b = SyncBrowser(serviceType: config.pairServiceType) { [weak self] endpoints in
            guard let self, self.pairConnection == nil, let first = endpoints.first else { return }
            let params = SyncTransport.parameters(key: pairKey, identity: identity)
            let c = PeerConnection(NWConnection(to: first, using: params)) { [weak self] conn, e in self?.pairingEvent(conn, e) }
            self.pairConnection = c
            c.start()
        }
        browser = b
        b.start()
        Task { [weak self] in                       // nobody answering: wrong code or the iPhone closed pairing
            try? await Task.sleep(for: .seconds(30))
            guard let self, self.pairing else { return }
            self.pairing = false
            self.stop()
            self.status = .failed("pairing timed out. Check the code and keep the iPhone app open")
        }
    }

    private func acceptPairing(_ nw: NWConnection) {
        guard pairConnection == nil else { nw.cancel(); return }
        let c = PeerConnection(nw) { [weak self] conn, e in self?.pairingEvent(conn, e) }
        pairConnection = c
        c.start()
    }

    private func pairingEvent(_ c: PeerConnection, _ e: PeerConnection.Event) {
        guard c === pairConnection else { return }
        switch e {
        case .ready:
            if role == .client { c.send(.hello(hello)) }
        case .message(.hello(let h)) where role == .host:
            guard h.app == config.app else { c.cancel(); return }
            let newKey = SyncTransport.randomKey()   // a fresh key each pairing: an old Mac stops getting in
            c.send(.hello(hello))
            c.send(.pairKey(newKey))
            remember(peer: h)
            config.defaults.set(newKey, forKey: k("key"))
            endPairingAfterSend(c)
            listener?.cancel(); listener = nil       // reopen the sync service with the new key
            for conn in connections.values { conn.cancel() }
            connections = [:]
            if running { start() }
        case .message(.hello(let h)) where role == .client:
            guard h.app == config.app else { c.cancel(); return }
            remember(peer: h)
        case .message(.pairKey(let newKey)) where role == .client:
            pairing = false
            config.defaults.set(newKey, forKey: k("key"))
            c.cancel()
            pairConnection = nil
            browser?.cancel(); browser = nil
            status = .waiting
            start()
        case .closed(let reason):
            if pairConnection === c { pairConnection = nil }
            if role == .client, pairing {
                pairing = false
                browser?.cancel(); browser = nil
                status = .failed(reason == nil ? "pairing closed" : "wrong code, or the iPhone isn't showing it")
            }
        default: break
        }
    }

    private func endPairingAfterSend(_ c: PeerConnection) {
        pairingCode = nil
        pairListener?.cancel(); pairListener = nil
        Task { [weak self] in                       // give the key a moment to leave before closing
            try? await Task.sleep(for: .seconds(2))
            c.cancel()
            if self?.pairConnection === c { self?.pairConnection = nil }
        }
    }

    // MARK: Host

    private func listenerState(_ s: String) {
        if s.hasPrefix("failed") { status = .failed("sync service stopped"); listener = nil }
    }

    private func accept(_ nw: NWConnection) {
        let c = PeerConnection(nw) { [weak self] conn, e in self?.hostEvent(conn, e) }
        connections[c.id] = c
        c.start()
    }

    private func hostEvent(_ c: PeerConnection, _ e: PeerConnection.Event) {
        switch e {
        case .ready:
            status = .connecting
        case .message(let m):
            handleHost(m, on: c)
        case .closed:
            connections[c.id] = nil
            if connections.isEmpty, listener != nil, status != .synced { status = .waiting }
        }
    }

    private func handleHost(_ m: SyncMessage, on c: PeerConnection) {
        guard let store else { return }
        do {
            switch m {
            case .hello(let h):
                guard h.app == config.app, h.protocolVersion == SyncMessage.protocolVersion else {
                    c.send(.failure("This copy of the app is a different version. Update both."))
                    c.cancel()
                    return
                }
                remember(peer: h)
                c.send(.hello(hello))
            case .manifestRequest:
                status = .syncing
                c.send(.manifest(SyncHash.manifest(try store.syncItems())))
            case .apply(let upserts, let deletes, let want):
                status = .syncing
                if !upserts.isEmpty || !deletes.isEmpty {
                    ignoreLocalUntil = Date().addingTimeInterval(1)
                    try store.applySync(upserts: upserts, deletes: deletes)
                }
                let now = try store.syncItems()
                let items = want.compactMap { key in now[key].map { SyncItem(key: key, payload: $0) } }
                c.send(.applied(items: items, manifest: SyncHash.manifest(now)))
                finishedRound(changes: upserts.count + deletes.count + items.count)
            case .changed:
                break                                // the Mac drives rounds; nothing to do here
            case .failure(let text):
                status = .failed(text)
            default:
                break
            }
        } catch {
            c.send(.failure("the iPhone couldn't save: \(error.localizedDescription)"))
            status = .failed("couldn't save synced data")
        }
    }

    // MARK: Client

    private func found(_ endpoints: [NWEndpoint]) {
        lastEndpoints = endpoints
        guard running, client == nil, let key else { return }
        // Prefer the iPhone we paired with; any other copy of the app on the network fails the handshake anyway.
        let preferred = endpoints.first { if case .service(let name, _, _, _) = $0 { return name == peerName } else { return false } }
        guard let endpoint = preferred ?? endpoints.first else { return }
        status = .connecting
        let c = PeerConnection(NWConnection(to: endpoint, using: SyncTransport.parameters(key: key, identity: config.app))) { [weak self] conn, e in
            self?.clientEvent(conn, e)
        }
        client = c
        c.start()
    }

    private func clientEvent(_ c: PeerConnection, _ e: PeerConnection.Event) {
        guard c === client else { return }
        switch e {
        case .ready:
            c.send(.hello(hello))
        case .message(let m):
            handleClient(m)
        case .closed:
            client = nil
            clientReady = false
            roundRunning = false
            roundPlan = nil
            guard running else { return }
            status = .waiting
            // Try again shortly with what the browser last saw; a fresh Bonjour result or the minute timer also reconnects.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                guard let self, self.running, self.client == nil else { return }
                self.found(self.lastEndpoints)
            }
        }
    }

    private func handleClient(_ m: SyncMessage) {
        guard let store, let c = client else { return }
        do {
            switch m {
            case .hello(let h):
                guard h.app == config.app, h.protocolVersion == SyncMessage.protocolVersion else {
                    status = .failed("the iPhone app is a different version. Update both.")
                    c.cancel()
                    return
                }
                remember(peer: h)
                clientReady = true
                requestRound()
            case .manifest(let remote):
                let local = try store.syncItems()
                let plan = SyncPlanner.plan(local: SyncHash.manifest(local), remote: remote, base: loadBase())
                roundPlan = plan
                let upserts = plan.push.compactMap { key in local[key].map { SyncItem(key: key, payload: $0) } }
                c.send(.apply(upserts: upserts, deletes: plan.deleteRemote, want: plan.pull))
            case .applied(let items, let remote):
                let plan = roundPlan ?? SyncPlan()
                if !items.isEmpty || !plan.deleteLocal.isEmpty {
                    ignoreLocalUntil = Date().addingTimeInterval(1)
                    try store.applySync(upserts: items, deletes: plan.deleteLocal)
                }
                let now = SyncHash.manifest(try store.syncItems())
                saveBase(SyncPlanner.agreed(now, remote))
                roundPlan = nil
                roundRunning = false
                finishedRound(changes: plan.changeCount)
                if roundPending { roundPending = false; requestRound() }
            case .changed:
                schedule(after: 1.5)
            case .failure(let text):
                status = .failed(text)
                roundRunning = false
                roundPlan = nil
            default:
                break
            }
        } catch {
            status = .failed("couldn't save synced data")
            roundRunning = false
            roundPlan = nil
        }
    }

    private func schedule(after seconds: Double) {
        guard role == .client else { return }
        scheduled?.cancel()
        scheduled = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.requestRound()
        }
    }

    private func requestRound() {
        guard role == .client, let c = client, clientReady else { return }
        if roundRunning { roundPending = true; return }
        roundRunning = true
        status = .syncing
        c.send(.manifestRequest)
    }

    private func finishedRound(changes: Int) {
        lastChangeCount = changes
        lastSync = Date()
        config.defaults.set(lastSync, forKey: k("lastSync"))
        status = .synced
    }

    // MARK: Identity and storage

    private var key: Data? { config.defaults.data(forKey: k("key")) }

    private var deviceID: String {
        if let id = config.defaults.string(forKey: k("deviceID")) { return id }
        let id = UUID().uuidString
        config.defaults.set(id, forKey: k("deviceID"))
        return id
    }

    private var hello: SyncHello {
        SyncHello(deviceID: deviceID, deviceName: Self.deviceName, app: config.app, protocolVersion: SyncMessage.protocolVersion)
    }

    private func remember(peer h: SyncHello) {
        peerName = h.deviceName
        config.defaults.set(h.deviceName, forKey: k("peerName"))
        config.defaults.set(h.deviceID, forKey: k("peerID"))
    }

    public static var deviceName: String {
        #if os(macOS)
        Host.current().localizedName ?? "Mac"
        #else
        "iPhone"
        #endif
    }

    private func k(_ name: String) -> String { "PeerSync.\(config.app).\(name)" }

    /// The base lives on the Mac only (it drives the rounds), one file per paired iPhone.
    private var baseURL: URL? {
        guard let peer = config.defaults.string(forKey: k("peerID")),
              let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
                .appendingPathComponent("PeerSync", isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(config.app)-base-\(peer).json")
    }

    private func loadBase() -> [String: String] {
        guard let url = baseURL, let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    private func saveBase(_ base: [String: String]) {
        guard let url = baseURL, let data = try? JSONEncoder().encode(base) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
