import Foundation

/// When this listener plays music, their genres and the artists they found, over a
/// period: worked out by the server from every device's listens.
public struct ListeningStats: Sendable {
    /// Something with the time spent on it.
    public struct Share: Decodable, Equatable, Sendable {
        public let name: String
        public let minutes: Int
    }

    /// An artist first played in the period.
    public struct NewArtist: Sendable {
        public let artist: MusicItem
        public let plays: Int
    }

    /// How old someone would be who was 18 when the music played most came out.
    public struct Age: Sendable {
        public let years: Int
        /// The five years that music is from.
        public let from: Int
        public let to: Int
        /// The songs of those years played most, three at most.
        public let topSongs: [MusicItem]
    }

    public let minutes: Int
    /// The day of the first listen there is, `yyyy-MM-dd`, in the period or before.
    public let since: String?
    /// Each day with any time, `yyyy-MM-dd`, oldest first.
    public let days: [Share]
    /// Each month with any time, `yyyy-MM`, oldest first.
    public let months: [Share]
    /// Minutes in each hour of the day, midnight first: 24 of them.
    public let hours: [Int]
    /// Most time first.
    public let genres: [Share]
    /// How many artists were first played in the period.
    public let newArtists: Int
    /// Those played most since.
    public let topNewArtists: [NewArtist]
    /// Nil with too little to go by.
    public let age: Age?
}

/// `ListeningStats` as Melete sends it.
struct WireListeningStats: Decodable {
    struct Day: Decodable {
        let date: String
        let minutes: Int
    }
    struct Month: Decodable {
        let month: String
        let minutes: Int
    }
    struct NewArtist: Decodable {
        let artist: WireArtist
        let plays: Int
    }
    struct Age: Decodable {
        struct Song: Decodable { let track: WireTrack }
        let age: Int
        let fromYear: Int
        let toYear: Int
        let topSongs: [Song]
    }

    let minutes: Int
    let since: String?
    let days: [Day]
    let months: [Month]
    let week: [[Int]]
    let genres: [ListeningStats.Share]
    let newArtists: Int
    let topNewArtists: [NewArtist]
    let listeningAge: Age?

    var stats: ListeningStats {
        ListeningStats(
            minutes: minutes,
            since: since,
            days: days.map { .init(name: $0.date, minutes: $0.minutes) },
            months: months.map { .init(name: $0.month, minutes: $0.minutes) },
            hours: (0..<24).map { hour in week.reduce(0) { $0 + ($1.indices.contains(hour) ? $1[hour] : 0) } },
            genres: genres,
            newArtists: newArtists,
            topNewArtists: topNewArtists.map { .init(artist: $0.artist.item, plays: $0.plays) },
            age: listeningAge.map {
                .init(years: $0.age, from: $0.fromYear, to: $0.toYear, topSongs: $0.topSongs.map(\.track.item))
            }
        )
    }
}
