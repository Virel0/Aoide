import CoreSpotlight
import MeleteKit
import PlaybackKit
import SwiftUI

struct RootView: View {
    @State private var session = AppSession.shared
    @AppStorage("aoide.appearance") private var appearance = AppearanceMode.dark
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        content
            // An alert rather than something in Settings: until this is answered the
            // store stays unclaimed and nothing syncs, so a version of this that
            // waited to be found would present as sync simply not working.
            .alert("Keep What's Already Here?", isPresented: unclaimedStorePrompt) {
                Button("Keep") { CurationDatabase.keepUnclaimedStore() }
                Button("Start Fresh", role: .destructive) { CurationDatabase.eraseUnclaimedStore() }
            } message: {
                Text("This device has playlists and listening history saved from before you signed in. Keep them if they're yours — if this was someone else's account, start fresh.")
            }
            .preferredColorScheme(appearance.colorScheme)
            .tint(.accentColor)
            // Coming back is the moment everything the other devices did while this
            // one was asleep is still unknown here. Read from the scene rather than
            // an `NSNotification` observer: this is main-actor by construction, with
            // no observer to keep alive and no closure that has to be safe to form
            // off the main actor. The coordinator throttles, so a launch that also
            // fires `.active` is one sync, not two.
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                // Maybe on another network than when it left: look again at
                // which of Melete's addresses answers.
                AwayAddress.shared.lookAgain()
                SyncCoordinator.shared.syncSoon(.foreground)
            }
    }

    /// True while the store is waiting to be told whose it is.
    ///
    /// One-way by construction: every button answers, and answering clears the
    /// underlying value. There is no dismissal that leaves the question open.
    private var unclaimedStorePrompt: Binding<Bool> {
        Binding(get: { CurationDatabase.unclaimedStoreOwner != nil }, set: { _ in })
    }

    @ViewBuilder
    private var content: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-AoideUIHarness") {
            UIHarness()
        } else if ProcessInfo.processInfo.arguments.contains("-AoidePlaybackProbe") {
            PlaybackProbeView()
        } else if ProcessInfo.processInfo.arguments.contains("-AoideTabPreview"),
                  let url = try? MeleteClient.normalizeServerURL("preview.invalid") {
            // The tab bar itself, without a login. Every screen inside will fail to
            // load — that's fine and beside the point: this exists to check the bar's
            // own layout, which is otherwise unreachable without signing in.
            MainTabView(client: MeleteClient(serverURL: url, device: AppSession.deviceProfile))
                .environment(AppSession.shared)
        } else {
            signedInContent
        }
        #else
        signedInContent
        #endif
    }

    @ViewBuilder
    private var signedInContent: some View {
        switch session.state {
        case .loading:
            ProgressView()
        case .signedOut:
            LoginView()
        case .signedIn:
            if let client = session.client {
                // Keyed on the user id so signing in as someone else builds a fresh
                // store rather than showing the previous account's cached library.
                MainTabView(client: client)
                    .id(client.credentials?.userId)
                    .environment(session)
                    // Asked here rather than at launch: on the login screen it would
                    // be requesting permission for something not yet usable.
                    .task { SiriAuthorization.shared.requestIfNeeded() }
            } else {
                ProgressView()
            }
        }
    }
}

struct MainTabView: View {
    private enum TabID: Hashable { case home, library, downloads, search }

    private let client: MeleteClient
    @Environment(\.scenePhase) private var scenePhase
    @State private var store: LibraryStore
    @State private var lyrics: LyricsStore
    @State private var smartSearch: SmartSearch
    @State private var playlists: LocalPlaylistStore
    @State private var isShowingNowPlaying = false
    @State private var engine = PlaybackEngine.shared
    @State private var selectedTab: TabID = .home
    /// Held here, not inside `LibraryView`, so a Spotlight result can push onto a
    /// tab that has never appeared.
    @State private var libraryPath = NavigationPath()

    init(client: MeleteClient) {
        self.client = client
        _store = State(initialValue: LibraryStore(client: client))
        _lyrics = State(initialValue: LyricsStore(client: client))
        _smartSearch = State(initialValue: SmartSearch(client: client))
        _playlists = State(initialValue: LocalPlaylistStore(client: client))
    }

    var body: some View {
        // Four tabs, not Apple Music's five. New and Radio exist because Apple has
        // a catalogue and an editorial staff; against a personal library they would
        // be two permanently empty screens. Downloads earns its place instead —
        // it's the one screen that still works with no signal, which is no use
        // buried a tap inside a Library list that can't load.
        TabView(selection: $selectedTab) {
            Tab("Home", systemImage: "house", value: TabID.home) {
                HomeView()
            }
            Tab("Library", systemImage: "music.note.list", value: TabID.library) {
                LibraryView(path: $libraryPath)
            }
            // `arrow.down.circle` is the download glyph everywhere else in the app,
            // but a tab bar substitutes the filled variant and it renders as a
            // solid white disc next to two outline neighbours. This one has no
            // fill to substitute.
            Tab("Downloads", systemImage: "arrow.down.to.line", value: TabID.downloads) {
                NavigationStack { DownloadedView() }
            }
            Tab("Search", systemImage: "magnifyingglass", value: TabID.search, role: .search) {
                SearchView()
            }
        }
        .task { await openToDownloadsIfOffline() }
        // Before the shelves load: coming back to a queue that is already
        // there is the difference between resuming and starting over.
        .task { await QueueRestorer.restore(client: client) }
        // After each sync that succeeds, never before the first: until then a built-in
        // the server already has isn't on this device, and making it again would
        // replace it everywhere.
        .task(id: SyncCoordinator.shared.lastSuccess) {
            guard SyncCoordinator.shared.lastSuccess != nil,
                  let userId = client.credentials?.userId else { return }
            await playlists.ensureBuiltIns(userId: userId)
        }
        .task { await SongIndexer.shared.indexIfStale(library: store) }
        // Heavy Rotation kept downloaded: after each sync, which can change what
        // was played most, and whenever the phone joins Wi-Fi.
        .task(id: "\(String(describing: SyncCoordinator.shared.lastSuccess))-\(String(describing: Reachability.shared.isOnWiFi))") {
            HeavyRotationDownloads.shared.refreshSoon(playlists: playlists, library: store)
        }
        .alert(
            "Keep Heavy Rotation on This iPhone?",
            isPresented: Bindable(HeavyRotationDownloads.shared).isSuggesting
        ) {
            Button("Keep Downloaded") {
                Task { await HeavyRotationDownloads.shared.setOn(true, playlists: playlists, library: store) }
            }
            Button("No Thanks", role: .cancel) { HeavyRotationDownloads.shared.decline() }
        } message: {
            Text("""
                You've played Heavy Rotation away from home a few times. Aoide can keep its \
                songs downloaded, adding new ones over Wi-Fi and removing ones that drop out, so \
                they play without streaming. You can change this in Settings.
                """)
        }
        // The op log already syncs on return (see RootView); the library caches
        // did not, so an album added from the desk stayed invisible on the phone
        // until a pull-to-refresh. The store decides whether it has been long
        // enough to be worth a request.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await store.refreshIfStale() }
        }
        .task { await SpotlightIndexer.shared.indexIfNeeded(client: client) }
        // Downloads from the builds for the previous server, named by its ids,
        // matched to Melete's songs and renamed so they show and play again.
        .task { await LegacyDownloads.shared.bringAcross(client: client) }
        .task {
            // Joining needs no button: when someone else on the call starts a
            // session, this picks it up and adopts what they're playing.
            SharePlayCoordinator.shared.connect(client: client)
            SharePlayCoordinator.shared.listenForSessions()
        }
        // Spotlight hands back the identifier it was given at index time and
        // nothing else, so the destination resolves it into a real item itself.
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            guard let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return }
            selectedTab = .library
            libraryPath.append(LibraryRoute.item(id: id))
        }
        // iOS 26's bottom accessory slot — the same one Apple Music's mini player
        // lives in, so it picks up the glass material and collapse behaviour rather
        // than us faking a bar on top of the tab bar.
        .tabViewBottomAccessory {
            MiniPlayerView(isShowingNowPlaying: $isShowingNowPlaying)
        }
        .sheet(isPresented: $isShowingNowPlaying) {
            // Injected directly into the sheet as well as inherited below. A sheet
            // is an environment boundary: content presented by a modifier attached
            // *above* an `.environment(_:)` call is hosted in the environment from
            // above it, where the value doesn't exist — and a missing `@Environment`
            // observable is a trap, not a nil.
            NowPlayingView()
                .environment(store)
                .environment(lyrics)
                .environment(playlists)
        }
        // Applied last so everything beneath — the tabs, the accessory, and the
        // sheet modifier itself — sees them.
        .environment(store)
        .environment(lyrics)
        .environment(smartSearch)
        .environment(playlists)
        // The lyrics of the record playing and the next, fetched on every
        // track change while Auto DJ is on — the decks cut between lines,
        // and can only read what has arrived.
        .task(id: engine.currentTrack?.id) {
            guard AutoDJPreference.isOn else { return }
            await lyrics.prefetchUpNext()
        }
    }

    /// Opens straight to Downloaded when there's no connection and something is
    /// actually downloaded.
    ///
    /// Both conditions are required. Offline with an empty download folder, the
    /// right screen is still Home — it can at least say what went wrong, whereas an
    /// empty Downloaded list looks like the library was lost.
    private func openToDownloadsIfOffline() async {
        await Reachability.shared.settled()
        guard Reachability.shared.isOnline == false else { return }
        guard DownloadStore.shared.downloadedCount > 0 else { return }
        selectedTab = .downloads
    }
}
