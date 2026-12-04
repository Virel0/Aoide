import Foundation
import GRDB
import Testing
@testable import CurationKit

/// v12 renames the track id and a playlist's source in place. A database that
/// already holds rows has to come out of it with the same rows under the new names.
@Suite("Track id rename migration")
struct TrackIdMigrationTests {
    /// The name a column had before v12, by position, so the test doesn't restate
    /// the names the migration is there to retire.
    private func columnName(_ db: Database, _ table: String, at position: Int) throws -> String {
        try #require(try String.fetchOne(db, sql: "SELECT name FROM pragma_table_info(?) WHERE cid = ?",
                                         arguments: [table, position]))
    }

    /// Rows in every renamed table, written by position against the v11 shape.
    private func fillV11(_ db: Database) throws {
        let oldSource = try columnName(db, "playlist", at: 11)
        let oldTrack = try columnName(db, "trackFlags", at: 1)
        try db.execute(sql: """
            INSERT INTO track VALUES ('t1', 'k1', 'mb1', 'Lantern', 'The Quiet Hours', 'Night', NULL, 200000, 2020, '["folk"]', 10, 'al1');
            INSERT INTO playlist VALUES ('p1', 'Mix', NULL, NULL, 0, NULL, 'a0', 20, 0, 'phone', ?, 'src-1', NULL, NULL, NULL);
            INSERT INTO playlistItem VALUES ('i1', 'p1', 't1', 'k1', NULL, 'a0', 30, 0, 'phone');
            INSERT INTO "like" VALUES ('l1', 't1', 'k1', 1, 40, 0, 'phone');
            INSERT INTO playEvent VALUES ('e1', 't1', 'k1', 100, 200, 100, 1, 0, 'album', 'phone', 'focus');
            INSERT INTO trackFlags VALUES ('f1', 't1', 'k1', 1, 0, 50, 0, 'phone', ?);
            """, arguments: [
                #"{"name":5,"\#(oldSource)":6}"#,
                #"{"\#(oldTrack)":7,"notInterested":8}"#,
            ])
    }

    @Test("rows written before the rename read back unchanged under the new names")
    func keepsRows() throws {
        let queue = try DatabaseQueue()
        try Schema.migrator.migrate(queue, upTo: "v11")
        let retired = try queue.write { db in
            try fillV11(db)
            return [try columnName(db, "track", at: 0), try columnName(db, "playlist", at: 11)]
        }
        try Schema.migrator.migrate(queue)

        try queue.read { db in
            let track = try #require(try TrackRef.fetchOne(db, key: "t1"))
            #expect(track.trackId == "t1" && track.title == "Lantern" && track.albumId == "al1")
            #expect(track.genreList == ["folk"])

            let playlist = try #require(try Playlist.fetchOne(db, key: "p1"))
            #expect(playlist.sourcePlaylistId == "src-1")
            #expect(playlist.fieldUpdatedAt == ["name": 5, "sourcePlaylistId": 6])

            let item = try #require(try PlaylistItem.fetchOne(db, key: "i1"))
            #expect(item.trackId == "t1" && item.contentKey == "k1" && item.position == "a0")

            #expect(try Like.fetchOne(db, key: "l1")?.trackId == "t1")

            let event = try #require(try PlayEvent.fetchOne(db, key: "e1"))
            #expect(event.trackId == "t1" && event.msPlayed == 100 && event.activity == "focus")

            let flags = try #require(try TrackFlags.fetchOne(db, key: "f1"))
            #expect(flags.trackId == "t1" && flags.notInterested)
            #expect(flags.fieldUpdatedAt == ["trackId": 7, "notInterested": 8])

            for table in ["track", "playlist", "playlistItem", "like", "playEvent", "trackFlags"] {
                #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \"\(table)\"") == 1, "\(table)")
            }

            let schema = try String.fetchAll(db, sql: "SELECT name || ' ' || IFNULL(sql, '') FROM sqlite_master")
                .joined(separator: "\n")
            for name in retired {
                #expect(!schema.contains(name), "\(name) is still in the schema")
            }
            #expect(try db.indexes(on: "playEvent").contains { $0.columns == ["trackId"] })
        }
    }

    @Test("after the rename an entry still needs a track or a waiting song")
    func keepsCheck() throws {
        let store = try CurationStore.inMemory()
        #expect(throws: DatabaseError.self) {
            try store.writeLocal { db in
                try db.execute(sql: """
                    INSERT INTO playlistItem (id, playlistId, position, updatedAt, originDevice)
                    VALUES ('bad', 'p1', 'a0', 1, 'phone')
                    """)
            }
        }
    }
}
