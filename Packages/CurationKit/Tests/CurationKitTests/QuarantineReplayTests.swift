import Foundation
import GRDB
import Testing
@testable import CurationKit

@Suite("Changes an older build set aside")
struct QuarantineReplayTests {
    private func store() throws -> CurationStore { try .inMemory(deviceId: "phone") }

    /// What a build that knew only `jellyfinId` said of a play carrying `trackId`.
    private let oldBuildReason = SyncFault.undecodablePayload(
        #"keyNotFound(CodingKeys(stringValue: "jellyfinId", intValue: nil))"#
    ).reason

    private func play(id: String = "e1") -> PlayEvent {
        PlayEvent(id: id, trackId: "t1", contentKey: "k1", startedAt: 5_000,
                  msPlayed: 1_000, originDevice: "mac")
    }

    private func setAside(_ store: CurationStore, id: String = "e1", payload: String, reason: String) throws {
        try store.writeLocal { db in
            try QuarantinedOp(
                opId: "op-\(id)", entity: SyncEntity.playEvent.wireName, entityId: id,
                direction: .inbound, reason: reason, payload: payload, quarantinedAt: 6_000
            ).insert(db)
        }
    }

    private func plays(_ store: CurationStore) throws -> Int {
        try store.read { try PlayEvent.fetchCount($0) }
    }

    @Test("a play an older build couldn't read is added on the next sync")
    func replaysUndecodedPlay() throws {
        let store = try store()
        try setAside(store, payload: try Wire.text(Wire.payload(play())), reason: oldBuildReason)

        let report = try store.replayQuarantinedInbound(now: 7_000)
        #expect(report.applied == 1)
        #expect(try plays(store) == 1)
        #expect(try store.quarantineCount() == 0)
        #expect(try store.pendingOps().isEmpty)
    }

    @Test("a play this build can't read either stays set aside")
    func keepsStillUndecodable() throws {
        let store = try store()
        try setAside(store, payload: #"{"id":"e1","originDevice":"mac"}"#, reason: oldBuildReason)

        try store.replayQuarantinedInbound(now: 7_000)
        #expect(try plays(store) == 0)
        #expect(try store.quarantineCount() == 1)
    }

    @Test("a change set aside for another reason stays where it is")
    func leavesOtherReasons() throws {
        let store = try store()
        try setAside(store, payload: try Wire.text(Wire.payload(play())),
                     reason: SyncFault.unknownEntity("plays").reason)

        try store.replayQuarantinedInbound(now: 7_000)
        #expect(try plays(store) == 0)
        #expect(try store.quarantineCount() == 1)
    }
}
