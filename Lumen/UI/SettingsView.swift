import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var app
    @Environment(AudioPlayer.self) private var audio

    private struct BitrateOption: Hashable {
        let label: String
        let value: Int
    }

    private let bitrates: [BitrateOption] = [
        .init(label: "Maximum (200 Mbps)", value: 200_000_000),
        .init(label: "120 Mbps", value: 120_000_000),
        .init(label: "80 Mbps", value: 80_000_000),
        .init(label: "40 Mbps", value: 40_000_000),
        .init(label: "20 Mbps", value: 20_000_000),
        .init(label: "10 Mbps", value: 10_000_000),
        .init(label: "4 Mbps", value: 4_000_000),
    ]

    @State private var djEngine: DJVoice.Engine = DJVoice.shared.engine
    @State private var kokoroURL = DJVoice.shared.kokoroURL
    @State private var kokoroVoice = DJVoice.shared.kokoroVoice
    @State private var kokoroRemoteURL = DJVoice.shared.kokoroRemoteURL
    @State private var kokoroSpeed = DJVoice.shared.kokoroSpeed
    @State private var serverVoice = DJVoice.shared.serverVoice
    @State private var serverDJState = DJVoice.shared.serverState
    @State private var openAIKey = DJVoice.shared.openAIKey
    @State private var openAIVoice = DJVoice.shared.openAIVoice
    @State private var elevenKey = DJVoice.shared.elevenKey
    @State private var elevenVoice = DJVoice.shared.elevenVoice
    @State private var testingVoice = false
    @State private var voiceTestResult: String?
    @State private var remoteField = ""
    @State private var localField = ""
    @State private var savingAddresses = false
    @State private var isAdmin = false
    @State private var showAddAccount = false
    @State private var showSyncPlay = false
    @State private var canFamily = false
    @AppStorage(PlaybackPrefs.keys.engine) private var engine = PlaybackEngine.auto.rawValue
    @AppStorage(EnginePrefs.nativeKey) private var nativeEngine = true
    @AppStorage(UpscalePrefs.key) private var upscale = true
    @AppStorage(PlaybackPrefs.keys.autoIntro) private var autoIntro = false
    @AppStorage(PlaybackPrefs.keys.autoRecap) private var autoRecap = false
    @AppStorage(PlaybackPrefs.keys.autoCredits) private var autoCredits = false
    @AppStorage(PlaybackPrefs.keys.delay) private var autoDelay = 3
    @AppStorage(PlaybackPrefs.keys.back) private var skipBack = 10
    @AppStorage(PlaybackPrefs.keys.forward) private var skipForward = 10

    @State private var pinTask: ProfilePINTask?
    @State private var pinTick = 0

    var body: some View {
        @Bindable var app = app
        Form {
            Section {
                NavigationLink { RemoteView() } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "appletvremote.gen4.fill")
                            .font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
                            .frame(width: 46, height: 46)
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.blue))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Remote").font(.sora(.headline))
                            Text("Control your Apple TV and type into its search").font(.sora(.caption)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                NavigationLink { RewindView() } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "sparkles.tv")
                            .font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
                            .frame(width: 46, height: 46)
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.yellow))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Huefin Rewind").font(.sora(.headline))
                            Text("Your year of watching, at a glance").font(.sora(.caption)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            if isAdmin, let client = app.client {
                Section {
                    NavigationLink { AdminDashboardView(client: client) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "gauge.with.dots.needle.67percent")
                                .font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 46, height: 46)
                                .background(RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .fill(LinearGradient(colors: [AdminPalette.violet, AdminPalette.pink],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing)))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Server Dashboard").font(.sora(.headline))
                                Text("Now playing, requests, stats, libraries, users, logs").font(.sora(.caption)).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            if RequestWatcher.shared.pending > 0 {
                                Text("\(RequestWatcher.shared.pending)")
                                    .font(.sora(.caption).weight(.heavy)).foregroundStyle(.black)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Capsule().fill(AdminPalette.orange))
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            if canFamily, let client = app.client {
                Section {
                    NavigationLink { FamilyView(client: client) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "figure.2.and.child.holdinghands")
                                .font(.system(size: 19, weight: .bold)).foregroundStyle(Accent.current)
                                .frame(width: 46, height: 46)
                                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.card))
                                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Family").font(.sora(.headline))
                                Text("See what everyone's watching, pause it, send a message").font(.sora(.caption)).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            Section {
                ForEach(app.accounts, id: \.key) { account in
                    Button {
                        if account.key != app.session?.key, ProfileLock.hasPIN(account.key) { pinTask = .init(kind: .open, account: account) }
                        else { app.switchTo(account) }
                    } label: {
                        HStack(spacing: 12) {
                            Text(String(account.userName.prefix(1)).uppercased())
                                .font(.sora(.headline).weight(.heavy)).foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .background(Circle().fill(Theme.card))
                                .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: 0.5))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(account.userName).font(.sora(.body).weight(.semibold)).foregroundStyle(.primary)
                                Text(account.serverName ?? URL(string: account.serverURL)?.host ?? "Jellyfin")
                                    .font(.sora(.caption)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if ProfileLock.hasPIN(account.key) { Image(systemName: "lock.fill").font(.sora(.caption)).foregroundStyle(.secondary) }
                            if account.key == app.session?.key {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Accent.current)
                            }
                        }
                    }
                    .swipeActions {
                        Button("Sign Out", role: .destructive) {
                            if ProfileLock.hasPIN(account.key) { pinTask = .init(kind: .remove, account: account) }
                            else { Task { await app.remove(account) } }
                        }
                    }
                }
                if let me = app.session {
                    let locked = ProfileLock.hasPIN(me.key)
                    Button {
                        pinTask = .init(kind: locked ? .clear : .set, account: me)
                    } label: {
                        Label(locked ? "Remove PIN from \(me.userName)" : "Add a PIN to \(me.userName)",
                              systemImage: locked ? "lock.open" : "lock")
                    }
                    .id(pinTick)
                    if let limit = ProfileLock.limitLabel(me.key) {
                        Label("Kids' limit: up to \(limit) (set on your Jellyfin server)", systemImage: "figure.and.child.holdinghands")
                            .font(.sora(.footnote)).foregroundStyle(.secondary)
                    }
                }
                Button { showAddAccount = true } label: {
                    Label("Add user or server", systemImage: "person.crop.circle.badge.plus")
                }
                if let client = app.client {
                    NavigationLink { QuickConnectAdminView(client: client) } label: {
                        Label("Quick Connect", systemImage: "qrcode")
                    }
                    NavigationLink { RequestsView() } label: {
                        Label("Requests", systemImage: "plus.rectangle.on.rectangle")
                    }
                    Button { showSyncPlay = true } label: {
                        Label(SyncPlayManager.shared.groupId == nil ? "Watch Together" : "Watch Together · in a group",
                              systemImage: "person.2.wave.2")
                    }
                    .sheet(isPresented: $showSyncPlay) { SyncPlaySheet(model: nil, client: client) }
                    NavigationLink { FeedbackView(client: client) } label: {
                        Label("Send Feedback", systemImage: "bubble.left.and.text.bubble.right")
                    }
                }
            } header: {
                Text("Accounts")
            } footer: {
                Text("Tap to switch. A PIN keeps others (like kids) from opening a profile on this device; what each profile may watch is set per user in your Jellyfin server's Dashboard → Users → Parental control. Quick Connect approves a code shown on a TV or another device so it signs in as you, no password typing.")
            }

            if let s = app.session {
                Section("Server") {
                    LabeledContent("Name", value: s.serverName ?? "Jellyfin")
                    LabeledContent("User", value: s.userName)
                    LabeledContent("Connected via") {
                        Label(app.route == .local ? "Home network" : "Remote",
                              systemImage: app.route == .local ? "house.fill" : "globe")
                            .foregroundStyle(app.route == .local ? Color.accentColor : .secondary)
                    }
                    if app.route == .remote, app.preferLocal {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Home address check").font(.sora(.caption)).foregroundStyle(.secondary)
                            Text(app.localStatus).font(.sora(.footnote))
                        }
                    }
                    Button("Check connection now") { Task { await app.recheckConnection() } }
                }

                Section {
                    Toggle("Use home network when available", isOn: $app.preferLocal)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Remote address").font(.sora(.caption)).foregroundStyle(.secondary)
                        TextField("https://example.duckdns.org", text: $remoteField)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Home network address").font(.sora(.caption)).foregroundStyle(.secondary)
                        TextField(app.session?.localURL.map { "Auto: \($0)" } ?? "Auto-detect (e.g. 192.168.1.20:8096)",
                                  text: $localField)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    Button {
                        savingAddresses = true
                        Task {
                            await app.updateAddresses(remote: remoteField, local: localField)
                            loadFields()
                            savingAddresses = false
                        }
                    } label: {
                        HStack {
                            Text("Save & reconnect")
                            if savingAddresses { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(savingAddresses || remoteField.isEmpty)
                } header: {
                    Text("Connection")
                } footer: {
                    Text("At home Huefin talks to your server directly over Wi‑Fi (faster, full quality, no internet needed); everywhere else it uses your remote address. It switches automatically. Leave the home address empty to auto-detect it.")
                }
            }

            AppearanceSection()

            SubtitleStyleSection()

            Section {
                Toggle("Automatic quality", isOn: $app.autoQuality)
                HStack {
                    Label("Connection", systemImage: "speedometer")
                    Spacer()
                    Button("Test again") { app.checkSpeed(force: true) }.font(.sora(.footnote))
                }
                Text(app.speedStatus).font(.sora(.footnote)).foregroundStyle(.secondary)
                Picker(app.autoQuality ? "Never more than" : "Max streaming quality", selection: $app.maxBitrate) {
                    ForEach(bitrates, id: \.self) { Text($0.label).tag($0.value) }
                }
            } header: {
                Text("Playback")
            } footer: {
                Text(app.autoQuality
                     ? "Huefin tests the connection to your server when it opens and whenever your network changes. When it's fast enough, files play untouched (full quality, Dolby Vision); when it isn't, the server sends a lighter stream so playback doesn't stutter. Downloads always use full quality."
                     : "Keep this at Maximum for untouched Direct Play. Lower it only if remote playback stutters; the server will then re-encode, which loses Dolby Vision. Downloads always use full quality.")
            }

            Section {
                Picker("Audio language", selection: $app.trackPrefs.audioLanguage) {
                    Text("File default").tag("")
                    ForEach(Languages.all, id: \.code) { Text($0.name).tag($0.code) }
                }
                Picker("Subtitles", selection: $app.trackPrefs.subtitleMode) {
                    ForEach(SubtitleMode.allCases) { Text($0.label).tag($0) }
                }
                Picker("Subtitle language", selection: $app.trackPrefs.subtitleLanguage) {
                    ForEach(Languages.all, id: \.code) { Text($0.name).tag($0.code) }
                }
            } header: {
                Text("Audio & Subtitles")
            } footer: {
                Text("Used for everything you play, on every device you sign in to (they're saved on your Jellyfin account). Change tracks in the player for one show and Huefin remembers that show's choice. Applied automatically when something starts playing; change tracks anytime with the captions button in the player. Picture-based subtitles (PGS, VobSub) are only used when you pick them yourself, because they force the server to re-encode the video and Dolby Vision is lost. To search OpenSubtitles from the player, install the Open Subtitles plugin on your Jellyfin server (Dashboard → Plugins → Catalog) and sign in with your opensubtitles.com account.")
            }

            Section {
                Toggle("Brightness slider (left side)", isOn: $app.showBrightnessSlider)
                Toggle("Volume slider (right side)", isOn: $app.showVolumeSlider)
                Toggle("DJ voice between music sets", isOn: Binding(get: { audio.djVoiceEnabled },
                                                                    set: { audio.setDJVoice($0) }))
            } header: {
                Text("Player")
            } footer: {
                Text("Pinch the video to zoom, or double-tap to switch between Fit and Fill.")
            }

            Section {
                Picker("Voice", selection: $djEngine) {
                    ForEach(DJVoice.Engine.allCases) { Text($0.label).tag($0) }
                }
                switch djEngine {
                case .server:
                    LabeledContent("On your server", value: serverStatusText)
                    Picker("Voice", selection: $serverVoice) {
                        Text("Server's choice").tag("default")
                        ForEach(Self.kokoroVoices, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Talking pace")
                            Spacer()
                            Text(String(format: "%.2f×", kokoroSpeed)).foregroundStyle(.secondary).monospacedDigit()
                        }
                        Slider(value: $kokoroSpeed, in: 0.9...1.3, step: 0.05)
                    }
                case .kokoro:
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Kokoro address").font(.sora(.caption)).foregroundStyle(.secondary)
                        TextField("192.168.1.20:8880", text: $kokoroURL)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Away-from-home address (optional)").font(.sora(.caption)).foregroundStyle(.secondary)
                        TextField("https://yourdomain/kokoro", text: $kokoroRemoteURL)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    Picker("Kokoro voice", selection: $kokoroVoice) {
                        ForEach(Self.kokoroVoices, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Talking pace")
                            Spacer()
                            Text(String(format: "%.2f×", kokoroSpeed)).foregroundStyle(.secondary).monospacedDigit()
                        }
                        Slider(value: $kokoroSpeed, in: 0.9...1.3, step: 0.05)
                    }
                case .openAI:
                    SecureField("OpenAI API key", text: $openAIKey)
                    Picker("OpenAI voice", selection: $openAIVoice) {
                        ForEach(["coral", "sage", "ballad", "verse", "ash", "nova", "shimmer", "onyx", "alloy", "echo", "fable"],
                                id: \.self) { Text($0.capitalized).tag($0) }
                    }
                case .elevenLabs:
                    SecureField("ElevenLabs API key", text: $elevenKey)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Voice ID (from your ElevenLabs voice library)").font(.sora(.caption)).foregroundStyle(.secondary)
                        TextField("21m00Tcm4TlvDq8Ikz7M", text: $elevenVoice)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                case .iPhone:
                    EmptyView()
                }
                Button {
                    saveVoice()
                    testingVoice = true
                    voiceTestResult = nil
                    Task {
                        await DJVoice.shared.say("Hey, hey! It's your Huefin DJ." + Stations.breath
                            + "So, here's how I sound." + Stations.beat + "Not bad, right? Okay, let's get you some music.")
                        voiceTestResult = DJVoice.shared.lastError.map { "Couldn't reach the voice: \($0)" }
                        testingVoice = false
                    }
                } label: {
                    HStack { Text("Test voice"); if testingVoice { Spacer(); ProgressView() } }
                }
                .disabled(testingVoice)
                if let voiceTestResult { Text(voiceTestResult).font(.sora(.footnote)).foregroundStyle(.red) }
            } header: {
                Text("DJ Voice")
            } footer: {
                Text(voiceFooter)
            }

            Section {
                Picker("Player", selection: $engine) {
                    ForEach(PlaybackEngine.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Toggle("Native Dolby Vision engine (beta)", isOn: $nativeEngine)
                Toggle("Huefin Sharp (sharper SD and 720p)", isOn: $upscale)
            } header: {
                Text("Playback engine")
            } footer: {
                Text("The native engine plays MKV and MP4 files itself through Apple's own video system: true Dolby Vision, Atmos and Picture in Picture, with nothing converted by the server. Anything it can't show as intended (like Dolby Vision Profile 7) plays in Huefin's mpv engine instead. Automatic uses Apple's player whenever it can play the original (best for Dolby Vision, HDR, AirPlay and Picture in Picture). For files it can't, like many MKV, AVI, DTS or TrueHD files, Huefin switches to its own engine and plays the original instead of making your server convert it. Each title's page shows which will happen. Huefin Sharp enlarges DVD-quality and 720p video on the GPU with detail-preserving sharpening, for a crisper picture on big screens; HDR is left as it is.")
            }

            Section {
                Toggle("Skip intros automatically", isOn: $autoIntro)
                Toggle("Skip recaps automatically", isOn: $autoRecap)
                Toggle("Skip credits to the next episode", isOn: $autoCredits)
                if autoIntro || autoRecap {
                    Picker("Wait before skipping", selection: $autoDelay) {
                        Text("Skip right away").tag(0)
                        ForEach([3, 5, 10], id: \.self) { Text("\($0) seconds").tag($0) }
                    }
                }
                Picker("Jump back", selection: $skipBack) {
                    ForEach([5, 10, 15, 30], id: \.self) { Text("\($0) seconds").tag($0) }
                }
                Picker("Jump forward", selection: $skipForward) {
                    ForEach([5, 10, 15, 30], id: \.self) { Text("\($0) seconds").tag($0) }
                }
            } header: {
                Text("Skipping")
            } footer: {
                Text("Auto-skip shows a \"Watch it\" button during the wait so you can keep an intro you like. Needs intro/credits markers on the server (Intro Skipper plugin).")
            }

            Section {
                Toggle("Send problem reports to my server", isOn: Binding(
                    get: { PlaybackDiary.enabled },
                    set: { UserDefaults.standard.set($0, forKey: PlaybackDiary.enabledKey) }))
            } footer: {
                Text("When something won't play, stalls or fails, Huefin sends a short note of what happened to your own Jellyfin server (Dashboard → Logs). Nothing goes anywhere else.")
            }

            Section("This device") {
                LabeledContent("Home Screen widget", value: WatchShelf.folder != nil ? "Connected"
                               : WatchShelf.keychainWorks ? "Connected (keychain)"
                               : WatchShelf.profile == nil ? "Not set up (no install profile found)"
                               : "Not set up (keychain: \(WatchShelf.keychainGroups.first ?? "none allowed"))")
                if WatchShelf.folder == nil {
                    Text(WatchShelf.installDetails).font(.sora(.caption).monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                }
                capability("Dolby Vision", DeviceCapabilities.dolbyVision)
                capability("HDR10", DeviceCapabilities.hdr10)
                capability("HLG", DeviceCapabilities.hlg)
                capability("HEVC hardware decode", DeviceCapabilities.hevc)
                capability("AV1 hardware decode", DeviceCapabilities.av1)
            }

            Section("About") {
                NavigationLink { OpenSourceLicensesView() } label: {
                    Label("Open-source licences", systemImage: "doc.text")
                }
            }

            Section {
                Button("Sign Out", role: .destructive) { Task { await app.logout() } }
            } footer: {
                Text("Huefin \(JellyfinClient.version) (build \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?")) · Downloads stay on this device after signing out.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Settings")
        .fullScreenCover(item: $pinTask) { ProfilePINScreen(task: $0) { pinTask = nil; pinTick += 1 } }
        .task(id: app.session?.userName) {
            if let client = app.client {
                isAdmin = await client.adminIsAdministrator()
                canFamily = await client.canControlOthers()
            } else { isAdmin = false; canFamily = false }
        }
        .onChange(of: app.maxBitrate) { app.persistSettings() }
        .onChange(of: app.autoQuality) { app.persistSettings() }
        .onChange(of: app.preferLocal) {
            app.persistSettings()
            app.scheduleRouteCheck()
        }
        .onChange(of: app.trackPrefs) { app.persistSettings() }
        .onChange(of: app.showBrightnessSlider) { app.persistSettings() }
        .onChange(of: app.showVolumeSlider) { app.persistSettings() }
        .onAppear {
            loadFields()
            if kokoroURL.isEmpty, let host = app.session?.localURL.flatMap({ URL(string: $0)?.host }) {
                kokoroURL = "\(host):8880"
            }
        }
        .onDisappear { saveVoice() }
        .fullScreenCover(isPresented: $showAddAccount) { LoginView(adding: true) }
        .onChange(of: djEngine) { saveVoice() }
        .task {
            guard let client = app.client else { return }
            await DJVoice.shared.connect(client, force: true)
            serverDJState = DJVoice.shared.serverState
            djEngine = DJVoice.shared.engine
        }
    }

    static let kokoroVoices: [(String, String)] = [
        ("af_heart", "Heart (warm, female)"),
        ("af_heart(2)+af_bella", "Heart + Bella (bright, female)"),
        ("af_bella", "Bella (energetic, female)"),
        ("af_nicole", "Nicole (soft, female)"),
        ("af_nova", "Nova (crisp, female)"),
        ("am_puck", "Puck (lively, male)"),
        ("am_michael", "Michael (smooth, male)"),
        ("am_michael+am_puck", "Michael + Puck (radio, male)"),
        ("am_fenrir", "Fenrir (deep, male)"),
        ("bm_george", "George (British, male)"),
        ("bf_emma", "Emma (British, female)"),
    ]

    private var serverStatusText: String {
        switch serverDJState {
        case "ready": return "Ready"
        case "downloading": return "Getting ready… \(Int(DJVoice.shared.serverProgress * 100))%"
        case "loading": return "Getting ready…"
        case "error": return "Not working; check the server log"
        case "not-installed": return "Not installed"
        case "unreachable": return "Server not reachable"
        default: return "Checking…"
        }
    }

    private var voiceFooter: String {
        switch djEngine {
        case .server:
            return serverDJState == "not-installed"
                ? "Your Jellyfin server doesn't have the Huefin DJ plugin yet. Whoever runs the server can add it in Dashboard → Plugins → Repositories with this address: https://github.com/DaGoobter/Lumim/releases/download/huefin-dj/manifest.json. Until then the DJ uses the iPhone voice."
                : "Free and private: a natural voice made by your own Jellyfin server, with nothing to set up here. Works at home and away."
        case .kokoro:
            return "Free and private: a natural-sounding voice running on your own PC. Run the Kokoro installer on your PC once, then enter your PC's address above (port 8880). Try a few voices and paces; Michael + Puck or Heart + Bella sound most like radio. "
        case .openAI:
            return "Very human voices that act like a radio DJ. Uses your OpenAI API key; DJ intros cost roughly a cent per few minutes of talking."
        case .elevenLabs:
            return "The most lifelike voices. ElevenLabs has a free monthly allowance that easily covers DJ intros."
        case .iPhone:
            return "Uses the iPhone's built-in speech. For a better iPhone voice, download an Enhanced or Premium English voice in Settings → Accessibility → Spoken Content → Voices."
        }
    }

    private func saveVoice() {
        let v = DJVoice.shared
        if v.engine != djEngine { v.engine = djEngine }
        if v.kokoroURL != kokoroURL { v.kokoroURL = kokoroURL }
        if v.kokoroVoice != kokoroVoice { v.kokoroVoice = kokoroVoice }
        if v.kokoroRemoteURL != kokoroRemoteURL { v.kokoroRemoteURL = kokoroRemoteURL }
        if v.kokoroSpeed != kokoroSpeed { v.kokoroSpeed = kokoroSpeed }
        if v.serverVoice != serverVoice { v.serverVoice = serverVoice }
        if v.openAIKey != openAIKey { v.openAIKey = openAIKey }
        if v.openAIVoice != openAIVoice { v.openAIVoice = openAIVoice }
        if v.elevenKey != elevenKey { v.elevenKey = elevenKey }
        if v.elevenVoice != elevenVoice { v.elevenVoice = elevenVoice }
    }

    private func loadFields() {
        remoteField = app.session?.serverURL ?? ""
        localField = app.session?.localURLIsManual == true ? (app.session?.localURL ?? "") : ""
    }

    private func capability(_ name: String, _ supported: Bool) -> some View {
        LabeledContent(name) {
            Image(systemName: supported ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(supported ? Color.accentColor : .secondary)
        }
    }
}

/// Settings → Subtitles: how subtitles look, with a live preview.
struct SubtitleStyleSection: View {
    @AppStorage(SubtitleStyle.keys.size) private var size = "medium"
    @AppStorage(SubtitleStyle.keys.color) private var color = "white"
    @AppStorage(SubtitleStyle.keys.background) private var background = "shadow"
    @AppStorage(SubtitleStyle.keys.position) private var position = "bottom"

    var body: some View {
        Section {
            ZStack {
                LinearGradient(colors: [Color(red: 0.18, green: 0.22, blue: 0.3), Color(red: 0.42, green: 0.36, blue: 0.3)],
                               startPoint: .top, endPoint: .bottom)
                EngineSubtitleView(subtitle: .text("We are in San Diego."))
                    .id(size + color + background + position)
            }
            .frame(height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            Picker("Size", selection: $size) { ForEach(SubtitleStyle.sizes, id: \.id) { Text($0.name).tag($0.id) } }
            Picker("Color", selection: $color) { ForEach(SubtitleStyle.colors, id: \.id) { Text($0.name).tag($0.id) } }
            Picker("Background", selection: $background) { ForEach(SubtitleStyle.backgrounds, id: \.id) { Text($0.name).tag($0.id) } }
            Picker("Position", selection: $position) { ForEach(SubtitleStyle.positions, id: \.id) { Text($0.name).tag($0.id) } }
        } header: {
            Text("Subtitles")
        } footer: {
            Text("Applies to the subtitles Huefin draws (most subtitles in both players). Styled anime subtitles and Blu-ray picture subtitles keep their own look.")
        }
    }
}



/// Appearance: Cinema accents, Solar Eclipse placement, home grid layout, typography, and section tab hues.
struct AppearanceSection: View {
    @AppStorage(Accent.key) private var accent = Accent.defaultID
    @AppStorage(Accent.sectionColorsKey) private var sectionColors = false
    @AppStorage(SolarEclipsePlacement.key) private var eclipseRaw = SolarEclipsePlacement.defaultPlacement.rawValue
    @AppStorage(HuefinLayoutPrefs.recentTwoRowKey) private var recentTwoRow = true
    @AppStorage(HuefinLayoutPrefs.useSystemFontKey) private var useSystemFont = true

    private var selectedAccentID: String {
        Accent.resolvedID(for: accent)
    }

    var body: some View {
        Section {
            HStack {
                ForEach(Accent.choices) { c in
                    let selected = selectedAccentID == c.id
                    Button { accent = c.id } label: {
                        Circle().fill(c.color).frame(width: 32, height: 32)
                            .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: 0.75))
                            .shadow(color: c.color.opacity(selected ? 0.45 : 0), radius: 6)
                            .overlay(Circle().strokeBorder(Color.white, lineWidth: selected ? 2.5 : 0).padding(-4))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(c.name)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    if c.id != Accent.choices.last?.id { Spacer(minLength: 0) }
                }
            }
            .padding(.vertical, 6)

            Picker("Solar Eclipse", selection: $eclipseRaw) {
                ForEach(SolarEclipsePlacement.allCases) { mode in
                    Text(mode.title).tag(mode.rawValue)
                }
            }

            Toggle("Two-row Recently Added", isOn: $recentTwoRow)
            Toggle("Native iOS Font (SF Pro)", isOn: $useSystemFont)
            Toggle("Section colours on tabs", isOn: $sectionColors)
        } header: { Text("Appearance") } footer: {
            Text("Cinema accents colour progress bars, playheads, and active controls. Solar Eclipse adds Huefin's orbiting prism aura to the chosen placement.")
        }
    }
}
