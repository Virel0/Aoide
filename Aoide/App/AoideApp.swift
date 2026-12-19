import Intents
import PlaybackKit
import SwiftUI

@main
struct AoideApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// Exists so the audio session is configured before any scene — phone *or* car —
/// asks for playback. SwiftUI's `App` lifecycle alone gives us no hook early enough.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        MainActor.assumeIsolated {
            AudioSessionController.activate()
            // Before the session restores, because restoring wires up the playback
            // reporters and CarPlay can start a track before the phone UI has ever
            // appeared. Opened from a view's `.task` instead, a whole drive's listening
            // would go unrecorded.
            CurationDatabase.open()
            // Before the sign-in that brings old downloads across reads the list.
            DownloadIndex.moveEarlierLegacyList()
            AppSession.shared.restore()
        // Bounds that arrive after a queue was built — the server's answer for a
        // streamed track — are read at the moment the player makes the item.
        PlaybackEngine.shared.soundResolver = { track in
            TrimSilencePreference.isOn ? SilenceIndex.shared.bounds(for: track.id) : nil
        }
        PlaybackEngine.shared.loudnessResolver = { track in
            AudioAnalysisSync.shared.gainDb(for: track.id)
        }
        // Tempo decides only how long a crossfade should be. See MixPlanner.
        PlaybackEngine.shared.tempoResolver = { track in
            AudioAnalysisSync.shared.tempo(for: track.id)
        }
        PlaybackEngine.shared.isCrossfading = CrossfadePreference.isOn
        PlaybackEngine.shared.isAlbumLocked = AlbumLockPreference.isOn
        PlaybackEngine.shared.repeatsQueuedSongs = RepeatQueuePreference.isOn

        // Auto DJ only ever touches records this device holds: the decks read
        // files, and a mix that might stall halfway is not a mix.
        PlaybackEngine.shared.isAutoDJing = AutoDJPreference.isOn
        PlaybackEngine.shared.localFileResolver = { track in
            DownloadStore.localURLIfPresent(for: track.id) ?? TransientTracks.shared.url(for: track.id)
        }
        PlaybackEngine.shared.beatGridResolver = { track in
            BeatGridSync.shared.grid(for: track.id)
        }
        PlaybackEngine.shared.arrangementResolver = { track in
            ArrangementSync.shared.arrangement(for: track.id)
        }
        }
        return true
    }

    /// Media intents are handled in-process rather than by an extension: an
    /// extension could resolve "play Boreas" but not start it, because the queue
    /// and the player live in this process.
    func application(
        _ application: UIApplication,
        handlerFor intent: INIntent
    ) -> Any? {
        guard intent is INPlayMediaIntent || intent is INSearchForMediaIntent else { return nil }
        return Self.mediaIntentHandler
    }

    /// Held for the process lifetime — the system keeps only a weak reference to
    /// whatever `handlerFor` returns.
    private static let mediaIntentHandler = MediaIntentHandler()
}

/// The app's identifiers, built at run time from its own bundle ID, so none is
/// written out in the source: the bundle ID is set once, by `AOIDE_BUNDLE_ID`
/// in Config/Local.xcconfig.
enum AppIdentity {
    /// The bundle ID (the logs' subsystem). "aoide" only outside a bundle.
    static let bundle = Bundle.main.bundleIdentifier ?? "aoide"

    /// `<bundle ID>.<suffix>`: the keychain service, the download session, …
    static func named(_ suffix: String) -> String { "\(bundle).\(suffix)" }
}
