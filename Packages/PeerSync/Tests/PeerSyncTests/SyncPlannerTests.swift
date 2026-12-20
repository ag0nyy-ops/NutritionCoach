import Foundation
import Testing
@testable import PeerSync

struct SyncPlannerTests {
    @Test func firstSyncPullsAndPushesEverything() {
        let p = SyncPlanner.plan(local: ["a": "1"], remote: ["b": "2"], base: [:])
        #expect(p.push == ["a"])
        #expect(p.pull == ["b"])
        #expect(p.conflicts == 0)
    }

    @Test func sameOnBothSidesDoesNothing() {
        #expect(SyncPlanner.plan(local: ["a": "1"], remote: ["a": "1"], base: [:]).isEmpty)
    }

    @Test func oneSidedEditWins() {
        let p = SyncPlanner.plan(local: ["a": "2"], remote: ["a": "1"], base: ["a": "1"])
        #expect(p.push == ["a"])
        let q = SyncPlanner.plan(local: ["a": "1"], remote: ["a": "3"], base: ["a": "1"])
        #expect(q.pull == ["a"])
    }

    @Test func deletesCarryOver() {
        let p = SyncPlanner.plan(local: [:], remote: ["a": "1"], base: ["a": "1"])
        #expect(p.deleteRemote == ["a"])
        let q = SyncPlanner.plan(local: ["a": "1"], remote: [:], base: ["a": "1"])
        #expect(q.deleteLocal == ["a"])
    }

    @Test func editBeatsDelete() {
        let p = SyncPlanner.plan(local: [:], remote: ["a": "2"], base: ["a": "1"])
        #expect(p.pull == ["a"])
        #expect(p.conflicts == 1)
        let q = SyncPlanner.plan(local: ["a": "2"], remote: [:], base: ["a": "1"])
        #expect(q.push == ["a"])
    }

    @Test func bothEditedPhoneWins() {
        let p = SyncPlanner.plan(local: ["a": "2"], remote: ["a": "3"], base: ["a": "1"])
        #expect(p.pull == ["a"])
        #expect(p.conflicts == 1)
    }

    @Test func deletedOnBothIsQuiet() {
        #expect(SyncPlanner.plan(local: [:], remote: [:], base: ["a": "1"]).isEmpty)
    }

    @Test func agreedKeepsOnlyMatches() {
        #expect(SyncPlanner.agreed(["a": "1", "b": "2"], ["a": "1", "b": "9"]) == ["a": "1"])
    }

    @Test func messagesRoundTrip() throws {
        let m = SyncMessage.apply(upserts: [SyncItem(key: "log:1", payload: Data("{}".utf8))], deletes: ["x"], want: ["y"])
        #expect(try SyncMessage.decode(m.encoded()) == m)
    }
}
