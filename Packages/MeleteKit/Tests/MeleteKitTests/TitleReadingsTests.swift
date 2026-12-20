import Foundation
import Testing
@testable import MeleteKit

@Suite("Names in Latin letters and in English")
struct TitleReadingsTests {
    private func decode<T: Decodable>(_ type: T.Type, _ value: Any) throws -> T {
        try JSONDecoder.melete.decode(type, from: Fixture.json(value))
    }

    @Test("a song's title, artist and album readings come through")
    func track() throws {
        var raw = Fixture.track(4, "青のすみか")
        raw["title_reading"] = "Ao no Sumika"
        raw["title_english"] = "Where Our Blue Is"
        raw["artist_reading"] = "Kitani Tatsuya"
        raw["artist_english"] = NSNull()
        raw["album_reading"] = "Ao no Sumika"
        raw["album_english"] = "Where Our Blue Is"
        let readings = try #require(try decode(WireTrack.self, raw).item.readings)
        #expect(readings.name.line == "Ao no Sumika · Where Our Blue Is")
        #expect(readings.artist.line == "Kitani Tatsuya")
        #expect(readings.album.english == "Where Our Blue Is")
    }

    @Test("a song from a server without readings, or with none for it, has none")
    func none() throws {
        #expect(try decode(WireTrack.self, Fixture.track(1, "Blue")).item.readings == nil)
        var raw = Fixture.track(2, "Blue")
        raw["title_reading"] = NSNull()
        raw["title_english"] = ""
        #expect(try decode(WireTrack.self, raw).item.readings == nil)
    }

    @Test("an artist's name reading comes through")
    func artist() throws {
        let raw: [String: Any] = [
            "id": 9, "name": "キタニタツヤ", "albums": 3, "appears_on": 0,
            "name_reading": "Kitani Tatsuya", "name_english": NSNull(),
        ]
        #expect(try decode(WireArtist.self, raw).item.readings?.name.line == "Kitani Tatsuya")
    }

    @Test("one line says both, or one, and doesn't repeat itself")
    func line() {
        #expect(NameReading(latin: "Ao no Sumika", english: "Where Our Blue Is").line == "Ao no Sumika · Where Our Blue Is")
        #expect(NameReading(english: "Spring Thief").line == "Spring Thief")
        #expect(NameReading(latin: "Tokyo", english: "tokyo").line == "Tokyo")
        #expect(NameReading().line == nil)
    }

    @Test("readings kept with a download decode, and older saved items without them too")
    func saved() throws {
        let item = MusicItem(id: "4", name: "青のすみか", type: .audio,
                             readings: .of(name: NameReading(latin: "Ao no Sumika")))
        let data = try JSONEncoder().encode(item)
        #expect(try JSONDecoder().decode(MusicItem.self, from: data).readings?.name.latin == "Ao no Sumika")
        let older = try JSONEncoder().encode(MusicItem(id: "5", name: "Blue", type: .audio))
        #expect(try JSONDecoder().decode(MusicItem.self, from: older).readings == nil)
    }
}
