import MeleteKit
import SwiftUI

/// An artist page: their portrait, transport, then their records.
///
/// The portrait is what Melete has for them: a picture in their folder, else
/// one from Wikimedia Commons, shown with its author and licence as the licence
/// asks. The page asks for the artist afresh, so it has the portrait even when
/// it was opened from a song's artist, which doesn't carry one.
///
/// The records go under Albums, Singles & EPs, Live and Compilations by the
/// release types Melete has from MusicBrainz (`ReleaseKind`), as its web shows
/// them.
struct ArtistDetailView: View {
    let artist: MusicItem

    @Environment(LibraryStore.self) private var store
    @State private var albums: [MusicItem] = []
    /// How much of this artist the listener actually finishes. Nil until
    /// there is enough history to say anything honest.
    @State private var finishRate: Double?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var palette: ArtworkPalette?
    /// The artist as their page answered, with their portrait; the one opened
    /// until then.
    @State private var loaded: MusicItem?

    private var shown: MusicItem { loaded ?? artist }

    private var kinds: [(kind: ReleaseKind, albums: [MusicItem])] { ReleaseKind.grouped(albums) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Design.Spacing.shelf) {
                header

                if isLoading {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                } else if let errorMessage {
                    ErrorRow(message: errorMessage) { Task { await load() } }
                } else if albums.isEmpty {
                    ContentUnavailableView("No Albums", systemImage: "square.stack")
                        .padding(.top, 40)
                } else {
                    ForEach(kinds, id: \.kind) { group in
                        section(group.kind.title, group.albums)
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .miniPlayerInset()
        .appBackground()
        .navigationTitle(artist.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .task { await loadFinishRate() }
        .task(id: shown.portrait ?? artist.id) {
            guard let url = store.artworkURL(for: shown, width: Design.ArtworkWidth.card) else { return }
            palette = await ArtworkColorExtractor.shared.palette(for: url)
        }
    }

    private var header: some View {
        VStack(spacing: 14) {
            ArtworkView(
                url: store.artworkURL(for: shown, width: Design.ArtworkWidth.hero),
                cornerRadius: Design.Radius.round
            )
            .frame(width: 180, height: 180)
            .shadow(color: .black.opacity(0.28), radius: 18, y: 10)

            if shown.portrait != nil, let credit = shown.portraitCredit {
                PosterCreditLine(credit: credit)
            }

            Text(artist.name)
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
            NameReadingText((shown.readings ?? artist.readings)?.name, font: .subheadline)

            if !albums.isEmpty {
                Text("\(albums.count) album\(albums.count == 1 ? "" : "s")".uppercased())
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .tracking(0.4)
            }

            // Absent rather than zero below the sample floor: a figure drawn
            // from two listens says something untrue about an artist.
            if let finishRate {
                Text("You finish \(Int((finishRate * 100).rounded()))% of this artist's songs")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            DetailActionRow(
                leadingIcon: "dot.radiowaves.left.and.right",
                leadingLabel: "Start Station",
                trailingIcon: "shuffle",
                trailingLabel: "Shuffle",
                trailingFills: false,
                isEnabled: !albums.isEmpty,
                onLeading: { Task { await store.startStation(seededBy: artist) } },
                onPlay: { Task { await playEverything(shuffled: false) } },
                onTrailing: { Task { await playEverything(shuffled: true) } }
            )
            .pageMargin()
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background {
            if let tint = palette?.tint {
                LinearGradient(
                    colors: [tint.opacity(0.5), tint.opacity(0.14), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea(edges: .top)
            }
        }
        .animation(.easeOut(duration: 0.45), value: palette)
    }

    private func section(_ title: String, _ items: [MusicItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PlainShelfHeader(title: title).pageMargin()
            AlbumGrid(albums: items).pageMargin()
        }
    }

    /// Plays the artist's whole catalogue in release order.
    ///
    /// The play source stays `.unknown` for both buttons. An artist is the one place in
    /// the app that plays from something the history has no word for — it is neither an
    /// album nor a playlist, and calling the shuffle button `.shuffle` while the play
    /// button was `.unknown` would split one page's listening across two meanings.
    /// Every song this artist has here, asked once. The album pages hold the
    /// track ids; the artist page holds albums, so they are gathered first.
    private func loadFinishRate() async {
        guard let db = CurationDatabase.shared else { return }
        var ids: [String] = []
        for album in albums {
            guard let tracks = try? await store.tracks(inAlbum: album.id) else { continue }
            ids.append(contentsOf: tracks.map(\.id))
        }
        guard !ids.isEmpty else { return }
        let wanted = ids
        finishRate = try? await Task.detached { try db.finishRate(trackIds: wanted) }.value
    }

    private func playEverything(shuffled: Bool) async {
        var everything: [MusicItem] = []
        for album in albums {
            guard let tracks = try? await store.tracks(inAlbum: album.id) else { continue }
            everything += tracks
        }
        guard !everything.isEmpty else { return }
        store.play(everything, shuffled: shuffled, repeatsWhole: true)
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let page = try await store.artistPage(id: artist.id)
            loaded = page.artist
            albums = page.albums
        } catch {
            errorMessage = (error as? MeleteError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }
}
