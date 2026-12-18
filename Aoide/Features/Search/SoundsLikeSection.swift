import MeleteKit
import SwiftUI

/// Search's songs that sound like the words typed ("slow, sad piano"): found by
/// Melete's own AI from how each song sounds, not from its name or tags, nearest
/// first. Nothing shows when there are none.
struct SoundsLikeSection: View {
    let songs: [MusicItem]
    /// A song tapped, by its place in ``songs``: they play in this order.
    let play: (Int) -> Void

    var body: some View {
        if !songs.isEmpty {
            Section {
                ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                    SongRow(song: song)
                        .contentShape(.rect)
                        .onTapGesture { play(index) }
                        .trackContextMenu(song, from: .search)
                }
            } header: {
                Label("Sounds Like", systemImage: "waveform")
                    .font(.footnote)
                    .textCase(nil)
            }
        }
    }
}
