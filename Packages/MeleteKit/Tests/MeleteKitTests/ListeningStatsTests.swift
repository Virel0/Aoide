import Foundation
import Testing
@testable import MeleteKit

@Suite("Listening stats")
struct ListeningStatsTests {
    private static func artist(_ id: Int, _ name: String) -> [String: Any] {
        ["id": id, "name": name, "albums": 1, "tracks": 9, "portrait": NSNull()]
    }

    private static func week() -> [[Int]] {
        var week = Array(repeating: Array(repeating: 0, count: 24), count: 7)
        week[0][8] = 30
        week[6][8] = 12
        week[6][23] = 5
        return week
    }

    @Test("asks on this clock, and adds the week up by hour of the day")
    func stats() async throws {
        let client = StubServer.client(host: "stats.test") { request, _ in
            guard request.url?.path() == "/api/v1/me/stats/listening", request.query("from") == "1767225600",
                  request.query("offset_minutes") == "60",
                  request.query("offset_changes") == "1774746000:120,1792890000:60"
            else { return (400, Data()) }
            return (200, Fixture.json([
                "minutes": 47, "plays": 11, "since": "2025-11-02",
                "days": [["date": "2026-01-05", "minutes": 47]], "months": [["month": "2026-01", "minutes": 47]],
                "week": Self.week(), "busiest_day": NSNull(), "genres": [["name": "Folk", "minutes": 40]],
                "new_artists": 3,
                "top_new_artists": [["artist": Self.artist(4, "Mira"), "plays": 6, "first_played": "2026-01-05"]],
                "listening_age": ["age": 34, "from_year": 2008, "to_year": 2012,
                                  "top_songs": [["plays": 5, "track": Fixture.track(8, "Low Tide")]]],
            ]))
        }
        let paris = try #require(TimeZone(identifier: "Europe/Paris"))
        let stats = try await client.listeningStats(
            from: Date(timeIntervalSince1970: 1_767_225_600), timeZone: paris,
            now: Date(timeIntervalSince1970: 1_798_700_000)
        )
        #expect(stats.minutes == 47 && stats.since == "2025-11-02")
        #expect(stats.hours.count == 24)
        #expect(stats.hours[8] == 42 && stats.hours[23] == 5 && stats.hours[0] == 0)
        #expect(stats.months == [.init(name: "2026-01", minutes: 47)])
        #expect(stats.genres == [.init(name: "Folk", minutes: 40)])
        #expect(stats.topNewArtists.map(\.artist.name) == ["Mira"])
        #expect(stats.age?.years == 34 && stats.age?.topSongs.map(\.name) == ["Low Tide"])
    }

    @Test("a clock that never changes says so")
    func steadyClock() throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let clock = MeleteClient.clock(tokyo, from: Date(timeIntervalSince1970: 0), to: Date(timeIntervalSince1970: 1e9))
        #expect(clock.offset == 540 && clock.changes.isEmpty)
    }

    @Test("a server without them says it has none")
    func olderServer() async {
        let client = StubServer.client(host: "stats-older.test") { _, _ in (404, Data()) }
        await #expect(throws: MeleteError.notFound(path: "api/v1/me/stats/listening")) {
            try await client.listeningStats(from: nil)
        }
    }
}
