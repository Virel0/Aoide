import Foundation
import GRDB

public extension CurationStore {
    /// Applies the changes from other devices that a build before this one set aside
    /// because it couldn't read them.
    ///
    /// Two kinds: a waiting song (a playlist item with `pending` and no track id),
    /// and anything whose payload didn't decode into the row that build had, as when
    /// Melete renamed `jellyfinId` to `trackId` under a build that knew only the old
    /// name. The pull cursor has moved past them since, so the server won't offer
    /// them again: the quarantined copy is the only one. Each goes through the
    /// ordinary merge, so a newer copy already here still wins, and leaves
    /// quarantine unless it is refused again.
    @discardableResult
    func replayQuarantinedInbound(now: Millis = Date().millis) throws -> SyncReport {
        try writeLocal { db in
            let held = try QuarantinedOp
                .filter(Column("direction") == SyncDirection.inbound.rawValue)
                .fetchAll(db)
            var applier = InboundApplier(policy: .default, now: now)
            for row in held {
                guard let op = Self.pulledOp(replaying: row) else { continue }
                let refusedBefore = applier.report.quarantinedInbound
                try applier.apply(op, in: db)
                if applier.report.quarantinedInbound == refusedBefore {
                    _ = try QuarantinedOp.deleteOne(db, key: row.opId)
                }
            }
            return applier.report
        }
    }

    /// The pulled op a set-aside change came in as, near enough to merge: its own
    /// payload, timed by its own `updatedAt` and received when it was set aside.
    /// `nil` for anything this build has no more reason to read than the last.
    private static func pulledOp(replaying row: QuarantinedOp) -> PulledOp? {
        guard let payload = try? JSONDecoder().decode(JSONValue.self, from: Data(row.payload.utf8)),
              let fields = payload.objectValue,
              isWaitingSong(row, fields) || row.reason.hasPrefix(Self.undecodable)
        else { return nil }
        let updatedAt = if case .int(let value)? = fields["updatedAt"] { value } else { row.quarantinedAt }
        return PulledOp(
            opId: row.opId,
            entity: row.entity,
            entityId: row.entityId,
            operation: fields["deleted"]?.isFlagSet == true ? Op.Kind.delete.rawValue : Op.Kind.upsert.rawValue,
            payload: payload,
            createdAt: updatedAt,
            seq: 0,
            deviceId: fields["originDevice"]?.stringValue ?? "",
            receivedAt: row.quarantinedAt
        )
    }

    private static func isWaitingSong(_ row: QuarantinedOp, _ fields: [String: JSONValue]) -> Bool {
        row.entity == SyncEntity.playlistItem.wireName && fields["pending"]?.objectValue != nil
    }

    /// How the reason for a payload that didn't decode begins, whatever the detail.
    private static var undecodable: String { SyncFault.undecodablePayload("").reason }
}
