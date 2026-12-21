import Foundation

/// The questions the on-device library takes and the answers it gives, in JSON:
/// the same answers `/api/v1/ai/music/mix` and `/search` give, inside
/// `{"ok": …}`, or `{"error": {"kind", "message"}}`.
public enum OnDeviceAnswer {
    /// Why the library couldn't answer.
    public struct Failure: Error, Equatable, LocalizedError {
        /// `file` for a model file that isn't the one the server gave,
        /// `unknown_model`, `listing`, `model` or `request`.
        public let kind: String
        public let message: String

        public init(kind: String, message: String) {
            self.kind = kind
            self.message = message
        }

        public var errorDescription: String? { message }
        /// Whether fetching the files again could help.
        public var needsFilesAgain: Bool { kind == "file" }
    }

    /// `genres` are the library's, most songs first, which is what the library
    /// reads the first 300 of.
    public static func mixRequest(_ description: String, genres: [String]) -> String {
        json(["mix": Mix(description: description, genres: genres)])
    }

    public static func searchRequest(
        _ phrase: String, genres: [String], artists: [String], thisYear: Int
    ) -> String {
        json(["music_search": Search(phrase: phrase, genres: genres, artists: artists, thisYear: thisYear)])
    }

    public static func mix(from answer: String) throws -> MusicMix { try read(answer) }
    public static func filters(from answer: String) throws -> MusicFilters { try read(answer) }
    /// An answer that says only whether it worked (loading the models).
    public static func succeeded(_ answer: String) throws { _ = try read(answer) as Nothing? }

    private struct Mix: Encodable { let description: String; let genres: [String] }
    private struct Search: Encodable {
        let phrase: String
        let genres: [String]
        let artists: [String]
        let thisYear: Int
    }
    private struct Nothing: Decodable {}
    private struct Why: Decodable { let kind: String; let message: String }
    private struct Refused: Decodable { let error: Why }
    private struct Answered<Value: Decodable>: Decodable { let ok: Value }

    private static func json(_ request: some Encodable) -> String {
        (try? JSONEncoder.melete.encode(request)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    private static func read<Value: Decodable>(_ answer: String) throws -> Value {
        let data = Data(answer.utf8)
        if let refused = try? JSONDecoder.melete.decode(Refused.self, from: data) {
            throw Failure(kind: refused.error.kind, message: refused.error.message)
        }
        return try JSONDecoder.melete.decode(Answered<Value>.self, from: data).ok
    }
}

extension MusicQuery {
    /// The songs of `items` this query matches, for a phone that can't reach the
    /// server: its downloads stand in for the library. An order only the server
    /// knows (most or recently played) leaves them as they come.
    public func songs(in items: [MusicItem]) -> [MusicItem] {
        let fold = { (text: String) in
            text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        }
        let wanted = Set(genres.map(fold))
        let term = searchTerm.map(fold)
        var found = items.filter { item in
            guard item.type == .audio else { return false }
            if let term, !([item.name, item.album ?? "", item.albumArtist ?? ""] + item.artists)
                .contains(where: { fold($0).contains(term) }) { return false }
            if !wanted.isEmpty, wanted.isDisjoint(with: item.genres.map(fold)) { return false }
            if !years.isEmpty, item.year.map(years.contains) != true { return false }
            return !favoritesOnly || item.liked
        }
        switch sort {
        case .name: found.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .releaseDate: found.sort { ($0.year ?? .min) > ($1.year ?? .min) }
        case .random: found.shuffle()
        default: break
        }
        return Array(found.prefix(limit))
    }
}
