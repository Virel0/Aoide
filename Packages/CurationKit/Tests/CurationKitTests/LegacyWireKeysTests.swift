import Foundation
import GRDB
import Testing
@testable import CurationKit

/// Until Melete rewrites its stored payloads, the track id and a playlist's source
/// travel under their old names: pushed exactly as before, pulled under either.
@Suite("Legacy wire names")
struct LegacyWireKeysTests {
    private static let track = LegacyWireKeys.trackId
    private static let source = LegacyWireKeys.sourcePlaylistId

    /// A record and the payload the build before the rename pushed for it.
    private struct Captured: Sendable {
        let name: String
        let record: any Encodable & Sendable
        let bytes: String
    }

    /// Captured from the build before the rename, through its `CurationStore.json`.
    /// Only the two wire names are spliced in, at the places that build put them.
    private static let pushedBefore: [Captured] = [
        Captured(name: "playlist", record: Playlist(
            id: "p1", name: "Café / Nights ✨ \"quoted\"", notes: "line\nbreak", folderId: "f1",
            sortIndex: "a0", updatedAt: 1_700_000_000_123, originDevice: "phone",
            fieldUpdatedAt: ["name": 1_700_000_000_001, "sourcePlaylistId": 1_700_000_000_002, "notes": 1_700_000_000_003],
            sourcePlaylistId: "src-1", artworkItemId: "al1", imageHash: "abc", imageMime: "image/png"
        ), bytes: #"{"artworkItemId":"al1","deleted":false,"#
            + #""fieldUpdatedAt":{"name":1700000000001,"notes":1700000000003,"\#(source)":1700000000002},"#
            + #""folderId":"f1","id":"p1","imageHash":"abc","imageMime":"image\/png","isSmart":false,"#
            + #""name":"Café \/ Nights ✨ \"quoted\"","notes":"line\nbreak","originDevice":"phone","#
            + #""sortIndex":"a0","\#(source)":"src-1","updatedAt":1700000000123}"#),
        Captured(
            name: "playlist without a source",
            record: Playlist(id: "p2", name: "Plain", sortIndex: "a1", updatedAt: 5, originDevice: "desk"),
            bytes: #"{"deleted":false,"id":"p2","isSmart":false,"name":"Plain","originDevice":"desk","#
                + #""sortIndex":"a1","updatedAt":5}"#
        ),
        Captured(name: "playlist item", record: PlaylistItem(
            id: "i1", playlistId: "p1", trackId: "t1", contentKey: "artist|album|title|200",
            position: "a0", updatedAt: 9_007_199_254_740_993, deleted: true, originDevice: "phone"
        ), bytes: #"{"contentKey":"artist|album|title|200","deleted":true,"id":"i1","\#(track)":"t1","#
            + #""originDevice":"phone","playlistId":"p1","position":"a0","updatedAt":9007199254740993}"#),
        Captured(name: "waiting item", record: PlaylistItem(
            id: "i2", playlistId: "p1",
            pending: PendingSong(requestId: 42, title: "Waiting", artist: "Someone", durationMs: 1000),
            position: "a1", updatedAt: 7, originDevice: "phone"
        ), bytes: #"{"deleted":false,"id":"i2","originDevice":"phone","#
            + #""pending":{"album":null,"artist":"Someone","durationMs":1000,"requestId":42,"title":"Waiting","why":null},"#
            + #""playlistId":"p1","position":"a1","updatedAt":7}"#),
        Captured(
            name: "like",
            record: Like(id: "l1", trackId: "t1", contentKey: "k", liked: true, updatedAt: 8, originDevice: "phone"),
            bytes: #"{"contentKey":"k","deleted":false,"id":"l1","\#(track)":"t1","liked":true,"#
                + #""originDevice":"phone","updatedAt":8}"#
        ),
        Captured(name: "track flags", record: TrackFlags(
            id: "tf1", trackId: "t1", contentKey: "k", notInterested: true, updatedAt: 10, originDevice: "phone",
            fieldUpdatedAt: ["trackId": 11, "notInterested": 12, "dontCount": 13]
        ), bytes: #"{"contentKey":"k","deleted":false,"dontCount":false,"#
            + #""fieldUpdatedAt":{"dontCount":13,"\#(track)":11,"notInterested":12},"#
            + #""id":"tf1","\#(track)":"t1","notInterested":true,"originDevice":"phone","updatedAt":10}"#),
        Captured(name: "track flags without stamps", record: TrackFlags(
            id: "tf2", trackId: "t2", contentKey: "k2", dontCount: true, updatedAt: 14, originDevice: "desk"
        ), bytes: #"{"contentKey":"k2","deleted":false,"dontCount":true,"id":"tf2","\#(track)":"t2","#
            + #""notInterested":false,"originDevice":"desk","updatedAt":14}"#),
        Captured(name: "play event", record: PlayEvent(
            id: "e1", trackId: "t1", contentKey: "k", startedAt: 100, endedAt: 200, msPlayed: 100,
            completed: true, source: .playlist, activity: .focus, originDevice: "phone"
        ), bytes: #"{"activity":"focus","completed":true,"contentKey":"k","endedAt":200,"id":"e1","#
            + #""\#(track)":"t1","msPlayed":100,"originDevice":"phone","skipped":false,"source":"playlist","#
            + #""startedAt":100}"#),
        Captured(name: "queue", record: QueueState(
            deviceId: "phone", deviceName: "Alex's phone", trackIds: ["t1", "t2"],
            position: 1, elapsedMs: 3000, updatedAt: 15
        ), bytes: #"{"deviceId":"phone","deviceName":"Alex's phone","elapsedMs":3000,"originDevice":"phone","#
            + #""position":1,"trackIds":"[\"t1\",\"t2\"]","updatedAt":15}"#),
        Captured(
            name: "folder",
            record: Folder(id: "f1", name: "Folder", sortIndex: "a0", updatedAt: 16, originDevice: "phone",
                           fieldUpdatedAt: ["name": 17]),
            bytes: #"{"deleted":false,"fieldUpdatedAt":{"name":17},"id":"f1","name":"Folder","#
                + #""originDevice":"phone","sortIndex":"a0","updatedAt":16}"#
        ),
        Captured(
            name: "album like",
            record: AlbumLike(id: "al1", albumId: "a1", contentKey: "artist|album", liked: false,
                              updatedAt: 18, originDevice: "phone"),
            bytes: #"{"albumId":"a1","contentKey":"artist|album","deleted":false,"id":"al1","liked":false,"#
                + #""originDevice":"phone","updatedAt":18}"#
        ),
    ]

    // MARK: - Pushing

    @Test("what is pushed is byte for byte what the build before the rename pushed")
    func pushedUnchanged() throws {
        for captured in Self.pushedBefore {
            #expect(try CurationStore.json(captured.record) == captured.bytes, "\(captured.name)")
        }
    }

    @Test("an op written through the store carries the old bytes")
    func storeOpUnchanged() throws {
        let store = try CurationStore.inMemory(deviceId: "phone")
        try store.record(Like(id: "l1", trackId: "t1", contentKey: "k", liked: true, updatedAt: 0, originDevice: "x"), at: 8)
        let op = try #require(try store.pendingOps().last)
        #expect(op.payload == Self.pushedBefore.first { $0.name == "like" }?.bytes)
    }

    // MARK: - Pulling

    /// A payload under this build's names, as the Melete release that rewrites
    /// them will serve it.
    private func newNames(_ record: some Encodable) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(record))
    }

    /// Applies `payload` to a fresh store and reads back the row it made.
    private func pulled<R: FetchableRecord & TableRecord>(
        _ entity: SyncEntity, _ payload: JSONValue, as type: R.Type, key: String
    ) throws -> R? {
        let store = try CurationStore.inMemory(deviceId: "phone")
        try store.applyOne(Wire.pulledRaw(entity: entity.wireName, entityId: key, payload: payload))
        return try store.read { try R.fetchOne($0, key: key) }
    }

    @Test("a pulled payload reads the same under the old names and the new")
    func pulledEitherName() throws {
        let playlist = Playlist(
            id: "p1", name: "Mix", sortIndex: "a0", updatedAt: 500, originDevice: "mac",
            fieldUpdatedAt: ["name": 400, "sourcePlaylistId": 450], sourcePlaylistId: "src-1"
        )
        let item = PlaylistItem(id: "i1", playlistId: "p1", trackId: "t1", contentKey: "k1",
                                position: "a0", updatedAt: 500, originDevice: "mac")
        let like = Like(id: "l1", trackId: "t1", contentKey: "k1", liked: true, updatedAt: 500, originDevice: "mac")
        let flags = TrackFlags(id: "f1", trackId: "t1", contentKey: "k1", notInterested: true, updatedAt: 500,
                               originDevice: "mac", fieldUpdatedAt: ["trackId": 300, "notInterested": 500])
        let event = PlayEvent(id: "e1", trackId: "t1", contentKey: "k1", startedAt: 100, endedAt: 400,
                              msPlayed: 300, completed: true, originDevice: "mac")

        for payload in [try Wire.payload(playlist), try newNames(playlist)] {
            #expect(try pulled(.playlist, payload, as: Playlist.self, key: "p1") == playlist)
        }
        for payload in [try Wire.payload(item), try newNames(item)] {
            #expect(try pulled(.playlistItem, payload, as: PlaylistItem.self, key: "i1") == item)
        }
        for payload in [try Wire.payload(like), try newNames(like)] {
            #expect(try pulled(.like, payload, as: Like.self, key: "l1") == like)
        }
        for payload in [try Wire.payload(flags), try newNames(flags)] {
            #expect(try pulled(.trackFlags, payload, as: TrackFlags.self, key: "f1") == flags)
        }
        for payload in [try Wire.payload(event), try newNames(event)] {
            #expect(try pulled(.playEvent, payload, as: PlayEvent.self, key: "e1") == event)
        }
    }

    @Test("the old payloads really do carry the old names")
    func oldPayloadsAreOld() throws {
        let flags = TrackFlags(id: "f1", trackId: "t1", contentKey: "k1", updatedAt: 1,
                               originDevice: "mac", fieldUpdatedAt: ["trackId": 1])
        let fields = try #require(try Wire.payload(flags).objectValue)
        #expect(fields[Self.track] == .string("t1"))
        #expect(fields["trackId"] == nil)
        #expect(fields["fieldUpdatedAt"]?.objectValue?.keys.sorted() == [Self.track])
    }

    @Test("a payload carrying both names is read under the new one")
    func bothNames() {
        let payload: JSONValue = .object([
            "trackId": .string("new"), Self.track: .string("old"),
            "fieldUpdatedAt": .object(["trackId": .int(2), Self.track: .int(1)]),
        ])
        #expect(LegacyWireKeys.reading(payload) == .object([
            "trackId": .string("new"), "fieldUpdatedAt": .object(["trackId": .int(2)]),
        ]))
    }
}
