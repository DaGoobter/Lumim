import SwiftUI

/// The look of the player controls: dark round buttons, a big play button in the middle,
/// and the progress bar in a rounded pill at the bottom. Shared by Apple's player and the Huefin Engine.
enum PlayerChrome {
    static let button: CGFloat = 50
    static let skip: CGFloat = 68
    static let play: CGFloat = 84
    static let fill = Color(white: 0.11).opacity(0.86)
}

extension View {
    /// A dark round button face of the given size.
    @ViewBuilder
    func playerCircle(_ size: CGFloat = PlayerChrome.button) -> some View {
        #if os(iOS)
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self
                .frame(width: size, height: size)
                .foregroundStyle(.white)
                .glassEffect(.regular.tint(Color.black.opacity(0.38)).interactive(), in: Circle())
                .shadow(color: .black.opacity(0.35), radius: 10, y: 3)
                .contentShape(Circle())
        } else {
            self
                .frame(width: size, height: size)
                .background(PlayerChrome.fill, in: Circle())
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.35), radius: 10, y: 3)
                .foregroundStyle(.white)
                .contentShape(Circle())
        }
        #else
        self
            .frame(width: size, height: size)
            .background(PlayerChrome.fill, in: Circle())
            .background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.35), radius: 10, y: 3)
            .foregroundStyle(.white)
            .contentShape(Circle())
        #endif
        #else
        self
            .frame(width: size, height: size)
            .background(PlayerChrome.fill, in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.09), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 10, y: 3)
            .foregroundStyle(.white)
            .contentShape(Circle())
        #endif
    }

    /// The same dark face, stretched into a pill.
    @ViewBuilder
    func playerPill(height: CGFloat = PlayerChrome.button) -> some View {
        #if os(iOS)
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self
                .frame(height: height)
                .foregroundStyle(.white)
                .glassEffect(.regular.tint(Color.black.opacity(0.38)), in: Capsule())
                .shadow(color: .black.opacity(0.35), radius: 10, y: 3)
        } else {
            self
                .frame(height: height)
                .background(PlayerChrome.fill, in: Capsule())
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.35), radius: 10, y: 3)
                .foregroundStyle(.white)
        }
        #else
        self
            .frame(height: height)
            .background(PlayerChrome.fill, in: Capsule())
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.35), radius: 10, y: 3)
            .foregroundStyle(.white)
        #endif
        #else
        self
            .frame(height: height)
            .background(PlayerChrome.fill, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.09), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 10, y: 3)
            .foregroundStyle(.white)
        #endif
    }
}

/// A plain round icon button for the player.
struct PlayerCircleButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = PlayerChrome.button
    var iconSize: CGFloat = 19
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: .semibold))
                .playerCircle(size)
        }
        .buttonStyle(PlayerPressStyle())
        .accessibilityLabel(label)
    }
}

struct PlayerPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Back · Play/Pause · Forward, each in its own circle.
struct PlayerTransport: View {
    let isPlaying: Bool
    var showSkips = true
    let onBack: () -> Void
    let onToggle: () -> Void
    let onForward: () -> Void
    /// Episodes only: previous episode (or back to the start of the first) and next episode.
    var onPreviousEpisode: (() -> Void)? = nil
    var onNextEpisode: (() -> Void)? = nil
    var hasNextEpisode = true
    /// A phone held upright: slightly smaller circles and tighter spacing so all five fit across the screen.
    var compact = false

    private var scale: CGFloat { compact ? 0.84 : 1 }

    var body: some View {
        HStack(spacing: (onPreviousEpisode == nil ? 30 : 22) * (compact ? 0.6 : 1)) {
            if let onPreviousEpisode {
                PlayerCircleButton(symbol: "backward.end.fill", label: "Previous episode",
                                   size: PlayerChrome.button * scale, iconSize: 18, action: onPreviousEpisode)
            }
            if showSkips {
                PlayerCircleButton(symbol: "gobackward.\(PlaybackPrefs.skipBack)", label: "Back \(PlaybackPrefs.skipBack) seconds",
                                   size: PlayerChrome.skip * scale, iconSize: 27 * scale, action: onBack)
            }
            Button(action: onToggle) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 36 * scale, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                    .playerCircle(PlayerChrome.play * scale)
            }
            .buttonStyle(PlayerPressStyle())
            .accessibilityLabel(isPlaying ? "Pause" : "Play")
            if showSkips {
                PlayerCircleButton(symbol: "goforward.\(PlaybackPrefs.skipForward)", label: "Forward \(PlaybackPrefs.skipForward) seconds",
                                   size: PlayerChrome.skip * scale, iconSize: 27 * scale, action: onForward)
            }
            if let onNextEpisode {
                PlayerCircleButton(symbol: "forward.end.fill", label: "Next episode",
                                   size: PlayerChrome.button * scale, iconSize: 18, action: onNextEpisode)
                    .opacity(hasNextEpisode ? 1 : 0.35)
                    .disabled(!hasNextEpisode)
            }
        }
    }
}

/// The player's top row. Sideways everything shares one line; held upright the buttons get their own line
/// and the title sits under them, so neither gets squeezed.
struct PlayerTopBar<Title: View, Buttons: View>: View {
    let upright: Bool
    let onClose: () -> Void
    @ViewBuilder var title: () -> Title
    @ViewBuilder var buttons: () -> Buttons

    var body: some View {
        if upright {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    PlayerCircleButton(symbol: "chevron.down", label: "Close", iconSize: 21, action: onClose)
                    Spacer(minLength: 0)
                    buttons()
                }
                title().frame(maxWidth: .infinity)
            }
        } else {
            HStack(alignment: .center, spacing: 12) {
                PlayerCircleButton(symbol: "chevron.down", label: "Close", iconSize: 21, action: onClose)
                title().frame(maxWidth: .infinity)
                buttons()
            }
        }
    }
}

/// The player's bottom row. Held upright the progress bar gets the full width with the buttons on a line below.
struct PlayerBottomBar<Progress: View, Buttons: View>: View {
    let upright: Bool
    @ViewBuilder var progress: () -> Progress
    @ViewBuilder var buttons: () -> Buttons

    var body: some View {
        if upright {
            VStack(spacing: 12) {
                progress()
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    buttons()
                }
            }
        } else {
            HStack(spacing: 10) {
                progress()
                buttons()
            }
        }
    }
}

/// Elapsed time, a slim draggable bar, and time remaining, inside a pill.
struct PlayerScrubPill<Track: View, Bubble: View>: View {
    let current: Double
    let duration: Double
    @Binding var scrubbing: Bool
    @Binding var scrubValue: Double
    let onCommit: (Double) -> Void
    @ViewBuilder var track: () -> Track      // chapter ticks, drawn behind the bar
    @ViewBuilder var bubble: () -> Bubble    // preview shown above the bar while dragging

    private func clock(_ s: Double) -> String {
        let t = Int(max(0, s))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }

    var body: some View {
        let shown = scrubbing ? scrubValue : current
        HStack(spacing: 14) {
            Text(clock(shown)).frame(minWidth: 38, alignment: .leading)
            GeometryReader { g in
                let frac = duration > 0 ? min(1, max(0, shown / duration)) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25)).frame(height: scrubbing ? 7 : 5)
                    track()
                    Capsule().fill(Accent.current).frame(width: max(0, g.size.width * frac), height: scrubbing ? 7 : 5)
                    Circle().fill(.white)
                        .frame(width: scrubbing ? 18 : 11, height: scrubbing ? 18 : 11)
                        .offset(x: g.size.width * frac - (scrubbing ? 9 : 5.5))
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            if !scrubbing { scrubbing = true }
                            scrubValue = max(0, min(duration, Double(v.location.x / max(1, g.size.width)) * duration))
                        }
                        .onEnded { _ in onCommit(scrubValue); scrubbing = false }
                )
                .overlay(alignment: .bottomLeading) { if scrubbing { bubble() } }
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: scrubbing)
            }
            Text("-" + clock(max(0, duration - shown))).frame(minWidth: 46, alignment: .trailing)
        }
        .font(.sora(.subheadline).weight(.semibold).monospacedDigit())
        .padding(.horizontal, 18)
        .playerPill()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(clock(shown)) of \(clock(duration))")
        .accessibilityAdjustableAction { dir in
            let step = Double(dir == .increment ? PlaybackPrefs.skipForward : -PlaybackPrefs.skipBack)
            onCommit(max(0, min(duration, current + step)))
        }
    }
}

/// "1×" in a circle; tap for speeds.
struct PlayerSpeedMenu: View {
    let speed: Float
    let onPick: (Float) -> Void
    private let speeds: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]

    private func label(_ s: Float) -> String { s == 1 ? "1×" : String(format: "%g×", s) }

    var body: some View {
        Menu {
            Section("Speed") {
                ForEach(speeds, id: \.self) { s in
                    Button { onPick(s) } label: {
                        if s == speed { Label(s == 1 ? "Normal" : label(s), systemImage: "checkmark") }
                        else { Text(s == 1 ? "Normal" : label(s)) }
                    }
                }
            }
        } label: {
            Text(label(speed))
                .font(.system(size: 17, weight: .bold))
                .minimumScaleFactor(0.7)
                .playerCircle()
        }
        .accessibilityLabel("Playback speed")
    }
}

/// Sleep timer button (the Huefin Engine's controls): pause after some minutes, or at the end of this episode.
struct SleepTimerMenu: View {
    let timer: SleepTimer
    var episode = true
    /// "End of this episode" (not for live channels).
    var allowsEnd = true
    let onPick: () -> Void

    var body: some View {
        Menu {
            Section(timer.label(episode: episode)) {
                Button { timer.set(minutes: nil); onPick() } label: {
                    if !timer.isOn { Label("Off", systemImage: "checkmark") } else { Text("Off") }
                }
                ForEach(SleepTimer.minuteChoices, id: \.self) { m in
                    Button("\(m) minutes") { timer.set(minutes: m); onPick() }
                }
                if allowsEnd {
                    Button { timer.setAtEnd(); onPick() } label: {
                        let title = "End of this \(episode ? "episode" : "video")"
                        if timer.atEnd { Label(title, systemImage: "checkmark") } else { Text(title) }
                    }
                }
            }
        } label: {
            Image(systemName: timer.isOn ? "moon.zzz.fill" : "moon.zzz")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(timer.isOn ? Accent.current : Color.white)
                .playerCircle()
        }
        .accessibilityLabel(timer.label(episode: episode))
    }
}

#if os(iOS)
/// Subtitle timing: nudge subtitles earlier or later while the video keeps playing, until they match the voices.
struct SubtitleSyncPanel: View {
    let delay: Double
    let set: (Double) -> Void
    let close: () -> Void
    var title = "Subtitle timing"
    var symbol = "timer"
    var hint = "Subtitles too early? Press +. Too late? Press −."
    /// Big and small step sizes.
    var steps: [Double] = [0.5, 0.1]

    static func label(_ d: Double) -> String {
        d == 0 ? "in sync" : String(format: "%@%@ s %@", d > 0 ? "+" : "−", fmt(abs(d)), d > 0 ? "later" : "earlier")
    }
    static func fmt(_ v: Double) -> String {
        let r = (v * 100).rounded() / 100
        return r == (r * 10).rounded() / 10 ? String(format: "%.1f", r) : String(format: "%.2f", r)
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Label(title, systemImage: symbol).font(.sora(.headline))
                Spacer()
                Button("Done", action: close).font(.sora(.headline))
            }
            Text(Self.label(delay)).font(.sora(.title3).monospacedDigit().weight(.semibold))
            HStack(spacing: 10) {
                step("−" + Self.fmt(steps[0]), -steps[0]); step("−" + Self.fmt(steps[1]), -steps[1])
                Button { set(0) } label: { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(.bordered).tint(.white).disabled(delay == 0)
                step("+" + Self.fmt(steps[1]), steps[1]); step("+" + Self.fmt(steps[0]), steps[0])
            }
            Text(hint).font(.sora(.caption)).foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(maxWidth: 420)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 16)
        .environment(\.colorScheme, .dark)
    }

    private func step(_ title: String, _ by: Double) -> some View {
        Button(title) { set(delay + by) }
            .font(.sora(.body).monospacedDigit().weight(.semibold))
            .buttonStyle(.bordered).tint(.white)
    }
}
#endif

