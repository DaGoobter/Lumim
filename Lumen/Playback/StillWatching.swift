import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// "Are you still watching?": after 3 episodes have started by themselves in a row AND at least 2 hours with nobody
/// touching the screen or the remote (or 3 hours of live TV), Huefin asks, as the next episode starts. With no answer in 60 seconds playback stops properly
/// (the server is told, a live tuner is let go) instead of streaming to an empty room all night.
@MainActor @Observable
final class StillWatching {
    static let episodesInARow = 3
    /// …and this long without any input, so a run of short sitcoms doesn't trigger it after an hour.
    static let idleLimit: TimeInterval = 2 * 60 * 60
    static let liveLimit: TimeInterval = 3 * 60 * 60
    static let answerSeconds = 60

    /// Seconds left to answer while the question is showing; nil when it isn't.
    private(set) var secondsLeft: Int?
    var isAsking: Bool { secondsLeft != nil }

    @ObservationIgnored private var autoEpisodes = 0
    @ObservationIgnored private var lastInput = Date()
    @ObservationIgnored private var countdown: Task<Void, Never>?
    /// Nobody answered (or Stop was chosen): stop playback and leave the player.
    @ObservationIgnored var onTimeout: (() -> Void)?
    /// The question just appeared (Apple TV shows it as an alert over the player).
    @ObservationIgnored var onAsk: (() -> Void)?
    /// For the playback diary.
    @ObservationIgnored var onNote: ((String) -> Void)?
    /// Takes the question box off screen, then calls back (Apple TV's alert). It has to be gone before the player
    /// closes: on tvOS a close aimed at the player while a box is showing only closes the box, which left the player
    /// stopped on a frozen frame that Back could no longer leave.
    @ObservationIgnored var dismissQuestion: ((@escaping () -> Void) -> Void)?

    /// Someone touched the screen or pressed the remote: they're here.
    func userActed() {
        autoEpisodes = 0
        lastInput = Date()
    }

    /// The next episode started by itself (Up Next countdown, credits skipped, or the end of the last one).
    func episodeAutoplayed() {
        autoEpisodes += 1
        if autoEpisodes >= Self.episodesInARow, Date().timeIntervalSince(lastInput) >= Self.idleLimit {
            ask("\(autoEpisodes) episodes in a row started by themselves, no input for 2 hours")
        }
    }

    /// Called regularly during playback; asks after 3 hours of live TV with no input.
    func check(live: Bool) {
        guard live, !isAsking, Date().timeIntervalSince(lastInput) >= Self.liveLimit else { return }
        ask("3 hours of live TV with no input")
    }

    private func ask(_ why: String) {
        guard !isAsking else { return }
        onNote?("asking \"Are you still watching?\" (\(why))")
        let deadline = Date().addingTimeInterval(TimeInterval(Self.answerSeconds))
        secondsLeft = Self.answerSeconds
        onAsk?()
        countdown?.cancel()
        countdown = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                let left = Int(deadline.timeIntervalSinceNow.rounded(.up))
                if left > 0 { self.secondsLeft = left; continue }
                self.onNote?("no answer within \(Self.answerSeconds) s: stopping playback")
                self.secondsLeft = nil
                self.countdown = nil
                if let dismiss = self.dismissQuestion {
                    self.dismissQuestion = nil
                    dismiss { [weak self] in self?.onTimeout?() }
                } else {
                    self.onTimeout?()
                }
                return
            }
        }
    }

    /// "Continue".
    func keepWatching() {
        countdown?.cancel()
        countdown = nil
        dismissQuestion = nil
        if isAsking { onNote?("still watching: continue") }
        secondsLeft = nil
        userActed()
    }

    /// "Stop".
    func stopNow() {
        countdown?.cancel()
        countdown = nil
        dismissQuestion = nil
        secondsLeft = nil
        onNote?("still watching: stop chosen")
        onTimeout?()
    }

    /// The player closed: forget any question in progress.
    func cancel() {
        countdown?.cancel()
        countdown = nil
        dismissQuestion = nil
        secondsLeft = nil
    }
}

/// Notices every touch (and, on Apple TV, every remote press or swipe) without getting in the way of anything:
/// it never recognizes, so all other controls work exactly as before.
final class InputSpyRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private let onInput: () -> Void

    init(onInput: @escaping () -> Void) {
        self.onInput = onInput
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onInput()
        state = .failed
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        onInput()
        state = .failed
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
}

#if os(iOS)
/// Watches the whole window for touches while the player screen is up.
struct InputSpy: UIViewRepresentable {
    let onInput: () -> Void

    func makeUIView(context: Context) -> SpyView {
        let v = SpyView()
        v.isUserInteractionEnabled = false
        v.onInput = onInput
        return v
    }

    func updateUIView(_ uiView: SpyView, context: Context) { uiView.onInput = onInput }

    final class SpyView: UIView {
        var onInput: (() -> Void)?
        private var spy: InputSpyRecognizer?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let spy { spy.view?.removeGestureRecognizer(spy) }
            spy = nil
            guard let window else { return }
            let s = InputSpyRecognizer { [weak self] in self?.onInput?() }
            window.addGestureRecognizer(s)
            spy = s
        }
    }
}

/// The question over the video, with a countdown.
struct StillWatchingCard: View {
    let secondsLeft: Int
    let onContinue: () -> Void
    let onStop: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "moon.zzz.fill").font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Text("Are you still watching?").font(.sora(.title3).weight(.bold))
                    .multilineTextAlignment(.center)
                Text("Playback stops in \(secondsLeft) s")
                    .font(.sora(.footnote).weight(.semibold)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.7))
                    .contentTransition(.numericText(countsDown: true))
                HStack(spacing: 12) {
                    Button(action: onStop) {
                        Text("Stop").font(.sora(.subheadline).weight(.semibold))
                            .padding(.horizontal, 22).padding(.vertical, 11)
                            .background(.white.opacity(0.18), in: Capsule())
                    }
                    Button(action: onContinue) {
                        Text("Continue").font(.sora(.subheadline).weight(.bold))
                            .padding(.horizontal, 22).padding(.vertical, 11)
                            .foregroundStyle(.black)
                            .background(.white, in: Capsule())
                    }
                }
                .padding(.top, 4)
            }
            .foregroundStyle(.white)
            .padding(26)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .environment(\.colorScheme, .dark)
            .padding(24)
        }
        .transition(.opacity)
    }
}

/// The player's controls hide on their own after this many seconds without a touch (even when paused).
enum PlayerAutoHide {
    static let seconds: Double = 5

    /// True while one of the player's pop-up menus (speed, audio & subtitles, sleep timer, more...) is open,
    /// so the controls underneath don't fade away while someone is choosing.
    @MainActor static var menuOpen: Bool {
        for scene in UIApplication.shared.connectedScenes {
            guard let ws = scene as? UIWindowScene else { continue }
            for window in ws.windows where !window.isHidden && contains(menuIn: window, depth: 0) { return true }
        }
        return false
    }

    @MainActor private static func contains(menuIn view: UIView, depth: Int) -> Bool {
        let name = String(describing: type(of: view))
        if name.contains("ContextMenuContainer") || name.contains("ContextMenuView") { return true }
        guard depth < 4 else { return false }
        return view.subviews.contains { contains(menuIn: $0, depth: depth + 1) }
    }
}
#endif

#if os(tvOS)
/// Apple TV: the question as a standard alert over the player (the remote's focus goes straight to it).
enum StillWatchingAlert {
    @MainActor static func present(from vc: UIViewController, watching: StillWatching) {
        var top = vc
        while let p = top.presentedViewController { top = p }
        let alert = UIAlertController(title: "Are you still watching?", message: message(watching.secondsLeft ?? StillWatching.answerSeconds),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Continue", style: .default) { _ in
            Task { @MainActor in watching.keepWatching() }
        })
        alert.addAction(UIAlertAction(title: "Stop", style: .destructive) { _ in
            Task { @MainActor in watching.stopNow() }
        })
        alert.preferredAction = alert.actions.first
        watching.dismissQuestion = { [weak alert] done in
            if let alert, alert.presentingViewController != nil { alert.dismiss(animated: false, completion: done) } else { done() }
        }
        top.present(alert, animated: true)
        // Count down in the alert; take it away if the question ends some other way (timed out, player closed).
        Task { @MainActor [weak alert] in
            while true {
                try? await Task.sleep(for: .seconds(1))
                guard let alert else { return }
                guard let left = watching.secondsLeft else {
                    if alert.presentingViewController != nil { alert.dismiss(animated: true) }
                    return
                }
                alert.message = message(left)
            }
        }
    }

    private static func message(_ left: Int) -> String {
        "Playback stops in \(left) seconds unless you continue."
    }
}
#endif
