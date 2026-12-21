import Foundation
import PlaybackKit

/// Crossfade: whether one song is faded into the next.
///
/// Off by default. It changes how every record on the device sounds, and a
/// player that starts doing that uninvited is a player that broke.
enum CrossfadePreference {
    static let key = "aoide.crossfade"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }
}

/// Repeat Automatically: playing an album, a playlist or other list, or
/// queueing songs by hand, turns repeat on, so they play again.
///
/// On by default: someone who chose what to hear wants to keep hearing it, not
/// to remember the repeat button each time.
enum RepeatQueuePreference {
    static let key = "aoide.repeatQueue"
    static var isOn: Bool {
        UserDefaults.standard.object(forKey: key) == nil ? true : UserDefaults.standard.bool(forKey: key)
    }

    /// Tells the player. Stands aside while Infinity is on: Infinity only adds
    /// songs while repeat is off, and turning repeat on would quietly stop it.
    @MainActor static func apply() {
        PlaybackEngine.shared.repeatsQueuedSongs = isOn && !InfinityQueue.shared.isOn
    }
}

/// Album lock: never mix across two consecutive tracks of one album.
///
/// On by default, and it is what makes crossfading safe to leave on — a record
/// that was sequenced to run continuously still does.
enum AlbumLockPreference {
    static let key = "aoide.albumLock"
    static var isOn: Bool {
        UserDefaults.standard.object(forKey: key) == nil ? true : UserDefaults.standard.bool(forKey: key)
    }
}
