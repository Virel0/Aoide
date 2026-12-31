import Foundation

extension MeleteClient {
    // MARK: - Stats

    /// This listener's own listening since `from` (nil for all of it), its days and
    /// hours on `timeZone`'s clock, with at most `limit` in each top list. Throws
    /// ``MeleteError/notFound(path:)`` from a server before 0.17.
    public func listeningStats(
        from: Date?, timeZone: TimeZone = .current, now: Date = Date(), limit: Int = 5
    ) async throws -> ListeningStats {
        let clock = Self.clock(timeZone, from: from ?? now.addingTimeInterval(-Self.clockYears), to: now)
        var query = [
            URLQueryItem(name: "offset_minutes", value: String(clock.offset)),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        if let from { query.append(URLQueryItem(name: "from", value: String(Int(from.timeIntervalSince1970)))) }
        if !clock.changes.isEmpty { query.append(URLQueryItem(name: "offset_changes", value: clock.changes)) }
        let wire: WireListeningStats = try await get(path: "api/v1/me/stats/listening", query: query)
        return wire.stats
    }

    /// How far back "all of it" follows the clock's changes: ten years.
    private static let clockYears: TimeInterval = 10 * 366 * 86_400

    /// `timeZone`'s offset from UTC in minutes at `from`, and where it changes until
    /// `to`, as `time:offset` with commas between.
    static func clock(_ timeZone: TimeZone, from: Date, to: Date) -> (offset: Int, changes: String) {
        func offset(_ date: Date) -> Int { timeZone.secondsFromGMT(for: date) / 60 }
        var changes: [String] = []
        var at = from
        while let next = timeZone.nextDaylightSavingTimeTransition(after: at), next > at, next < to {
            changes.append("\(Int(next.timeIntervalSince1970)):\(offset(next))")
            at = next
        }
        return (offset(from), changes.joined(separator: ","))
    }
}
