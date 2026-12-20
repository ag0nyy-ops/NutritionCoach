import Foundation

// The merge rules, kept pure so they can be tested without a network.
//
// Every record an app syncs has a key ("log:<uuid>") and a hash of its contents. The device that starts a sync (the Mac) compares three
// lists of key -> hash: what it has now, what the iPhone has now, and what both had when their last sync finished (`base`). That tells
// it who changed what since then, so edits and deletes on either side carry over without timestamps on the records.

/// What one sync round does.
public struct SyncPlan: Sendable, Equatable {
    /// Keys whose remote copy replaces (or becomes) the local one.
    public var pull: [String] = []
    /// Keys deleted on the other device since the last sync.
    public var deleteLocal: [String] = []
    /// Keys whose local copy goes to the other device.
    public var push: [String] = []
    /// Keys deleted here since the last sync.
    public var deleteRemote: [String] = []
    /// Records both devices changed differently since the last sync (settled by `SyncPlanner.Winner`).
    public var conflicts = 0

    public init() {}
    public var isEmpty: Bool { pull.isEmpty && deleteLocal.isEmpty && push.isEmpty && deleteRemote.isEmpty }
    public var changeCount: Int { pull.count + deleteLocal.count + push.count + deleteRemote.count }
}

public enum SyncPlanner {
    /// Who wins when both devices changed the same record. An edit always beats a delete, whichever side made it.
    public enum Winner: Sendable { case local, remote }

    public static func plan(local: [String: String], remote: [String: String], base: [String: String], tieWinner: Winner = .remote) -> SyncPlan {
        var p = SyncPlan()
        let keys = Set(local.keys).union(remote.keys).union(base.keys)
        for k in keys.sorted() {
            let l = local[k], r = remote[k], b = base[k]
            if l == r { continue }
            let localChanged = l != b, remoteChanged = r != b
            let winner: Winner
            if localChanged && !remoteChanged { winner = .local }
            else if remoteChanged && !localChanged { winner = .remote }
            else {
                p.conflicts += 1
                if l == nil { winner = .remote } else if r == nil { winner = .local } else { winner = tieWinner }
            }
            switch winner {
            case .local: if l == nil { p.deleteRemote.append(k) } else { p.push.append(k) }
            case .remote: if r == nil { p.deleteLocal.append(k) } else { p.pull.append(k) }
            }
        }
        return p
    }

    /// The base to keep after a round: only the records both devices now hold with the same contents. Anything that still differs (a
    /// write that failed half way) is left out, so the next round treats it as changed on both sides instead of trusting it.
    public static func agreed(_ a: [String: String], _ b: [String: String]) -> [String: String] {
        a.filter { b[$0.key] == $0.value }
    }
}
