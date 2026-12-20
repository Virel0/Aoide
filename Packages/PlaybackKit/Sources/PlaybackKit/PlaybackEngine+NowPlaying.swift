#if os(iOS)

import Foundation
import MediaPlayer
import UIKit

// MARK: - Now Playing

extension PlaybackEngine {
    /// Feeds the lock screen, the Control Center widget, and the CarPlay
    /// now-playing screen. All three read this one dictionary.
    func updateNowPlayingInfo() {
        guard let track = queue.currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            lastArtworkTrackId = nil
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed.seconds,
            // From the player, not our derived state. The car draws its play/pause
            // glyph from this, and anything computed from intent can disagree with
            // whether audio is actually moving — which showed as a play triangle
            // over a running track.
            MPNowPlayingInfoPropertyPlaybackRate: isUsingDecks
                ? (state.isPlaying ? 1 : 0)
                : Double(player.rate),
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: false,
        ]
        if let duration {
            info[MPMediaItemPropertyPlaybackDuration] = duration.seconds
        }
        if let trackNumber = track.trackNumber {
            info[MPMediaItemPropertyAlbumTrackNumber] = trackNumber
        }

        // Keep the artwork already on screen if it belongs to this track, so a
        // simple pause doesn't blank the cover while the image reloads.
        if let existing = MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyArtwork],
           lastArtworkTrackId == track.id {
            info[MPMediaItemPropertyArtwork] = existing
        } else if upcomingArtwork?.trackId == track.id,
                  let data = upcomingArtwork?.data,
                  let artwork = makeArtwork(from: data) {
            // Fetched while the last track played: the title and the cover go to
            // the car in one update. A car asks for the cover when the title
            // changes, and some never ask again for one that arrives later.
            info[MPMediaItemPropertyArtwork] = artwork
            lastArtworkTrackId = track.id
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        loadArtworkIfNeeded(for: track)
        fetchUpcomingArtwork()
    }

    private func loadArtworkIfNeeded(for track: Track) {
        guard lastArtworkTrackId != track.id else { return }
        guard let url = track.artworkURL, let artworkLoader else {
            log.notice("No now-playing artwork: url=\(track.artworkURL != nil, privacy: .public) loader=\(self.artworkLoader != nil, privacy: .public)")
            lastArtworkTrackId = track.id
            return
        }
        lastArtworkTrackId = track.id

        Task { [weak self] in
            // A slow or dropped connection gets two more tries, a few seconds
            // apart, while the track is still the one playing.
            for attempt in 0..<Self.artworkAttempts {
                if attempt > 0 { try? await Task.sleep(for: .seconds(5)) }
                guard await MainActor.run(body: { self?.queue.currentTrack?.id == track.id }) else { return }
                guard let data = await artworkLoader(url), let artwork = makeArtwork(from: data) else { continue }
                await MainActor.run {
                    guard let self, self.queue.currentTrack?.id == track.id else { return }
                    MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyArtwork] = artwork
                }
                return
            }
            self?.log.notice("No now-playing artwork: the cover didn't load")
        }
    }

    private static let artworkAttempts = 3

    /// Fetches the next track's cover ahead of the hand-over. Once per track.
    private func fetchUpcomingArtwork() {
        let window = queue.renderWindow(count: 2)
        guard window.count == 2, let url = window[1].track.artworkURL, let artworkLoader else { return }
        let id = window[1].track.id
        guard upcomingArtwork?.trackId != id else { return }
        upcomingArtwork = (id, nil)
        Task { [weak self] in
            let data = await artworkLoader(url)
            await MainActor.run {
                guard let self, self.upcomingArtwork?.trackId == id else { return }
                self.upcomingArtwork = (id, data)
            }
        }
    }
}

/// Builds the artwork **outside** any actor, deliberately.
///
/// `MPMediaItemArtwork` stores its request handler and calls it later, on
/// MediaPlayer's own private queue, every time it needs the image at a new size.
/// A closure formed inside a `@MainActor` context carries that isolation with it,
/// so Swift 6's executor check trips the instant MediaPlayer invokes it — an
/// `EXC_BREAKPOINT` crash the moment a track with cover art starts playing.
/// Declaring this at file scope keeps the closure non-isolated.
private func makeArtwork(from data: Data) -> MPMediaItemArtwork? {
    guard let image = UIImage(data: data) else { return nil }
    return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
}

#endif
