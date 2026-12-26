import SwiftUI
import UIKit

/// On-screen state for the engine's controls.
@MainActor @Observable
final class EngineUIState {
    var showControls = true
    /// Which small button next to the progress bar is highlighted (nil = the progress bar itself).
    var button: Int?
    /// Which button's menu is open, and the highlighted row in it.
    var menu: Int?
    var row = 0
    /// The season shown in the Episodes pop-up (nil = the one playing); ◀︎ ▶︎ on the remote moves through the show.
    var season: String?
    /// Where the playhead is being dragged to with a swipe on the remote (nil = not scrubbing).
    var scrubTime: Double?
}

/// The small buttons next to the progress bar, like Apple's own player.
enum EngineMenus {
    static let buttons: [(title: String, symbol: String)] = [("Subtitles", "captions.bubble"), ("Audio", "speaker.wave.2"),
                                                             ("Speed & report", "gauge.with.dots.needle.67percent"), ("Subtitle timing", "timer"),
                                                             ("Sleep timer", "moon.zzz")]
    /// Episodes get one more button: the show's episodes, a season at a time.
    static let episodesButton = (title: "Episodes", symbol: "list.bullet")
    /// Videos with chapters get a Chapters button (pop-up 6): jump straight to one.
    static let chaptersID = 6
    static let chaptersButton = (title: "Chapters", symbol: "list.bullet.rectangle")
    /// The Quality pop-up (7): a lower streaming quality hands over to the server's lighter stream.
    static let qualityID = 7
    static let qualityButton = (title: "Quality", symbol: "slider.horizontal.3")
    /// Button ids that do something straight away instead of opening a pop-up.
    static let previousID = 10, nextID = 11
    /// What each button in the row is, left to right: ⏮ Previous and ⏭ Next episode (when there is one), then the
    /// pop-up buttons (their id is the pop-up's number).
    @MainActor static func slots(_ m: EnginePlayerModel) -> [Int] {
        let chapters = m.extras.chapters.count > 1 ? [chaptersID] : []
        let quality = m.isOffline ? [] : [qualityID]
        guard m.item.type == "Episode" else { return Array(buttons.indices) + quality + chapters }
        var ids: [Int] = []
        if m.extras.previous != nil { ids.append(previousID) }
        if m.nextEpisode != nil { ids.append(nextID) }
        return ids + Array(buttons.indices) + quality + chapters + [5]
    }
    static func info(_ id: Int) -> (title: String, symbol: String) {
        switch id {
        case previousID: return ("Previous episode", "backward.end.fill")
        case nextID: return ("Next episode", "forward.end.fill")
        case 5: return episodesButton
        case chaptersID: return chaptersButton
        case qualityID: return qualityButton
        default: return buttons[id]
        }
    }
    @MainActor static func visibleButtons(_ m: EnginePlayerModel) -> [(title: String, symbol: String)] {
        slots(m).map(info)
    }
    /// The Episodes pop-up: Previous episode, Next episode, then the season. Each row knows what it plays.
    /// `season`: another season of the show picked with ◀︎ ▶︎ (nil = the one playing); it lists only its episodes.
    @MainActor static func episodeRows(_ m: EnginePlayerModel, _ season: String? = nil) -> [(name: String, on: Bool, play: BaseItem?, next: Bool)] {
        var rows: [(name: String, on: Bool, play: BaseItem?, next: Bool)] = []
        let playing = season == nil || season == m.item.seasonId
        if playing, let prev = m.extras.previous { rows.append(("⏮  Previous · \(prev.episodeLabel ?? prev.name ?? "")", false, prev, false)) }
        if playing, let next = m.nextEpisode { rows.append(("⏭  Next · \(next.episodeLabel ?? next.name ?? "")", false, nil, true)) }
        let episodes: [BaseItem]? = playing ? m.extras.season : season.flatMap { m.extras.episodes(inSeason: $0) }
        guard let episodes else { rows.append(("Loading…", false, nil, false)); return rows }
        for ep in episodes {
            let watched = ep.userData?.played == true && ep.id != m.item.id ? "  ✓" : ""
            rows.append(([ep.indexNumber.map { "\($0)." }, ep.name].compactMap { $0 }.joined(separator: " ") + watched,
                         ep.id == m.item.id, ep, false))
        }
        return rows
    }
    /// The season the Episodes pop-up shows, and its name.
    @MainActor static func seasonName(_ m: EnginePlayerModel, _ season: String?) -> String? {
        let id = season ?? m.item.seasonId
        if let s = m.extras.seasons.first(where: { $0.id == id }) { return s.name ?? s.indexNumber.map { "Season \($0)" } }
        return season == nil ? m.item.parentIndexNumber.map { "Season \($0)" } : nil
    }
    /// The Chapters pop-up: each chapter's name and where it starts; the one playing is ticked.
    @MainActor static func chapterRows(_ m: EnginePlayerModel) -> [(name: String, on: Bool)] {
        let current = m.extras.chapter(at: m.currentTime)
        return m.extras.chapters.enumerated().map { i, ch in
            ("\(ch.name?.isEmpty == false ? ch.name! : "Chapter \(i + 1)")  ·  \(clock(ch.start))", ch == current)
        }
    }
    static func clock(_ s: Double) -> String {
        let t = Int(max(0, s))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
    static let timingSteps: [Double] = [-0.5, -0.1, 0, 0.1, 0.5]
    static let audioSteps: [Double] = [-0.25, -0.05, 0, 0.05, 0.25]
    @MainActor static func audioExtras(_ m: EnginePlayerModel) -> [(name: String, on: Bool)] {
        [("Night mode (dialogue boost)", m.nightMode)] + audioSteps.map {
            ($0 == 0 ? "Audio sync: reset" : String(format: "Audio sync %@%.2f s", $0 > 0 ? "+" : "−", abs($0)), false)
        }
    }
    /// Rows that change a setting rather than pick a track keep the pop-up open.
    @MainActor static func keepsOpen(_ menu: Int, _ row: Int, _ m: EnginePlayerModel) -> Bool {
        menu == 3 || (menu == 1 && row >= m.audioTracks.count) || (menu == 2 && row == speeds.count)
    }
    static func timingLabel(_ d: Double) -> String {
        d == 0 ? "in sync" : String(format: "%@%.1f s %@", d > 0 ? "+" : "−", abs(d), d > 0 ? "later" : "earlier")
    }
    /// The heading of a pop-up (the timing one shows the current setting).
    @MainActor static func title(_ menu: Int, _ m: EnginePlayerModel, _ season: String? = nil) -> String {
        if menu == 5 {
            let name = seasonName(m, season).map { "Episodes · \($0)" } ?? "Episodes"
            return m.extras.seasons.count > 1 ? name + "   ◀︎ ▶︎ other seasons" : name
        }
        if menu == qualityID { return "Quality · \(PlayerQuality.label(pick: m.qualityPick, settings: m.settingsBitrate))" }
        return menu == chaptersID ? "Chapters"
            : menu == 4 ? m.sleepTimer.label(episode: m.item.type == "Episode")
            : menu == 3 ? "Subtitle timing · \(timingLabel(m.subtitleDelay))"
            : menu == 1 ? "Audio · sync \(timingLabel(m.audioDelay))" : buttons[menu].title
    }
    /// Sleep timer rows: Off, the minutes, End of this episode.
    @MainActor static func sleepOptions(_ m: EnginePlayerModel) -> [(name: String, on: Bool)] {
        let t = m.sleepTimer
        var rows: [(name: String, on: Bool)] = [(name: "Off", on: !t.isOn)]
        for minutes in SleepTimer.minuteChoices { rows.append((name: "\(minutes) minutes", on: false)) }
        let what = m.item.type == "Episode" ? "episode" : "video"
        rows.append((name: "End of this \(what)", on: t.atEnd))
        return rows
    }
    static let speeds: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 2]

    @MainActor static func options(_ menu: Int, _ m: EnginePlayerModel, _ season: String? = nil) -> [(name: String, on: Bool)] {
        switch menu {
        case 0: return m.subtitleTracks.map { ($0.name, $0.index == m.subtitleTrack) }
        case 1: return m.audioTracks.map { ($0.name, $0.index == m.audioTrack) } + audioExtras(m)
        case 2: return speeds.map { ($0 == 1 ? "Normal" : String(format: "%gx", $0), $0 == m.speed) }
            + [(m.reportSent ? "Playback report sent ✓" : "Something looks wrong? Send a playback report", false)]
        case 4: return sleepOptions(m)
        case 5: return episodeRows(m, season).map { ($0.name, $0.on) }
        case chaptersID: return chapterRows(m)
        case qualityID: return PlayerQuality.rows(pick: m.qualityPick, settings: m.settingsBitrate).map { (name: $0.label, on: $0.on) }
        default: return timingSteps.map { ($0 == 0 ? "Reset" : String(format: "%@%.1f s", $0 > 0 ? "+" : "−", abs($0)), false) }
        }
    }
    @MainActor static func choose(_ menu: Int, _ row: Int, _ m: EnginePlayerModel, _ season: String? = nil) {
        switch menu {
        case 0: if m.subtitleTracks.indices.contains(row) { m.setSubtitle(m.subtitleTracks[row].index) }
        case 1:
            if m.audioTracks.indices.contains(row) { m.setAudio(m.audioTracks[row].index); return }
            let extra = row - m.audioTracks.count
            if extra == 0 { m.setNightMode(!m.nightMode) }
            else if audioSteps.indices.contains(extra - 1) {
                let step = audioSteps[extra - 1]
                m.setAudioDelay(step == 0 ? 0 : m.audioDelay + step)   // voices before lips: +
            }
        case 2:
            if speeds.indices.contains(row) { m.setSpeed(speeds[row]) }
            else if row == speeds.count && !m.reportSent { m.sendReport() }
        case chaptersID:
            if m.extras.chapters.indices.contains(row) { m.seek(to: m.extras.chapters[row].start) }
        case qualityID:
            let rows = PlayerQuality.rows(pick: m.qualityPick, settings: m.settingsBitrate)
            if rows.indices.contains(row) { m.chooseQuality(rows[row].bitrate) }
        case 5:
            let rows = episodeRows(m, season)
            guard rows.indices.contains(row), !rows[row].on else { return }
            if rows[row].next { Task { await m.playNextEpisode() } }
            else if let ep = rows[row].play { Task { await m.playEpisode(ep, startTicks: EpisodeExtras.resumeTicks(ep)) } }
        case 4:
            let minutes = SleepTimer.minuteChoices
            if row == 0 { m.sleepTimer.set(minutes: nil) }
            else if minutes.indices.contains(row - 1) { m.sleepTimer.set(minutes: minutes[row - 1]) }
            else if row == minutes.count + 1 { m.sleepTimer.setAtEnd() }
        default:
            // Subtitles too early: +. Too late: −.
            if timingSteps.indices.contains(row) { m.setSubtitleDelay(timingSteps[row] == 0 ? 0 : m.subtitleDelay + timingSteps[row]) }
        }
    }
}

/// The Huefin Engine on Apple TV: plays MKV and other files straight from the original, so the server
/// doesn't repackage anything and sound stays perfectly in sync.
///
/// It is a plain UIKit screen (not SwiftUI) so every Siri Remote click, swipe and button press reaches it.
/// Remote: click or ▶︎❚❚ = play/pause (or Skip Intro when offered), swipe or press ◀︎ ▶︎ = skip,
/// swipe up = show controls, swipe down = the Subtitles / Audio / Speed buttons (and ⏮ / ⏭ episode buttons and the
/// season's Episodes), Menu = back out, then exit. Paused, once the controls fade, the story and cast show.
final class TVEngineViewController: UIViewController, UIGestureRecognizerDelegate {
    private let model: EnginePlayerModel
    private let ui = EngineUIState()
    private let videoView = UIView()
    private var hideTask: Task<Void, Never>?
    private var closing = false
    private let client: JellyfinClient?

    init(request: PlaybackRequest, client: JellyfinClient?, settingsBitrate: Int = PlayerQuality.maximum) {
        model = EnginePlayerModel(request: request, client: client, settingsBitrate: settingsBitrate)
        self.client = client
        super.init(nibName: nil, bundle: nil)
        EnginePlayerModel.active = model
        model.closeScreen = { [weak self] in self?.close() }
        model.handToServer = { [weak self] pick in self?.handOverForQuality(pick) }
        modalPresentationStyle = .fullScreen
    }
    required init?(coder: NSCoder) { fatalError() }

    final class FocusView: UIView {
        override var canBecomeFocused: Bool { true }
    }

    override func loadView() {
        let root = FocusView()
        root.backgroundColor = .black
        videoView.isUserInteractionEnabled = false
        videoView.backgroundColor = .black
        let wrapper = UIView(frame: root.bounds)
        wrapper.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        wrapper.isUserInteractionEnabled = false
        videoView.frame = wrapper.bounds
        videoView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        wrapper.addSubview(videoView)
        root.addSubview(wrapper)
        view = root

        let overlay = UIHostingController(rootView: EngineOverlay(model: model, ui: ui, client: client))
        overlayHost = overlay
        overlay.view.backgroundColor = .clear
        overlay.view.isUserInteractionEnabled = false
        addChild(overlay)
        overlay.view.frame = root.bounds
        overlay.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        root.addSubview(overlay.view)
        overlay.didMove(toParent: self)

        // Sliding a finger left/right on the touch surface drags the playhead along the progress bar
        // (like Apple's player). Clicking the left/right edge of the remote still skips by the set amount.
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        pan.delegate = self
        root.addGestureRecognizer(pan)
        scrubPan = pan
        for (dir, action) in [(UISwipeGestureRecognizer.Direction.left, #selector(swipeLeft)), (.right, #selector(swipeRight)),
                              (.down, #selector(swipeDown)), (.up, #selector(swipeUp))] {
            let g = UISwipeGestureRecognizer(target: self, action: action)
            g.direction = dir
            if dir == .left || dir == .right { g.require(toFail: pan) }   // a swipe on the bar scrubs instead
            root.addGestureRecognizer(g)
        }
        // Menu / Back through a gesture recognizer: these see the button before tvOS's own "Back leaves
        // the screen" handling, so an open Subtitles / Audio panel closes first instead of playback ending.
        let back = UITapGestureRecognizer(target: self, action: #selector(menuTapped))
        back.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
        root.addGestureRecognizer(back)
        // Any click or swipe on the remote means someone is watching ("Are you still watching?").
        // Any press or touch while the controls are up also starts their 5 seconds again.
        root.addGestureRecognizer(InputSpyRecognizer { [weak self] in
            guard let self else { return }
            self.model.stillWatching.userActed()
            if self.ui.showControls, self.ui.scrubTime == nil { self.reveal() }
        })
    }
    @objc private func menuTapped() { onMenu() }

    // MARK: Scrubbing

    private weak var scrubPan: UIPanGestureRecognizer?
    private var scrubStart: Double = 0

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard let pan = g as? UIPanGestureRecognizer, pan === scrubPan else { return true }
        // Only on the progress bar itself (not while a button or its menu is highlighted), and only sideways.
        guard ui.menu == nil, ui.button == nil, model.duration > 0, model.errorMessage == nil else { return false }
        let v = pan.velocity(in: view)
        return abs(v.x) > abs(v.y) * 1.5
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        let d = model.duration
        guard d > 0 else { return }
        switch g.state {
        case .began:
            scrubStart = ui.scrubTime ?? model.currentTime
            ui.scrubTime = scrubStart
            ui.showControls = true
            hideTask?.cancel()
        case .changed:
            // Like Apple's player: the playhead moves by how far your thumb moved since the last update, scaled by how
            // fast it's moving. A slow glide creeps a few seconds at a time so you can land on an exact moment; a
            // quick flick covers a big chunk. The scale changes smoothly with speed, so slowing down mid-swipe never
            // makes the playhead jump back.
            let width = max(view.bounds.width, 1)
            let span = min(max(240, d / 4), 1800)          // a full, quick swipe at normal speed
            let dx = Double(g.translation(in: view).x / width)
            g.setTranslation(.zero, in: view)
            let speed = Double(abs(g.velocity(in: view).x))
            let gain = min(2.2, max(0.12, pow(speed / 900, 1.3)))
            let t = min(max(0, (ui.scrubTime ?? scrubStart) + dx * span * gain), d)
            ui.scrubTime = t
            scrubStart = t
        case .ended, .cancelled, .failed:
            scrubStart = ui.scrubTime ?? model.currentTime
            scheduleScrubTimeout()
        default: break
        }
    }

    /// Jump to the scrubbed spot.
    private func commitScrub() {
        guard let t = ui.scrubTime else { return }
        ui.scrubTime = nil
        model.seek(to: t)
        reveal()
    }
    private func cancelScrub() {
        ui.scrubTime = nil
        reveal()
    }
    /// If you scrub and then leave the remote alone, the marker goes back to where it was.
    private func scheduleScrubTimeout() {
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, let self, self.ui.scrubTime != nil else { return }
            self.cancelScrub()
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        attachCore()
        watchOverlay()
        model.onCoreChange = { [weak self] in self?.attachCore() }
        model.stillWatching.onAsk = { [weak self] in
            guard let self else { return }
            StillWatchingAlert.present(from: self, watching: self.model.stillWatching)
        }
        model.displayInfo = { [weak self] in
            let m = self?.view.window?.avDisplayManager
            return "TV refresh \(UIScreen.main.maximumFramesPerSecond) Hz · Match Content \(m?.isDisplayCriteriaMatchingEnabled == true ? "on" : "off")"
                + (m?.isDisplayModeSwitchInProgress == true ? " (switching)" : "")
        }
        Task { await model.start(); reveal() }
    }

    /// Puts the current core's picture on screen (again, if the engine swapped cores).
    private func attachCore() {
        videoView.subviews.forEach { $0.removeFromSuperview() }
        let surface = model.player.videoView
        surface.frame = videoView.bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        videoView.addSubview(surface)
        // Switch the TV to the video's HDR / Dolby Vision mode and frame rate (Match Content), holding the picture until it has.
        model.player.onVideoReconfig = { [weak self] in self?.matchDisplay() }
    }

    private var matchedGamma: String?
    private func matchDisplay() {
        let gamma = model.player.displaySignature
        guard gamma != matchedGamma else { return }
        guard model.player.matchDisplay(in: view.window) else {
            matchedGamma = gamma
            suggestMatchContent()
            return
        }
        matchedGamma = gamma
        let wasPaused = model.player.isPaused
        model.player.pause()
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            for _ in 0..<40 {   // a TV mode switch usually takes 1–3 seconds
                guard let self, self.view.window?.avDisplayManager.isDisplayModeSwitchInProgress == true else { break }
                try? await Task.sleep(for: .milliseconds(150))
            }
            if !wasPaused { self?.model.player.play() }
        }
    }

    /// Films are 24 frames a second; a TV left at 60 Hz shows them unevenly (2 and 3 refreshes per frame).
    /// The Apple TV only switches to the film's rate when Match Content is on, so say so (once).
    private func suggestMatchContent() {
        #if canImport(Libavformat) && canImport(Libavcodec) && canImport(Libswresample)
        guard let native = model.player as? NativeCore else { return }
        let fps = native.videoFrameRate
        #else
        let fps: Float = 0
        #endif
        guard fps > 0, view.window?.avDisplayManager.isDisplayCriteriaMatchingEnabled == false else { return }
        // 30 and 60 fps fit a 60 Hz TV evenly; 24 and 25 don't.
        let even = [29.97, 30, 59.94, 60].contains { abs(Double(fps) - $0) < 0.05 }
        let key = "huefin.matchContentTipShown"
        guard !even, !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let tip = UILabel()
        tip.text = "For smoother motion: Settings → Video and Audio → Match Content → turn on Match Frame Rate"
        tip.font = .preferredFont(forTextStyle: .callout)
        tip.textColor = .white
        tip.textAlignment = .center
        tip.backgroundColor = UIColor.black.withAlphaComponent(0.75)
        tip.layer.cornerRadius = 18; tip.clipsToBounds = true
        tip.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tip)
        NSLayoutConstraint.activate([tip.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                                     tip.topAnchor.constraint(equalTo: view.topAnchor, constant: 60),
                                     tip.widthAnchor.constraint(equalToConstant: 1300), tip.heightAnchor.constraint(equalToConstant: 80)])
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { UIView.animate(withDuration: 0.4, animations: { tip.alpha = 0 }) { _ in tip.removeFromSuperview() } }
    }

    /// Nothing at all on top of the video unless there's something to show. Apple's player does the same: with the
    /// picture alone on screen, the Apple TV can send it straight to the TV, timed by the hardware. A transparent
    /// layer on top (even an empty one that redraws a few times a second for the clock) makes it composite the
    /// whole 4K picture on every frame, and a composite that misses its moment is a held frame.
    private var overlayHost: UIViewController?
    private var overlayWatch: Timer?
    private var lastReaction: UUID?
    private var reactionUntil = Date.distantPast
    private func watchOverlay() {
        overlayWatch?.invalidate()
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateOverlayVisibility() }
        }
        RunLoop.main.add(t, forMode: .common)
        overlayWatch = t
    }
    private func updateOverlayVisibility() {
        let m = model
        let socket = SessionSocket.shared
        if let r = socket.reaction, r.id != lastReaction { lastReaction = r.id; reactionUntil = Date().addingTimeInterval(4) }
        let needed = ui.showControls || ui.menu != nil || ui.button != nil || ui.scrubTime != nil
            || m.subtitle != nil || m.isLoading || m.errorMessage != nil || m.activeSkip != nil
            || m.upNextCountdown != nil || socket.notice != nil || Date() < reactionUntil
            || (!m.isPlaying && m.extras.details != nil)
        if let v = overlayHost?.view, v.isHidden == needed { v.isHidden = !needed }
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] { [view] }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setNeedsFocusUpdate(); updateFocusIfNeeded()
        becomeFirstResponder()
    }
    override var canBecomeFirstResponder: Bool { true }

    // MARK: Remote buttons

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var handled = false
        for p in presses {
            switch p.type {
            case .select: onSelect(); handled = true
            case .playPause:
                if ui.scrubTime != nil { commitScrub(); if !model.isPlaying { model.togglePlay() } }
                else { model.togglePlay(); reveal() }
                handled = true
            case .menu: handled = true   // acted on by the Back gesture above
            case .leftArrow: swipeLeft(); handled = true
            case .rightArrow: swipeRight(); handled = true
            case .downArrow: swipeDown(); handled = true
            case .upArrow: swipeUp(); handled = true
            default: break
            }
        }
        if !handled { super.pressesBegan(presses, with: event) }
    }
    // Swallow the matching "ended" events so tvOS doesn't also act on them (Menu would leave the app).
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let ours: Set<UIPress.PressType> = [.select, .playPause, .menu, .leftArrow, .rightArrow, .upArrow, .downArrow]
        if !presses.contains(where: { ours.contains($0.type) }) { super.pressesEnded(presses, with: event) }
    }
    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let ours: Set<UIPress.PressType> = [.select, .playPause, .menu, .leftArrow, .rightArrow, .upArrow, .downArrow]
        if !presses.contains(where: { ours.contains($0.type) }) { super.pressesCancelled(presses, with: event) }
    }

    private func onSelect() {
        if ui.scrubTime != nil { commitScrub(); return }
        if let menu = ui.menu {
            let keep = EngineMenus.keepsOpen(menu, ui.row, model)
            EngineMenus.choose(menu, ui.row, model, ui.season)
            if !keep { ui.menu = nil }   // timing and sync stay open so you can keep nudging
            reveal(); return
        }
        if let b = ui.button, ui.showControls {
            let ids = EngineMenus.slots(model)
            guard ids.indices.contains(b) else { ui.button = nil; reveal(); return }
            let id = ids[b]
            if id == EngineMenus.previousID, let prev = model.extras.previous {
                ui.button = nil
                Task { await model.playEpisode(prev, startTicks: EpisodeExtras.resumeTicks(prev)) }
                reveal(); return
            }
            if id == EngineMenus.nextID {
                ui.button = nil
                Task { await model.playNextEpisode() }
                reveal(); return
            }
            ui.menu = id
            ui.season = nil   // Episodes opens on the season playing
            ui.row = id == 3 ? 3 : (EngineMenus.options(id, model).firstIndex(where: \.on) ?? 0)
            hideTask?.cancel(); return
        }
        if model.upNextCountdown != nil { Task { await model.playNextEpisode() } }
        else if let seg = model.activeSkip { model.seek(to: seg.end) }
        else if ui.showControls || !model.isPlaying { model.togglePlay() }
        reveal()
    }
    private func onMenu() {
        if ui.scrubTime != nil { cancelScrub(); return }
        if ui.menu != nil { ui.menu = nil; reveal() }
        else if ui.button != nil { ui.button = nil; reveal() }
        else if model.upNextCountdown != nil { model.dismissUpNext() }
        else if ui.showControls { hideTask?.cancel(); ui.button = nil; ui.showControls = false }
        else { close() }
    }
    @objc private func swipeLeft() {
        if ui.menu == 5 { switchSeason(by: -1); return }
        if ui.menu != nil { return }
        if let t = ui.scrubTime { ui.scrubTime = max(0, t - Double(PlaybackPrefs.skipBack)); scheduleScrubTimeout(); return }
        if let b = ui.button, ui.showControls { ui.button = max(0, b - 1); reveal(); return }
        model.skip(by: -Double(PlaybackPrefs.skipBack)); reveal()
    }
    @objc private func swipeRight() {
        if ui.menu == 5 { switchSeason(by: 1); return }
        if ui.menu != nil { return }
        if let t = ui.scrubTime { ui.scrubTime = min(model.duration, t + Double(PlaybackPrefs.skipForward)); scheduleScrubTimeout(); return }
        if let b = ui.button, ui.showControls { ui.button = min(EngineMenus.visibleButtons(model).count - 1, b + 1); reveal(); return }
        model.skip(by: Double(PlaybackPrefs.skipForward)); reveal()
    }
    @objc private func swipeUp() {
        if ui.menu != nil { ui.row = max(0, ui.row - 1); return }
        if ui.scrubTime != nil { return }
        ui.button = nil
        reveal()
    }
    @objc private func swipeDown() {
        if let menu = ui.menu { ui.row = max(0, min(EngineMenus.options(menu, model, ui.season).count - 1, ui.row + 1)); return }
        if ui.scrubTime != nil { return }
        // Start on Subtitles, not on ⏮ / ⏭, so a stray click never changes the episode.
        if ui.showControls { ui.button = ui.button ?? (EngineMenus.slots(model).firstIndex(where: { $0 < 10 }) ?? 0) }
        reveal()
    }

    /// In the Episodes pop-up, ◀︎ / ▶︎ shows the season before / after, so the whole show can be browsed without
    /// leaving the video. A season's episodes load the first time it's shown.
    private func switchSeason(by step: Int) {
        let seasons = model.extras.seasons
        guard seasons.count > 1 else { return }
        let shown = ui.season ?? model.item.seasonId
        let k = seasons.firstIndex { $0.id == shown } ?? 0
        let n = min(max(0, k + step), seasons.count - 1)
        guard n != k else { return }
        let id = seasons[n].id
        ui.season = id == model.item.seasonId ? nil : id
        ui.row = EngineMenus.options(5, model, ui.season).firstIndex(where: \.on) ?? 0
        let extras = model.extras, client = self.client
        Task { await extras.loadSeason(id, client: client) }
    }

    /// Shows the controls; they fade after 5 seconds without a press, playing or paused. A pop-up menu, a scrub,
    /// the first load or the "Are you still watching?" question holds them, and the 5 seconds start once it's over.
    private func reveal() {
        ui.showControls = true
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            var quiet = 0.0
            while quiet < 5 {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { return }
                let m = self.model
                let busy = self.ui.menu != nil || self.ui.scrubTime != nil || m.stillWatching.isAsking
                    || m.errorMessage != nil || (m.isLoading && m.duration <= 0)
                quiet = busy ? 0 : quiet + 0.5
            }
            guard let self else { return }
            self.ui.button = nil
            self.ui.showControls = false
        }
    }

    /// A Quality below the original file's was picked: the server's lighter stream plays in Apple's player from this
    /// moment (like away from home), keeping the pick for this session; Maximum there comes back to the engine.
    private func handOverForQuality(_ pick: Int?) {
        guard !closing else { return }
        let m = model
        var req = PlaybackRequest(item: m.item, startTicks: Int64(max(0, m.currentTime) * 10_000_000))
        req.mediaSourceId = m.playingSourceId
        req.forceApple = true
        req.qualityPick = pick
        req.qualityHandoff = true
        close { AppRouter.shared.playRequest = req }
    }

    private func close(then next: (() -> Void)? = nil) {
        guard !closing else { return }
        closing = true
        overlayWatch?.invalidate(); overlayWatch = nil
        hideTask?.cancel()
        let m = model
        AppRouter.shared.lastPlayed = m.item
        MPVCore.resetDisplay(in: view.window)
        Task { await m.stop() }
        // Close from whatever presented the player, so anything still showing over it (a question, a menu) goes too
        // and the player really leaves; aimed at the player itself, tvOS would only close the box on top.
        (presentingViewController ?? self).dismiss(animated: true) { AppRouter.shared.playerClosedAt = Date(); next?() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed && !closing {
            closing = true
            let m = model
            AppRouter.shared.lastPlayed = m.item
            MPVCore.resetDisplay(in: view.window ?? presentingViewController?.view.window)
            Task { await m.stop() }
            AppRouter.shared.playerClosedAt = Date()
        }
    }

    /// Opens the engine over whatever is on screen.
    @MainActor static func present(request: PlaybackRequest, client: JellyfinClient?, settingsBitrate: Int = PlayerQuality.maximum) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              var top = scene.windows.first(where: \.isKeyWindow)?.rootViewController ?? scene.windows.first?.rootViewController
        else { return }
        while let p = top.presentedViewController { top = p }
        top.present(TVEngineViewController(request: request, client: client, settingsBitrate: settingsBitrate), animated: true)
    }
}

/// The picture-on-top part: title, progress bar, Skip Intro. Purely visual — the remote is handled above.
private struct EngineOverlay: View {
    let model: EnginePlayerModel
    let ui: EngineUIState
    let client: JellyfinClient?

    private func clock(_ s: Double) -> String {
        let t = Int(max(0, s))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }

    var body: some View {
        let m = model
        ZStack {
        if !ui.showControls, !m.isPlaying, !m.isLoading, m.errorMessage == nil, let details = m.extras.details {
            PausedInfoView(details: details, client: client)
        }
        EngineSubtitleView(subtitle: m.subtitle, aspect: m.player.videoAspect)
        PlayerOverlayNotices()
        if m.isLoading && m.errorMessage == nil { ProgressView().scaleEffect(1.5) }
        if let e = m.errorMessage {
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 50)).foregroundStyle(Theme.yellow)
                Text(e).font(.sora(.headline))
                Text("Press Menu to go back.").foregroundStyle(.secondary)
            }.padding(50).background(Theme.card, in: RoundedRectangle(cornerRadius: 26))
        }
        if let seg = m.activeSkip {
            VStack { Spacer(); HStack { Spacer()
                Label(seg.type == "Recap" ? "Click to Skip Recap" : "Click to Skip Intro", systemImage: "forward.end.fill")
                    .font(.sora(.headline)).foregroundStyle(Theme.ink).padding(.horizontal, 26).padding(.vertical, 14)
                    .background(Theme.paper, in: Capsule())
            }}.padding(.trailing, 80).padding(.bottom, ui.showControls ? 170 : 80)
        }
        if let countdown = m.upNextCountdown, let next = m.nextEpisode {
            VStack { Spacer(); HStack { Spacer()
                HStack(spacing: 22) {
                    Color.clear.aspectRatio(16 / 9, contentMode: .fit).frame(width: 260)
                        .overlay { TVImage(url: client?.imageURL(next.id, type: "Primary", maxWidth: 560)) }
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Up Next in \(countdown)").font(.sora(.callout).weight(.bold)).foregroundStyle(Theme.blue)
                        Text(next.episodeLabel ?? next.displayTitle).font(.sora(.headline)).lineLimit(2)
                        Text("Click to play now · Menu to watch the credits").font(.sora(.caption)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: 420, alignment: .leading)
                }
                .padding(20)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            }}.padding(.trailing, 80).padding(.bottom, ui.showControls ? 170 : 80)
        }
        if ui.showControls {
            VStack(alignment: .leading, spacing: 10) {
                Spacer()
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 3) {
                        if let e = m.item.episodeLabel {
                            Text("\(m.item.seriesName ?? "") · \(e)").font(.sora(.caption).weight(.semibold)).foregroundStyle(.secondary)
                        }
                        Text(m.item.type == "Episode" ? (m.item.name ?? "") : m.item.displayTitle).font(.sora(.headline)).lineLimit(1)
                        if !m.pictureInfo.isEmpty {
                            Text(m.pictureInfo).font(.sora(.caption2)).foregroundStyle(.tertiary).lineLimit(1)
                        }
                    }
                    Spacer()
                    HStack(spacing: 10) {
                        let buttons = EngineMenus.visibleButtons(m)
                        let ids = EngineMenus.slots(m)
                        ForEach(buttons.indices, id: \.self) { i in
                            let on = ui.button == i
                            let id = ids.indices.contains(i) ? ids[i] : -1
                            Image(systemName: buttons[i].symbol)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(on ? Color.black : Color.white.opacity(0.9))
                                .frame(width: 46, height: 46)
                                .background(on ? Color.white : Color.white.opacity(0.14), in: Circle())
                                .scaleEffect(on ? 1.1 : 1)
                                .overlay(alignment: .bottomTrailing) {
                                    if ui.menu == id { menuCard(id, m).fixedSize().offset(y: -62) }
                                }
                        }
                    }
                }
                .padding(.bottom, 6)
                progressBar(m)
                HStack {
                    Text(clock(ui.scrubTime ?? m.currentTime)).monospacedDigit()
                    Spacer()
                    if ui.scrubTime != nil {
                        Text("Click to jump · Back to cancel").foregroundStyle(.tertiary)
                        Spacer()
                    } else if let b = ui.button, ui.menu == nil, EngineMenus.visibleButtons(m).indices.contains(b) {
                        Text(EngineMenus.visibleButtons(m)[b].title).foregroundStyle(.secondary)
                        Spacer()
                    }
                    Text("-" + clock(max(0, m.duration - (ui.scrubTime ?? m.currentTime)))).monospacedDigit()
                }
                .font(.sora(.caption).weight(.medium)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 90).padding(.bottom, 48)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: UnitPoint(x: 0.5, y: 0.55), endPoint: .bottom).ignoresSafeArea())
            .transition(.opacity)
        }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.25), value: ui.showControls)
        .animation(.easeInOut(duration: 0.4), value: m.isPlaying)
        .animation(.easeOut(duration: 0.15), value: ui.button)
        .animation(.easeOut(duration: 0.15), value: ui.menu)
    }

    /// A thin bar like Apple's player: it thickens a little while it's the thing you're controlling, and while you
    /// swipe a playhead with a preview picture (from the server's trickplay images, when it has them) follows your finger.
    private func progressBar(_ m: EnginePlayerModel) -> some View {
        let active = ui.button == nil && ui.menu == nil
        let h: CGFloat = ui.scrubTime != nil ? 10 : (active ? 7 : 5)
        return GeometryReader { g in
            let w = g.size.width
            let frac = { (t: Double) in m.duration > 0 ? CGFloat(min(1, max(0, t / m.duration))) : 0 }
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.22))
                Capsule().fill(Accent.current.opacity(ui.scrubTime == nil ? 1 : 0.5)).frame(width: max(h, w * frac(m.currentTime)))
                // A small mark where each chapter starts.
                if m.duration > 0, m.extras.chapters.count > 1 {
                    ForEach(Array(m.extras.chapters.enumerated()), id: \.offset) { _, ch in
                        if ch.start > 1 {
                            Capsule().fill(Color.white.opacity(0.6)).frame(width: 3, height: h + 6).offset(x: w * frac(ch.start) - 1.5)
                        }
                    }
                }
                if let t = ui.scrubTime {
                    Capsule().fill(Color.white).frame(width: 3, height: h + 14).offset(x: w * frac(t) - 1.5)
                }
            }
            .frame(height: h)
            .overlay(alignment: .bottomLeading) {
                if let t = ui.scrubTime {
                    ScrubPreview(thumbs: m.thumbs, time: t, text: clock(t), chapter: m.extras.chapter(at: t)?.name)
                        .offset(x: min(max(0, w * frac(t) - ScrubPreview.width / 2), max(0, w - ScrubPreview.width)), y: -(h + 18))
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: 10)
        .animation(.easeOut(duration: 0.15), value: h)
    }

    /// The little pop-up list above a button. Shows up to 8 rows around the highlighted one.
    private func menuCard(_ menu: Int, _ m: EnginePlayerModel) -> some View {
        let opts = EngineMenus.options(menu, m, ui.season)
        let first = max(0, min(ui.row - 3, opts.count - 8))
        let rows = Array(opts.indices).dropFirst(first).prefix(8)
        return VStack(alignment: .leading, spacing: 2) {
            Text(EngineMenus.title(menu, m, ui.season)).font(.sora(.caption).bold()).foregroundStyle(.secondary)
                .padding(.horizontal, 18).padding(.bottom, 4)
            if opts.isEmpty { Text("None available").font(.sora(.callout)).padding(.horizontal, 18).padding(.vertical, 8) }
            ForEach(Array(rows), id: \.self) { r in
                let hi = r == ui.row
                HStack(spacing: 12) {
                    Image(systemName: "checkmark").opacity(opts[r].on ? 1 : 0)
                    Text(opts[r].name).lineLimit(1)
                }
                .font(.sora(.callout))
                .foregroundStyle(hi ? Color.black : Color.white)
                .padding(.horizontal, 18).padding(.vertical, 8)
                .frame(minWidth: 320, maxWidth: 520, alignment: .leading)
                .background(hi ? Color.white : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            }
            if opts.count > 8 { Text("\(ui.row + 1) of \(opts.count)").font(.sora(.caption2)).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.top, 4) }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        .environment(\.colorScheme, .dark)
    }
}


/// The picture above the playhead while you scrub, like Apple's player. Loads the server's trickplay frame for
/// the spot (only when the frame would change) and keeps showing the last one while the next arrives.
private struct ScrubPreview: View {
    static let width: CGFloat = 352
    let thumbs: TrickplayThumbs?
    let time: Double
    let text: String
    /// The chapter the spot falls in, shown above the time.
    var chapter: String? = nil
    @State private var image: UIImage?

    var body: some View {
        VStack(spacing: 8) {
            if thumbs != nil {
                ZStack {
                    Color.black
                    if let image { Image(uiImage: image).resizable().aspectRatio(contentMode: .fill) }
                }
                .frame(width: Self.width, height: Self.width * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 1))
            }
            VStack(spacing: 2) {
                if let chapter, !chapter.isEmpty {
                    Text(chapter).font(.sora(.caption).weight(.semibold)).lineLimit(1)
                }
                Text(text).font(.sora(.callout).monospacedDigit().weight(.semibold))
            }
                .padding(.horizontal, 12).padding(.vertical, 4)
                .background(.ultraThinMaterial, in: Capsule())
                .environment(\.colorScheme, .dark)
        }
        .frame(width: Self.width)
        .shadow(color: .black.opacity(0.5), radius: 14, y: 4)
        .task(id: thumbs?.frameIndex(at: time) ?? -1) {
            guard let thumbs else { return }
            try? await Task.sleep(for: .milliseconds(40))   // skip frames you swipe straight past
            guard !Task.isCancelled else { return }
            if let img = await thumbs.thumbnail(at: time), !Task.isCancelled { image = img }
        }
    }
}
