import Foundation
import MeleteKit
import os

/// Turns a phrase like "upbeat rock from the nineties" into a `MusicQuery`.
///
/// Melete's model does the translating, through OpenRouter: words in, filters
/// out. It never chooses tracks. That split is not stylistic — measured against
/// this library, a model picked the right songs for a named genre 2–5 times out
/// of 8, which is worse than useless when the server can answer the same question
/// exactly. Mapping a phrase onto a genre name
/// and a year range is the part it is reliably good at, and Melete does the
/// selecting afterwards. Melete tells the model the library's genres and keeps
/// only those, so an invented "Chill" never empties a search.
@MainActor
@Observable
final class SmartSearch {
    private let log = Logger(subsystem: AppIdentity.bundle, category: "smart-search")
    private let client: MeleteClient

    /// Which AI features the server offers, once it has said. With none, the
    /// plain search is the whole feature and nothing says otherwise.
    private var serverAI: AIAbout?

    init(client: MeleteClient) {
        self.client = client
    }

    /// Worth offering the smart path at all.
    ///
    /// One or two words is a name, and the plain search already handles names better
    /// than any interpretation of them would.
    static func looksLikeAPhrase(_ text: String) -> Bool {
        text.split(whereSeparator: \.isWhitespace).count >= 3
    }

    /// Whether the server offers AI. Asked once; an answer that can't be had
    /// (no signal) is a no for now and asked again next time.
    func isAvailable() async -> Bool {
        await about()?.enabled ?? false
    }

    /// Whether the server finds songs by how they sound (Melete's own AI,
    /// which can be on with the rest off).
    func canSearchBySound() async -> Bool {
        await about()?.soundSearch ?? false
    }

    private func about() async -> AIAbout? {
        if let serverAI { return serverAI }
        do {
            let about = try await client.aiAbout()
            serverAI = about
            return about
        } catch let error as MeleteError where error.meansAIOff {
            serverAI = AIAbout(enabled: false, soundSearch: false)
            return serverAI
        } catch {
            return nil
        }
    }

    /// Songs that sound like `text`, or none when the server can't say.
    /// Never reports a failure, as ``interpret(_:)`` doesn't.
    func songs(soundingLike text: String) async -> [MusicItem] {
        do {
            return try await client.songs(soundingLike: text)
        } catch let error as MeleteError where error.meansAIOff {
            serverAI = serverAI.map { AIAbout(enabled: $0.enabled, soundSearch: false) }
            return []
        } catch is CancellationError {
            return []
        } catch {
            log.error("Search by sound failed: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    /// Parses a phrase, or returns nil when nothing usable came back.
    ///
    /// Never reports a failure: a phrase the server couldn't read leaves the plain
    /// results to stand on their own.
    func interpret(_ text: String) async -> MusicQuery? {
        do {
            let query = try await client.musicFilters(describing: text).query.grounded(in: text)
            // An empty query means the phrase was understood as nothing at all. Running
            // it would return the library in alphabetical order dressed up as an answer.
            return query.isEmpty ? nil : query
        } catch let error as MeleteError where error.meansAIOff {
            // Off, or a Melete older than the music AI (404): the plain search
            // carries on alone, and the next launch asks again.
            serverAI = serverAI.map { AIAbout(enabled: false, soundSearch: $0.soundSearch) }
            return nil
        } catch is CancellationError {
            return nil
        } catch {
            log.error("Smart search failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
