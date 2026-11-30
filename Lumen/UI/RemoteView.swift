import SwiftUI

// MARK: - Remote control of another device (Apple TV, another phone, any Jellyfin client)

extension JellyfinClient {
    /// Your other devices that can be controlled from here (not this phone).
    func remoteTargets() async -> [AdminSession] {
        await remoteDevices().filter { $0.supportsRemoteControl == true }
    }

    /// All your other devices seen recently: controllable ones first, then ones that aren't (with no live link).
    func remoteDevices() async -> [AdminSession] {
        let controllable: [AdminSession] = (try? await get("Sessions", query: ["controllableByUserId": userId, "activeWithinSeconds": "3600"])) ?? []
        let mine: [AdminSession] = ((try? await get("Sessions", query: ["activeWithinSeconds": "3600"]) as [AdminSession]) ?? [])
            .filter { $0.userId?.replacingOccurrences(of: "-", with: "").lowercased() == userId?.replacingOccurrences(of: "-", with: "").lowercased() }
        var seen = Set<String>(), out: [AdminSession] = []
        for s in controllable + mine where s.deviceId != JellyfinClient.deviceId && !seen.contains(s.id) {
            seen.insert(s.id); out.append(s)
        }
        // Leave out leftovers: a device that's already listed as controllable (an older session from before a
        // reinstall), and anything not controllable that hasn't been active for 10 minutes.
        let controllableNames = Set(out.filter { $0.supportsRemoteControl == true }.compactMap { $0.deviceName })
        out = out.filter { s in
            if s.supportsRemoteControl == true { return true }
            if let n = s.deviceName, controllableNames.contains(n) { return false }
            if let t = s.lastActive, Date().timeIntervalSince(t) > 600 { return false }
            return true
        }
        func rank(_ s: AdminSession) -> Int { (s.supportsRemoteControl == true ? 0 : 2) + (s.nowPlayingItem != nil ? 0 : 1) }
        return out.sorted { (rank($0), $0.deviceName ?? "") < (rank($1), $1.deviceName ?? "") }
    }

    func remotePlay(_ sessionId: String, itemId: String, startTicks: Int64) async -> Bool {
        (try? await send("Sessions/\(sessionId)/Playing",
                         query: ["playCommand": "PlayNow", "itemIds": itemId, "startPositionTicks": String(startTicks)])) != nil
    }

    func remote(_ sessionId: String, _ command: String, query: [String: String?] = [:]) async {
        _ = try? await send("Sessions/\(sessionId)/Playing/\(command)", query: query)
    }

    func remoteType(_ sessionId: String, _ text: String) async {
        _ = try? await send("Sessions/\(sessionId)/Command",
                            body: ["Name": "SendString", "Arguments": ["String": text]] as [String: Any])
    }
}

/// The phone as a remote: pick a device, then play/pause, skip, stop, or type into its search.
struct RemoteView: View {
    @Environment(AppState.self) private var app
    @State private var targets: [AdminSession] = []
    @State private var chosen: String?
    @State private var loading = true
    @State private var typed = ""

    private var target: AdminSession? {
        targets.first { $0.id == chosen && $0.supportsRemoteControl == true } ?? targets.first { $0.supportsRemoteControl == true }
    }

    var body: some View {
        List {
            if loading && targets.isEmpty {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else if targets.isEmpty {
                ContentUnavailableView("No devices found", systemImage: "appletv",
                                       description: Text("Open Huefin on your Apple TV (or another device) signed in as you, then come back."))
            } else {
                Section("Device") {
                    ForEach(targets) { s in
                        let ok = s.supportsRemoteControl == true
                        Button { if ok { chosen = s.id } } label: {
                            HStack {
                                Image(systemName: icon(s)).frame(width: 28).accessibilityHidden(true)
                                VStack(alignment: .leading) {
                                    Text(s.deviceName ?? "Device").font(.sora(.headline))
                                    Text(ok ? ([s.client ?? "Idle", s.nowPlayingItem.map { "Playing \($0.displayTitle)" }].compactMap { $0 }.joined(separator: " · "))
                                            : "Can't be controlled yet: open \(s.client ?? "Huefin") on it (or update it), then wait a moment")
                                        .font(.sora(.caption)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if s.id == target?.id { Image(systemName: "checkmark").foregroundStyle(Theme.red) }
                            }
                        }
                        .foregroundStyle(.primary)
                        .accessibilityAddTraits(s.id == target?.id ? .isSelected : [])
                    }
                }
                if let t = target { controls(t) }
            }
        }
        .navigationTitle("Remote")
        .task {
            while !Task.isCancelled {
                if let c = app.client { targets = await c.remoteDevices() }
                loading = false
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    @ViewBuilder private func controls(_ t: AdminSession) -> some View {
        Section("Now playing") {
            if let item = t.nowPlayingItem {
                HStack(spacing: 12) {
                    RemoteImage(url: app.client?.posterURL(for: item, width: 160))
                        .frame(width: 54, height: 80).clipShape(RoundedRectangle(cornerRadius: 8)).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.displayTitle).font(.sora(.headline))
                        if item.type == "Episode" { Text(item.name ?? "").font(.sora(.subheadline)).foregroundStyle(.secondary) }
                        if let pos = t.playState?.positionTicks, let total = item.runTimeTicks, total > 0 {
                            ProgressView(value: Double(pos), total: Double(total)).tint(Theme.red)
                        }
                    }
                }
                HStack {
                    pad("gobackward.10", "Back 10 seconds") { seek(t, by: -10) }
                    pad(t.isPaused ? "play.fill" : "pause.fill", t.isPaused ? "Play" : "Pause", big: true) { send(t, "PlayPause") }
                    pad("goforward.30", "Forward 30 seconds") { seek(t, by: 30) }
                }
                .frame(maxWidth: .infinity)
                HStack {
                    pad("backward.end.fill", "Previous") { send(t, "PreviousTrack") }
                    pad("stop.fill", "Stop") { send(t, "Stop") }
                    pad("forward.end.fill", "Next") { send(t, "NextTrack") }
                }
                .frame(maxWidth: .infinity)
            } else {
                Text("Nothing playing. Open a movie or episode here and choose \u{201C}Play on…\u{201D} to send it over.")
                    .font(.sora(.subheadline)).foregroundStyle(.secondary)
            }
        }
        Section {
            HStack {
                TextField("Type to search on \(t.deviceName ?? "the TV")", text: $typed)
                    .submitLabel(.search)
                    .onSubmit { sendText(t) }
                Button("Send") { sendText(t) }.disabled(typed.isEmpty)
            }
        } header: { Text("Keyboard") } footer: { Text("Opens Search on the TV with what you typed.") }
    }

    private func pad(_ symbol: String, _ label: String, big: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: big ? 28 : 20, weight: .bold))
                .frame(width: big ? 72 : 56, height: big ? 72 : 56)
                .background(Circle().fill(big ? Theme.red : Theme.wash))
                .foregroundStyle(big ? Theme.ink : .primary)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(label)
    }

    private func send(_ t: AdminSession, _ command: String) {
        Task { await app.client?.remote(t.id, command); await refresh() }
    }

    private func seek(_ t: AdminSession, by seconds: Int64) {
        let now = t.playState?.positionTicks ?? 0
        let to = max(0, now + seconds * 10_000_000)
        Task { await app.client?.remote(t.id, "Seek", query: ["seekPositionTicks": String(to)]); await refresh() }
    }

    private func sendText(_ t: AdminSession) {
        let text = typed.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        Task { await app.client?.remoteType(t.id, text) }
    }

    private func refresh() async {
        try? await Task.sleep(for: .milliseconds(500))
        if let c = app.client { targets = await c.remoteDevices() }
    }

    private func icon(_ s: AdminSession) -> String {
        let n = "\(s.deviceName ?? "") \(s.client ?? "")".lowercased()
        if n.contains("tv") { return "appletv.fill" }
        if n.contains("ipad") { return "ipad" }
        if n.contains("iphone") || n.contains("android") { return "iphone" }
        return "display"
    }
}

/// "Play on…": sends this title to another device and opens the remote.
struct PlayOnSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    let item: BaseItem
    @State private var targets: [AdminSession]?
    @State private var sent = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Group {
                if sent { RemoteView() }
                else {
                    List {
                        if let targets {
                            if targets.isEmpty {
                                ContentUnavailableView("No devices found", systemImage: "appletv",
                                                       description: Text("Open Huefin on your Apple TV signed in as you, then try again."))
                            }
                            ForEach(targets) { s in
                                Button {
                                    Task {
                                        guard let c = app.client else { return }
                                        if await c.remotePlay(s.id, itemId: item.id, startTicks: item.resumeTicks) { sent = true } else { failed = true }
                                    }
                                } label: {
                                    Label(s.deviceName ?? "Device", systemImage: "appletv").font(.sora(.headline))
                                }
                            }
                        } else {
                            HStack { Spacer(); ProgressView(); Spacer() }
                        }
                        if failed { Text("That device didn't answer. Make sure Huefin is open on it.").foregroundStyle(.secondary) }
                    }
                    .navigationTitle("Play \(item.displayTitle) on…")
                    .navigationBarTitleDisplayMode(.inline)
                }
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
            .task { targets = await app.client?.remoteTargets() ?? [] }
        }
        .presentationDetents([.medium, .large])
    }
}
