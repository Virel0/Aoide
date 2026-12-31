import Foundation

extension MeleteClient {
    // MARK: - Requests

    /// Artists, albums or songs on MusicBrainz matching `words`, best first (20 at
    /// most), each marked in the library, wanted, or asked for already. HTTP 409
    /// when the server has MusicBrainz off; 502 when MusicBrainz didn't answer.
    public func requestSearch(_ kind: RequestKind, words: String) async throws -> [RequestCandidate] {
        try await get(path: "api/v1/requests/search", query: [
            URLQueryItem(name: "kind", value: kind.rawValue),
            URLQueryItem(name: "q", value: words.trimmingCharacters(in: .whitespaces)),
        ])
    }

    /// Artists, albums or songs matching `words`, the best known first where the
    /// server has its quicker catalogue on, which forgives typos; else as
    /// ``requestSearch(_:words:)``, as from servers before 0.17.
    public func musicSearch(_ kind: RequestKind, words: String) async throws -> MusicSearch {
        struct Wire: Decodable {
            let source: String
            let musicbrainz: Bool
            let results: [RequestCandidate]
        }
        do {
            let found: Wire = try await get(path: "api/v1/requests/search/music", query: [
                URLQueryItem(name: "kind", value: kind.rawValue),
                URLQueryItem(name: "q", value: words.trimmingCharacters(in: .whitespaces)),
            ])
            return MusicSearch(
                results: found.results, canLookFurther: found.musicbrainz && found.source != "MusicBrainz"
            )
        } catch MeleteError.notFound, MeleteError.http(status: 405, _, _) {
            return MusicSearch(results: try await requestSearch(kind, words: words), canLookFurther: false)
        }
    }

    /// Asks for `candidate`: approved at once for an admin, or a user whose
    /// requests go straight through; otherwise it waits for an admin. An artist or
    /// album may first have to be looked up in the background. HTTP 409 when it's
    /// been asked for already.
    public func askFor(_ candidate: RequestCandidate) async throws -> AskedFor {
        // Only the id of its own kind, or the one it was found by: others are refused.
        var body = NewRequest(kind: candidate.kind)
        switch (candidate.deezerId, candidate.kind) {
        case (let id?, _): body.deezerId = id
        case (nil, .artist): body.mbArtistId = candidate.mbArtistId
        case (nil, .album): body.mbReleaseGroupId = candidate.mbReleaseGroupId
        case (nil, .song), (nil, .other): body.mbRecordingId = candidate.mbRecordingId
        }
        let (data, status) = try await ask(body)
        if status == 202 { return .lookingUp(try decode(RequestLookedUp.self, from: data, path: Self.requestsPath)) }
        return .request(try decode(MusicRequest.self, from: data, path: Self.requestsPath))
    }

    /// Asks for a song For You suggested, by its recording, as a search's song is
    /// asked for. HTTP 409 when it's been asked for already.
    public func askFor(_ song: ForYouSong) async throws -> MusicRequest {
        let (data, _) = try await ask(NewRequest(kind: .song, mbRecordingId: song.mbRecordingId))
        return try decode(MusicRequest.self, from: data, path: Self.requestsPath)
    }

    private static let requestsPath = "api/v1/requests"

    private struct NewRequest: Encodable {
        let kind: RequestKind
        var mbArtistId: String?
        var mbReleaseGroupId: String?
        var mbRecordingId: String?
        var deezerId: Int64?
    }

    private func ask(_ body: NewRequest) async throws -> (data: Data, status: Int) {
        try await sendWithStatus(jsonRequest("POST", path: Self.requestsPath, body: body), path: Self.requestsPath)
    }

    /// What this user asked for that's still being looked up, or was given up,
    /// newest first. None from servers before 0.17.
    public func requestsLookedUp() async throws -> [RequestLookedUp] {
        do {
            return try await get(path: "api/v1/requests/looking-up")
        } catch MeleteError.notFound, MeleteError.http(status: 405, _, _) {
            return []
        }
    }

    /// Takes something off ``requestsLookedUp()``, so it isn't asked for.
    public func takeBackLookedUp(id: Int64) async throws {
        try await sendIgnoringResponse("DELETE", path: "api/v1/requests/looking-up/\(id)")
    }

    /// This user's music requests, newest first (the latest 200).
    public func musicRequests() async throws -> [MusicRequest] {
        struct Page: Decodable { let items: [MusicRequest] }
        let page: Page = try await get(path: "api/v1/requests", query: [
            URLQueryItem(name: "limit", value: "200"),
            URLQueryItem(name: "service", value: "music"),
        ])
        return page.items
    }

    /// Takes back a request still waiting for an admin; HTTP 409 once it's decided.
    public func withdrawRequest(id: Int64) async throws {
        try await sendIgnoringResponse("DELETE", path: "api/v1/requests/\(id)")
    }

    #if !canImport(FoundationNetworking)
    /// Follows this user's music requests live: their newest (50 at most, music
    /// only) each time one changes, handed to `each` until the server ends the
    /// stream, which it does after 10 minutes: follow again. Cancelling the
    /// calling task stops it.
    public func followRequests(_ each: @escaping @MainActor ([MusicRequest]) -> Void) async throws {
        let path = "api/v1/requests/events"
        try await followEvents(path: path) { event in
            guard event.name == "requests" else { return }
            let requests = try decode([MusicRequest].self, from: Data(event.data.utf8), path: path)
            let music = requests.filter { $0.kind != .other }
            await each(music)
        }
    }
    #endif
}
