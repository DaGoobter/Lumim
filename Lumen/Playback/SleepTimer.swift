import Foundation
import Observation

/// The player's sleep timer (same choices as the Android app): pause after 15–90 minutes, or at the end of this
/// episode / video instead of going on to the next one.
@MainActor @Observable
final class SleepTimer {
    static let minuteChoices = [15, 30, 45, 60, 90]

    /// When playback pauses (nil = no minutes timer).
    private(set) var endsAt: Date?
    /// Stop at the end of this episode / video.
    private(set) var atEnd = false
    var isOn: Bool { endsAt != nil || atEnd }

    @ObservationIgnored private var task: Task<Void, Never>?
    /// Time's up: pause.
    @ObservationIgnored var onFire: (() -> Void)?

    func set(minutes: Int?) {
        task?.cancel()
        task = nil
        atEnd = false
        guard let minutes, minutes > 0 else { endsAt = nil; return }
        let at = Date().addingTimeInterval(Double(minutes) * 60)
        endsAt = at
        task = Task { [weak self] in
            // Checks the clock rather than one long sleep, so it stays right however long the wait.
            while !Task.isCancelled, Date() < at {
                try? await Task.sleep(for: .seconds(min(15, max(0.2, at.timeIntervalSinceNow))))
            }
            guard let self, !Task.isCancelled else { return }
            self.endsAt = nil
            self.task = nil
            self.onFire?()
        }
    }

    func setAtEnd() {
        task?.cancel()
        task = nil
        endsAt = nil
        atEnd = true
    }

    /// This episode / video just ended. True when the timer wanted playback to stop here (it's then off).
    func takeEndOfVideo() -> Bool {
        guard atEnd else { return false }
        atEnd = false
        return true
    }

    func cancel() {
        task?.cancel()
        task = nil
        endsAt = nil
        atEnd = false
    }

    /// "Sleep timer", "Sleep · 23 min left", "Sleep · end of episode".
    func label(episode: Bool) -> String {
        if atEnd { return "Sleep · end of \(episode ? "episode" : "video")" }
        if let at = endsAt { return "Sleep · \(max(1, Int(ceil(at.timeIntervalSinceNow / 60)))) min left" }
        return "Sleep timer"
    }
}
