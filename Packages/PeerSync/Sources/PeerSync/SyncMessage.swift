import Foundation
import CryptoKit

/// One synced record: its key ("food:<uuid>") and its contents as canonical JSON (sorted keys), so the same record hashes the same on
/// every device.
public struct SyncItem: Codable, Sendable, Equatable {
    public var key: String
    public var payload: Data
    public init(key: String, payload: Data) { self.key = key; self.payload = payload }
}

public enum SyncHash {
    /// SHA-256 of the payload, hex.
    public static func of(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    public static func manifest(_ items: [String: Data]) -> [String: String] { items.mapValues(of) }
}

public struct SyncHello: Codable, Sendable, Equatable {
    public var deviceID: String
    public var deviceName: String
    /// "nutrition" / "liquid": a Liquid Mac never talks to the Nutrition phone app by mistake.
    public var app: String
    public var protocolVersion: Int
}

/// What goes over the wire, one JSON message per frame. The Mac (client) drives every round; the iPhone (host) answers.
public enum SyncMessage: Codable, Sendable, Equatable {
    case hello(SyncHello)
    /// Client -> host: send me your key -> hash list.
    case manifestRequest
    /// Host -> client.
    case manifest([String: String])
    /// Client -> host: store these, delete these, and send me the contents of `want`.
    case apply(upserts: [SyncItem], deletes: [String], want: [String])
    /// Host -> client: the records asked for and the host's list after applying.
    case applied(items: [SyncItem], manifest: [String: String])
    /// Either way: something changed here, a round is worth running.
    case changed
    /// Host -> client, only on the pairing connection: the long-term key for every later connection.
    case pairKey(Data)
    case failure(String)

    public static let protocolVersion = 1

    func encoded() throws -> Data { try JSONEncoder().encode(self) }
    static func decode(_ data: Data) throws -> SyncMessage { try JSONDecoder().decode(SyncMessage.self, from: data) }
}
