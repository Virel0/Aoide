import Foundation
import GRDB
import Testing
@testable import CurationKit

/// The track id and a playlist's source travel as `trackId` and `sourcePlaylistId`,
/// the names they have in the app's tables, pushed and pulled alike.
@Suite("Wire names")
struct WireNamesTests {
    /// A record and the exact payload pushed for it.
    private struct Pinned: Sendable {
        let name: String
        let record: any Encodable & Sendable
        let bytes: String
    }

    /// Every syncable record, through `CurationStore.json`, byte for byte.
    private static let pushed: [Pinned] = [
        Pinned(name: "playlist", record: Playlist(
            id: "p1", name: "Café / Nights ✨ \"quoted\"", notes: "line\nbreak", folderId: "f1",
            sortIndex: "a0", updatedAt: 1_700_000_000_123, originDevice: "phone",
            fieldUpdatedAt: ["name": 1_700_000_000_001, "sourcePlaylistId": 1_700_000_000_002, "notes": 1_700_000_000_003],
            sourcePlaylistId: "src-1", artworkItemId: "al1", imageHash: "abc", imageMime: "image/png"
        ), bytes: #"{"artworkItemId":"al1","deleted":false,"#
            + #""fieldUpdatedAt":{"name":1700000000001,"notes":1700000000003,"sourcePlaylistId":1700000000002},"#
            + #""folderId":"f1","id":"p1","imageHash":"abc","imageMime":"image\/png","isSmart":false,"#
            + #""name":"Café \/ Nights ✨ \"quoted\"","notes":"line\nbreak","originDevice":"phone","#
            + #""sortIndex":"a0","sourcePlaylistId":"src-1","updatedAt":1700000000123}"#),
        Pinned(
            name: "playlist without a source",
            record: Playlist(id: "p2", name: "Plain", sortIndex: "a1", updatedAt: 5, originDevice: "desk"),
            bytes: #"{"deleted":false,"id":"p2","isSmart":false,"name":"Plain","originDevice":"desk","#
                + #""sortIndex":"a1","updatedAt":5}"#
        ),
        Pinned(name: "playlist item", record: PlaylistItem(
            id: "i1", playlistId: "p1", trackId: "t1", contentKey: "artist|album|title|200",
            position: "a0", updatedAt: 9_007_199_254_740_993, deleted: true, originDevice: "phone"
        ), bytes: #"{"contentKey":"artist|album|title|200","deleted":true,"id":"i1","#
            + #""originDevice":"phone","playlistId":"p1","position":"a0","trackId":"t1","updatedAt":9007199254740993}"#),
        Pinned(name: "waiting item", record: PlaylistItem(
            id: "i2", playlistId: "p1",
            pending: PendingSong(requestId: 42, title: "Waiting", artist: "Someone", durationMs: 1000),
            position: "a1", updatedAt: 7, originDevice: "phone"
        ), bytes: #"{"deleted":false,"id":"i2","originDevice":"phone","#
            + #""pending":{"album":null,"artist":"Someone","durationMs":1000,"requestId":42,"title":"Waiting","why":null},"#
            + #""playlistId":"p1","position":"a1","updatedAt":7}"#),
        Pinned(
            name: "like",
            record: Like(id: "l1", trackId: "t1", contentKey: "k", liked: true, updatedAt: 8, originDevice: "phone"),
            bytes: #"{"contentKey":"k","deleted":false,"id":"l1","liked":true,"#
                + #""originDevice":"phone","trackId":"t1","updatedAt":8}"#
        ),
        Pinned(name: "track flags", record: TrackFlags(
            id: "tf1", trackId: "t1", contentKey: "k", notInterested: true, updatedAt: 10, originDevice: "phone",
            fieldUpdatedAt: ["trackId": 11, "notInterested": 12, "dontCount": 13]
        ), bytes: #"{"contentKey":"k","deleted":false,"dontCount":false,"#
            + #""fieldUpdatedAt":{"dontCount":13,"notInterested":12,"trackId":11},"#
            + #""id":"tf1","notInterested":true,"originDevice":"phone","trackId":"t1","updatedAt":10}"#),
        Pinned(name: "track flags without stamps", record: TrackFlags(
            id: "tf2", trackId: "t2", contentKey: "k2", dontCount: true, updatedAt: 14, originDevice: "desk"
        ), bytes: #"{"contentKey":"k2","deleted":false,"dontCount":true,"id":"tf2","#
            + #""notInterested":false,"originDevice":"desk","trackId":"t2","updatedAt":14}"#),
        Pinned(name: "play event", record: PlayEvent(
            id: "e1", trackId: "t1", contentKey: "k", startedAt: 100, endedAt: 200, msPlayed: 100,
            completed: true, source: .playlist, activity: .focus, originDevice: "phone"
        ), bytes: #"{"activity":"focus","completed":true,"contentKey":"k","endedAt":200,"id":"e1","#
            + #""msPlayed":100,"originDevice":"phone","skipped":false,"source":"playlist","#
            + #""startedAt":100,"trackId":"t1"}"#),
        Pinned(name: "queue", record: QueueState(
            deviceId: "phone", deviceName: "Alex's phone", trackIds: ["t1", "t2"],
            position: 1, elapsedMs: 3000, updatedAt: 15
        ), bytes: #"{"deviceId":"phone","deviceName":"Alex's phone","elapsedMs":3000,"originDevice":"phone","#
            + #""position":1,"trackIds":"[\"t1\",\"t2\"]","updatedAt":15}"#),
        Pinned(
            name: "folder",
            record: Folder(id: "f1", name: "Folder", sortIndex: "a0", updatedAt: 16, originDevice: "phone",
                           fieldUpdatedAt: ["name": 17]),
            bytes: #"{"deleted":false,"fieldUpdatedAt":{"name":17},"id":"f1","name":"Folder","#
                + #""originDevice":"phone","sortIndex":"a0","updatedAt":16}"#
        ),
        Pinned(
            name: "album like",
            record: AlbumLike(id: "al1", albumId: "a1", contentKey: "artist|album", liked: false,
                              updatedAt: 18, originDevice: "phone"),
            bytes: #"{"albumId":"a1","contentKey":"artist|album","deleted":false,"id":"al1","liked":false,"#
                + #""originDevice":"phone","updatedAt":18}"#
        ),
    ]

    // MARK: - Pushing

    @Test("what is pushed carries the new names, byte for byte")
    func pushedBytes() throws {
        for pinned in Self.pushed {
            #expect(try CurationStore.json(pinned.record) == pinned.bytes, "\(pinned.name)")
        }
    }

    @Test("an op written through the store carries the new names")
    func storeOp() throws {
        let store = try CurationStore.inMemory(deviceId: "phone")
        try store.record(Like(id: "l1", trackId: "t1", contentKey: "k", liked: true, updatedAt: 0, originDevice: "x"), at: 8)
        let op = try #require(try store.pendingOps().last)
        #expect(op.payload == Self.pushed.first { $0.name == "like" }?.bytes)
        #expect(op.payload.contains(#""trackId":"t1""#))
    }

    @Test("a pushed payload names its fields exactly as the tables do")
    func pushedKeys() throws {
        let flags = TrackFlags(id: "f1", trackId: "t1", contentKey: "k1", updatedAt: 1,
                               originDevice: "mac", fieldUpdatedAt: ["trackId": 1])
        let fields = try #require(try Wire.payload(flags).objectValue)
        #expect(fields["trackId"] == .string("t1"))
        #expect(Set(fields.keys) == [
            "id", "trackId", "contentKey", "notInterested", "dontCount", "updatedAt", "deleted",
            "originDevice", "fieldUpdatedAt",
        ])
        #expect(fields["fieldUpdatedAt"]?.objectValue?.keys.sorted() == ["trackId"])

        let playlist = Playlist(id: "p1", name: "Mix", sortIndex: "a0", updatedAt: 1, originDevice: "mac",
                                fieldUpdatedAt: ["sourcePlaylistId": 1], sourcePlaylistId: "src-1")
        let list = try #require(try Wire.payload(playlist).objectValue)
        #expect(list["sourcePlaylistId"] == .string("src-1"))
        #expect(list["fieldUpdatedAt"]?.objectValue?.keys.sorted() == ["sourcePlaylistId"])
    }

    // MARK: - Pulling

    /// Applies `payload` to a fresh store and reads back the row it made.
    private func pulled<R: FetchableRecord & TableRecord>(
        _ entity: SyncEntity, _ payload: JSONValue, as type: R.Type, key: String
    ) throws -> R? {
        let store = try CurationStore.inMemory(deviceId: "phone")
        try store.applyOne(Wire.pulledRaw(entity: entity.wireName, entityId: key, payload: payload))
        return try store.read { try R.fetchOne($0, key: key) }
    }

    @Test("a pulled payload under the new names reads back as it was pushed")
    func pulledNewNames() throws {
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

        #expect(try pulled(.playlist, Wire.payload(playlist), as: Playlist.self, key: "p1") == playlist)
        #expect(try pulled(.playlistItem, Wire.payload(item), as: PlaylistItem.self, key: "i1") == item)
        #expect(try pulled(.like, Wire.payload(like), as: Like.self, key: "l1") == like)
        #expect(try pulled(.trackFlags, Wire.payload(flags), as: TrackFlags.self, key: "f1") == flags)
        #expect(try pulled(.playEvent, Wire.payload(event), as: PlayEvent.self, key: "e1") == event)
    }

    @Test("a pulled like with no trackId is refused, not read under another name")
    func pulledWithoutTrackId() throws {
        let like = Like(id: "l1", trackId: "t1", contentKey: "k1", liked: true, updatedAt: 500, originDevice: "mac")
        var fields = try #require(try Wire.payload(like).objectValue)
        fields["trackId"] = nil
        let store = try CurationStore.inMemory(deviceId: "phone")
        let report = try store.applyOne(Wire.pulledRaw(entity: SyncEntity.like.wireName, entityId: "l1",
                                                        payload: .object(fields)))
        #expect(report.quarantinedInbound == 1)
        #expect(try store.read { try Like.fetchOne($0, key: "l1") } == nil)
    }
}
