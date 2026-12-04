import SwiftUI

// MARK: Music

struct TVMusicView: View {
    var library: BaseItem? = nil
    @Environment(AppState.self) private var app
    @Environment(AudioPlayer.self) private var audio
    @State private var lib: BaseItem?
    @State private var albums: [BaseItem] = []
    @State private var nowPlaying = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 50) {
                if let cur = audio.current {
                    Button { nowPlaying = true } label: {
                        HStack(spacing: 30) {
                            TVImage(url: app.client?.albumArtURL(for: cur, width: 300)).frame(width: 110, height: 110).clipShape(RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 6) {
                                Text(audio.station.map { "Playing from \($0.name)" } ?? "Now playing").font(.sora(.caption)).foregroundStyle(Theme.violet)
                                Text(cur.name ?? "").font(.sora(.headline))
                                Text(cur.artistLine ?? "").foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill").font(.sora(.title))
                        }.padding(26)
                    }.buttonStyle(.card).padding(.horizontal, 80)
                }
                // The DJ and stations.
                ScrollView(.horizontal) {
                    HStack(spacing: 40) {
                        station("Huefin DJ", "Your music with a voice between sets", "waveform", [Theme.violet, Theme.red, Theme.orange]) { Stations.dj(libraryId: lib?.id) }
                        station("Heavy Rotation", "Your most played", "flame.fill", [Theme.orange, Theme.red]) { Stations.heavyRotation(libraryId: lib?.id) }
                        station("Favorites Mix", "Songs you've hearted", "heart.fill", [Theme.red, Theme.violet]) { Stations.favorites(libraryId: lib?.id) }
                        station("Throwbacks", "Not played in a while", "clock.arrow.circlepath", [Theme.green, Theme.blue]) { Stations.throwbacks(libraryId: lib?.id) }
                        station("Discover", "Never played yet", "sparkles", [Theme.yellow, Theme.green]) { Stations.discover(libraryId: lib?.id) }
                    }.padding(.horizontal, 80).padding(.vertical, 30)
                }.scrollClipDisabled()
                if !albums.isEmpty {
                    Text("Recently added albums").font(.sora(.headline)).padding(.horizontal, 80)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 200), spacing: 40)], spacing: 44) {
                        ForEach(albums) { a in
                            VStack(alignment: .leading, spacing: 8) {
                                NavigationLink(value: a) { TVImage(url: app.client?.albumArtURL(for: a, width: 400)).frame(width: 200, height: 200) }.buttonStyle(.card)
                                Text(a.name ?? "").font(.sora(.caption).bold()).lineLimit(1)
                                Text(a.artistLine ?? "").font(.sora(.caption2)).foregroundStyle(.secondary).lineLimit(1)
                            }.frame(width: 200)
                        }
                    }.padding(.horizontal, 80)
                }
            }.padding(.vertical, 40)
        }
        .itemDestinations()
        .fullScreenCover(isPresented: $nowPlaying) { TVNowPlaying().environment(\.colorScheme, .dark) }
        .task {
            guard let c = app.client, albums.isEmpty else { return }
            let views = (try? await c.userViews()) ?? []
            lib = library ?? views.first { $0.collectionType == "music" }
            guard let lib else { return }
            albums = (try? await c.items(parentId: lib.id, types: "MusicAlbum", recursive: true, sortBy: "DateCreated", sortOrder: "Descending", start: 0, limit: 60).items) ?? []
        }
    }

    private func station(_ title: String, _ sub: String, _ icon: String, _ colors: [Color], make: @escaping () -> Station) -> some View {
        Button {
            guard let c = app.client else { return }
            Task { await audio.play(station: make(), client: c); nowPlaying = true }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon).font(.sora(.title2))
                Spacer()
                Text(title).font(.sora(.headline).weight(.heavy))
                Text(sub).font(.sora(.caption)).opacity(0.8)
            }
            .foregroundStyle(Theme.ink).padding(22).frame(width: 320, height: 180, alignment: .leading)
            .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
        }.buttonStyle(.card)
    }
}

struct TVAlbumView: View {
    let album: BaseItem
    @Environment(AppState.self) private var app
    @Environment(AudioPlayer.self) private var audio
    @State private var tracks: [BaseItem] = []
    var body: some View {
        HStack(alignment: .top, spacing: 80) {
            VStack(alignment: .leading, spacing: 20) {
                TVImage(url: app.client?.albumArtURL(for: album, width: 900)).frame(width: 420, height: 420).clipShape(RoundedRectangle(cornerRadius: 20))
                Text(album.name ?? "").font(.sora(.title3).bold())
                Text(album.artistLine ?? "").foregroundStyle(Theme.violet)
                HStack(spacing: 24) {
                    Button { audio.play(tracks, client: app.client) } label: { Label("Play", systemImage: "play.fill") }.hueAction(primary: true, hue: Theme.violet)
                    Button { audio.play(tracks, shuffle: true, client: app.client) } label: { Label("Shuffle", systemImage: "shuffle") }.hueAction()
                    Button { if let c = app.client { Task { await audio.play(station: Stations.radio(name: "\(album.name ?? "Album") Radio", seedId: album.id), client: c) } } } label: { Image(systemName: "dot.radiowaves.left.and.right") }.hueAction()
                }
            }.frame(width: 420)
            List {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { n, t in
                    Button { audio.play(tracks, startAt: n, client: app.client) } label: {
                        HStack {
                            Text(t.indexNumber.map(String.init) ?? "").foregroundStyle(.secondary).frame(width: 50, alignment: .leading)
                            Text(t.name ?? "")
                            Spacer()
                            Text(t.runtimeText ?? "").foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(80)
        .task { if !tracks.isEmpty { return }; tracks = (try? await (album.type == "Playlist" ? app.client?.playlistItems(album.id) : app.client?.albumTracks(album.id))) ?? [] }
    }
}

struct TVArtistView: View {
    let artist: BaseItem
    @Environment(AppState.self) private var app
    @Environment(AudioPlayer.self) private var audio
    @State private var albums: [BaseItem] = []
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                HStack(spacing: 40) {
                    Text(artist.name ?? "").font(.sora(.title2).bold())
                    Button { if let c = app.client { Task { await audio.play(station: Stations.radio(name: "\(artist.name ?? "Artist") Radio", seedId: artist.id), client: c) } } } label: {
                        Label("Artist Radio", systemImage: "dot.radiowaves.left.and.right")
                    }.hueAction(primary: true, hue: Theme.violet)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 200), spacing: 40)], spacing: 44) {
                    ForEach(albums) { a in
                        VStack(alignment: .leading) {
                            NavigationLink(value: a) { TVImage(url: app.client?.albumArtURL(for: a, width: 400)).frame(width: 200, height: 200) }.buttonStyle(.card)
                            Text(a.name ?? "").font(.sora(.caption).bold()).lineLimit(1)
                        }.frame(width: 200)
                    }
                }
            }.padding(80)
        }
        .task { if albums.isEmpty { albums = (try? await app.client?.artistAlbums(artist.id)) ?? [] } }
    }
}

/// Full-screen Now Playing: the artwork, song, artist and album, a progress bar with times, the transport buttons,
/// the DJ's line, and the lyrics (lit up line by line when they're synced).
struct TVNowPlaying: View {
    @Environment(AppState.self) private var app
    @Environment(AudioPlayer.self) private var audio
    @State private var lyrics: Lyrics?
    @FocusState private var focused: Control?
    private enum Control: Hashable { case previous, playPause, next, stop }

    var body: some View {
        ZStack {
            if let cur = audio.current {
                TVImage(url: app.client?.albumArtURL(for: cur, width: 600)).blur(radius: 80).opacity(0.5).ignoresSafeArea()
                LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.55)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                if let lyrics {
                    HStack(alignment: .center, spacing: 90) {
                        VStack(alignment: .leading, spacing: 26) {
                            artwork(cur, size: 440)
                            details(cur)
                        }
                        .frame(width: 640, alignment: .leading)
                        LyricsView(lyrics: lyrics, time: audio.currentTime, duration: audio.duration, fontSize: 40, lineSpacing: 26)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .padding(.horizontal, 100).padding(.vertical, 60)
                } else {
                    HStack(spacing: 90) {
                        artwork(cur, size: 560)
                        details(cur).frame(maxWidth: 900, alignment: .leading)
                    }
                    .padding(.horizontal, 100)
                }
            } else {
                Text("Nothing playing").font(.sora(.title2)).foregroundStyle(.secondary)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .onPlayPauseCommand { audio.togglePlay() }
        .task(id: audio.current?.id) { await loadLyrics() }
        .onAppear { focused = .playPause }
    }

    private func artwork(_ cur: BaseItem, size: CGFloat) -> some View {
        TVImage(url: app.client?.albumArtURL(for: cur, width: 1000))
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 26))
            .shadow(color: .black.opacity(0.45), radius: 30, y: 14)
            .scaleEffect(audio.isPlaying ? 1 : 0.94)
            .animation(.spring(response: 0.5, dampingFraction: 0.75), value: audio.isPlaying)
    }

    private func details(_ cur: BaseItem) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if let s = audio.station { Text("Playing from \(s.name)").font(.sora(.callout).weight(.semibold)).foregroundStyle(Theme.violet) }
            Text(cur.name ?? "").font(.system(size: 46, weight: .heavy)).lineLimit(2)
            if let artist = cur.artistLine, !artist.isEmpty {
                Text(artist).font(.sora(.title3)).foregroundStyle(.secondary).lineLimit(1)
            }
            if let album = cur.album, !album.isEmpty {
                Text(album).font(.sora(.headline)).foregroundStyle(.tertiary).lineLimit(1)
            }
            if let line = audio.djLine {
                HStack(alignment: .top, spacing: 14) { Image(systemName: "mic.fill").foregroundStyle(Theme.violet); Text(line).lineLimit(3) }
                    .font(.sora(.callout))
                    .padding(22).background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
            }
            progress.padding(.top, 8)
            HStack(spacing: 36) {
                Button { audio.previous() } label: { Image(systemName: "backward.fill") }.hueAction()
                    .focused($focused, equals: .previous)
                Button { audio.togglePlay() } label: { Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill") }
                    .hueAction(primary: true, hue: Theme.violet)
                    .focused($focused, equals: .playPause)
                Button { audio.next() } label: { Image(systemName: "forward.fill") }.hueAction()
                    .disabled(!audio.hasNext)
                    .focused($focused, equals: .next)
                Button { audio.stop() } label: { Image(systemName: "stop.fill") }.hueAction()
                    .focused($focused, equals: .stop)
            }
        }
    }

    private var progress: some View {
        let total = max(audio.duration, 0)
        let now = min(max(0, audio.currentTime), total > 0 ? total : max(0, audio.currentTime))
        return VStack(spacing: 10) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.22))
                    Capsule().fill(Theme.violet).frame(width: total > 0 ? max(8, g.size.width * CGFloat(now / total)) : 0)
                }
            }
            .frame(height: 8)
            HStack {
                Text(Self.clock(now))
                Spacer()
                Text(total > 0 ? "-" + Self.clock(total - now) : "")
            }
            .font(.sora(.caption).weight(.semibold).monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    private static func clock(_ s: Double) -> String {
        let t = Int(max(0, s))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }

    private func loadLyrics() async {
        lyrics = nil
        guard let cur = audio.current, !cur.isAudiobook, let client = app.client else { return }
        let found = await client.lyrics(itemId: cur.id)
        guard !Task.isCancelled, audio.current?.id == cur.id else { return }
        withAnimation(.easeInOut(duration: 0.3)) { lyrics = found }
    }
}

// MARK: Settings

struct TVSettingsView: View {
    @Environment(AppState.self) private var app
    @State private var adding = false
    @AppStorage(Appearance.key) private var appearance = "huefin"
    @State private var pinTask: ProfilePINTask?
    @State private var pinTick = 0
    @State private var groups: [SyncPlayManager.GroupInfo] = []
    @State private var sync = SyncPlayManager.shared
    @AppStorage(PlaybackPrefs.keys.autoIntro) private var autoIntro = false
    @AppStorage(SubtitleStyle.keys.size) private var subSize = "medium"
    @AppStorage(SubtitleStyle.keys.color) private var subColor = "white"
    @AppStorage(SubtitleStyle.keys.background) private var subBackground = "shadow"
    @AppStorage(SubtitleStyle.keys.position) private var subPosition = "bottom"
    @AppStorage(PlaybackPrefs.keys.autoCredits) private var autoCredits = false
    @AppStorage("prism.askWhoIsWatching") private var askWho = true
    @AppStorage(EnginePrefs.nativeKey) private var nativeEngine = true
    @AppStorage(UpscalePrefs.key) private var upscale = true
    @AppStorage(PlaybackPrefs.keys.engine) private var engine = PlaybackEngine.auto.rawValue
    @AppStorage("huefin.presentMode") private var presentMode = "decoded"
    @AppStorage("huefin.dvDecoded.v2") private var dvDecoded = true
    @AppStorage(Accent.key) private var accent = "sky"

    var body: some View {
        @Bindable var app = app
        List {
            Section {
                NavigationLink { TVRewindView() } label: {
                    Label("Huefin Rewind — your year of watching", systemImage: "sparkles.tv")
                }
            }
            Section {
                Picker("Accent colour", selection: $accent) {
                    ForEach(Accent.choices) { c in
                        Label { Text(c.name) } icon: { Image(systemName: "circle.fill").foregroundStyle(c.color) }.tag(c.id)
                    }
                }
            } footer: { Text("Used for progress bars and the playhead.") }
            Section("Who's watching") {
                ForEach(app.accounts, id: \.key) { a in
                    Button {
                        if a.key != app.session?.key, ProfileLock.hasPIN(a.key) { pinTask = .init(kind: .open, account: a) }
                        else { app.switchTo(a) }
                    } label: {
                        HStack {
                            if ProfileLock.hasPIN(a.key) { Image(systemName: "lock.fill").foregroundStyle(.secondary) }
                            Text(a.userName).bold()
                            Text(a.serverName ?? a.serverURL).foregroundStyle(.secondary)
                            Spacer()
                            if a.key == app.session?.key { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green) }
                        }
                    }
                    .contextMenu { Button("Sign out \(a.userName)", role: .destructive) {
                        if ProfileLock.hasPIN(a.key) { pinTask = .init(kind: .remove, account: a) } else { Task { await app.remove(a) } }
                    } }
                }
                Button("Add someone") { adding = true }
                if let me = app.session {
                    let locked = ProfileLock.hasPIN(me.key)
                    Button(locked ? "Remove PIN from \(me.userName)" : "Add a PIN to \(me.userName)") {
                        pinTask = .init(kind: locked ? .clear : .set, account: me)
                    }
                    .id(pinTick)
                    if let limit = ProfileLock.limitLabel(me.key) {
                        Text("Kids' limit: up to \(limit) · set per user on your Jellyfin server").foregroundStyle(.secondary)
                    }
                }
                Toggle("Ask who's watching when Huefin opens", isOn: $askWho)
            }
            Section("Watch Together") {
                if sync.groupId != nil {
                    Text("In \(sync.groupName ?? "a group") with \(sync.participants.joined(separator: ", "))")
                    Button("Leave group", role: .destructive) { Task { await sync.leave() } }
                } else {
                    ForEach(groups) { g in
                        Button("Join \(g.name)") { if let c = app.client { Task { try? await sync.join(client: c, group: g, model: nil) } } }
                    }
                    Button("Look for groups") { Task { if let c = app.client { groups = await sync.listGroups(client: c) } } }
                    Text("Someone starts a group from Huefin on their phone or PC (or Jellyfin's web app); join it here and play, pause and seeking are shared.")
                        .font(.sora(.caption)).foregroundStyle(.secondary)
                }
            }
            Section {
                Picker("Audio language", selection: Binding(get: { app.trackPrefs.audioLanguage }, set: { app.trackPrefs.audioLanguage = $0 })) {
                    Text("File default").tag("")
                    ForEach(Languages.all, id: \.code) { Text($0.name).tag($0.code) }
                }
                .pickerStyle(.menu)
                Picker("Subtitles", selection: Binding(get: { app.trackPrefs.subtitleMode }, set: { app.trackPrefs.subtitleMode = $0 })) {
                    ForEach(SubtitleMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.menu)
                Picker("Subtitle language", selection: Binding(get: { app.trackPrefs.subtitleLanguage }, set: { app.trackPrefs.subtitleLanguage = $0 })) {
                    ForEach(Languages.all, id: \.code) { Text($0.name).tag($0.code) }
                }
                .pickerStyle(.menu)
            } header: {
                Text("Audio & Subtitles")
            } footer: {
                Text("Used for everything you play, on every device you sign in to. Change tracks in the player for one show and Huefin remembers that show's choice.")
                    .font(.sora(.caption)).foregroundStyle(.secondary)
            }
            Section("Subtitle look") {
                Picker("Size", selection: $subSize) { ForEach(SubtitleStyle.sizes, id: \.id) { Text($0.name).tag($0.id) } }
                Picker("Color", selection: $subColor) { ForEach(SubtitleStyle.colors, id: \.id) { Text($0.name).tag($0.id) } }
                Picker("Background", selection: $subBackground) { ForEach(SubtitleStyle.backgrounds, id: \.id) { Text($0.name).tag($0.id) } }
                Picker("Position", selection: $subPosition) { ForEach(SubtitleStyle.positions, id: \.id) { Text($0.name).tag($0.id) } }
            }
            Section("Playback") {
                Toggle("Automatic quality", isOn: Binding(get: { app.autoQuality }, set: { app.autoQuality = $0; app.persistSettings() }))
                Button {
                    app.checkSpeed(force: true)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Connection · test again")
                        Text(app.speedStatus).font(.sora(.caption)).foregroundStyle(.secondary)
                    }
                }
                Picker(app.autoQuality ? "Never more than" : "Streaming quality", selection: $app.maxBitrate) {
                    ForEach([200, 120, 80, 40, 20, 10], id: \.self) { m in Text(m == 200 ? "Maximum" : "\(m) Mbps").tag(m * 1_000_000) }
                }
                .onChange(of: app.maxBitrate) { _, _ in app.persistSettings() }
                Toggle("Skip intros automatically", isOn: $autoIntro)
                Toggle("Go straight to the next episode at the credits", isOn: $autoCredits)
                Picker("Player", selection: $engine) {
                    Text("Automatic (Apple's player when it can)").tag(PlaybackEngine.auto.rawValue)
                    Text("Huefin Engine always").tag(PlaybackEngine.prism.rawValue)
                    Text("Apple's player only").tag(PlaybackEngine.apple.rawValue)
                }
                if engine == PlaybackEngine.prism.rawValue {
                    Picker("Engine picture timing (test)", selection: $presentMode) {
                        Text("A · follows the sound's clock").tag("sync")
                        Text("B · own clock, kept centred").tag("centred")
                        Text("C · decoded ahead by Huefin (recommended)").tag("decoded")
                    }
                    if presentMode == "decoded" {
                        Toggle("Dolby Vision through C too", isOn: $dvDecoded)
                    }
                }
                Toggle("Native Dolby Vision engine (beta)", isOn: $nativeEngine)
                Toggle("Huefin Sharp: sharper SD and 720p", isOn: $upscale)
            }
            Section("Connection") {
                LabeledContent("Using", value: app.route == .local ? "Home network" : "Remote address")
                Toggle("Send problem reports to my server", isOn: Binding(
                    get: { PlaybackDiary.enabled },
                    set: { UserDefaults.standard.set($0, forKey: PlaybackDiary.enabledKey) }))
                LabeledContent("Top Shelf", value: WatchShelf.folder != nil ? "Connected"
                               : WatchShelf.keychainWorks ? "Connected (keychain)"
                               : WatchShelf.profile == nil ? "Not set up (no install profile found)"
                               : "Not set up (keychain: \(WatchShelf.keychainGroups.first ?? "none allowed"))")
                LabeledContent("Server", value: app.session?.serverURL ?? "")
                Button("Check connection") { Task { await app.recheckConnection() } }
            }
            Section("About") {
                NavigationLink { TVLicensesView() } label: {
                    Label("Open-source licences", systemImage: "doc.text")
                }
            }
            Section {
                Button("Sign out", role: .destructive) { Task { await app.logout() } }
            } footer: { Text("Huefin for Apple TV \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")") }
        }
        .frame(maxWidth: 1300)
        .fullScreenCover(isPresented: $adding) { TVLoginView(adding: true) { adding = false } }
        .fullScreenCover(item: $pinTask) { ProfilePINScreen(task: $0) { pinTask = nil; pinTick += 1 } }
    }
}

struct TVProfilePicker: View {
    /// Opened because the last profile is locked: even that profile needs its PIN.
    var atLaunch = false
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var unlocking: LockedProfile?
    private let hues = [Theme.red, Theme.blue, Theme.orange, Theme.green, Theme.violet]
    var body: some View {
        VStack(spacing: 70) {
            Text("Who's watching?").font(.system(size: 52, weight: .heavy))
            HStack(spacing: 70) {
                ForEach(Array(app.accounts.enumerated()), id: \.element.key) { n, a in
                    Button {
                        if (a.key != app.session?.key || atLaunch) && ProfileLock.hasPIN(a.key) { unlocking = LockedProfile(account: a) }
                        else { app.switchTo(a); dismiss() }
                    } label: {
                        VStack(spacing: 20) {
                            Text(String(a.userName.prefix(1)).uppercased()).font(.system(size: 72, weight: .black)).foregroundStyle(Theme.ink)
                                .frame(width: 180, height: 180).background(hues[n % hues.count])
                                .overlay(alignment: .bottomTrailing) {
                                    if ProfileLock.hasPIN(a.key) {
                                        Image(systemName: "lock.fill").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                                            .padding(12).background(.black.opacity(0.6), in: Circle()).padding(10)
                                    }
                                }
                        }
                    }.buttonStyle(.card)
                    .overlay(alignment: .bottom) {
                        VStack(spacing: 4) {
                            Text(a.userName).font(.sora(.title3).bold())
                            if let limit = ProfileLock.limitLabel(a.key) {
                                Text("Kids · up to \(limit)").font(.sora(.caption).bold()).foregroundStyle(Theme.green)
                            }
                        }.offset(y: 75)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .interactiveDismissDisabled(atLaunch)
        .fullScreenCover(item: $unlocking) { locked in
            PINPad(title: "Enter \(locked.account.userName)'s PIN", submit: { pin in
                guard ProfileLock.check(pin, for: locked.account.key) else { return false }
                unlocking = nil
                let a = locked.account
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { app.switchTo(a); dismiss() }
                return true
            }, cancel: { unlocking = nil })
        }
    }
}
