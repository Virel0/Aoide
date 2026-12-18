import CurationKit
import Foundation
import MeleteKit
import os

/// Keep Heavy Rotation Downloaded: the songs in Heavy Rotation are downloaded,
/// and the ones that drop out of it are removed, so what's played most plays
/// without streaming.
///
/// Brought up to date after each sync and whenever the phone joins Wi-Fi, and
/// only on Wi-Fi, since downloads are lossless. Only songs it fetched itself are
/// ever removed (``KeptDownloads``). With it off, playing Heavy Rotation away
/// from home a few times suggests it once (``DownloadNudge``); a no is final.
@MainActor
@Observable
final class HeavyRotationDownloads {
    static let shared = HeavyRotationDownloads()

    private static let onKey = "aoide.keepHeavyRotation"
    private static let fetchedKey = "aoide.keepHeavyRotation.fetched"
    private static let nudgeKey = "aoide.keepHeavyRotation.nudge"

    private(set) var isOn: Bool
    /// Set when it's time to suggest turning it on, for the root view to ask.
    var isSuggesting = false

    @ObservationIgnored private var fetched: Set<String>
    @ObservationIgnored private var nudge: DownloadNudge
    @ObservationIgnored private var isRefreshing = false
    /// Asked again while a refresh ran: it runs once more when done, so a
    /// sync that lands mid-refresh isn't missed.
    @ObservationIgnored private var refreshAgain = false
    @ObservationIgnored private let log = Logger(subsystem: AppIdentity.bundle, category: "downloads")

    private init() {
        let defaults = UserDefaults.standard
        isOn = defaults.bool(forKey: Self.onKey)
        fetched = Set(defaults.stringArray(forKey: Self.fetchedKey) ?? [])
        nudge = defaults.data(forKey: Self.nudgeKey)
            .flatMap { try? JSONDecoder().decode(DownloadNudge.self, from: $0) } ?? DownloadNudge()
    }

    /// Turned on or off in Settings, or by saying yes to the suggestion. Off,
    /// the songs it downloaded go, and it is never suggested again.
    func setOn(_ on: Bool, playlists: LocalPlaylistStore, library: LibraryStore) async {
        isOn = on
        isSuggesting = false
        UserDefaults.standard.set(on, forKey: Self.onKey)
        if on {
            await refresh(playlists: playlists, library: library)
        } else {
            nudge.decline()
            stopKeeping()
            save()
        }
    }

    /// "No Thanks" to the suggestion: it isn't made again.
    func decline() {
        nudge.decline()
        isSuggesting = false
        save()
    }

    /// Something was started from a list. Heavy Rotation played away from home
    /// counts towards suggesting this.
    func started(_ context: RecentContext) {
        guard context.kind == .localPlaylist,
              BuiltInPlaylist(playlistId: context.id) == .heavyRotation
        else { return }
        let away = AwayAddress.shared.choice == .away || Reachability.shared.isOnWiFi == false
        if nudge.played(away: away, keeping: isOn) { isSuggesting = true }
        save()
    }

    /// Brings it up to date in a task of its own, which a view going away or
    /// asking again can't cancel halfway: a cancelled lookup reads as the
    /// server not answering, and nothing would be fetched.
    func refreshSoon(playlists: LocalPlaylistStore, library: LibraryStore) {
        Task { await refresh(playlists: playlists, library: library) }
    }

    /// Downloads what's new in Heavy Rotation and removes what left it. Asked
    /// while already at it, it goes round once more when done.
    func refresh(playlists: LocalPlaylistStore, library: LibraryStore) async {
        guard isOn else { return }
        guard !isRefreshing else {
            refreshAgain = true
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        repeat {
            refreshAgain = false
            await refreshOnce(playlists: playlists, library: library)
        } while refreshAgain && isOn
    }

    /// One pass. Only on Wi-Fi, and only when the server answered for every
    /// song: a song that couldn't be looked up mustn't read as one that left.
    private func refreshOnce(playlists: LocalPlaylistStore, library: LibraryStore) async {
        guard Reachability.shared.isOnWiFi == true else { return }
        if !playlists.hasLoaded { await playlists.reload() }
        guard let playlist = playlists.playlists.first(where: {
            BuiltInPlaylist(playlistId: $0.id) == .heavyRotation
        }) else { return }
        let contents = await playlists.contents(of: playlist)
        guard contents.errorMessage == nil, contents.offlineMessage == nil else { return }

        let items = contents.playbackOrder
        let current = items.map(\.id)
        let downloads = DownloadStore.shared
        let present = Set(current.filter {
            let state = downloads.state(for: $0)
            return state.isPresent || state.isBusy
        })
        let plan = KeptDownloads.plan(
            current: current, fetched: fetched, present: present,
            heldElsewhere: heldElsewhere(than: playlist.id)
        )
        for trackId in plan.toRemove { downloads.remove(trackId) }
        let collection = DownloadedCollection(
            id: playlist.id, kind: .playlist, name: playlist.name, subtitle: nil, trackIds: current
        )
        let wanted = Set(plan.toDownload)
        let fresh = items.filter { wanted.contains($0.id) }
        if !fresh.isEmpty {
            library.download(fresh, in: collection)
        } else if !current.isEmpty {
            DownloadIndex.shared.record(collection)
        }
        if !plan.toDownload.isEmpty || !plan.toRemove.isEmpty {
            log.info("Heavy Rotation: \(plan.toDownload.count, privacy: .public) to download, \(plan.toRemove.count, privacy: .public) removed")
        }
        fetched = plan.fetched
        save()
    }

    /// Removes what it downloaded, and lists Heavy Rotation in Downloads only for
    /// the songs still there.
    private func stopKeeping() {
        let downloads = DownloadStore.shared
        let index = DownloadIndex.shared
        let kept = index.collections.filter { BuiltInPlaylist(playlistId: $0.id) == .heavyRotation }
        let plan = KeptDownloads.stop(
            fetched: fetched,
            heldElsewhere: Set(index.collections.filter { !kept.contains($0) }.flatMap(\.trackIds))
        )
        for trackId in plan.toRemove { downloads.remove(trackId) }
        for collection in kept {
            var left = collection
            left.trackIds = collection.trackIds.filter { downloads.state(for: $0).isPresent }
            if left.trackIds.isEmpty { index.forget(collection.id) } else { index.record(left) }
        }
        fetched = plan.fetched
    }

    /// Songs another downloaded album or playlist lists.
    private func heldElsewhere(than playlistId: String) -> Set<String> {
        Set(DownloadIndex.shared.collections.filter { $0.id != playlistId }.flatMap(\.trackIds))
    }

    private func save() {
        let defaults = UserDefaults.standard
        defaults.set(fetched.sorted(), forKey: Self.fetchedKey)
        if let data = try? JSONEncoder().encode(nudge) { defaults.set(data, forKey: Self.nudgeKey) }
    }
}
