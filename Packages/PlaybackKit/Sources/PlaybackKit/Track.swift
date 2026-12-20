import Foundation

/// Everything the player needs to play and display one song.
///
/// Deliberately knows nothing about Melete. The app maps `MusicItem` into this,
/// which keeps the queue logic testable without a server and leaves room for locally
/// downloaded files to become `Track`s with a `file://` stream URL.
public struct Track: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let artist: String
    public let album: String
    public let duration: Duration?
    /// Where the audio comes from — a remote stream or a downloaded file.
    public let streamURL: URL
    public let artworkURL: URL?
    /// Track number, used only for display.
    public let trackNumber: Int?
    /// Where the sound is, when the file has been measured. See ``SilenceBounds``.
    public let sound: SilenceBounds?
    /// The title and the artist in Latin letters and in English, one line each,
    /// for a name in another script; display only.
    public let titleReading: String?
    public let artistReading: String?

    public init(
        id: String,
        title: String,
        artist: String,
        album: String,
        duration: Duration?,
        streamURL: URL,
        artworkURL: URL? = nil,
        trackNumber: Int? = nil,
        sound: SilenceBounds? = nil,
        titleReading: String? = nil,
        artistReading: String? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.streamURL = streamURL
        self.artworkURL = artworkURL
        self.trackNumber = trackNumber
        self.sound = sound
        self.titleReading = titleReading
        self.artistReading = artistReading
    }

    /// Two entries for the same song in one queue must stay distinguishable —
    /// a playlist can legitimately contain the same track twice, and removing one
    /// shouldn't remove both.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(streamURL)
    }
}

extension Duration {
    /// `Duration` as a plain `Double` of seconds — what sliders, `CMTime`, and
    /// `MPNowPlayingInfoCenter` all want. Public because the UI needs it too; it
    /// lives here rather than in the iOS-only engine file so tests can reach it.
    public var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

public enum RepeatMode: String, CaseIterable, Sendable {
    case off
    /// Loop the whole queue.
    case all
    /// Loop the current track.
    case one
}

/// A track the engine gave up on, and the reason in the player's own words.
public struct PlaybackFailure: Equatable, Sendable {
    public let trackTitle: String
    public let message: String
}

public enum PlaybackState: Equatable, Sendable {
    case idle
    case buffering
    case playing
    case paused
    /// Playback stopped because something went wrong; the message is user-facing.
    case failed(String)

    public var isPlaying: Bool { self == .playing }
}
