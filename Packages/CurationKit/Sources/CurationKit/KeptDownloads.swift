import Foundation

/// What keeping a playlist downloaded asks for when its songs change: the songs
/// to fetch, and the songs to delete because they left it.
///
/// Only songs this keeping fetched itself are ever deleted (`fetched`), and not
/// those another downloaded album or playlist still lists (`heldElsewhere`): a
/// song someone downloaded on purpose isn't the playlist's to take away.
public struct KeptDownloads: Equatable, Sendable {
    /// In the playlist's order.
    public let toDownload: [String]
    public let toRemove: [String]
    /// The songs this keeping fetched, after it.
    public let fetched: Set<String>

    /// The playlist holds `current`; `present` are the songs on this device or on
    /// their way, whoever asked for them.
    public static func plan(
        current: [String],
        fetched: Set<String>,
        present: Set<String>,
        heldElsewhere: Set<String>
    ) -> KeptDownloads {
        let inPlaylist = Set(current)
        var seen: Set<String> = []
        let toDownload = current.filter { !present.contains($0) && seen.insert($0).inserted }
        let left = fetched.subtracting(inPlaylist)
        return KeptDownloads(
            toDownload: toDownload,
            toRemove: left.subtracting(heldElsewhere).sorted(),
            fetched: fetched.intersection(inPlaylist).union(toDownload)
        )
    }

    /// Keeping turned off: every song it fetched goes, but for those another
    /// download still lists.
    public static func stop(fetched: Set<String>, heldElsewhere: Set<String>) -> KeptDownloads {
        KeptDownloads(toDownload: [], toRemove: fetched.subtracting(heldElsewhere).sorted(), fetched: [])
    }
}

/// When to suggest keeping a playlist downloaded: once it has been played a few
/// times away from home with keeping off, and never again once the listener
/// said no, or turned keeping off themselves.
public struct DownloadNudge: Codable, Equatable, Sendable {
    /// Plays away from home before the suggestion.
    public static let awayPlaysBeforeAsking = 3

    public private(set) var awayPlays = 0
    public private(set) var declined = false

    public init() {}

    /// The playlist was played. True when it's time to suggest keeping it.
    public mutating func played(away: Bool, keeping: Bool) -> Bool {
        guard away, !keeping, !declined else { return false }
        awayPlays += 1
        return awayPlays >= Self.awayPlaysBeforeAsking
    }

    /// The listener said no, or turned keeping off: never ask again.
    public mutating func decline() {
        declined = true
    }
}
