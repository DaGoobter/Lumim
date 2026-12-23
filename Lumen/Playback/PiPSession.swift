import AVKit
import SwiftUI

/// Real Picture in Picture: when the video pops out, the full-screen player closes so you can keep using Huefin
/// (or other apps) while it plays in the corner. Tapping "back to full screen" in the little window reopens the
/// player right where you are; closing the little window ends playback and saves your spot.
@MainActor
final class PiPSession: NSObject, AVPictureInPictureControllerDelegate {
    static let shared = PiPSession()

    /// The player screen currently on screen (it could pop out at any moment).
    private struct Candidate {
        let model: PlayerModel
        let request: PlaybackRequest
        let handle: VideoSurfaceHandle
        let dismiss: () -> Void
    }
    private var candidate: Candidate?

    /// The video playing in the little window right now.
    private var floating: Candidate?
    /// Did the full-screen player close when it popped out? (Only when you tap the PiP button inside the app.
    /// Swiping home leaves it in place, so coming back is instant.)
    private var screenClosed = false
    /// Set just before the PiP button starts it, to tell a button press from a swipe home.
    var startedByButton = false

    override init() {
        super.init()
        // Back in the app after swiping home: shrink the little window straight back into the full-screen player.
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                guard let f = PiPSession.shared.floating, !PiPSession.shared.screenClosed,
                      f.handle.pip?.isPictureInPictureActive == true else { return }
                PiPSession.shared.playingWhenStopping = f.model.player.rate > 0
                f.handle.pip?.stopPictureInPicture()
            }
        }
    }
    private var restoreDone: ((Bool) -> Void)?
    /// Was the video playing when the little window shrank back? iOS pauses it on the way; it carries on after.
    private var playingWhenStopping = false
    private(set) var restoring = false

    var isFloating: Bool { floating != nil }

    /// Is this model being kept alive in the little window? (Then closing its screen must not stop it.)
    func owns(_ model: PlayerModel?) -> Bool {
        guard let model, let f = floating else { return false }
        return f.model === model
    }

    /// Called by Apple's player screen once its video is set up.
    func register(model: PlayerModel, request: PlaybackRequest, handle: VideoSurfaceHandle, dismiss: @escaping () -> Void) {
        candidate = Candidate(model: model, request: request, handle: handle, dismiss: dismiss)
        handle.pip?.delegate = self
        handle.onPiPCreated = { [weak self] pip in pip.delegate = self }
    }

    func unregister(_ model: PlayerModel?) {
        if let model, candidate?.model === model { candidate = nil }
    }

    /// A reopened player screen takes the floating video back.
    func adopt() -> PlayerModel? {
        guard restoring, let f = floating else { return nil }
        let done = restoreDone
        restoreDone = nil
        // Let the new screen draw its first frame, then shrink the little window back into it.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            done?(true)
        }
        return f.model
    }

    /// Something else is about to play: close the little window and stop its video.
    func endForNewVideo() async {
        guard let f = floating, !restoring else { return }
        floating = nil
        // Not freed here: iOS is still animating the little window away.
        PiPGraveyard.retire(f.handle.pip, keeping: [f.handle, f.model, f.handle.pip?.playerLayer, f.handle.pip?.playerLayer.player])
        await f.model.stop()
    }

    // MARK: AVPictureInPictureControllerDelegate

    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            guard let c = candidate, c.handle.pip === controller else { return }
            floating = c
            candidate = nil
            restoring = false
            // The little window shows only the video: keep subtitles visible there.
            Task { await c.model.pictureInPictureChanged(true) }
        }
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            guard let f = floating, f.handle.pip === controller else { return }
            let byButton = startedByButton
            startedByButton = false
            // Tapped PiP inside the app: close the full-screen player so you can browse while it plays in the corner.
            // Swiped home: leave everything as it is; the system takes care of the rest.
            if byButton && UIApplication.shared.applicationState == .active {
                screenClosed = true
                f.dismiss()
            } else {
                screenClosed = false
            }
        }
    }

    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController,
                                                failedToStartPictureInPictureWithError error: Error) {
        MainActor.assumeIsolated {
            startedByButton = false
            if let f = floating, f.handle.pip === controller { candidate = f; floating = nil }
        }
    }

    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController,
                                                restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        MainActor.assumeIsolated {
            guard let f = floating, f.handle.pip === controller else { completionHandler(false); return }
            restoring = true
            if !screenClosed {
                // The full-screen player never went away; the video slides straight back into it.
                completionHandler(true)
                return
            }
            restoreDone = completionHandler
            AppRouter.shared.playRequest = PlaybackRequest(item: f.request.item, startTicks: f.request.startTicks,
                                                           localDownload: f.request.localDownload,
                                                           mediaSourceId: f.request.mediaSourceId, forceApple: true)
            // If the player can't reopen for some reason, don't leave iOS waiting.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(4))
                if let done = self?.restoreDone { self?.restoreDone = nil; done(false) }
            }
        }
    }

    nonisolated func pictureInPictureControllerWillStopPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            guard let f = floating, f.handle.pip === controller else { return }
            if f.model.player.rate > 0 { playingWhenStopping = true }
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            guard let f = floating, f.handle.pip === controller else { return }
            floating = nil
            let resume = playingWhenStopping
            playingWhenStopping = false
            if restoring {
                restoring = false            // back in the full-screen player, which now owns the video
                Task { await f.model.pictureInPictureChanged(false) }
                if resume, f.model.player.rate == 0 { f.model.player.play() }
                if !screenClosed { candidate = f } // same screen keeps going; it can pop out again
                screenClosed = false
            } else if screenClosed {
                // Closed the little window: stop and save your spot. The controller is not freed inside this
                // callback (iOS is still in the middle of it; freeing it here crashed the app inside AVKit).
                PiPGraveyard.retire(controller, keeping: [f.handle, f.model, controller.playerLayer, controller.playerLayer.player])
                Task { await f.model.stop() }
            } else {
                candidate = f                 // player screen is still open underneath; just stay put (paused)
                Task { await f.model.pictureInPictureChanged(false) }
            }
            screenClosed = false
        }
    }
}


/// Where Picture in Picture controllers go when their screen closes.
///
/// iOS's Picture in Picture service keeps talking to a controller for a while after an app lets go of it
/// (swiping home just as a video closes, the little window animating away, an automatic pop-out being set up).
/// Freeing the controller, its video layer or the player behind it during that time crashed the app inside
/// Apple's code (crash reports from builds 73, 107 and 118). So retired controllers are switched off right away
/// but kept alive, with everything they point at, until the app has been in the foreground and settled for a while.
@MainActor
enum PiPGraveyard {
    private struct Grave { let controller: AVPictureInPictureController; let keep: [AnyObject]; let since: Date }
    private static var graves: [Grave] = []
    private static var sweeper: Timer?
    private static var activeSince: Date? = UIApplication.shared.applicationState == .active ? Date() : nil
    private static var watching = false

    /// How many retired controllers are being kept, and whether any is somehow floating (for problem reports).
    static var summary: String {
        "\(graves.count) retired, \(graves.filter { $0.controller.isPictureInPictureActive }.count) of them floating"
    }
    static func retire(_ controller: AVPictureInPictureController?, keeping keep: [AnyObject?] = []) {
        guard let controller else { return }
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        controller.delegate = nil
        if controller.isPictureInPictureActive { controller.stopPictureInPicture() }
        guard !graves.contains(where: { $0.controller === controller }) else { return }
        graves.append(Grave(controller: controller, keep: keep.compactMap { $0 }, since: Date()))
        watchAppState()
        if sweeper == nil {
            let t = Timer(timeInterval: 5, repeats: true) { _ in MainActor.assumeIsolated { sweep() } }
            RunLoop.main.add(t, forMode: .common)
            sweeper = t
        }
    }

    private static func watchAppState() {
        guard !watching else { return }
        watching = true
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { activeSince = Date() }
        }
        nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { activeSince = nil }
        }
    }

    private static func sweep() {
        // Only let go while the app is in front, calm for 15 s, and the controller has been retired for 30 s.
        guard UIApplication.shared.applicationState == .active, let since = activeSince,
              Date().timeIntervalSince(since) > 15 else { return }
        let now = Date()
        graves.removeAll { !$0.controller.isPictureInPictureActive && now.timeIntervalSince($0.since) > 30 }
        if graves.isEmpty { sweeper?.invalidate(); sweeper = nil }
    }
}
