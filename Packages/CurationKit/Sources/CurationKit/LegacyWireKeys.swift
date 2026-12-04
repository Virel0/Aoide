import Foundation

/// The two payload fields Melete still stores under the names of the server Aoide
/// began on, and the only place those names are written down.
///
/// Locally the fields are `trackId` and `sourcePlaylistId`. Melete stores payloads
/// verbatim and hands them back as they were written, so every op already on the
/// server, and every op from a build before the rename, carries the old names.
/// Until a Melete release rewrites those stored payloads, what this build pushes
/// keeps the old names, byte for byte as before, and what it pulls is read under
/// either. Their stamps in `fieldUpdatedAt` are keyed by field name, so they are
/// renamed the same way.
///
/// The next step, once Melete has rewritten the stored payloads, deletes this type
/// and its two call sites (`CurationStore.json` and `InboundApplier.decodeRow`),
/// and pushes the new names.
enum LegacyWireKeys {
    /// The wire name of `trackId`.
    static let trackId = "jellyfinId"
    /// The wire name of `sourcePlaylistId`.
    static let sourcePlaylistId = "sourceJellyfinId"

    /// Each field's name in this build, and the name it still has on the wire.
    private static let names: [(local: String, wire: String)] = [
        ("trackId", trackId),
        ("sourcePlaylistId", sourcePlaylistId),
    ]

    /// A payload about to be pushed, with the two fields under their wire names.
    static func writing(_ payload: JSONValue) -> JSONValue {
        renaming(payload, names.map { ($0.local, $0.wire) })
    }

    /// A pulled payload with the two fields under this build's names, whichever
    /// names it was written with. Where a payload carries both, the new name wins.
    static func reading(_ payload: JSONValue) -> JSONValue {
        renaming(payload, names.map { ($0.wire, $0.local) })
    }

    /// Renames top-level keys, and the same keys inside `fieldUpdatedAt`. Rows are
    /// flat, so nothing deeper names a field.
    private static func renaming(_ payload: JSONValue, _ pairs: [(from: String, to: String)]) -> JSONValue {
        guard var fields = payload.objectValue else { return payload }
        fields = renamingKeys(fields, pairs)
        if let stamps = fields["fieldUpdatedAt"]?.objectValue {
            fields["fieldUpdatedAt"] = .object(renamingKeys(stamps, pairs))
        }
        return .object(fields)
    }

    private static func renamingKeys(
        _ fields: [String: JSONValue],
        _ pairs: [(from: String, to: String)]
    ) -> [String: JSONValue] {
        var result = fields
        for (from, to) in pairs {
            guard let value = result.removeValue(forKey: from) else { continue }
            if result[to] == nil { result[to] = value }
        }
        return result
    }
}
