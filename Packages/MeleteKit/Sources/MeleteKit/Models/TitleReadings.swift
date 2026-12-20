import Foundation

/// A name in Latin letters and in English, as Melete gives them for text in
/// another script (Melete's title readings and title translation, both off
/// unless its admin turns them on). Both nil for a name in Latin letters.
public struct NameReading: Codable, Hashable, Sendable {
    /// How it's said, in Latin letters: 青のすみか is "Ao no Sumika".
    public var latin: String?
    /// What it means, in English.
    public var english: String?

    public init(latin: String? = nil, english: String? = nil) {
        self.latin = latin.flatMap { $0.isEmpty ? nil : $0 }
        self.english = english.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Both, for one line under the name: "Ao no Sumika · Where Our Blue Is".
    /// Nil when there's neither; the English alone when it says the same.
    public var line: String? {
        switch (latin, english) {
        case let (latin?, english?) where latin.caseInsensitiveCompare(english) == .orderedSame: latin
        case let (latin?, english?): "\(latin) · \(english)"
        case let (latin?, nil): latin
        case let (nil, english?): english
        case (nil, nil): nil
        }
    }
}

/// The readings of an item's names: its own (a song's title, an album's title,
/// an artist's name), its artist's, and a song's album's.
public struct TitleReadings: Codable, Hashable, Sendable {
    public var name: NameReading
    public var artist: NameReading
    public var album: NameReading

    public init(name: NameReading = .init(), artist: NameReading = .init(), album: NameReading = .init()) {
        self.name = name
        self.artist = artist
        self.album = album
    }

    /// Nil when none of the names has a reading, so an item without any stays
    /// as it was.
    static func of(name: NameReading, artist: NameReading = .init(), album: NameReading = .init()) -> Self? {
        let readings = Self(name: name, artist: artist, album: album)
        return [name, artist, album].allSatisfy { $0.line == nil } ? nil : readings
    }
}
