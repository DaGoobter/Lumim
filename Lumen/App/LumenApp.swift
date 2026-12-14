import SwiftUI
import AVFoundation

final class AppDelegate: NSObject, UIApplicationDelegate {
    static var backgroundCompletionHandlers: [String: () -> Void] = [:]

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Movie playback audio session: keeps playing with the silent switch on, enables
        // multichannel / Dolby Atmos output to AirPods, AirPlay and HDMI.
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .moviePlayback, options: [])
        try? audio.setSupportsMultichannelContent(true)

        // Bigger image cache so posters don't reload constantly.
        URLCache.shared = URLCache(memoryCapacity: 64 * 1024 * 1024, diskCapacity: 512 * 1024 * 1024)
        #if canImport(GoogleCast)
        Task { @MainActor in CastManager.shared.setUp() }
        #endif
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        AppDelegate.backgroundCompletionHandlers[identifier] = completionHandler
        _ = DownloadManager.shared // re-attach to the background session
    }
}

@main
struct LumenApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var app = AppState()
    @State private var downloads = DownloadManager.shared
    @AppStorage(Appearance.key) private var appearance = "huefin"

    init() {
        EngineGuard.checkLastRun()
        // Page titles in Huefin's display type.
        if HuefinFont.available {
            func font(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
                let d = UIFontDescriptor(fontAttributes: [.family: HuefinFont.family,
                                                          .traits: [UIFontDescriptor.TraitKey.weight: weight]])
                return UIFont(descriptor: d, size: size)
            }
            let bar = UINavigationBar.appearance()
            bar.largeTitleTextAttributes = [.font: font(34, .heavy)]
            bar.titleTextAttributes = [.font: font(17, .bold)]
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(downloads)
                .environment(AudioPlayer.shared)
                .preferredColorScheme(.dark)   // Huefin, glowing: always dark
            .font(.sora(.body))
            // Requests: connect from (or share with) your other devices as soon as you're signed in.
            .task(id: app.session?.key) {
                guard let s = app.session, let c = app.client else { return }
                await app.syncTrackPrefs()   // audio & subtitle languages chosen on any of your devices
                await Seerr.shared.activate(accountKey: s.key, jellyfinURL: s.serverURL, client: c)
                await RequestWatcher.shared.check()   // new requests waiting for your approval
            }
                .tint(Color.accentColor)
        }
    }
}

struct RootView: View {
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var router = AppRouter.shared
    @State private var socket = SessionSocket.shared
    @State private var showProfiles = false
    /// The last profile has a PIN: Huefin opens on "Who's watching?" and asks for it.
    @State private var launchLocked = false
    @State private var askedThisLaunch = false
    @AppStorage("prism.askWhoIsWatching") private var askOnLaunch = true
    @AppStorage(WelcomeTour.seenKey) private var tourSeen = false
    @State private var showTour = false

    var body: some View {
        Group {
            if let client = app.client {
                MainTabView()
                    .task(id: client.baseURL) {
                        await CrashReporter.shared.upload(baseURL: client.baseURL, authorization: client.authorizationHeader)
                    }
                    .id(app.session?.key)   // switching account rebuilds every screen
            } else {
                LoginView()
            }
        }
        .animation(.easeInOut(duration: 0.35), value: app.client != nil)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                app.scheduleRouteCheck()
                if let c = app.client { Task { await socket.connect(c) } }
                if app.client != nil { Task { await RequestWatcher.shared.check() } }
            }
        }
        .task(id: app.client.map { ObjectIdentifier($0) }) {
            if let c = app.client {
                await ServerDefaults.apply(app: app)
                await socket.connect(c)
            } else { socket.disconnect() }
        }
        .overlay(alignment: .top) {
            if let notice = socket.notice {
                NoticeBanner(notice: notice) { withAnimation { socket.notice = nil } }
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: notice.id) {
                        try? await Task.sleep(for: .seconds(12))
                        withAnimation { if socket.notice?.id == notice.id { socket.notice = nil } }
                    }
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: socket.notice)
        .sheet(isPresented: $showTour) { WelcomeTour() }
        .onChange(of: app.client != nil) { _, signedIn in
            if signedIn && !tourSeen { Task { try? await Task.sleep(for: .seconds(1)); showTour = !tourSeen && !showProfiles } }
        }
        .fullScreenCover(isPresented: $showProfiles, onDismiss: { launchLocked = false }) { ProfilePickerView(atLaunch: launchLocked) }
        .onChange(of: router.showProfiles) { _, v in if v { router.showProfiles = false; showProfiles = true } }
        .onAppear {
            guard !askedThisLaunch else { return }
            askedThisLaunch = true
            if let s = app.session, app.client != nil, ProfileLock.hasPIN(s.key) { launchLocked = true; showProfiles = true }
            else if askOnLaunch, app.accounts.count > 1, app.client != nil, router.pending == nil { showProfiles = true }
        }
        // Siri or Watch Together started a video.
        .fullScreenCover(item: $router.playRequest) { PlayerScreen(request: $0) }
        // The Continue Watching widget opens huefin://play/<id>.
        .onOpenURL { url in if let a = AppRouter.action(for: url) { router.pending = a } }
        .task(id: router.pending) {
            guard let action = router.pending, app.client != nil else { return }
            router.pending = nil
            await router.perform(action, app: app)
        }
        .onChange(of: app.client != nil) { _, signedIn in
            if signedIn, let action = router.pending {
                router.pending = nil
                Task { await router.perform(action, app: app) }
            }
        }
    }
}

struct MainTabView: View {
    enum TabID: Hashable { case home, library, music, live, search }
    @State private var selection: TabID = .home

    /// The tab bar takes the color of the section you're in.
    private var hue: Color {
        switch selection {
        case .home: return Theme.home
        case .library: return Theme.library
        case .music: return Theme.music
        case .live: return Theme.live
        case .search: return Theme.search
        }
    }

    var body: some View {
        if #available(iOS 18.0, *) {
            // Tab bar on iPhone; on iPad it can expand into a sidebar. Four sections and Search: an iPhone tab bar
            // holds five, and a sixth pushed the last ones into a "More" menu. Downloads is a button on Home and Library.
            TabView(selection: $selection) {
                Tab("Home", systemImage: "house.fill", value: TabID.home) {
                    NavigationStack { HomeView() }.withMiniPlayer().sectionHue(Theme.home)
                }
                Tab("Library", systemImage: "square.grid.2x2.fill", value: TabID.library) {
                    NavigationStack { LibrariesView() }.withMiniPlayer().sectionHue(Theme.library)
                }
                Tab("Music", systemImage: "music.note", value: TabID.music) {
                    NavigationStack { MusicTabView() }.withMiniPlayer().sectionHue(Theme.music)
                }
                Tab("Live TV", systemImage: "tv", value: TabID.live) {
                    NavigationStack { LiveTVView() }.withMiniPlayer().sectionHue(Theme.live)
                }
                Tab(value: TabID.search, role: .search) {
                    NavigationStack { SearchView() }.withMiniPlayer().sectionHue(Theme.search)
                }
            }
            .tabViewStyle(.sidebarAdaptable)
            .tint(hue)
            .withNowPlaying()
        } else {
            TabView(selection: $selection) {
                NavigationStack { HomeView() }.withMiniPlayer().sectionHue(Theme.home)
                    .tabItem { Label("Home", systemImage: "house.fill") }.tag(TabID.home)
                NavigationStack { LibrariesView() }.withMiniPlayer().sectionHue(Theme.library)
                    .tabItem { Label("Library", systemImage: "square.grid.2x2.fill") }.tag(TabID.library)
                NavigationStack { MusicTabView() }.withMiniPlayer().sectionHue(Theme.music)
                    .tabItem { Label("Music", systemImage: "music.note") }.tag(TabID.music)
                NavigationStack { LiveTVView() }.withMiniPlayer().sectionHue(Theme.live)
                    .tabItem { Label("Live TV", systemImage: "tv") }.tag(TabID.live)
                NavigationStack { SearchView() }.withMiniPlayer().sectionHue(Theme.search)
                    .tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(TabID.search)
            }
            .tint(hue)
            .withNowPlaying()
        }
    }
}

/// Downloads, from the top of Home and Library (it no longer has its own tab, so Search can).
struct DownloadsButton: View {
    var size: CGFloat = 34
    var body: some View {
        NavigationLink { DownloadsView().sectionHue(Theme.downloads) } label: {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: size * 0.5, weight: .semibold)).foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Circle().fill(Theme.card))
                .outlined(size / 2, line: 1.25)
        }
        .accessibilityLabel("Downloads")
    }
}

/// Your account bubble: tap for Settings, long-press to switch user or server.
struct AccountButton: View {
    @Environment(AppState.self) private var app
    var size: CGFloat = 34

    var body: some View {
        NavigationLink { SettingsView() } label: {
            Text(String(app.session?.userName.prefix(1) ?? "?").uppercased())
                .font(.custom("Sora", size: size * 0.47).weight(.heavy)).foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Circle().fill(Theme.gradient))
                .outlined(size / 2, line: 1.25)
        }
        .contextMenu {
            Button { AppRouter.shared.showProfiles = true } label: { Label("Who's watching?", systemImage: "person.2.crop.square.stack") }
            ForEach(app.accounts, id: \.key) { account in
                Button { app.switchTo(account) } label: {
                    Label("\(account.userName) · \(account.serverName ?? "Jellyfin")",
                          systemImage: account.key == app.session?.key ? "checkmark.circle.fill" : "person.crop.circle")
                }
            }
        }
        .accessibilityLabel("Account and settings")
    }
}

/// The Music tab: straight into your music library (Home with the DJ, Albums, Artists, Songs, Playlists).
/// With more than one music library, the first one; with none, a short note.
struct MusicTabView: View {
    @Environment(AppState.self) private var app
    @State private var library: BaseItem?
    @State private var checked = false

    var body: some View {
        Group {
            if let library {
                MusicLibraryView(library: library)
            } else if checked {
                ContentUnavailableView("No music library", systemImage: "music.note",
                                       description: Text("Add a Music library on your Jellyfin server and it shows up here."))
            } else {
                ProgressView()
            }
        }
        // The Music tab is its own navigation stack, so it needs its own route for albums, artists and playlists
        // (without this, tapping an album on Music Home did nothing).
        .navigationDestination(for: BaseItem.self) { ItemRouter(item: $0) }
        .task(id: app.session?.key) {
            library = try? await app.client?.userViews().first { $0.collectionType == "music" }
            checked = true
        }
    }
}
