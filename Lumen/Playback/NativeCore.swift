import UIKit
import AVFoundation
import AVKit
import CoreMedia
import AudioToolbox
import VideoToolbox
#if canImport(Libavformat) && canImport(Libavcodec) && canImport(Libswresample)
import Libavformat
import Libavcodec
import Libavutil
import Libswresample

// FFmpeg macros Swift can't import.
private let AV_NOPTS: Int64 = .min
private let AVERR_EOF: Int32 = -0x2046_4F45          // FFERRTAG('E','O','F',' ')
private let AVERR_EAGAIN: Int32 = -35                // AVERROR(EAGAIN) on Apple platforms
private let AVERR_INVALIDDATA: Int32 = -0x4144_4E49   // FFERRTAG('I','N','D','A')

/// The layer Apple's own video pipeline draws into.
final class NativeVideoView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isUserInteractionEnabled = false
        displayLayer.videoGravity = .resizeAspect
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// The Huefin Engine's native core (Level 4).
///
/// Huefin reads the file itself with FFmpeg (no server repackaging) and hands the untouched video to Apple's own
/// decoder and display layer, exactly as Apple's player would:
/// - **Dolby Vision** Profiles 5 and 8 are labelled as Dolby Vision ('dvh1' with their configuration record), so the
///   screen or TV runs in real Dolby Vision. HDR10, HDR10+ and HLG show as HDR.
/// - **Dolby Digital Plus with Atmos** goes to Apple's audio system untouched, so Atmos reaches AirPods, HomePods,
///   soundbars and receivers. TrueHD, DTS-HD, FLAC and everything else are decoded losslessly to multichannel PCM.
/// - **Picture in Picture** works natively (the layer is Apple's).
/// - Subtitles (text and Blu-ray/DVD pictures) are decoded here and drawn by the app.
///
/// Anything it can't show as intended (Dolby Vision Profile 7, codecs Apple can't decode) is handed to mpv.
final class NativeCore: NSObject, EngineCore {
    let view = NativeVideoView()
    var videoView: UIView { view }
    var engineName: String { "native" }
    var isReady: Bool { true }
    var onPlaybackRestart: (() -> Void)?
    var onEnd: ((EngineEnd) -> Void)?
    var onVideoReconfig: (() -> Void)?

    private let layer: AVSampleBufferDisplayLayer
    private let audioRenderer = AVSampleBufferAudioRenderer()
    private let sync = AVSampleBufferRenderSynchronizer()
    private let videoFeed = DispatchQueue(label: "app.huefin.native.video")
    private let audioFeed = DispatchQueue(label: "app.huefin.native.audio")
    private let subQueue = DispatchQueue(label: "app.huefin.native.subs", qos: .utility)

    // Everything below is shared between the main thread, the demux thread and the feeders: guarded by `lock`.
    private let lock = NSLock()
    private var videoQ: [CMSampleBuffer] = []
    private var audioQ: [CMSampleBuffer] = []
    private var videoBytes = 0
    private var videoWaiting = false
    private var audioWaiting = false
    private var lastQueuedAudio = 0.0
    private var lastQueuedVideo = 0.0
    private var eof = false
    private var pendingSeek: (Double, Bool)?
    /// After a snapped seek: the keyframe time playback really starts from (read by the clock).
    private var snappedTo: Double?
    /// When the current start/seek began, to judge how fast the connection is.
    private var startWall = CACurrentMediaTime()
    /// How long opening took, for Stream info.
    private(set) var startTimings = ""
    /// Huefin Sharp for this video (SD / 720p on a big screen); only touched on the video feed queue.
    private var upscaler: VideoUpscaler?
    #if os(iOS)
    /// While floating in Picture in Picture with subtitles on: decodes the video itself and paints the subtitle in.
    private var burner: PiPSubtitleBurner?
    #endif
    /// The latest enlarged picture handed to the screen (video feed queue only).
    private var lastShownPTS = -Double.infinity {
        didSet { statsLock.lock(); shownEdge = lastShownPTS; statsLock.unlock() }
    }
    /// The same, readable from the clock (under statsLock), and whether Huefin decodes the pictures itself.
    private var shownEdge = -Double.infinity
    private var decodesPictures = false
    /// iPhone/iPad: builds Huefin Sharp again after Picture in Picture (main thread).
    var rebuildSharp: (() -> VideoUpscaler?)?
    var sharpParked = false
    /// iPhone/iPad: the video is floating in Picture in Picture (main thread).
    var pipActive = false
    var pipReportSent = false
    var playingWhenPiPStopped = false
    var pipController: AVPictureInPictureController?
    var bgTokens: [NSObjectProtocol] = []
    /// Asks the player to send a playback report now (main thread).
    var onReportWanted: (() -> Void)?
    /// Between a seek being asked for and the reader actually flushing: what's on the queues is from before.
    private var seekInFlight = false

    #if os(tvOS)
    /// The picture's clock: the sound's clock plus `videoOffset` (Apple TV).
    private var videoTimebase: CMTimebase?
    private var videoOffset = 0.0
    private var lastCentring = 0.0

    /// Where the TV's refreshes fall between frames on the picture's clock: 0.5 = half-way (safest).
    private var videoRefreshPhase: Double? {
        let r = vsyncPeriod
        lock.lock(); let base = frameBase; lock.unlock()
        guard let tb = videoTimebase, r > 0, lastVsync > 0, let base, sync.rate > 0 else { return nil }
        let fd = gridDuration > 0 ? gridDuration : (frameRate > 0 ? 1 / Double(frameRate) : 0)
        guard fd > 0, abs(fd / r - (fd / r).rounded()) < 0.01 else { return nil }   // whole refreshes per frame only
        let v = CMTimebaseGetTime(tb).seconds - (CACurrentMediaTime() - lastVsync) * Double(sync.rate)
        var ph = (v - base).truncatingRemainder(dividingBy: r) / r
        if ph < 0 { ph += 1 }
        return ph
    }

    /// Twice a second while playing: if frames have drifted toward a refresh edge (a seek, the clock holding back,
    /// slow drift), move the picture's clock back so they sit half-way again. At most half a frame, picture only;
    /// usually it doesn't need to move at all.
    private func keepFramesCentred() {
        guard let tb = videoTimebase, case .playing = phase, !userPaused else { return }
        let now = CACurrentMediaTime()
        guard now - lastCentring > 0.5, let ph = videoRefreshPhase else { return }
        lastCentring = now
        guard ph < 0.3 || ph > 0.7 else { return }
        let r = vsyncPeriod
        var shift = (0.5 - ph) * r
        // Keep the picture within half a frame of the sound.
        let fd = gridDuration > 0 ? gridDuration : 1 / Double(frameRate)
        if abs(videoOffset + shift) > 0.5 * fd { shift += (videoOffset + shift > 0 ? -r : r) }
        videoOffset += shift
        CMTimebaseSetTime(tb, time: CMTimeAdd(CMTimebaseGetTime(tb), CMTime(seconds: shift, preferredTimescale: 240_000)))
        statsLock.lock(); centrings += 1; statsLock.unlock()
        onNote?(String(format: "picture re-centred between refreshes (phase %.2f → 0.50, offset %+.1f ms)", ph, videoOffset * 1000))
    }
    /// After a seek or a new file: the picture's clock back on the sound's clock.
    private func resetVideoOffset() {
        guard let tb = videoTimebase else { return }
        videoOffset = 0
        CMTimebaseSetTime(tb, time: sync.currentTime())
    }
    #endif

    // MARK: Lining frames up with the screen's refreshes
    //
    // With Match Frame Rate on, the TV refreshes exactly once per film frame. Each frame is shown at the first
    // refresh after its moment on the clock. Where those moments fall between two refreshes depends on the instant
    // the clock started, which was random: if they fell right at the edge of a refresh, the tiniest clock jitter
    // pushed some frames to the next refresh (the old frame stays up, then the next one comes on time: a small
    // hitch every few seconds, while every frame had arrived in time). So the clock is now started at the instant
    // that puts every frame half-way between two refreshes. Sound moves with it, so lip sync is untouched.
    private var vsyncLink: CADisplayLink?
    private var lastVsync: CFTimeInterval = 0
    private var vsyncPeriod: CFTimeInterval = 0
    /// The first frame shown since the last start or seek: where the frame grid sits (demux thread writes, under lock).
    private var frameBase: Double?
    @objc private func vsyncTick(_ link: CADisplayLink) {
        if lastRefreshSeen > 0, vsyncPeriod > 0, case .playing = phase, link.timestamp - lastRefreshSeen > vsyncPeriod * 1.5 {
            statsLock.lock(); refreshMisses += 1; statsLock.unlock()
        }
        if link.timestamp - lastRefreshSeen > vsyncPeriod * 1.5 { lastShown = nil }   // missed a refresh: can't compare
        lastRefreshSeen = link.timestamp
        lastVsync = link.timestamp
        checkScreen()
        let p = link.targetTimestamp - link.timestamp
        if p > 0.004 && p < 0.1 { vsyncPeriod = p }
    }
    private func watchVsync() {
        guard vsyncLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(vsyncTick(_:)))
        link.add(to: .main, forMode: .common)
        vsyncLink = link
    }

    /// Starts (or resumes) the clock at `media`, timed so frames fall half-way between the screen's refreshes.
    private func startClock(at media: Double) {
        #if os(tvOS)
        // Apple TV keeps frames centred with a picture-only offset instead (keepFramesCentred): the sound isn't moved.
        if videoTimebase != nil {
            sync.setRate(rate, time: CMTime(seconds: media, preferredTimescale: 90_000))
            return
        }
        #endif
        let fd = frameRate > 0 ? 1 / Double(frameRate) : 0
        let r = vsyncPeriod
        lock.lock(); let base = frameBase; lock.unlock()
        let now = CACurrentMediaTime()
        // Only when each frame lasts a whole number of refreshes (24 fps at 24 Hz, or 48 Hz, …), rate 1, and the
        // refresh clock is fresh.
        guard rate == 1, fd > 0, r > 0, lastVsync > 0, now - lastVsync < 0.5, let base else {
            sync.setRate(rate, time: CMTime(seconds: media, preferredTimescale: 90_000)); return
        }
        let ratio = fd / r
        guard abs(ratio - ratio.rounded()) < 0.01 else {
            sync.setRate(rate, time: CMTime(seconds: media, preferredTimescale: 90_000)); return
        }
        // Start now from (media + shift): the media time at refresh V = lastVsync + k·r is then
        // media + shift + (V − now). Choose the shift (at most half a frame either way, ~20 ms) so that falls
        // half a refresh past a frame boundary: frames land half-way between refreshes.
        let atLastVsync = media + (lastVsync - now) - base
        var shift = (0.5 * r - atLastVsync).truncatingRemainder(dividingBy: r)
        if shift < -0.5 * r { shift += r }
        if shift >= 0.5 * r { shift -= r }
        sync.setRate(rate, time: CMTime(seconds: max(0, media + shift), preferredTimescale: 240_000))
        onNote?(String(format: "clock lined up with the screen: refresh %.3f ms, frame %.3f ms", r * 1000, fd * 1000))
    }

    // Frame statistics, for playback reports (video feed queue writes, read under `statsLock`).
    private let statsLock = NSLock()
    private var framesHanded = 0, framesLate = 0, stallCount = 0
    /// The clock itself: moments it moved slower than real time (it follows the sound, so a sound renderer running
    /// short pauses it and the picture holds even though every frame was on time), and jumps forward.
    private var clockHiccups = 0, clockLostMs = 0.0, clockJumps = 0
    private var lastClockSample: (host: Double, media: Double)?
    /// Feeders found nothing to hand over while playing (the queue ran dry).
    private var audioDry = 0, videoDry = 0
    /// Screen refreshes that came late (the display link skipped one or more).
    private var refreshMisses = 0, lastRefreshSeen: CFTimeInterval = 0
    private var centrings = 0
    /// Refreshes where the picture on screen didn't change while playing at the TV's own rate: held frames,
    /// read straight from the display layer (what you see as a hitch).
    private var screenRepeats = 0, screenChecks = 0
    private var lastShown: CVPixelBuffer?
    /// "sync" (A: the layer follows the sound's clock), "centred" (B, default), "decoded" (C: decode ahead).
    static var presentMode: String { UserDefaults.standard.string(forKey: "huefin.presentMode") ?? "decoded" }
    private func checkScreen() {
        guard #available(iOS 17.4, tvOS 17.4, *), case .playing = phase, !userPaused, sync.rate == 1 else { lastShown = nil; return }
        let fd = gridDuration > 0 ? gridDuration : (frameRate > 0 ? 1 / Double(frameRate) : 0)
        guard fd > 0, vsyncPeriod > 0, abs(fd / vsyncPeriod - 1) < 0.01 else { lastShown = nil; return }   // one frame per refresh
        guard let pb = layer.sampleBufferRenderer.displayedPixelBuffer() else { return }
        defer { lastShown = pb }
        guard let prev = lastShown else { return }
        statsLock.lock(); screenChecks += 1; statsLock.unlock()
        if pb === prev {
            statsLock.lock(); screenRepeats += 1; let n = screenRepeats; statsLock.unlock()
            if n <= 30 { onNote?(String(format: "held frame on screen at %.2f s", sync.currentTime().seconds)) }
        }
    }
    /// A frame handed to the screen after its moment had already passed can't be shown: it's dropped.
    private func countFrame(_ sb: CMSampleBuffer) {
        let pts = CMSampleBufferGetPresentationTimeStamp(sb).seconds
        var hidden = false
        if let atts = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[String: Any]],
           atts.first?[kCMSampleAttachmentKey_DoNotDisplay as String] as? Bool == true { hidden = true }
        let late = !hidden && sync.rate > 0 && pts.isFinite && pts < sync.currentTime().seconds - 0.005
        statsLock.lock(); framesHanded += 1; if late { framesLate += 1 }; statsLock.unlock()
    }
    /// "frames handed 1234, late 3 (dropped) · stalls 0 · 23.976 fps"
    var frameStats: (handed: Int, late: Int, stalls: Int) {
        statsLock.lock(); defer { statsLock.unlock() }
        return (framesHanded, framesLate, stallCount)
    }
    /// Where the screen's refreshes fall between frames right now: 0.5 = half-way (ideal), near 0 or 1 = on the edge.
    var refreshPhase: Double? {
        #if os(tvOS)
        if videoTimebase != nil { return videoRefreshPhase }
        #endif
        let r = vsyncPeriod
        lock.lock(); let base = frameBase; lock.unlock()
        guard r > 0, lastVsync > 0, let base, sync.rate > 0 else { return nil }
        let atVsync = sync.currentTime().seconds - (CACurrentMediaTime() - lastVsync) * Double(sync.rate)
        var ph = (atVsync - base).truncatingRemainder(dividingBy: r) / r
        if ph < 0 { ph += 1 }
        return ph
    }
    var frameReport: String {
        let s = frameStats
        statsLock.lock()
        let clock = String(format: " · clock hiccups %d (%.0f ms lost), jumps %d · sound ran dry %d, video ran dry %d · refresh %.3f ms, missed %d · picture re-centred %d",
                           clockHiccups, clockLostMs, clockJumps, audioDry, videoDry, vsyncPeriod * 1000, refreshMisses, centrings)
            + String(format: " · held frames on screen %d of %d refreshes · mode %@", screenRepeats, screenChecks, Self.presentMode)
        statsLock.unlock()
        return String(format: "frames handed %d, late %d (dropped) · stalls %d · video %.3f fps", s.handed, s.late, s.stalls, frameRate) + clock
            + (refreshPhase.map { String(format: " · refresh phase %.2f (0.50 ideal)", $0) } ?? "")
            + (upscaleLabel.map { " · \($0)" } ?? "")
    }
    /// What Huefin Sharp is doing, for the stats ("Huefin Sharp 720×480 → 3840×2160").
    private(set) var upscaleLabel: String?
    private var screenPixels = CGSize.zero
    private var demuxRunning = false
    private var audioStreamIndex: Int32 = -1
    private var subStreamIndex: Int32 = -1
    private var cues: [Int32: [Cue]] = [:]
    /// Styled (ASS/SSA) subtitles, drawn by libass.
    #if canImport(Libass)
    private var ass: AssRenderer?
    #endif
    private var videoPixels = (w: 0, h: 0)
    /// Shifts subtitles later (positive) or earlier (negative), in seconds.
    var subtitleDelay: Double = 0
    /// The video's shape (width ÷ height), so subtitles line up with the picture on any aspect ratio.
    private(set) var videoAspect: Double = 16.0 / 9.0
    private var trackList: (audio: [EngineTrack], subs: [EngineTrack]) = ([], [])
    private var externalSubs: [(id: Int32, name: String)] = []
    private var reopenAudio = false
    private var noPassthrough = false
    /// Sound later (positive) or earlier (negative) than the picture, in seconds.
    private var audioDelayValue: Double = 0
    /// Night mode: voices lifted, loud bangs tamed (decodes Dolby itself while on, so no spatial Atmos then).
    private var nightModeValue = false
    private var audioReapply: DispatchWorkItem?
    var audioDelay: Double {
        get { lock.lock(); defer { lock.unlock() }; return audioDelayValue }
        set { lock.lock(); let changed = audioDelayValue != newValue; audioDelayValue = newValue; lock.unlock(); if changed { reapplyAudioSoon() } }
    }
    var nightMode: Bool {
        get { lock.lock(); defer { lock.unlock() }; return nightModeValue }
        set { lock.lock(); let changed = nightModeValue != newValue; nightModeValue = newValue; lock.unlock(); if changed { reapplyAudioSoon() } }
    }
    /// Rebuilds the sound at the current moment (after a short pause in tapping, so nudges don't stutter).
    private func reapplyAudioSoon() {
        audioReapply?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.currentURL != nil else { return }
            self.lock.lock(); self.reopenAudio = true; self.lock.unlock()
            self.seek(to: self.time)
        }
        audioReapply = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    // Main-thread state.
    private enum Phase { case idle, starting(Double), playing, buffering, ended }
    private var phase: Phase = .idle
    private var userPaused = false
    private var rate: Float = 1
    private var durationSeconds = 0.0
    private var clock: Timer?
    private var demuxThread: Thread?
    private var demuxDone = DispatchSemaphore(value: 0)
    private var startedOnce = false
    private var passthroughFailed = false
    private var currentURL: URL?
    private var pendingExternal: [(URL, String, String?)] = []
    private(set) var videoFormat: CMVideoFormatDescription?
    private var frameRate: Float = 0 { didSet { updateScreenRate() } }

    #if os(iOS)
    /// ProMotion iPhones and iPads: ask the screen to refresh at a whole multiple of the video's frame rate
    /// (120 Hz for 24 fps, 100 Hz for 25), so every frame stays on screen for the same time. Without this the
    /// screen ran at 60 Hz and 24 fps film alternated 2 and 3 refreshes per frame (uneven motion on pans).
    private var rateLink: CADisplayLink?
    @objc private func rateTick() {}
    private func updateScreenRate() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.rateLink?.invalidate(); self.rateLink = nil
            let fps = self.frameRate
            guard fps >= 10, fps <= 120 else { return }
            let maxHz = Float(UIScreen.main.maximumFramesPerSecond)
            let multiple = max(1, (maxHz / fps).rounded(.down))
            let target = fps * multiple
            let link = CADisplayLink(target: self, selector: #selector(self.rateTick))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: target, maximum: target, preferred: target)
            link.add(to: .main, forMode: .common)
            self.rateLink = link
            self.onNote?(String(format: "screen asked for %.2f Hz (video %.3f fps, screen max %.0f Hz)", target, fps, maxHz))
        }
    }
    #else
    private func updateScreenRate() {}
    #endif
    /// Steady frame timing: MKV/WebM store each frame's time rounded to the millisecond, so a 23.976 fps film's
    /// frames arrive 41 or 42 ms apart instead of exactly 41.708. On a TV running at exactly 23.976 Hz that wobble
    /// can push frames a refresh early or late (a constant slight stutter). Times within 2 ms of the film's
    /// exact frame grid are put back on it.
    private var gridDuration: Double = 0
    private var gridBase: Double?
    private var dvProfile: Int = 0
    private var hdrLabel = "SDR"
    private var audioLabel = ""

    struct Cue { let start: Double; var end: Double; let content: EngineSubtitle }

    override init() {
        layer = view.displayLayer
        super.init()
        #if os(tvOS)
        // Apple TV: the picture runs on its own clock that follows the sound's clock exactly, plus a small video-only
        // offset that keeps frames half-way between the TV's refreshes (see keepFramesCentred).
        // (Test mode A: the layer follows the sound's clock directly, as before.)
        var tb: CMTimebase?
        if Self.presentMode != "sync" {
        CMTimebaseCreateWithSourceTimebase(allocator: kCFAllocatorDefault, sourceTimebase: sync.timebase, timebaseOut: &tb)
        }
        if let tb {
            CMTimebaseSetRate(tb, rate: 1)
            layer.controlTimebase = tb
            videoTimebase = tb
        } else {
            sync.addRenderer(layer)
        }
        #else
        sync.addRenderer(layer)
        #endif
        sync.addRenderer(audioRenderer)
        audioRenderer.audioTimePitchAlgorithm = .spectral
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(foreground), name: UIApplication.willEnterForegroundNotification, object: nil)
        // The system flushed the sound by itself (the output changed under it): refill from this moment, or the
        // picture would carry on with no sound until the next seek.
        nc.addObserver(self, selector: #selector(audioFlushedBySystem), name: .AVSampleBufferAudioRendererWasFlushedAutomatically, object: audioRenderer)
        if #available(iOS 17.0, tvOS 17.0, *) {
            // A different output (AirPods, a receiver switching modes, HDMI to speaker): rebuild the sound for it.
            nc.addObserver(self, selector: #selector(audioOutputChanged), name: .AVSampleBufferAudioRendererOutputConfigurationDidChange, object: audioRenderer)
        }
        // Calls, Siri, alarms: pause, and carry on afterwards if the system says to.
        nc.addObserver(self, selector: #selector(audioInterrupted(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        nc.addObserver(self, selector: #selector(mediaServicesReset), name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        // The synchronizer changing its own rate (e.g. pausing itself when the sound runs short): log it.
        if #available(iOS 15.0, tvOS 15.0, *) {
            nc.addObserver(forName: AVSampleBufferRenderSynchronizer.rateDidChangeNotification, object: sync, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.onNote?(String(format: "synchronizer rate → %.2f at %.2f s", self.sync.rate, self.sync.currentTime().seconds))
            }
        }
        // Apple's decoder choked on a frame: restart it from this moment (and give the file to mpv if it keeps happening).
        nc.addObserver(self, selector: #selector(videoDecodeFailed), name: .AVSampleBufferDisplayLayerFailedToDecode, object: layer)
    }

    private var videoRestarts: [Double] = []

    @objc private func videoDecodeFailed() { DispatchQueue.main.async { [weak self] in self?.restartVideo("a frame couldn't be decoded") } }

    /// Restart the picture at the current moment. Three times in a minute means this file isn't for Apple's
    /// decoder: carry on in mpv from here.
    private func restartVideo(_ why: String) {
        guard currentURL != nil else { return }
        switch phase { case .idle, .ended: return; default: break }
        let now = CACurrentMediaTime()
        if let last = videoRestarts.last, now - last < 3 { return }
        #if os(iOS)
        // Going to the background (or floating in Picture in Picture) interrupts Apple's decoder; that's not the
        // file's fault. Counting it handed playback to mpv, which can't float: the little window went black.
        if pipActive || UIApplication.shared.applicationState != .active {
            videoRestarts.append(now)
            videoRestarts = videoRestarts.filter { now - $0 < 3 }
            onNote?("picture restarted (\(pipActive ? "floating" : "in the background")): \(why)")
            seek(to: time)
            return
        }
        #endif
        videoRestarts = videoRestarts.filter { now - $0 < 60 } + [now]
        onNote?("video restarted: \(why)")
        if videoRestarts.count >= 3 {
            let t = time
            clock?.invalidate(); clock = nil
            onEnd?(.fallback(t))
            return
        }
        seek(to: time)
    }

    private var pausedByInterruption = false
    private var lastAudioRebuild = 0.0

    /// Rebuild the sound at the current moment (at most every 2 s, so a burst of notices is one rebuild).
    private func rebuildAudio(_ why: String) {
        guard currentURL != nil else { return }
        switch phase { case .idle, .ended: return; default: break }
        let now = CACurrentMediaTime()
        guard now - lastAudioRebuild > 2 else { return }
        lastAudioRebuild = now
        onNote?("sound rebuilt: \(why)")
        Self.prepareSurroundOutput()
        lock.lock(); reopenAudio = true; lock.unlock()
        seek(to: time)
    }

    @objc private func audioFlushedBySystem() { DispatchQueue.main.async { [weak self] in self?.rebuildAudio("the system flushed it") } }
    /// The speakers in use (device, connection and channel count). Switching to a Dolby track changes the
    /// renderer's own format and sends the same "output changed" notice; only a real change of speakers counts.
    private static func outputSignature() -> String {
        let s = AVAudioSession.sharedInstance()
        return s.currentRoute.outputs.map { "\($0.portType.rawValue)|\($0.uid)|\($0.channels?.count ?? 0)" }.joined(separator: ",")
            + "#\(s.maximumOutputNumberOfChannels)"
    }
    private var lastOutput = NativeCore.outputSignature()

    @objc private func audioOutputChanged() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let now = Self.outputSignature()
            guard now != self.lastOutput else { return }
            self.lastOutput = now
            self.rebuildAudio("output changed")
        }
    }
    @objc private func mediaServicesReset() { DispatchQueue.main.async { [weak self] in self?.rebuildAudio("media services restarted") } }

    @objc private func audioInterrupted(_ n: Notification) {
        guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        let options = (n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt).map(AVAudioSession.InterruptionOptions.init) ?? []
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch type {
            case .began:
                if self.isPlaying { self.pausedByInterruption = true; self.pause(); self.onNote?("paused for an interruption") }
            case .ended:
                guard self.pausedByInterruption else { return }
                self.pausedByInterruption = false
                if options.contains(.shouldResume) { try? AVAudioSession.sharedInstance().setActive(true); self.play() }
            @unknown default: break
            }
        }
    }

    deinit { destroy() }

    // MARK: - Eligibility

    /// Whether the native core can show this file as intended. Checked again (more precisely) once the file is open.
    static func canPlay(_ src: MediaSource?) -> Bool {
        guard EnginePrefs.nativeEnabled, let src, let v = src.mediaStreams?.first(where: { $0.type == "Video" }) else { return false }
        let codec = (v.codec ?? "").lowercased()
        guard codec == "hevc" || codec == "h264" || (codec == "av1" && DeviceCapabilities.av1) else { return false }
        let containers = (src.container ?? "").lowercased().split(separator: ",").map(String.init)
        guard containers.contains(where: { ["mkv", "matroska", "webm", "mp4", "m4v", "mov"].contains($0) }) else { return false }
        let range = v.videoRangeType ?? ""
        if range.contains("WithEL") || v.dvProfile == 7 { return false }   // Profile 7 (dual layer): mpv
        if codec == "hevc" && !DeviceCapabilities.hevc { return false }
        if range == "DOVI" && !DeviceCapabilities.dolbyVision { return false }   // Profile 5 needs a DV decoder
        return true
    }

    // MARK: - Loading

    /// Lets surround sound reach the TV or receiver as surround: ask for every output channel the
    /// HDMI / AirPlay route has (up to 7.1), so 5.1 and 7.1 sound isn't folded down to stereo on the way.
    static func prepareSurroundOutput() {
        let session = AVAudioSession.sharedInstance()
        try? session.setSupportsMultichannelContent(true)
        let most = session.maximumOutputNumberOfChannels
        if most > 2 { try? session.setPreferredOutputNumberOfChannels(most) }
    }

    func load(_ url: URL, start: Double) {
        Self.prepareSurroundOutput()
        screenPixels = UpscalePrefs.screenPixels
        teardown()
        watchVsync()
        lock.lock(); frameBase = nil; lock.unlock()
        currentURL = url
        lock.lock()
        videoQ = []; audioQ = []; videoBytes = 0; eof = false; pendingSeek = nil
        lastQueuedAudio = start; lastQueuedVideo = start
        cues = [:]; externalSubs = []
        lock.unlock()
        phase = .starting(start)
        startWall = CACurrentMediaTime()
        startedOnce = false
        sync.setRate(0, time: CMTime(seconds: start, preferredTimescale: 90_000))
        demuxDone = DispatchSemaphore(value: 0)
        lock.lock(); demuxRunning = true; lock.unlock()
        let t = Thread { [weak self] in self?.demuxMain(url: url, start: start) }
        t.name = "huefin-native-demux"
        t.qualityOfService = .userInitiated
        demuxThread = t
        t.start()
        startClock()
        for (u, title, lang) in pendingExternal { loadExternalSubtitle(u, title: title, lang: lang) }
        pendingExternal = []
    }

    /// After a seek or stop: whoever decodes pictures ahead forgets the old ones (call on the video feed's queue).
    private func resetPictureStages() {
        upscaler?.reset()
        #if os(iOS)
        burner?.reset()
        #endif
    }

    private func teardown() {
        lock.lock(); let wasRunning = demuxRunning; demuxRunning = false; lock.unlock()
        if wasRunning { _ = demuxDone.wait(timeout: .now() + 3) }
        demuxThread = nil
        layer.stopRequestingMediaData()
        audioRenderer.stopRequestingMediaData()
        videoFeed.sync { layer.flush(); resetPictureStages(); lastShownPTS = -.infinity }
        audioFeed.sync { audioRenderer.flush() }
    }

    func destroy() {
        clock?.invalidate(); clock = nil
        vsyncLink?.invalidate(); vsyncLink = nil
        #if os(iOS)
        rateLink?.invalidate(); rateLink = nil
        #endif
        NotificationCenter.default.removeObserver(self)
        #if os(iOS)
        bgTokens.forEach { NotificationCenter.default.removeObserver($0) }; bgTokens = []
        pipController = nil   // (the controller keeps this core alive while iOS may still talk to it)
        #endif
        teardown()
        sync.setRate(0, time: .zero)
        phase = .idle
    }

    func stop() { destroy() }

    // MARK: - Demuxing (its own thread; the only place FFmpeg's file context is touched)

    private func running() -> Bool { lock.lock(); defer { lock.unlock() }; return demuxRunning }

    private func demuxMain(url: URL, start: Double) {
        defer { demuxDone.signal() }
        // Opened ahead of time (Instant Play) when possible; otherwise open it now.
        let warmed = Self.takeWarm(url: url, start: start)
        var opened = warmed ?? Self.openFile(url: url, start: start)
        // Away from home the first connection to the server failed every time (an "Input/output error" after 5 s),
        // while mpv, which connects more simply, got through. Try once more the way mpv does (one plain connection,
        // no automatic reconnecting) before handing over: mpv would face the same network anyway.
        if opened == nil, !url.isFileURL, running() {
            Self.warmLock.lock(); let why = Self.lastOpenFailure ?? ""; Self.warmLock.unlock()
            if why.hasPrefix("couldn't open the stream") || why.hasPrefix("couldn't read the file's tracks") {
                trace("connection to the server failed (\(why)); trying a plain connection")
                opened = Self.openFile(url: url, start: start, plain: true)
                if opened != nil { trace("plain connection worked") }
            }
        }
        guard let w = opened, w.decodesOK else {
            Self.warmLock.lock(); let why = Self.lastOpenFailure ?? "unknown"; Self.warmLock.unlock()
            trace("native core couldn't start: \(why)")
            fail("", fallback: true, at: start); return
        }
        defer { w.close() }
        let ctx = w.ctx, videoIndex = w.videoIndex, stash = w.stash
        guard let vStream = ctx.pointee.streams[Int(videoIndex)],
              let format = makeVideoFormat(vStream, config: w.config) else { fail("", fallback: true, at: start); return }
        let timings = warmed != nil ? "opened ahead of time (Instant Play)"
                                    : String(format: "open %.2fs · first frame ready %.2fs", w.openSeconds, w.readySeconds)
        DispatchQueue.main.async { [weak self] in self?.startTimings = timings }
        // Huefin Sharp: SD and 720p get enlarged on the GPU for big screens.
        var up: VideoUpscaler? = VideoUpscaler.plan(format: format, screen: screenPixels).flatMap { VideoUpscaler(format: format, plan: $0) }
        #if os(tvOS)
        // Test mode C: decode ahead (not for Dolby Vision, whose picture data must reach the screen undecoded).
        // Experiment: Dolby Vision through C too (on unless turned off).
        let dvDecoded = UserDefaults.standard.object(forKey: "huefin.dvDecoded.v2") as? Bool ?? true
        if up == nil, Self.presentMode == "decoded", dvProfile == 0 || dvDecoded { up = VideoUpscaler.decodeAhead(format: format) }
        if dvProfile > 0 && Self.presentMode == "decoded" {
            let state = !dvDecoded ? "switch off" : (up?.decodeOnly == true ? "running" : "couldn't start the decoder for this Dolby Vision video")
            DispatchQueue.main.async { [weak self] in self?.onNote?("Dolby Vision decode-ahead experiment: \(state)") }
        }
        if let up, up.decodeOnly, dvProfile > 0 {
            let u = up
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                self?.onNote?("Dolby Vision decoded ahead (experiment) · first frame carried: \(u.firstAttachments ?? "nothing yet")")
            }
        }
        #endif
        let giveUp: () -> Void = { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.videoFeed.sync { self.upscaler = nil }
                self.statsLock.lock(); self.decodesPictures = false; self.statsLock.unlock()
                self.upscaleLabel = nil
                self.rebuildSharp = nil
                self.seek(to: self.time)   // back to the normal path from the nearest keyframe
            }
        }
        up?.onGiveUp = giveUp
        #if os(iOS)
        if up != nil {
            let sp = screenPixels
            let make: () -> VideoUpscaler? = {
                let u = VideoUpscaler.plan(format: format, screen: sp).flatMap { VideoUpscaler(format: format, plan: $0) }
                u?.onGiveUp = giveUp
                return u
            }
            DispatchQueue.main.async { [weak self] in self?.rebuildSharp = make }
        }
        #endif
        videoFeed.sync { self.upscaler = up }
        statsLock.lock(); decodesPictures = up != nil; statsLock.unlock()
        let label = up?.label
        DispatchQueue.main.async { [weak self] in self?.upscaleLabel = label }
        let durUs = ctx.pointee.duration
        // Files that don't record an average frame rate still have the base rate; without either the TV would never
        // switch to 24 Hz for a film.
        var fps = vStream.pointee.avg_frame_rate
        if fps.num <= 0 || fps.den <= 0 { fps = vStream.pointee.r_frame_rate }
        let fpsValue = fps.den > 0 && fps.num > 0 ? Double(fps.num) / Double(fps.den) : 0
        gridDuration = fpsValue >= 10 && fpsValue <= 120 ? 1 / fpsValue : 0
        gridBase = nil
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.videoFormat = format
            self.durationSeconds = durUs > 0 ? Double(durUs) / 1_000_000 : 0
            self.frameRate = fps.den > 0 ? Float(fps.num) / Float(fps.den) : 0
            self.onVideoReconfig?()
        }

        // Tracks.
        var audioTracks: [EngineTrack] = [], subTracks: [EngineTrack] = []
        let bestAudio = av_find_best_stream(ctx, AVMEDIA_TYPE_AUDIO, -1, videoIndex, nil, 0)
        for i in 0..<Int(ctx.pointee.nb_streams) {
            guard let st = ctx.pointee.streams[i], let par = st.pointee.codecpar else { continue }
            let type = par.pointee.codec_type
            if type == AVMEDIA_TYPE_AUDIO { audioTracks.append(EngineTrack(id: Int32(i), name: Self.trackName(st, audio: true), selected: Int32(i) == bestAudio)) }
            else if type == AVMEDIA_TYPE_SUBTITLE { subTracks.append(EngineTrack(id: Int32(i), name: Self.trackName(st, audio: false), selected: false)) }
            if Int32(i) != videoIndex && Int32(i) != bestAudio && type != AVMEDIA_TYPE_SUBTITLE { st.pointee.discard = AVDISCARD_ALL }
        }
        // Styled subtitles: the fonts that ship inside the file, and each ASS/SSA track's style header.
        #if canImport(Libass)
        let assStreams = (0..<Int(ctx.pointee.nb_streams)).filter { i in
            guard let id = ctx.pointee.streams[i]?.pointee.codecpar?.pointee.codec_id else { return false }
            return id == AV_CODEC_ID_ASS || id == AV_CODEC_ID_SSA
        }
        if !assStreams.isEmpty, let r = AssRenderer() {
            for i in 0..<Int(ctx.pointee.nb_streams) {
                guard let st = ctx.pointee.streams[i], let par = st.pointee.codecpar,
                      par.pointee.codec_type == AVMEDIA_TYPE_ATTACHMENT, par.pointee.extradata_size > 0, let x = par.pointee.extradata else { continue }
                let name = av_dict_get(st.pointee.metadata, "filename", nil, 0).map { String(cString: $0.pointee.value) } ?? "font\(i)"
                r.addFont(name: name, data: Data(bytes: x, count: Int(par.pointee.extradata_size)))
            }
            for i in assStreams {
                guard let par = ctx.pointee.streams[i]?.pointee.codecpar?.pointee else { continue }
                let header = par.extradata_size > 0 && par.extradata != nil ? Data(bytes: par.extradata, count: Int(par.extradata_size)) : nil
                r.addTrack(Int32(i), header: header)
            }
            lock.lock(); ass = r; lock.unlock()
        }
        #endif
        let vpar = vStream.pointee.codecpar.pointee
        let sar = vpar.sample_aspect_ratio
        let pixelAspect = sar.num > 0 && sar.den > 0 ? Double(sar.num) / Double(sar.den) : 1
        lock.lock()
        videoPixels = (Int(vpar.width), Int(vpar.height))
        if vpar.width > 0 && vpar.height > 0 { videoAspect = Double(vpar.width) * pixelAspect / Double(vpar.height) }
        trackList = (audioTracks, subTracks)
        if audioStreamIndex < 0 || !audioTracks.contains(where: { $0.id == audioStreamIndex }) { audioStreamIndex = bestAudio }
        lock.unlock()

        var audio: AudioPipe? = nil
        var subDecoders: [Int32: UnsafeMutablePointer<AVCodecContext>] = [:]
        defer { for c in subDecoders.values { var p: UnsafeMutablePointer<AVCodecContext>? = c; avcodec_free_context(&p) } }

        func openAudio(_ index: Int32) {
            audio?.close(); audio = nil
            guard index >= 0, let st = ctx.pointee.streams[Int(index)] else { return }
            for i in 0..<Int(ctx.pointee.nb_streams) where ctx.pointee.streams[i]?.pointee.codecpar.pointee.codec_type == AVMEDIA_TYPE_AUDIO {
                ctx.pointee.streams[i]?.pointee.discard = Int32(i) == index ? AVDISCARD_DEFAULT : AVDISCARD_ALL
            }
            lock.lock(); let allow = !noPassthrough && !nightModeValue, delay = audioDelayValue, night = nightModeValue; lock.unlock()
            audio = AudioPipe(stream: st, allowPassthrough: allow, delay: delay, night: night)
            let label = audio?.label ?? ""
            DispatchQueue.main.async { [weak self] in self?.audioLabel = label }
        }
        openAudio(audioStreamIndex)

        let pkt = av_packet_alloc()
        defer { var p = pkt; av_packet_free(&p) }
        var seekTarget = start
        var openedAudio = audioStreamIndex
        // Connection trouble mid-file: where reading got to (stream time units), to carry on from exactly there.
        var lastVideoDTS: Int64? = nil, lastAudioPTS: Int64? = nil
        var recovery: (since: Double, tries: Int, reached: Double)? = nil
        var skipVideoThrough: Int64? = nil, skipAudioThrough: Int64? = nil
        var shortFile = false   // the file really ends before its header says
        let fileSeconds = durUs > 0 ? Double(durUs) / 1_000_000 : 0
        startFeeding()

        while running() {
            // Seeks (and audio track changes, which are done as a seek to the same moment).
            lock.lock()
            let seekTo = pendingSeek; pendingSeek = nil
            let wantAudio = audioStreamIndex
            let wantSub = subStreamIndex
            let reopen = reopenAudio; reopenAudio = false
            lock.unlock()
            if wantAudio != openedAudio || reopen { openedAudio = wantAudio; openAudio(wantAudio) }
            if let sk = seekTo {
                let s = sk.0, snap = sk.1
                stash.clear()
                av_seek_frame(ctx, -1, Int64(max(0, s) * 1_000_000), AVSEEK_FLAG_BACKWARD)
                audio?.flush()
                for (_, c) in subDecoders { avcodec_flush_buffers(c) }
                var target = s
                if snap {
                    // Big jump (scrubbing): start from the keyframe right there instead of downloading and decoding
                    // up to several seconds of 4K video to land on the exact frame. Feels instant; lands within a
                    // couple of seconds of where you let go.
                    if let k = Self.peekKeyframeTime(ctx, videoIndex, stash: stash), k <= s, s - k < 10 { target = k }
                }
                lock.lock(); videoQ = []; audioQ = []; videoBytes = 0; eof = false; lastQueuedAudio = target; lastQueuedVideo = target
                if target != s { snappedTo = target }
                lock.unlock()
                videoFeed.sync { layer.flush(); resetPictureStages(); lastShownPTS = -.infinity }
                statsLock.lock(); seekInFlight = false; statsLock.unlock()
                audioFeed.sync { audioRenderer.flush() }
                seekTarget = target
                lock.lock(); frameBase = nil; lock.unlock()
                lastVideoDTS = nil; lastAudioPTS = nil; skipVideoThrough = nil; skipAudioThrough = nil; recovery = nil; shortFile = false
            }
            // Read well ahead so Wi-Fi hiccups don't interrupt the picture: up to a minute, limited by how much
            // memory this device can spare (about 1/16 of it, 150–500 MB: roughly 15 s to a minute of a 4K remux).
            if bufferedAhead() > Self.readAheadSeconds || queuedVideoBytes() > Self.readAheadBytes {
                Thread.sleep(forTimeInterval: 0.02); continue
            }

            let r = stash.isEmpty ? av_read_frame(ctx, pkt) : stash.take(into: pkt)
            if r < 0 {
                if r == AVERR_EAGAIN { Thread.sleep(forTimeInterval: 0.05); continue }
                lock.lock(); let reached = max(lastQueuedVideo, lastQueuedAudio); lock.unlock()
                let isEOF = r == AVERR_EOF || ctx.pointee.pb?.pointee.eof_reached == 1
                // A real end only when reading got (nearly) to the end of the file. A dropped connection or a server
                // hiccup also shows up as an "end" or an error: before, that ended the movie early (and could mark it
                // watched or jump to the next episode). Now Huefin reconnects and carries on from where it got to.
                if isEOF && (shortFile || fileSeconds <= 0 || reached >= fileSeconds - 3) {
                    lock.lock(); eof = true; lock.unlock()
                    Thread.sleep(forTimeInterval: 0.05)
                    continue
                }
                let now = CACurrentMediaTime()
                var rec = recovery ?? (since: now, tries: 0, reached: reached)
                rec.tries += 1
                recovery = rec
                // A file whose header promises more than it holds: the same "end" three times in a row, with nothing
                // new read in between, is the real end.
                // A file on this device, or damaged data at the cut: no connection to come back, so same rule.
                let noConnection = currentURL?.isFileURL == true || r == AVERR_INVALIDDATA
                if (isEOF || noConnection) && rec.tries >= 3 && reached <= rec.reached + 0.01 {
                    trace("file ends at \(String(format: "%.1f", reached)) s (header said \(String(format: "%.1f", fileSeconds)) s)")
                    lock.lock(); eof = true; lock.unlock()
                    recovery = nil; shortFile = true
                    Thread.sleep(forTimeInterval: 0.05)
                    continue
                }
                if now - rec.since > 45 {
                    fail("Lost the connection to your server.", fallback: false, at: reached)
                    return
                }
                trace("read problem (\(r)) at \(String(format: "%.1f", reached)) s; reconnecting, try \(rec.tries)")
                Thread.sleep(forTimeInterval: min(4, 0.25 * Double(rec.tries)))
                guard running() else { break }
                if let pb = ctx.pointee.pb { pb.pointee.eof_reached = 0; pb.pointee.error = 0 }
                stash.clear()
                // Back to the keyframe before where reading stopped, then skip everything already handed over.
                skipVideoThrough = lastVideoDTS; skipAudioThrough = lastAudioPTS
                let resumeAt = max(0, (lastVideoDTS.flatMap { d in ctx.pointee.streams[Int(videoIndex)].map { Self.cmTime(d, $0.pointee.time_base).seconds } } ?? reached) - 0.5)
                av_seek_frame(ctx, -1, Int64(resumeAt * 1_000_000), AVSEEK_FLAG_BACKWARD)
                continue
            }
            // Back to normal only once something new has arrived (re-reading what was already played doesn't count).
            if let rec = recovery {
                lock.lock(); let got = max(lastQueuedVideo, lastQueuedAudio); lock.unlock()
                if got > rec.reached + 0.01 { trace("reconnected"); recovery = nil }
            }
            defer { av_packet_unref(pkt) }
            guard let p = pkt else { continue }
            let si = p.pointee.stream_index
            guard let st = ctx.pointee.streams[Int(si)] else { continue }
            let tb = st.pointee.time_base
            if si == videoIndex {
                let d = p.pointee.dts != AV_NOPTS ? p.pointee.dts : p.pointee.pts
                if let skip = skipVideoThrough, d != AV_NOPTS {
                    if d <= skip { continue }   // already played (re-read after reconnecting)
                    skipVideoThrough = nil
                }
                if d != AV_NOPTS { lastVideoDTS = d }
                if let sb = videoSample(p, tb: tb, format: format, hideBefore: seekTarget) {
                    let pts = CMSampleBufferGetPresentationTimeStamp(sb).seconds
                    lock.lock()
                    videoQ.append(sb); videoBytes += Int(p.pointee.size)
                    if pts.isFinite { lastQueuedVideo = max(lastQueuedVideo, pts) }
                    let wake = videoWaiting; videoWaiting = false
                    lock.unlock()
                    if wake { requestVideo() }
                }
            } else if si == wantAudio, let a = audio {
                if let skip = skipAudioThrough, p.pointee.pts != AV_NOPTS {
                    if p.pointee.pts <= skip { continue }
                    skipAudioThrough = nil
                }
                if p.pointee.pts != AV_NOPTS { lastAudioPTS = p.pointee.pts }
                let samples = a.samples(for: p, tb: tb, dropBefore: seekTarget)
                guard !samples.isEmpty else { continue }
                lock.lock()
                audioQ.append(contentsOf: samples)
                if let last = samples.last {
                    let end = (CMSampleBufferGetPresentationTimeStamp(last) + CMSampleBufferGetDuration(last)).seconds
                    if end.isFinite { lastQueuedAudio = max(lastQueuedAudio, end) }
                }
                let wake = audioWaiting; audioWaiting = false
                lock.unlock()
                if wake { requestAudio() }
            } else if st.pointee.codecpar.pointee.codec_type == AVMEDIA_TYPE_SUBTITLE, si == wantSub {
                #if canImport(Libass)
                if let a = ass, a.has(si), let data = p.pointee.data, p.pointee.size > 0, p.pointee.pts != AV_NOPTS {
                    let startMs = Int64(Self.cmTime(p.pointee.pts, tb).seconds * 1000)
                    let durMs = p.pointee.duration > 0 ? Int64(Self.cmTime(p.pointee.duration, tb).seconds * 1000) : 5000
                    a.add(si, data: data, size: Int(p.pointee.size), startMs: startMs, durationMs: durMs)
                }
                #endif
                if subDecoders[si] == nil, let c = Self.openDecoder(st) { subDecoders[si] = c }
                if let c = subDecoders[si] { decodeSubtitle(c, packet: p, tb: tb, track: si, videoSize: (Int(vStream.pointee.codecpar.pointee.width), Int(vStream.pointee.codecpar.pointee.height))) }
            }
        }
        audio?.close()
    }

    private func bufferedAhead() -> Double {
        let now = sync.currentTime().seconds
        lock.lock(); defer { lock.unlock() }
        let edge = audioStreamIndex >= 0 ? lastQueuedAudio : lastQueuedVideo
        return edge - (now.isFinite ? now : 0)
    }
    /// How far the picture is ready ahead of the clock. When Huefin decodes the pictures itself, that's the finished
    /// pictures already handed to the screen (they trail the compressed data by the decoder's reordering); otherwise
    /// the compressed video queued. The sound usually arrives a little ahead of the picture in a file, so going by
    /// the sound alone started the clock before the pictures were there: they came late and were shown in a quick
    /// burst to catch up (the picture "playing fast" for a moment after starting or jumping).
    private func pictureAhead() -> Double {
        let now = sync.currentTime().seconds
        guard now.isFinite else { return 0 }
        statsLock.lock(); let decoded = decodesPictures, shown = shownEdge, stale = seekInFlight; statsLock.unlock()
        if stale { return -1 }
        if decoded { return shown.isFinite ? shown - now : -1 }
        lock.lock(); defer { lock.unlock() }
        return lastQueuedVideo - now
    }
    /// Whether the picture side is as far ahead as it can get while the clock is stopped. When Huefin decodes the
    /// pictures itself (4K Dolby Vision on Apple TV), the screen only takes a few finished pictures at a time while
    /// paused, about 0.2 s: waiting for 0.3 s there never finished, and every start and resume sat for the 5 s
    /// safety limit.
    private func pictureReadyToStart() -> Bool {
        let ahead = pictureAhead()
        if ahead >= 0.3 { return true }
        statsLock.lock(); let decoded = decodesPictures; statsLock.unlock()
        guard decoded, ahead >= 0.1 else { return false }
        lock.lock(); let held = videoWaiting && !videoQ.isEmpty; lock.unlock()
        return held || !layer.isReadyForMoreMediaData
    }
    private func queuedVideoBytes() -> Int { lock.lock(); defer { lock.unlock() }; return videoBytes }

    /// Notes for the problem report (reconnects and the like), delivered on the main thread.
    var onNote: ((String) -> Void)?
    private func trace(_ s: String) { DispatchQueue.main.async { [weak self] in self?.onNote?(s) } }

    private func fail(_ message: String, fallback: Bool, at time: Double) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.clock?.invalidate(); self.clock = nil
            self.onEnd?(fallback ? .fallback(time) : .failed(message))
        }
    }

    // MARK: - Read-ahead

    static let readAheadSeconds: Double = 60
    static let readAheadBytes: Int = {
        let share = Int(ProcessInfo.processInfo.physicalMemory / 16)
        return min(500_000_000, max(150_000_000, share))
    }()

    // MARK: - Opening a file (now, or ahead of time for Instant Play)

    /// A file that's open, with its header read and the first picture checked, ready to play.
    final class WarmOpen: @unchecked Sendable {
        let url: URL, start: Double
        let ctx: UnsafeMutablePointer<AVFormatContext>
        let videoIndex: Int32
        let config: Data
        let stash: PacketStash
        let decodesOK: Bool
        let openSeconds: Double, readySeconds: Double
        private var closed = false
        init(url: URL, start: Double, ctx: UnsafeMutablePointer<AVFormatContext>, videoIndex: Int32, config: Data,
             stash: PacketStash, decodesOK: Bool, openSeconds: Double, readySeconds: Double) {
            self.url = url; self.start = start; self.ctx = ctx; self.videoIndex = videoIndex; self.config = config
            self.stash = stash; self.decodesOK = decodesOK; self.openSeconds = openSeconds; self.readySeconds = readySeconds
        }
        func close() {
            guard !closed else { return }
            closed = true
            stash.clear()
            var c: UnsafeMutablePointer<AVFormatContext>? = ctx
            avformat_close_input(&c)
        }
    }

    /// Opens the file, reads its header and the first keyframe (at `start`), and test-decodes it.
    fileprivate static func openFile(url: URL, start: Double, plain: Bool = false) -> WarmOpen? {
        var fmt: UnsafeMutablePointer<AVFormatContext>? = nil
        var opts: OpaquePointer? = nil
        // Keep one connection to the server open across seeks (no new handshake each time) and skip radio metadata.
        // "Plain" is how mpv connects: one ordinary connection with a long wait, nothing else.
        let settings: [(String, String)] = plain
            ? [("rw_timeout", "30000000"), ("user_agent", "Huefin")]
            : [("reconnect", "1"), ("reconnect_streamed", "1"), ("reconnect_on_network_error", "1"),
               ("reconnect_delay_max", "4"), ("rw_timeout", "30000000"), ("user_agent", "Huefin"),
               ("multiple_requests", "1"), ("icy", "0")]
        for (k, v) in settings { av_dict_set(&opts, k, v, 0) }
        Self.addTrustedRoots(&opts)
        let path = url.isFileURL ? url.path : url.absoluteString
        let t0 = CACurrentMediaTime()
        fmt = avformat_alloc_context()
        // MKV and MP4 describe their tracks in the header, so a short look is enough (FFmpeg's default reads up to
        // 5 MB, which on a big 4K file is a noticeable wait before anything happens).
        fmt?.pointee.probesize = 2_000_000
        fmt?.pointee.max_analyze_duration = 1_500_000
        if !url.isFileURL { FFmpegLogCapture.start() }
        let openResult = avformat_open_input(&fmt, path, nil, &opts)
        let ffmpegSaid = url.isFileURL ? "" : FFmpegLogCapture.stop()
        av_dict_free(&opts)
        guard openResult >= 0, let ctx = fmt else {
            noteOpenFailure(String(format: "couldn't open the stream after %.1f s: ", CACurrentMediaTime() - t0) + Self.errorText(openResult)
                            + (plain ? " [plain]" : "") + (ffmpegSaid.isEmpty ? "" : " · FFmpeg said: " + ffmpegSaid)); return nil
        }
        let infoResult = avformat_find_stream_info(ctx, nil)
        guard infoResult >= 0 else {
            noteOpenFailure("couldn't read the file's tracks: " + Self.errorText(infoResult))
            var c: UnsafeMutablePointer<AVFormatContext>? = ctx; avformat_close_input(&c); return nil
        }
        let tOpen = CACurrentMediaTime()
        let videoIndex = av_find_best_stream(ctx, AVMEDIA_TYPE_VIDEO, -1, -1, nil, 0)
        // Resuming: go straight to the spot once and test-decode the keyframe there, instead of peeking at the
        // start of the file, jumping back, then jumping again (three trips to the server before a picture).
        if start > 0.5 { av_seek_frame(ctx, -1, Int64(start * 1_000_000), AVSEEK_FLAG_BACKWARD) }
        // Everything read while peeking is kept and played, so nothing has to be downloaded twice.
        let stash = PacketStash()
        guard videoIndex >= 0, let vStream = ctx.pointee.streams[Int(videoIndex)],
              let prepared = prepareVideo(ctx, vStream, videoIndex, stash: stash) else {
            noteOpenFailure(videoIndex < 0 ? "no video track" : "couldn't find the first picture")
            stash.clear(); var c: UnsafeMutablePointer<AVFormatContext>? = ctx; avformat_close_input(&c); return nil
        }
        // Pre-flight: Apple's decoder must turn the first keyframe into a picture before we commit to it. Anything
        // it can't show (odd tags, missing setup data, unusual profiles) goes to mpv instead of a black screen.
        let ok = videoFormat(vStream, config: prepared.config).map { decodesFirstFrame($0.format, keyframe: prepared.keyframe) } ?? false
        if !ok { noteOpenFailure("Apple's decoder couldn't show the first picture") }
        return WarmOpen(url: url, start: start, ctx: ctx, videoIndex: videoIndex, config: prepared.config, stash: stash,
                        decodesOK: ok, openSeconds: tOpen - t0, readySeconds: CACurrentMediaTime() - t0)
    }

    /// Secure (https://) connections to the server: FFmpeg checks the server's certificate itself, but on iPhone,
    /// iPad and Apple TV it has no list of trusted certificate authorities to check it against, so every https
    /// server failed ("Peer certificate failed verification") and playback away from home always fell back to mpv.
    /// The app carries the standard list (Mozilla's, as used by curl and Python) and hands it to FFmpeg, so the
    /// check still happens, now with something to check against.
    static let trustedRootsPath = Bundle.main.path(forResource: "TrustedRoots", ofType: "pem")
    static func addTrustedRoots(_ opts: inout OpaquePointer?) {
        if let path = trustedRootsPath { av_dict_set(&opts, "ca_file", path, 0) }
    }

    /// Why the last open didn't work (for the problem report when playback moves to mpv).
    nonisolated(unsafe) static var lastOpenFailure: String?
    private static func noteOpenFailure(_ why: String) { warmLock.lock(); lastOpenFailure = why; warmLock.unlock() }
    static func errorText(_ code: Int32) -> String {
        var buf = [CChar](repeating: 0, count: 256)
        av_strerror(code, &buf, 256)
        return String(cString: buf) + " (\(code))"
    }

    private static let warmLock = NSLock()
    nonisolated(unsafe) private static var warm: WarmOpen?
    nonisolated(unsafe) private static var warming: (url: URL, start: Double, done: DispatchSemaphore)?

    /// Instant Play: open a file in the background before Play is pressed (on a movie's page, near the end of an
    /// episode). If Play comes within 90 seconds, playback picks up from here instead of starting from scratch.
    static func prewarm(url: URL, start: Double) {
        warmLock.lock()
        if let w = warm, w.url == url, abs(w.start - start) < 1 { warmLock.unlock(); return }
        if let f = warming, f.url == url, abs(f.start - start) < 1 { warmLock.unlock(); return }
        let old = warm; warm = nil
        let done = DispatchSemaphore(value: 0)
        warming = (url, start, done)
        warmLock.unlock()
        old?.close()
        DispatchQueue.global(qos: .utility).async {
            let w = openFile(url: url, start: start)
            warmLock.lock()
            let stillWanted = warming?.url == url
            if stillWanted { warming = nil; warm = w }
            warmLock.unlock()
            done.signal()
            guard stillWanted, let w else { if !stillWanted { w?.close() }; return }
            DispatchQueue.global().asyncAfter(deadline: .now() + 90) {
                warmLock.lock()
                let expired = warm === w
                if expired { warm = nil }
                warmLock.unlock()
                if expired { w.close() }
            }
        }
    }

    /// The pre-opened file for this URL and start time, if there is one (waits for one still opening).
    fileprivate static func takeWarm(url: URL, start: Double) -> WarmOpen? {
        warmLock.lock()
        let pending = warming.flatMap { $0.url == url && abs($0.start - start) < 1 ? $0.done : nil }
        warmLock.unlock()
        if let pending { _ = pending.wait(timeout: .now() + 10) }
        warmLock.lock(); defer { warmLock.unlock() }
        guard let w = warm, w.url == url, abs(w.start - start) < 1 else { return nil }
        warm = nil
        return w
    }

    // MARK: - Video

    /// Describes the video to Apple's decoder: HEVC / H.264 configuration, Dolby Vision record, HDR colour.
    private func makeVideoFormat(_ st: UnsafeMutablePointer<AVStream>, config: Data) -> CMVideoFormatDescription? {
        guard let r = Self.videoFormat(st, config: config) else { return nil }
        hdrLabel = r.label
        if let dv = r.dvProfile { dvProfile = dv }
        return r.format
    }

    /// The same, without needing a player (used when opening a file ahead of time).
    fileprivate static func videoFormat(_ st: UnsafeMutablePointer<AVStream>, config: Data)
        -> (format: CMVideoFormatDescription, label: String, dvProfile: Int?)? {
        var hdrLabel = "SDR"
        var dvProfile: Int? = nil
        guard let par = st.pointee.codecpar?.pointee else { return nil }
        let isHEVC = par.codec_id == AV_CODEC_ID_HEVC
        let isAV1 = par.codec_id == AV_CODEC_ID_AV1
        guard isAV1 ? config.first == 0x81 : config.first == 1 else { return nil }
        guard isHEVC || isAV1 || par.codec_id == AV_CODEC_ID_H264 else { return nil }
        var atoms: [String: Any] = [isAV1 ? "av1C" : isHEVC ? "hvcC" : "avcC": config]
        var codec = isAV1 ? CMVideoCodecType(0x6176_3031) : isHEVC ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264

        if isHEVC, let sd = av_packet_side_data_get(par.coded_side_data, par.nb_coded_side_data, AV_PKT_DATA_DOVI_CONF),
           let raw = sd.pointee.data {
            let dv = UnsafeRawPointer(raw).assumingMemoryBound(to: AVDOVIDecoderConfigurationRecord.self).pointee
            dvProfile = Int(dv.dv_profile)
            if dv.dv_profile == 7 { return nil }   // dual layer: mpv
            let compat = dv.dv_bl_signal_compatibility_id
            if DeviceCapabilities.dolbyVision {
                var rec = [UInt8](repeating: 0, count: 24)
                rec[0] = dv.dv_version_major; rec[1] = dv.dv_version_minor
                rec[2] = (dv.dv_profile << 1) | (dv.dv_level >> 5)
                rec[3] = ((dv.dv_level & 0x1F) << 3) | (dv.rpu_present_flag << 2) | (dv.el_present_flag << 1) | dv.bl_present_flag
                rec[4] = (compat << 4) | ((dv.dv_md_compression & 0x3) << 2)
                atoms[dv.dv_profile > 7 ? "dvvC" : "dvcC"] = Data(rec)
                codec = kCMVideoCodecType_DolbyVisionHEVC
                hdrLabel = "Dolby Vision \(dv.dv_profile).\(compat == 0 ? "0" : String(compat))"
            } else if compat == 0 {
                return nil   // Profile 5 without a Dolby Vision decoder would show the wrong colours: mpv
            } else {
                hdrLabel = compat == 4 ? "HLG (Dolby Vision base)" : "HDR10 (Dolby Vision base)"
            }
        } else {
            switch par.color_trc {
            case AVCOL_TRC_SMPTE2084: hdrLabel = "HDR10"
            case AVCOL_TRC_ARIB_STD_B67: hdrLabel = "HLG"
            default: hdrLabel = "SDR"
            }
        }

        var ext: [CFString: Any] = [kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms: atoms]
        switch par.color_primaries {
        case AVCOL_PRI_BT2020: ext[kCMFormatDescriptionExtension_ColorPrimaries] = kCMFormatDescriptionColorPrimaries_ITU_R_2020
        case AVCOL_PRI_BT709: ext[kCMFormatDescriptionExtension_ColorPrimaries] = kCMFormatDescriptionColorPrimaries_ITU_R_709_2
        default: break
        }
        switch par.color_trc {
        case AVCOL_TRC_SMPTE2084: ext[kCMFormatDescriptionExtension_TransferFunction] = kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ
        case AVCOL_TRC_ARIB_STD_B67: ext[kCMFormatDescriptionExtension_TransferFunction] = kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG
        case AVCOL_TRC_BT709: ext[kCMFormatDescriptionExtension_TransferFunction] = kCMFormatDescriptionTransferFunction_ITU_R_709_2
        default: break
        }
        switch par.color_space {
        case AVCOL_SPC_BT2020_NCL: ext[kCMFormatDescriptionExtension_YCbCrMatrix] = kCMFormatDescriptionYCbCrMatrix_ITU_R_2020
        case AVCOL_SPC_BT709: ext[kCMFormatDescriptionExtension_YCbCrMatrix] = kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2
        default: break
        }
        if par.color_range == AVCOL_RANGE_JPEG { ext[kCMFormatDescriptionExtension_FullRangeVideo] = true }
        // Pixel shape (anamorphic DVDs: 720×480 shown at 16:9). The container's value wins over the stream's,
        // as players do; square pixels need nothing.
        var sar = st.pointee.sample_aspect_ratio
        if sar.num <= 0 || sar.den <= 0 { sar = par.sample_aspect_ratio }
        if sar.num > 0, sar.den > 0, sar.num != sar.den {
            ext[kCMFormatDescriptionExtension_PixelAspectRatio] = [
                kCMFormatDescriptionKey_PixelAspectRatioHorizontalSpacing: Int(sar.num),
                kCMFormatDescriptionKey_PixelAspectRatioVerticalSpacing: Int(sar.den),
            ] as [CFString: Any]
        }

        var desc: CMVideoFormatDescription?
        let status = CMVideoFormatDescriptionCreate(allocator: kCFAllocatorDefault, codecType: codec,
                                                    width: par.width, height: par.height,
                                                    extensions: ext as CFDictionary, formatDescriptionOut: &desc)
        guard status == noErr, let desc else { return nil }
        return (desc, hdrLabel, dvProfile)
    }

    // MARK: - Making odd files playable

    /// Gets the decoder setup (HEVC 'hvcC' / H.264 'avcC') ready and finds the first keyframe.
    ///
    /// Some files keep their setup data (VPS/SPS/PPS) inside the video itself instead of in the file header —
    /// MP4s tagged 'hev1' or 'avc3', some web downloads and TV recordings. Apple's decoder needs it in the header,
    /// so Huefin reads the first frames, pulls the setup data out, and rebuilds a complete header.
    fileprivate static func prepareVideo(_ ctx: UnsafeMutablePointer<AVFormatContext>, _ st: UnsafeMutablePointer<AVStream>,
                                         _ index: Int32, stash: PacketStash? = nil) -> (config: Data, keyframe: Data?)? {
        guard let par = st.pointee.codecpar?.pointee, par.extradata_size > 0, let extra = par.extradata else { return nil }
        var config = Data(bytes: extra, count: Int(par.extradata_size))
        // AV1 (many anime and web files): Apple decodes it in hardware on newer chips (A17 Pro / M3 and later).
        // The file's 'av1C' record goes to the decoder as-is; older devices keep using mpv.
        if par.codec_id == AV_CODEC_ID_AV1 {
            guard config.first == 0x81, VTIsHardwareDecodeSupported(CMVideoCodecType(0x6176_3031)) else { return nil }
            return (config, firstKeyframe(ctx, index, stash: stash))
        }
        // MKV/MP4 carry a configuration record (first byte 1) and length-prefixed NAL units, which Apple takes as-is.
        guard config.first == 1 else { return nil }
        let isHEVC = par.codec_id == AV_CODEC_ID_HEVC
        guard isHEVC || par.codec_id == AV_CODEC_ID_H264 else { return nil }
        // H.264 above 8-bit 4:2:0 (High 10 "Hi10P" anime, 4:2:2/4:4:4 profiles): Apple has no decoder for these and
        // can jam instead of refusing, so they go straight to mpv without asking it.
        if !isHEVC, [110, 122, 244, 44].contains(Int(par.profile)) || par.bits_per_raw_sample > 8 { return nil }
        // Interlaced video (old TV and DVD rips): the native path can't deinterlace and would show comb lines, and
        // Apple's decoder is slow with it. mpv deinterlaces it properly.
        if par.field_order != AV_FIELD_PROGRESSIVE && par.field_order != AV_FIELD_UNKNOWN { return nil }
        let nalLength = isHEVC ? (config.count > 21 ? Int(config[21] & 3) + 1 : 4) : (config.count > 4 ? Int(config[4] & 3) + 1 : 4)
        let needed: [UInt8] = isHEVC ? [32, 33, 34] : [7, 8]
        let present = Set(Self.parameterSets(in: config, hevc: isHEVC).map(\.type))
        let complete = needed.allSatisfy { present.contains($0) }

        // Read until the first keyframe (and gather any setup data on the way).
        var found: [UInt8: Data] = [:]
        var keyframe: Data?
        let pkt = av_packet_alloc()
        defer { var p = pkt; av_packet_free(&p) }
        var budget = 400
        while budget > 0, keyframe == nil, let p = pkt, av_read_frame(ctx, p) >= 0 {
            defer { av_packet_unref(p) }
            stash?.add(p)
            budget -= 1
            guard p.pointee.stream_index == index, let data = p.pointee.data, p.pointee.size > 0 else { continue }
            let bytes = Data(bytes: data, count: Int(p.pointee.size))
            for nal in Self.nalUnits(bytes, lengthSize: nalLength) {
                guard let first = nal.first else { continue }
                let type = isHEVC ? (first >> 1) & 0x3F : first & 0x1F
                if needed.contains(type), found[type] == nil { found[type] = nal }
            }
            if p.pointee.flags & AV_PKT_FLAG_KEY != 0 { keyframe = bytes }
        }
        if !complete {
            guard needed.allSatisfy({ found[$0] != nil }) else { return nil }
            config = isHEVC ? Self.rebuildHVCC(header: config, sets: needed.compactMap { t in found[t].map { (t, $0) } })
                            : Self.rebuildAVCC(header: config, sps: found[7]!, pps: found[8]!)
        }
        return (config, keyframe)
    }

    /// Reads ahead to the first keyframe of the video stream (for the decoder pre-flight test).
    fileprivate static func firstKeyframe(_ ctx: UnsafeMutablePointer<AVFormatContext>, _ index: Int32,
                                          stash: PacketStash? = nil) -> Data? {
        let pkt = av_packet_alloc()
        defer { var p = pkt; av_packet_free(&p) }
        var budget = 400
        while budget > 0, let p = pkt, av_read_frame(ctx, p) >= 0 {
            defer { av_packet_unref(p) }
            stash?.add(p)
            budget -= 1
            guard p.pointee.stream_index == index, let data = p.pointee.data, p.pointee.size > 0,
                  p.pointee.flags & AV_PKT_FLAG_KEY != 0 else { continue }
            return Data(bytes: data, count: Int(p.pointee.size))
        }
        return nil
    }

    /// After a seek: reads ahead to the first video keyframe (keeping everything read) and returns its time.
    fileprivate static func peekKeyframeTime(_ ctx: UnsafeMutablePointer<AVFormatContext>, _ index: Int32, stash: PacketStash) -> Double? {
        let pkt = av_packet_alloc()
        defer { var p = pkt; av_packet_free(&p) }
        var budget = 300
        while budget > 0, let p = pkt, av_read_frame(ctx, p) >= 0 {
            defer { av_packet_unref(p) }
            stash.add(p)
            budget -= 1
            guard p.pointee.stream_index == index, p.pointee.flags & AV_PKT_FLAG_KEY != 0,
                  let st = ctx.pointee.streams[Int(index)] else { continue }
            let ts = p.pointee.pts != AV_NOPTS ? p.pointee.pts : p.pointee.dts
            guard ts != AV_NOPTS else { return nil }
            let tb = st.pointee.time_base
            return Double(ts) * Double(tb.num) / Double(max(1, tb.den))
        }
        return nil
    }

    /// Splits length-prefixed video data into its NAL units.
    fileprivate static func nalUnits(_ data: Data, lengthSize: Int) -> [Data] {
        var out: [Data] = []
        var i = data.startIndex
        while i + lengthSize <= data.endIndex {
            var len = 0
            for k in 0..<lengthSize { len = (len << 8) | Int(data[i + k]) }
            i += lengthSize
            guard len > 0, i + len <= data.endIndex else { break }
            out.append(data.subdata(in: i..<(i + len)))
            i += len
        }
        return out
    }

    /// The setup NAL units already inside a configuration record.
    fileprivate static func parameterSets(in config: Data, hevc: Bool) -> [(type: UInt8, data: Data)] {
        let b = [UInt8](config)
        var out: [(UInt8, Data)] = []
        func u16(_ i: Int) -> Int { i + 1 < b.count ? Int(b[i]) << 8 | Int(b[i + 1]) : 0 }
        if hevc {
            guard b.count > 22 else { return [] }
            var i = 23
            for _ in 0..<Int(b[22]) {
                guard i + 3 <= b.count else { break }
                let type = b[i] & 0x3F; let count = u16(i + 1); i += 3
                for _ in 0..<count {
                    let len = u16(i); i += 2
                    guard len > 0, i + len <= b.count else { return out }
                    out.append((type, Data(b[i..<(i + len)]))); i += len
                }
            }
        } else {
            guard b.count > 6 else { return [] }
            var i = 6
            for _ in 0..<Int(b[5] & 0x1F) {
                let len = u16(i); i += 2
                guard len > 0, i + len <= b.count else { return out }
                out.append((7, Data(b[i..<(i + len)]))); i += len
            }
            guard i < b.count else { return out }
            let pps = Int(b[i]); i += 1
            for _ in 0..<pps {
                let len = u16(i); i += 2
                guard len > 0, i + len <= b.count else { return out }
                out.append((8, Data(b[i..<(i + len)]))); i += len
            }
        }
        return out
    }

    fileprivate static func rebuildHVCC(header: Data, sets: [(UInt8, Data)]) -> Data {
        var out = Data(header.prefix(22))
        out.append(UInt8(sets.count))
        for (type, nal) in sets {
            out.append(0x80 | type)                       // array_completeness = 1
            out.append(0); out.append(1)                  // one NAL unit
            out.append(UInt8(nal.count >> 8)); out.append(UInt8(nal.count & 0xFF))
            out.append(nal)
        }
        return out
    }

    fileprivate static func rebuildAVCC(header: Data, sps: Data, pps: Data) -> Data {
        var out = Data([1, sps.count > 1 ? sps[sps.startIndex + 1] : header[1], sps.count > 2 ? sps[sps.startIndex + 2] : header[2],
                        sps.count > 3 ? sps[sps.startIndex + 3] : header[3], header.count > 4 ? header[4] | 0xFC : 0xFF, 0xE1])
        out.append(UInt8(sps.count >> 8)); out.append(UInt8(sps.count & 0xFF)); out.append(sps)
        out.append(1)
        out.append(UInt8(pps.count >> 8)); out.append(UInt8(pps.count & 0xFF)); out.append(pps)
        return out
    }

    /// Asks Apple's decoder to decode one keyframe. False means it can't show this video (so mpv should).
    fileprivate static func decodesFirstFrame(_ format: CMVideoFormatDescription, keyframe: Data?) -> Bool {
        guard let keyframe, !keyframe.isEmpty else { return true }   // nothing to test with; the live check still runs
        var session: VTDecompressionSession?
        guard VTDecompressionSessionCreate(allocator: kCFAllocatorDefault, formatDescription: format, decoderSpecification: nil,
                                           imageBufferAttributes: nil, outputCallback: nil,
                                           decompressionSessionOut: &session) == noErr, let session else { return false }
        // Shut the test decoder down right away when it answered (so the decoder is free for playback); only a stuck
        // one is shut down off this thread, since shutting it down waits for it.
        nonisolated(unsafe) let toClose = session
        var stuck = false
        defer {
            if stuck { DispatchQueue.global(qos: .utility).async { VTDecompressionSessionInvalidate(toClose) } }
            else { VTDecompressionSessionInvalidate(toClose) }
        }
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: keyframe.count,
                                                 blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
                                                 dataLength: keyframe.count, flags: 0, blockBufferOut: &block) == noErr, let block,
              keyframe.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block,
                                                                         offsetIntoDestination: 0, dataLength: keyframe.count) }) == noErr
        else { return false }
        var sample: CMSampleBuffer?
        var size = keyframe.count
        guard CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format,
                                        sampleCount: 1, sampleTimingEntryCount: 0, sampleTimingArray: nil,
                                        sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample) == noErr,
              let sample else { return false }
        final class Result: @unchecked Sendable { var ok = false; var status: OSStatus = noErr }
        let result = Result()
        // Apple's decoder occasionally stalls on a file it doesn't like instead of refusing it. Give it 3 seconds;
        // a stall counts as "can't show this" so mpv takes over instead of the player freezing.
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) let s = session, smp = sample
        DispatchQueue.global(qos: .userInitiated).async {
            result.status = VTDecompressionSessionDecodeFrame(s, sampleBuffer: smp, flags: [], infoFlagsOut: nil) { status, _, image, _, _ in
                result.ok = status == noErr && image != nil
            }
            VTDecompressionSessionWaitForAsynchronousFrames(s)
            done.signal()
        }
        guard done.wait(timeout: .now() + 3) == .success else { stuck = true; return false }
        // kVTInvalidSessionErr happens when the app is in the background; don't blame the file for that.
        if result.status == kVTInvalidSessionErr { return true }
        return result.status == noErr && result.ok
    }

    private static func cmTime(_ v: Int64, _ tb: AVRational) -> CMTime {
        v == AV_NOPTS ? .invalid : CMTimeMake(value: v * Int64(tb.num), timescale: tb.den)
    }

    private func videoSample(_ p: UnsafeMutablePointer<AVPacket>, tb: AVRational, format: CMVideoFormatDescription, hideBefore: Double) -> CMSampleBuffer? {
        let size = Int(p.pointee.size)
        guard size > 0, let data = p.pointee.data, let block = Self.block(data, size) else { return nil }
        // No decode timestamp: frames are handed over in decode order already, which is all Apple's decoder needs.
        // MKV doesn't store decode times (they're estimated), and an estimate that's slightly off can make the
        // display layer show two neighbouring frames in the wrong order now and then: jittery motion with every
        // frame on time and none held.
        var timing = CMSampleTimingInfo(duration: p.pointee.duration > 0 ? Self.cmTime(p.pointee.duration, tb) : .invalid,
                                        presentationTimeStamp: Self.cmTime(p.pointee.pts, tb),
                                        decodeTimeStamp: .invalid)
        // Coarse (millisecond) time bases only: those are the ones that wobble.
        if gridDuration > 0, tb.num == 1, tb.den <= 1000, p.pointee.pts != AV_NOPTS {
            func snap(_ t: Double) -> Double? {
                guard let base = gridBase else { return nil }
                let exact = base + ((t - base) / gridDuration).rounded() * gridDuration
                return abs(exact - t) < 0.002 ? exact : nil
            }
            let pts = timing.presentationTimeStamp.seconds
            if snap(pts) == nil { gridBase = pts }   // first frame, a seek, or a change of rhythm: start a new grid here
            if let sp = snap(pts) {
                timing.presentationTimeStamp = CMTime(seconds: sp, preferredTimescale: 240_000)
                if timing.decodeTimeStamp.isValid, let sd = snap(timing.decodeTimeStamp.seconds) {
                    timing.decodeTimeStamp = CMTime(seconds: min(sd, sp), preferredTimescale: 240_000)
                }
                timing.duration = CMTime(seconds: gridDuration, preferredTimescale: 240_000)
            }
        }
        var sz = size
        var sb: CMSampleBuffer?
        guard CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format,
                                        sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                                        sampleSizeEntryCount: 1, sampleSizeArray: &sz, sampleBufferOut: &sb) == noErr, let sb
        else { return nil }
        if let atts = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true), CFArrayGetCount(atts) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(atts, 0), to: CFMutableDictionary.self)
            if p.pointee.flags & AV_PKT_FLAG_KEY == 0 {
                CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(),
                                     Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
            }
            let pts = timing.presentationTimeStamp.seconds
            if pts.isFinite && pts < hideBefore - 0.001 {   // after a seek: decode from the keyframe, show from the target
                CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DoNotDisplay).toOpaque(),
                                     Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
            } else if pts.isFinite {
                lock.lock(); if frameBase == nil { frameBase = pts }; lock.unlock()
            }
        }
        return sb
    }

    fileprivate static func block(_ data: UnsafeMutablePointer<UInt8>, _ size: Int) -> CMBlockBuffer? {
        var bb: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: size,
                                                 blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
                                                 dataLength: size, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &bb) == noErr,
              let bb, CMBlockBufferReplaceDataBytes(with: data, blockBuffer: bb, offsetIntoDestination: 0, dataLength: size) == noErr
        else { return nil }
        return bb
    }

    // MARK: - Feeding Apple's renderers

    private func startFeeding() { requestVideo(); requestAudio() }

    private func requestVideo() {
        layer.requestMediaDataWhenReady(on: videoFeed) { [weak self] in
            guard let self else { return }
            while self.layer.isReadyForMoreMediaData {
                self.lock.lock()
                guard !self.videoQ.isEmpty else {
                    let atEnd = self.eof
                    if !atEnd { self.statsLock.lock(); self.videoDry += 1; self.statsLock.unlock() }
                    // Stop before saying we're waiting, so new data can never arrive in between and be missed.
                    self.layer.stopRequestingMediaData()
                    self.videoWaiting = true
                    self.lock.unlock()
                    if atEnd, let up = self.upscaler { for f in up.drain() { self.layer.enqueue(f) } }
                    #if os(iOS)
                    if atEnd, let b = self.burner { for f in b.drain() { self.layer.enqueue(f) } }
                    #endif
                    return
                }
                #if os(iOS)
                // Painted pictures are finished pictures: keep only a short run of them ahead of the clock.
                if self.burner != nil {
                    let ahead = self.lastShownPTS - self.sync.currentTime().seconds
                    if ahead.isFinite && ahead > 0.4 {
                        self.layer.stopRequestingMediaData()
                        self.videoWaiting = true   // the clock wakes the feeder again in 50 ms
                        self.lock.unlock()
                        return
                    }
                }
                #endif
                // Enlarged frames are big: keep only a short run of them queued ahead of the clock.
                if let up = self.upscaler {
                    // Measured from the finished pictures already handed to the screen (they trail the compressed
                    // queue by the decoder's reordering, about a quarter second): keep a real cushion of them.
                    // Decoded 4K frames are ~25 MB each: a shorter run of them (about 11 frames) keeps memory in check.
                    let limit = up.plan.output.height > 1500 ? (up.decodeOnly ? 0.45 : 0.7) : 1.0
                    let ahead = self.lastShownPTS - self.sync.currentTime().seconds
                    if ahead.isFinite && ahead > limit {
                        self.layer.stopRequestingMediaData()
                        self.videoWaiting = true   // the clock wakes the feeder again in 50 ms
                        self.lock.unlock()
                        return
                    }
                }
                let sb = self.videoQ.removeFirst()
                self.videoBytes -= CMSampleBufferGetTotalSampleSize(sb)
                self.lock.unlock()
                #if os(iOS)
                if let b = self.burner {
                    for f in b.process(sb) {
                        self.countFrame(f)
                        self.layer.enqueue(f)
                        self.lastShownPTS = CMSampleBufferGetPresentationTimeStamp(f).seconds
                    }
                    continue
                }
                #endif
                if let up = self.upscaler {
                    for f in up.process(sb) {
                        self.countFrame(f)
                        self.layer.enqueue(f)
                        self.lastShownPTS = CMSampleBufferGetPresentationTimeStamp(f).seconds
                    }
                } else {
                    self.countFrame(sb)
                    self.layer.enqueue(sb)
                }
            }
        }
    }

    private func requestAudio() {
        audioRenderer.requestMediaDataWhenReady(on: audioFeed) { [weak self] in
            guard let self else { return }
            while self.audioRenderer.isReadyForMoreMediaData {
                self.lock.lock()
                guard !self.audioQ.isEmpty else {
                    if !self.eof { self.statsLock.lock(); self.audioDry += 1; self.statsLock.unlock() }
                    // Stop before saying we're waiting, so new data can never arrive in between and be missed.
                    self.audioRenderer.stopRequestingMediaData()
                    self.audioWaiting = true
                    self.lock.unlock()
                    return
                }
                let sb = self.audioQ.removeFirst()
                self.lock.unlock()
                self.audioRenderer.enqueue(sb)
            }
        }
    }

    // MARK: - The clock: starting, buffering, the end, and recovering from problems

    private func startClock() {
        clock?.invalidate()
        let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.clockTick() }
        RunLoop.main.add(t, forMode: .common)
        clock = t
    }

    private func clockTick() {
        // Is the clock keeping real time? (Measured at one instant: timer jitter doesn't matter.)
        if case .playing = phase, !userPaused, sync.rate > 0 {
            let h = CACurrentMediaTime(), m = sync.currentTime().seconds
            if let last = lastClockSample {
                let expected = (h - last.host) * Double(sync.rate), moved = m - last.media
                statsLock.lock()
                let hiccup = expected - moved > 0.010
                if hiccup { clockHiccups += 1; clockLostMs += (expected - moved) * 1000 }
                if moved - expected > 0.010 { clockJumps += 1 }
                let n = clockHiccups
                statsLock.unlock()
                // The first 40: exactly what the sound side looked like when the clock held back.
                if hiccup && n <= 40 {
                    lock.lock(); let qa = audioQ.count, aheadA = lastQueuedAudio - m, dry = audioWaiting; lock.unlock()
                    onNote?(String(format: "clock held back %.0f ms at %.2f s · sound queued %d buffers (%.1f s) · renderer wants more %@ · feeder idle %@ · renderer %@",
                                   (expected - moved) * 1000, m, qa, aheadA,
                                   audioRenderer.isReadyForMoreMediaData ? "yes" : "no", dry ? "yes" : "no",
                                   audioRenderer.status == .rendering ? "rendering" : audioRenderer.status == .failed ? "failed" : "unknown"))
                }
            }
            lastClockSample = (h, m)
        } else {
            lastClockSample = nil
        }
        lock.lock(); let atEnd = eof; let lastMedia = max(lastQueuedVideo, audioStreamIndex >= 0 ? lastQueuedAudio : 0); lock.unlock()
        let ahead = bufferedAhead()
        // Safety net: if a feeder is idle but data is waiting, wake it.
        lock.lock()
        let kickVideo = videoWaiting && !videoQ.isEmpty, kickAudio = audioWaiting && !audioQ.isEmpty
        if kickVideo { videoWaiting = false }
        if kickAudio { audioWaiting = false }
        lock.unlock()
        if kickVideo { requestVideo() }
        if kickAudio { requestAudio() }

        // The decoder was suspended or lost its place (not just from going to the background): restart it here.
        if layer.requiresFlushToResumeDecoding, layer.status != .failed, case .playing = phase {
            restartVideo("decoder needed a restart")
            return
        }
        // Apple's decoder refused the video (e.g. a Dolby Vision file this device can't decode): mpv takes over.
        if layer.status == .failed {
            let code = (layer.error as NSError?)?.code ?? 0
            if code == -11847 {   // interrupted by the app going to the background; handled on return…
                #if os(iOS)
                // …unless the video is floating: then it has to come back now, or the little window stays black.
                if pipActive { restartVideo("interrupted while floating") }
                #endif
                return
            }
            let t = time
            clock?.invalidate(); clock = nil
            onEnd?(.fallback(t))
            return
        }
        // Dolby audio passthrough rejected: decode it here instead.
        if audioRenderer.status == .failed && !passthroughFailed {
            passthroughFailed = true
            lock.lock(); noPassthrough = true; reopenAudio = true; lock.unlock()
            seek(to: time)
            return
        }

        switch phase {
        case .starting(var at):
            lock.lock(); let snapped = snappedTo; snappedTo = nil; lock.unlock()
            if let snapped {
                at = snapped
                phase = .starting(snapped)
                sync.setRate(0, time: CMTime(seconds: snapped, preferredTimescale: 90_000))
            }
            // Start as soon as it's safe: half a second of video is enough when it's arriving at least 2.5x faster
            // than it plays (home network, good connection); otherwise build up 1.5 seconds first.
            let waited = max(0.05, CACurrentMediaTime() - startWall)
            let fastLink = ahead >= 0.5 && ahead / waited >= 2.5
            // Wait until Apple's sound renderer has enough to start cleanly; otherwise the clock sits still for a
            // quarter of a second after starting and the picture freezes (seen at every start, seek and resume).
            // Never wait more than 1.5 s extra for it.
            let soundReady = audioStreamIndex < 0 || audioRenderer.hasSufficientMediaDataForReliablePlaybackStart
                || waited > 1.5 + (fastLink ? 0.5 : 1.5)
            let pictureReady = atEnd || waited > 5 || pictureReadyToStart()
            if (fastLink || ahead >= 1.5 || atEnd) && soundReady && pictureReady {
                if waited > 0.6 { onNote?(String(format: "started after %.2f s (sound %.2f s ahead, picture %.2f s ahead)", waited, ahead, pictureAhead())) }
                phase = .playing
                if userPaused { sync.setRate(0, time: CMTime(seconds: at, preferredTimescale: 90_000)) }
                else { startClock(at: at) }
                #if os(tvOS)
                resetVideoOffset()
                lastCentring = 0
                #endif
                if !startedOnce { startedOnce = true }
                onPlaybackRestart?()
            }
        case .playing:
            #if os(tvOS)
            keepFramesCentred()
            #endif
            // Only when Huefin decodes the pictures itself (that's where a late picture becomes a burst).
            statsLock.lock(); let decoded = decodesPictures; statsLock.unlock()
            let pic = decoded ? pictureAhead() : 1
            if !atEnd && (ahead < 0.25 || pic < 0.04) && !userPaused {
                statsLock.lock(); stallCount += 1; statsLock.unlock()
                onNote?(String(format: "stalled at %.1f s (%.2f s buffered, picture %.2f s ahead)", time, ahead, pic))
                phase = .buffering
                startWall = CACurrentMediaTime()
                sync.rate = 0
            } else if atEnd && time >= lastMedia - 0.15 {
                phase = .ended
                sync.rate = 0
                onEnd?(.finished)
            }
        case .buffering:
            // Resume after a stall once there's a safe cushion: 1 s when data is pouring in again, 2.5 s otherwise.
            let waited = max(0.05, CACurrentMediaTime() - startWall)
            let soundReady = audioStreamIndex < 0 || audioRenderer.hasSufficientMediaDataForReliablePlaybackStart || waited > 3
            let pictureReady = atEnd || waited > 5 || pictureReadyToStart()
            if (ahead >= 2.5 || atEnd || (ahead >= 1 && ahead / waited >= 2.5)) && soundReady && pictureReady {
                phase = .playing
                if !userPaused { startClock(at: sync.currentTime().seconds) }
            }
        case .idle, .ended:
            break
        }
    }

    @objc private func foreground() {
        if layer.requiresFlushToResumeDecoding || layer.status == .failed {
            seek(to: time)
        }
    }

    // MARK: - Controls

    func play() {
        userPaused = false
        if case .playing = phase { startClock(at: sync.currentTime().seconds) }
        #if os(iOS)
        pipController?.invalidatePlaybackState()
        #endif
    }
    func pause() {
        userPaused = true
        sync.rate = 0
        #if os(iOS)
        pipController?.invalidatePlaybackState()
        #endif
    }
    func seek(to seconds: Double) {
        let s = max(0, durationSeconds > 0 ? min(seconds, durationSeconds - 0.5) : seconds)
        // Long jumps (scrubbing) snap to the nearest keyframe for speed; short skips land exactly.
        let snap = abs(s - time) > 30
        lock.lock(); pendingSeek = (s, snap); snappedTo = nil; eof = false; lock.unlock()
        statsLock.lock(); seekInFlight = true; statsLock.unlock()
        startWall = CACurrentMediaTime()
        sync.setRate(0, time: CMTime(seconds: s, preferredTimescale: 90_000))
        phase = .starting(s)
    }

    var time: Double { let t = sync.currentTime().seconds; return t.isFinite ? max(0, t) : 0 }
    var duration: Double { durationSeconds }
    var isPaused: Bool { userPaused }
    var isPlaying: Bool { if case .playing = phase { return !userPaused } else { return false } }
    var speed: Double {
        get { Double(rate) }
        set { rate = Float(newValue); if isPlaying { sync.rate = rate } }
    }
    var volume: Double {
        get { Double(audioRenderer.volume) * 100 }
        set { audioRenderer.volume = Float(min(100, max(0, newValue)) / 100) }
    }

    func tracks(_ type: String) -> [EngineTrack] {
        lock.lock(); defer { lock.unlock() }
        if type == "audio" {
            return trackList.audio.map { EngineTrack(id: $0.id, name: $0.name, selected: $0.id == audioStreamIndex) }
        }
        let all = trackList.subs + externalSubs.map { EngineTrack(id: $0.id, name: $0.name, selected: false) }
        return all.map { EngineTrack(id: $0.id, name: $0.name, selected: $0.id == subStreamIndex) }
    }
    func selectAudio(_ id: Int32) {
        lock.lock(); let changed = id != audioStreamIndex; audioStreamIndex = id; lock.unlock()
        if changed { seek(to: time) }   // reopens the audio at the same moment
    }
    func selectSubtitle(_ id: Int32) {
        lock.lock(); let changed = id != subStreamIndex; subStreamIndex = id; let haveCues = cues[id]?.isEmpty == false; lock.unlock()
        // Embedded subtitles are read as the file plays; jump back a moment so the current line appears now.
        if changed && id >= 0 && id < 1000 && !haveCues { seek(to: time) }
    }

    var overlaySubtitle: EngineSubtitle? { subtitle(at: time - subtitleDelay) }

    /// The subtitle showing at a moment of the video (seconds, after the timing nudge). Safe from any thread.
    func subtitle(at t: Double) -> EngineSubtitle? {
        lock.lock()
        let track = subStreamIndex, size = videoPixels
        #if canImport(Libass)
        let a = ass
        #endif
        let list = cues[track]
        lock.unlock()
        guard track >= 0 else { return nil }
        #if canImport(Libass)
        // Styled subtitles, drawn exactly as the release intended.
        if let a, a.has(track) {
            guard let (img, rect) = a.render(track, atMs: Int64(t * 1000), videoWidth: size.w > 0 ? size.w : 1920,
                                             videoHeight: size.h > 0 ? size.h : 1080) else { return nil }
            return .image(img, rect)
        }
        #endif
        return list?.last(where: { $0.start <= t && t < $0.end })?.content
    }

    var pictureDescription: String {
        let out: String
        #if os(tvOS)
        out = hdrLabel.hasPrefix("Dolby Vision") ? "Dolby Vision mode" : hdrLabel == "SDR" ? "SDR" : "HDR mode"
        #else
        out = hdrLabel == "SDR" ? "SDR" : "HDR screen"
        #endif
        return "\(hdrLabel) → \(out) · Apple decoder" + (upscaleLabel.map { " · \($0)" } ?? "") + (audioLabel.isEmpty ? "" : " · \(audioLabel)")
            + (startTimings.isEmpty ? "" : " · \(startTimings)")
    }

    // MARK: - Apple TV display mode

    #if os(tvOS)
    var displaySignature: String { hdrLabel + "@" + String(frameRate) }

    /// With the real format description, the TV switches into Dolby Vision (or HDR10/HLG) and the film's frame rate.
    /// The video's frame rate, for the Apple TV's "match frame rate" check.
    var videoFrameRate: Float { frameRate }

    @MainActor func matchDisplay(in window: UIWindow?) -> Bool {
        guard let manager = window?.avDisplayManager, manager.isDisplayCriteriaMatchingEnabled, let videoFormat else {
            onNote?("TV mode not switched: Match Content is \(window?.avDisplayManager.isDisplayCriteriaMatchingEnabled == true ? "on" : "off") in the Apple TV's settings")
            return false
        }
        onNote?(String(format: "TV asked for %.3f fps · %@", frameRate, hdrLabel))
        manager.preferredDisplayCriteria = AVDisplayCriteria(refreshRate: frameRate, formatDescription: videoFormat)
        return true
    }
    #endif

    // MARK: - Subtitles

    func addSubtitle(_ url: URL, title: String, lang: String?) {
        if currentURL == nil { pendingExternal.append((url, title, lang)); return }
        loadExternalSubtitle(url, title: title, lang: lang)
    }

    /// Subtitle files next to the video on the server: read whole (they're small) and decoded up front.
    private func loadExternalSubtitle(_ url: URL, title: String, lang: String?) {
        lock.lock(); let id = Int32(1000 + externalSubs.count); externalSubs.append((id, title)); lock.unlock()
        subQueue.async { [weak self] in
            var fmt: UnsafeMutablePointer<AVFormatContext>? = nil
            var opts: OpaquePointer? = nil
            NativeCore.addTrustedRoots(&opts)
            let opened = avformat_open_input(&fmt, url.absoluteString, nil, &opts)
            av_dict_free(&opts)
            guard opened >= 0, let ctx = fmt else { return }
            defer { var c: UnsafeMutablePointer<AVFormatContext>? = ctx; avformat_close_input(&c) }
            avformat_find_stream_info(ctx, nil)
            guard ctx.pointee.nb_streams > 0, let st = ctx.pointee.streams[0], let dec = Self.openDecoder(st) else { return }
            #if canImport(Libass)
            // A styled .ass/.ssa file: hand the whole file to libass as well (plain text stays as a fallback).
            let codec = st.pointee.codecpar.pointee.codec_id
            if codec == AV_CODEC_ID_ASS || codec == AV_CODEC_ID_SSA, let data = try? Data(contentsOf: url), let self {
                self.lock.lock()
                if self.ass == nil { self.ass = AssRenderer() }
                let a = self.ass
                self.lock.unlock()
                a?.addFile(id, data: data)
            }
            #endif
            defer { var p: UnsafeMutablePointer<AVCodecContext>? = dec; avcodec_free_context(&p) }
            let pkt = av_packet_alloc()
            defer { var p = pkt; av_packet_free(&p) }
            while av_read_frame(ctx, pkt) >= 0 {
                if let p = pkt { self?.decodeSubtitle(dec, packet: p, tb: st.pointee.time_base, track: id, videoSize: (0, 0)) }
                av_packet_unref(pkt)
            }
        }
    }

    fileprivate static func openDecoder(_ st: UnsafeMutablePointer<AVStream>) -> UnsafeMutablePointer<AVCodecContext>? {
        guard let par = st.pointee.codecpar, let codec = avcodec_find_decoder(par.pointee.codec_id),
              let c = avcodec_alloc_context3(codec) else { return nil }
        var ctx: UnsafeMutablePointer<AVCodecContext>? = c
        guard avcodec_parameters_to_context(c, par) >= 0 else { avcodec_free_context(&ctx); return nil }
        c.pointee.pkt_timebase = st.pointee.time_base
        guard avcodec_open2(c, codec, nil) >= 0 else { avcodec_free_context(&ctx); return nil }
        return c
    }

    private func decodeSubtitle(_ dec: UnsafeMutablePointer<AVCodecContext>, packet p: UnsafeMutablePointer<AVPacket>,
                                tb: AVRational, track: Int32, videoSize: (Int, Int)) {
        var sub = AVSubtitle()
        var got: Int32 = 0
        guard avcodec_decode_subtitle2(dec, &sub, &got, p) >= 0, got != 0 else { return }
        defer { avsubtitle_free(&sub) }
        let base = p.pointee.pts != AV_NOPTS ? Self.cmTime(p.pointee.pts, tb).seconds : (sub.pts != AV_NOPTS ? Double(sub.pts) / 1_000_000 : 0)
        let start = base + Double(sub.start_display_time) / 1000
        var end: Double
        if sub.end_display_time > sub.start_display_time { end = base + Double(sub.end_display_time) / 1000 }
        else if p.pointee.duration > 0 { end = base + Self.cmTime(p.pointee.duration, tb).seconds }
        else { end = .infinity }   // picture subtitles: shown until the next one clears it

        var content: EngineSubtitle?
        if sub.num_rects > 0, let rects = sub.rects {
            var lines: [String] = []
            var image: (CGImage, CGRect)?
            for i in 0..<Int(sub.num_rects) {
                guard let r = rects[i]?.pointee else { continue }
                if r.type == SUBTITLE_BITMAP {
                    let w = videoSize.0 > 0 ? videoSize.0 : Int(dec.pointee.width), h = videoSize.1 > 0 ? videoSize.1 : Int(dec.pointee.height)
                    if image == nil, let img = Self.bitmap(r), w > 0, h > 0 {
                        image = (img, CGRect(x: Double(r.x) / Double(w), y: Double(r.y) / Double(h),
                                             width: Double(r.w) / Double(w), height: Double(r.h) / Double(h)))
                    }
                } else if let ass = r.ass {
                    lines.append(Self.plainText(fromASS: String(cString: ass)))
                } else if let text = r.text {
                    lines.append(String(cString: text))
                }
            }
            if let image { content = .image(image.0, image.1) }
            else if !lines.isEmpty { content = .text(lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        lock.lock()
        var list = cues[track] ?? []
        // A new subtitle (or an empty "clear") ends a picture subtitle that had no set end.
        if let last = list.indices.last, list[last].end == .infinity, list[last].start <= start { list[last].end = start }
        var empty = content == nil
        if case .text(let s)? = content, s.isEmpty { empty = true }
        if !empty, let content {
            if let i = list.firstIndex(where: { abs($0.start - start) < 0.001 }) { list[i] = Cue(start: start, end: end, content: content) }
            else { list.append(Cue(start: start, end: end, content: content)); list.sort { $0.start < $1.start } }
        }
        if list.count > 4000 { list.removeFirst(list.count - 4000) }
        cues[track] = list
        lock.unlock()
    }

    /// "ReadOrder,Layer,Style,Name,MarginL,MarginR,MarginV,Effect,Text" → the text, without styling tags.
    private static func plainText(fromASS line: String) -> String {
        let parts = line.split(separator: ",", maxSplits: 8, omittingEmptySubsequences: false)
        var text = parts.count == 9 ? String(parts[8]) : line
        while let open = text.range(of: "{"), let close = text.range(of: "}", range: open.upperBound..<text.endIndex) {
            text.removeSubrange(open.lowerBound..<close.upperBound)
        }
        return text.replacingOccurrences(of: "\\N", with: "\n").replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\h", with: " ")
    }

    /// A palette subtitle picture (PGS / DVD) as an RGBA image.
    private static func bitmap(_ r: AVSubtitleRect) -> CGImage? {
        guard r.w > 0, r.h > 0, let idx = r.data.0, let pal = r.data.1 else { return nil }
        let w = Int(r.w), h = Int(r.h), stride = Int(r.linesize.0)
        let palette = UnsafeRawPointer(pal).assumingMemoryBound(to: UInt32.self)
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let argb = palette[Int(idx[y * stride + x])]
                let a = UInt8((argb >> 24) & 0xFF)
                let o = (y * w + x) * 4
                // Premultiplied RGBA.
                rgba[o] = UInt8((UInt32((argb >> 16) & 0xFF) * UInt32(a)) / 255)
                rgba[o + 1] = UInt8((UInt32((argb >> 8) & 0xFF) * UInt32(a)) / 255)
                rgba[o + 2] = UInt8((UInt32(argb & 0xFF) * UInt32(a)) / 255)
                rgba[o + 3] = a
            }
        }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func trackName(_ st: UnsafeMutablePointer<AVStream>, audio: Bool) -> String {
        func tag(_ k: String) -> String? {
            guard let e = av_dict_get(st.pointee.metadata, k, nil, 0), let v = e.pointee.value else { return nil }
            let s = String(cString: v); return s.isEmpty ? nil : s
        }
        var parts: [String] = []
        if let t = tag("title") { parts.append(t) }
        if let l = tag("language"), l != "und" { parts.append(Locale.current.localizedString(forLanguageCode: l) ?? l) }
        if let par = st.pointee.codecpar, let name = avcodec_get_name(par.pointee.codec_id) {
            parts.append(String(cString: name).uppercased().replacingOccurrences(of: "HDMV_PGS_SUBTITLE", with: "PGS")
                .replacingOccurrences(of: "SUBRIP", with: "SRT").replacingOccurrences(of: "DCA", with: "DTS"))
            if audio {
                let ch = Int(par.pointee.ch_layout.nb_channels)
                parts.append([1: "Mono", 2: "Stereo", 6: "5.1", 8: "7.1"][ch] ?? "\(ch)ch")
            }
        }
        if st.pointee.disposition & AV_DISPOSITION_FORCED != 0 { parts.append("Forced") }
        var seen = Set<String>()
        return parts.filter { seen.insert($0).inserted }.joined(separator: " · ")
    }
}

// MARK: - iPhone / iPad Picture in Picture

#if os(iOS)
extension NativeCore: AVPictureInPictureSampleBufferPlaybackDelegate, AVPictureInPictureControllerDelegate {
    /// Picture in Picture straight from the engine's own layer (no hand-off to another player).
    func makePiPController() -> AVPictureInPictureController? {
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return nil }
        // One controller per picture: a second one on the same layer fought the first when leaving the app (iOS
        // floated the old one, black, and closed the real one).
        if let pipController { return pipController }
        let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: layer, playbackDelegate: self)
        let c = AVPictureInPictureController(contentSource: source)
        c.canStartPictureInPictureAutomaticallyFromInline = true
        c.delegate = self
        pipController = c
        // The controller calls back into this core; keep the core alive for as long as the controller exists (a
        // controller kept around after a switch of core called into a freed one and crashed the app).
        objc_setAssociatedObject(c, &NativeCore.pipOwnerKey, self, .OBJC_ASSOCIATION_RETAIN)
        return c
    }

    // Huefin Sharp enlarges pictures on the GPU with its own decoder, and iOS stops both the moment the app goes to
    // the background: the little window went black after swiping home. While floating, Apple's decoder (which is
    // allowed to keep going for Picture in Picture) shows the video instead; Sharp comes back afterwards.
    nonisolated(unsafe) static var pipOwnerKey: UInt8 = 0
    /// Notes on going to the background and coming back (what the picture side is doing), for reports.
    func watchBackground() {
        bgTokens.append(NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.onNote?("app went to the background · PiP active \(self.pipActive) · " + self.pipState() + " · old PiP windows: " + MainActor.assumeIsolated { PiPGraveyard.summary + " · Apple-player PiP floating \(PiPSession.shared.isFloating)" })
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
                guard let self, UIApplication.shared.applicationState == .background, self.currentURL != nil else { return }
                self.onNote?("10 s in the background · PiP active \(self.pipActive) · " + self.pipState())
            }
        })
        bgTokens.append(NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.onNote?("back in the app · " + self.pipState())
        })
    }
    func pictureInPictureControllerWillStartPictureInPicture(_ c: AVPictureInPictureController) {
        DispatchQueue.main.async { self.pipActive = true; self.onNote?("Picture in Picture starting"); self.parkSharp(); self.startPaintingSubtitles() }
    }
    func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) {
        DispatchQueue.main.async {
            self.onNote?("Picture in Picture floating · \(self.pipState())")
            // What the picture side looks like a little later (by then you've usually gone home), for reports.
            for delay in [3.0, 10.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, self.pipActive else { return }
                    self.onNote?(String(format: "Picture in Picture after %.0f s · ", delay) + self.pipState())
                }
            }
        }
    }
    /// Everything about the picture that matters for a black little window.
    func pipState() -> String {
        let app: String = switch UIApplication.shared.applicationState { case .active: "in front"; case .inactive: "inactive"; default: "background" }
        let st: String = switch layer.status { case .rendering: "rendering"; case .failed: "failed"; default: "unknown" }
        let err = (layer.error as NSError?).map { " \($0.domain) \($0.code)" } ?? ""
        lock.lock(); let q = videoQ.count; lock.unlock()
        let (handed, late, _) = frameStats
        return "app \(app) · layer \(st)\(err) · needs flush \(layer.requiresFlushToResumeDecoding) · wants more \(layer.isReadyForMoreMediaData)"
            + " · queued \(q) · handed \(handed) late \(late) · clock \(String(format: "%.1f", time)) rate \(sync.rate)"
            + " · in window \(view.window != nil) hidden \(view.isHidden || view.superview?.isHidden == true) size \(Int(view.bounds.width))x\(Int(view.bounds.height))"
            + " · Sharp \(decodesPictures ? "on" : "off")"
    }
    func pictureInPictureControllerWillStopPictureInPicture(_ c: AVPictureInPictureController) {
        // Remember whether it was playing: iOS pauses it on the way back into the app, and it should carry on.
        let wasPlaying = !userPaused
        DispatchQueue.main.async { self.playingWhenPiPStopped = wasPlaying }
        DispatchQueue.main.async {
            self.onNote?("Picture in Picture stopping · app \(UIApplication.shared.applicationState == .active ? "in front" : UIApplication.shared.applicationState == .background ? "background" : "inactive") · suspended \(c.isPictureInPictureSuspended) · possible \(c.isPictureInPicturePossible)")
        }
    }
    func pictureInPictureController(_ c: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        // The full-screen player never went away: the video slides straight back into it.
        DispatchQueue.main.async { self.onNote?("Picture in Picture: back to full screen") }
        completionHandler(true)
    }
    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        DispatchQueue.main.async {
            self.pipActive = false; self.onNote?("Picture in Picture ended"); self.stopPaintingSubtitles(); self.unparkSharp()
            if self.playingWhenPiPStopped, self.userPaused, UIApplication.shared.applicationState != .background {
                self.onNote?("carrying on playing after Picture in Picture")
                self.play()
            }
            self.playingWhenPiPStopped = false
        }
    }
    func pictureInPictureController(_ c: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        DispatchQueue.main.async { self.pipActive = false; self.onNote?("Picture in Picture couldn't start: \(error.localizedDescription)"); self.stopPaintingSubtitles(); self.unparkSharp() }
    }
    /// The little window shows only the video: with subtitles on, paint them into the pictures while it floats.
    private func startPaintingSubtitles() {
        lock.lock(); let track = subStreamIndex; lock.unlock()
        guard track >= 0, let format = videoFormat else { return }
        // Dolby Vision without an HDR10/SDR base (profile 5) only has the right colours through Apple's decoder.
        if hdrLabel.hasPrefix("Dolby Vision"), hdrLabel.hasSuffix(".0") {
            onNote?("Picture in Picture: subtitles can't be painted into this Dolby Vision video"); return
        }
        guard let b = PiPSubtitleBurner(format: format, subtitleAt: { [weak self] t in
            guard let self else { return nil }
            return self.subtitle(at: t - self.subtitleDelay)
        }) else { onNote?("Picture in Picture: couldn't start painting the subtitles in"); return }
        b.onGiveUp = { [weak self] in
            DispatchQueue.main.async { self?.stopPaintingSubtitles(reason: "this device couldn't keep up") }
        }
        videoFeed.sync { burner = b }
        onNote?("Picture in Picture: Huefin paints the subtitles into the picture")
        seek(to: time)   // start again from the nearest keyframe, through the painter
    }
    private func stopPaintingSubtitles(reason: String? = nil) {
        var had = false
        videoFeed.sync { had = burner != nil; burner = nil }
        guard had else { return }
        onNote?("Picture in Picture: subtitle painting stopped" + (reason.map { " (\($0))" } ?? ""))
        seek(to: time)   // back to Apple's decoder from the nearest keyframe
    }
    private func parkSharp() {
        guard rebuildSharp != nil, !sharpParked else { return }
        var had = false
        videoFeed.sync { had = upscaler != nil; upscaler = nil }
        guard had else { return }
        sharpParked = true
        statsLock.lock(); decodesPictures = false; statsLock.unlock()
        onNote?("Picture in Picture: Apple's decoder shows the video while it floats (Huefin Sharp paused)")
        seek(to: time)
    }
    private func unparkSharp() {
        guard sharpParked else { return }
        sharpParked = false
        guard UIApplication.shared.applicationState != .background, let up = rebuildSharp?() else { return }
        videoFeed.sync { upscaler = up }
        statsLock.lock(); decodesPictures = true; statsLock.unlock()
        onNote?("Picture in Picture ended: Huefin Sharp back on")
        seek(to: time)
    }
    func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying playing: Bool) {
        DispatchQueue.main.async {
            self.onNote?("Picture in Picture asked to \(playing ? "play" : "pause") · app \(UIApplication.shared.applicationState == .active ? "in front" : UIApplication.shared.applicationState == .background ? "background" : "inactive")")
            playing ? self.play() : self.pause()
            c.invalidatePlaybackState()
        }
    }
    func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .zero, duration: CMTime(seconds: max(durationSeconds, 1), preferredTimescale: 600))
    }
    func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool { userPaused }
    func pictureInPictureController(_ c: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
    func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion: @escaping () -> Void) {
        DispatchQueue.main.async { self.seek(to: self.time + skipInterval.seconds); completion() }
    }
}
#endif

// MARK: - Audio

/// One audio track on its way to Apple's audio renderer.
/// Dolby Digital / Dolby Digital Plus (incl. Atmos) go untouched; everything else is decoded to float PCM.
private final class AudioPipe {
    let label: String
    private var passthrough: CMAudioFormatDescription?
    private var dec: UnsafeMutablePointer<AVCodecContext>?
    private var swr: OpaquePointer?
    private var pcmFormat: CMAudioFormatDescription?
    private var pcmChannels: Int32 = 0
    private var pcmRate: Int32 = 0
    private var lastInChannels: Int32 = 0
    private let frame = av_frame_alloc()

    /// Added to every sound timestamp (audio sync).
    private let delay: Double
    /// Night mode: stereo mix with dialogue up front, plus a compressor.
    private let night: Bool
    private var compressor = NightCompressor()
    /// Where the next decoded sound should start, in samples. Containers like MKV store times rounded to the
    /// millisecond while an AAC frame lasts 21.33 ms, so trusting each frame's own time leaves tiny overlaps and
    /// gaps between frames, which the speakers play as crackles. Frames that land within 40 ms of where the
    /// previous one ended are placed exactly there instead, so the sound is seamless.
    private var nextSample: Int64?
    /// Decoded sound waiting to be handed over. Some formats (Dolby TrueHD: 40 samples a frame, 1,200 frames a
    /// second) come in pieces far too small for the speakers' queue, so pieces are gathered into ~20 ms blocks.
    private var pending = Data()
    private var pendingStart: Int64 = 0
    private var pendingFrames = 0
    private var pendingFormat: CMAudioFormatDescription?
    private var pendingRate: Int32 = 48_000

    init?(stream st: UnsafeMutablePointer<AVStream>, allowPassthrough: Bool, delay: Double = 0, night: Bool = false) {
        self.delay = delay
        self.night = night
        guard let par = st.pointee.codecpar?.pointee else { return nil }
        let id = par.codec_id
        let ch = par.ch_layout.nb_channels
        if allowPassthrough && (id == AV_CODEC_ID_EAC3 || id == AV_CODEC_ID_AC3) && par.sample_rate > 0 {
            var asbd = AudioStreamBasicDescription(mSampleRate: Float64(par.sample_rate),
                                                   mFormatID: id == AV_CODEC_ID_EAC3 ? kAudioFormatEnhancedAC3 : kAudioFormatAC3,
                                                   mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: 1536, mBytesPerFrame: 0,
                                                   mChannelsPerFrame: UInt32(max(ch, 2)), mBitsPerChannel: 0, mReserved: 0)
            var fd: CMAudioFormatDescription?
            if CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: 0, layout: nil,
                                              magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &fd) == noErr {
                passthrough = fd
            }
        }
        if passthrough == nil {
            dec = NativeCore.openDecoder(st)
            if dec == nil { return nil }
        }
        let name = String(cString: avcodec_get_name(id)).uppercased().replacingOccurrences(of: "DCA", with: "DTS")
        label = passthrough != nil ? "\(name) untouched"
            : night ? "\(name) → night mode (stereo, dialogue boosted)"
            : "\(name) → PCM \(ch == 8 ? "7.1" : ch == 6 ? "5.1" : "\(ch)ch")"
    }

    func flush() {
        if let dec { avcodec_flush_buffers(dec) }
        nextSample = nil
        pending.removeAll(keepingCapacity: true); pendingFrames = 0; pendingFormat = nil
    }

    /// Hands over the gathered sound as one sample buffer.
    private func takePending() -> CMSampleBuffer? {
        guard pendingFrames > 0, let fd = pendingFormat else { return nil }
        defer { pending.removeAll(keepingCapacity: true); pendingFrames = 0 }
        let count = pending.count
        let bb: CMBlockBuffer? = pending.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return nil }
            return NativeCore.block(UnsafeMutableRawPointer(mutating: base).assumingMemoryBound(to: UInt8.self), count)
        }
        guard let bb else { return nil }
        let pts = CMTime(value: pendingStart + Int64((delay * Double(pendingRate)).rounded()), timescale: pendingRate)
        var sb: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: kCFAllocatorDefault, dataBuffer: bb, formatDescription: fd,
                                                             sampleCount: CMItemCount(pendingFrames), presentationTimeStamp: pts,
                                                             packetDescriptions: nil, sampleBufferOut: &sb)
        return sb
    }

    func close() {
        var d = dec; avcodec_free_context(&d); dec = nil
        if swr != nil { swr_free(&swr) }
        var f = frame; av_frame_free(&f)
    }

    func samples(for p: UnsafeMutablePointer<AVPacket>, tb: AVRational, dropBefore: Double) -> [CMSampleBuffer] {
        if let fd = passthrough {
            let pts = p.pointee.pts != AV_NOPTS
                ? CMTimeAdd(CMTimeMake(value: p.pointee.pts * Int64(tb.num), timescale: tb.den), CMTime(seconds: delay, preferredTimescale: 90_000))
                : .invalid
            let dur = Double(p.pointee.duration) * Double(tb.num) / Double(tb.den)
            if pts.isValid && pts.seconds + dur < dropBefore { return [] }
            guard let data = p.pointee.data, let bb = NativeCore.block(data, Int(p.pointee.size)) else { return [] }
            var desc = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(p.pointee.size))
            var sb: CMSampleBuffer?
            CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: kCFAllocatorDefault, dataBuffer: bb, formatDescription: fd,
                                                                 sampleCount: 1, presentationTimeStamp: pts, packetDescriptions: &desc,
                                                                 sampleBufferOut: &sb)
            return sb.map { [$0] } ?? []
        }
        guard let dec, let frame, avcodec_send_packet(dec, p) >= 0 else { return [] }
        var out: [CMSampleBuffer] = []
        while avcodec_receive_frame(dec, frame) >= 0 {
            defer { av_frame_unref(frame) }
            let n = frame.pointee.nb_samples
            guard n > 0 else { continue }
            let ts = frame.pointee.best_effort_timestamp != AV_NOPTS ? frame.pointee.best_effort_timestamp : frame.pointee.pts
            let start = ts != AV_NOPTS ? Double(ts) * Double(tb.num) / Double(tb.den) : .nan
            let rate = frame.pointee.sample_rate
            if start.isFinite && start + Double(n) / Double(rate) < dropBefore { continue }
            guard prepare(frame.pointee), let swr, let fd = pcmFormat else { continue }
            let ch = Int(pcmChannels)
            let bytes = Int(n) * ch * 4
            let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: bytes)
            defer { buf.deallocate() }
            var outPtrs: [UnsafeMutablePointer<UInt8>?] = [buf]
            let inPtrs = UnsafeRawPointer(frame.pointee.extended_data).assumingMemoryBound(to: UnsafePointer<UInt8>?.self)
            let got = outPtrs.withUnsafeMutableBufferPointer { o in swr_convert(swr, o.baseAddress, n, inPtrs, n) }
            guard got > 0 else { continue }
            if night {
                buf.withMemoryRebound(to: Float.self, capacity: Int(got) * ch) { compressor.process($0, frames: Int(got), channels: ch, rate: Double(rate)) }
            }
            var at: Int64? = start.isFinite ? Int64((start * Double(rate)).rounded()) : nil
            if let expected = nextSample, at == nil || abs(at! - expected) < Int64(rate) / 25 { at = expected }
            guard let first = at else { continue }
            // A jump in time or a change of format ends the current block.
            if pendingFrames > 0 && (first != pendingStart + Int64(pendingFrames) || pendingFormat !== fd || pendingRate != rate) {
                if let sb = takePending() { out.append(sb) }
            }
            if pendingFrames == 0 { pendingStart = first; pendingFormat = fd; pendingRate = rate }
            pending.append(buf, count: Int(got) * ch * 4)
            pendingFrames += Int(got)
            nextSample = first + Int64(got)
            if pendingFrames >= Int(rate) / 50, let sb = takePending() { out.append(sb) }
        }
        return out
    }

    /// Sets up the converter and the PCM description (with the right speaker positions) for this frame's layout.
    private func prepare(_ f: AVFrame) -> Bool {
        let inCh = f.ch_layout.nb_channels
        let outCh: Int32 = night && inCh > 2 ? 2 : inCh
        if swr != nil && outCh == pcmChannels && f.sample_rate == pcmRate && inCh == lastInChannels { return true }
        lastInChannels = inCh
        if swr != nil { swr_free(&swr) }
        var inLayout = f.ch_layout
        var outLayout = AVChannelLayout()
        // Night mode mixes surround down to stereo with the centre (dialogue) channel at full level.
        let downmix = night && f.ch_layout.nb_channels > 2
        if downmix { av_channel_layout_default(&outLayout, 2) } else { av_channel_layout_copy(&outLayout, &inLayout) }
        defer { av_channel_layout_uninit(&outLayout) }
        let inFormat = AVSampleFormat(rawValue: f.format)
        guard swr_alloc_set_opts2(&swr, &outLayout, AV_SAMPLE_FMT_FLT, f.sample_rate, &inLayout, inFormat, f.sample_rate, 0, nil) >= 0
        else { return false }
        if downmix, let sw = swr {
            let o = UnsafeMutableRawPointer(sw)
            av_opt_set_double(o, "center_mix_level", 1.0, 0)      // voices: full level (default −3 dB)
            av_opt_set_double(o, "surround_mix_level", 0.5, 0)    // effects and music around: −6 dB
            av_opt_set_double(o, "lfe_mix_level", 0, 0)           // no rumble from the sub channel
        }
        guard swr_init(swr) >= 0 else { return false }
        let ch = outLayout.nb_channels
        pcmChannels = ch; pcmRate = f.sample_rate

        var asbd = AudioStreamBasicDescription(mSampleRate: Float64(f.sample_rate), mFormatID: kAudioFormatLinearPCM,
                                               mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                               mBytesPerPacket: UInt32(4 * ch), mFramesPerPacket: 1, mBytesPerFrame: UInt32(4 * ch),
                                               mChannelsPerFrame: UInt32(ch), mBitsPerChannel: 32, mReserved: 0)
        // Speaker positions, one per channel in FFmpeg's order.
        let n = Int(max(ch, 1))
        let size = MemoryLayout<AudioChannelLayout>.size + (n - 1) * MemoryLayout<AudioChannelDescription>.stride
        let raw = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: MemoryLayout<AudioChannelLayout>.alignment)
        defer { raw.deallocate() }
        raw.initializeMemory(as: UInt8.self, repeating: 0, count: size)
        let layout = raw.assumingMemoryBound(to: AudioChannelLayout.self)
        var layoutSize = MemoryLayout<AudioChannelLayout>.size
        if ch == 1 { layout.pointee.mChannelLayoutTag = kAudioChannelLayoutTag_Mono }
        else if ch == 2 { layout.pointee.mChannelLayoutTag = kAudioChannelLayoutTag_Stereo }
        else {
            layoutSize = size
            layout.pointee.mChannelLayoutTag = kAudioChannelLayoutTag_UseChannelDescriptions
            layout.pointee.mNumberChannelDescriptions = UInt32(n)
            let offset = MemoryLayout<AudioChannelLayout>.offset(of: \.mChannelDescriptions) ?? 12
            let descs = (raw + offset).assumingMemoryBound(to: AudioChannelDescription.self)
            var lay = f.ch_layout
            var chans: [Int32] = []
            for i in 0..<n { chans.append(av_channel_layout_channel_from_index(&lay, UInt32(i)).rawValue) }
            let hasSide = chans.contains(9) || chans.contains(10)
            for (i, c) in chans.enumerated() {
                let label: UInt32
                switch c {
                case 0: label = 1; case 1: label = 2; case 2: label = 3; case 3: label = 4          // L R C LFE
                case 4: label = hasSide ? 33 : 5; case 5: label = hasSide ? 34 : 6                  // back L/R
                case 9: label = 5; case 10: label = 6                                               // side L/R
                case 6: label = 7; case 7: label = 8; case 8: label = 9                             // Lc Rc Cs
                case 11: label = 12; case 12: label = 13; case 13: label = 14; case 14: label = 15
                case 15: label = 16; case 16: label = 17; case 17: label = 18
                default: label = 0
                }
                descs[i] = AudioChannelDescription(mChannelLabel: label, mChannelFlags: [], mCoordinates: (0, 0, 0))
            }
        }
        var fd: CMAudioFormatDescription?
        guard CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: layoutSize, layout: layout,
                                             magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &fd) == noErr
        else { return false }
        pcmFormat = fd
        return true
    }
}

/// Night mode's compressor: quiet speech up, sudden loud moments down, never clipping.
/// A smooth feed-forward compressor (−26 dB threshold, 3:1, 10 ms attack, 250 ms release, +8 dB make-up)
/// followed by a soft ceiling at −1 dBFS. Linked across channels so the stereo image doesn't wander.
private struct NightCompressor {
    private var envelope: Float = 0
    private var gain: Float = 1

    mutating func process(_ x: UnsafeMutablePointer<Float>, frames: Int, channels: Int, rate: Double) {
        guard frames > 0, channels > 0 else { return }
        let attack = Float(exp(-1.0 / (0.010 * rate))), release = Float(exp(-1.0 / (0.250 * rate)))
        let threshold: Float = -26, ratio: Float = 3, makeup: Float = 8, ceiling: Float = 0.89
        for i in 0..<frames {
            var peak: Float = 0
            for c in 0..<channels { peak = max(peak, abs(x[i * channels + c])) }
            envelope = peak > envelope ? attack * envelope + (1 - attack) * peak : release * envelope + (1 - release) * peak
            let level = 20 * log10(max(envelope, 1e-6))
            let over = level - threshold
            let reduce = over > 0 ? over * (1 - 1 / ratio) : 0
            let target = powf(10, (makeup - reduce) / 20)
            gain += (target - gain) * 0.002          // glide, no zipper noise
            for c in 0..<channels {
                var v = x[i * channels + c] * gain
                if abs(v) > ceiling { v = (v > 0 ? 1 : -1) * (ceiling + (1 - ceiling) * tanhf((abs(v) - ceiling) / (1 - ceiling))) }
                x[i * channels + c] = v
            }
        }
    }
}

// MARK: - Self test (used by the engine test suite in CI)

/// What the native engine makes of one file, without playing it: can Apple's decoder show the picture,
/// how long that took, does jumping to the middle work, and can every audio and subtitle track be read.
struct EngineSelfTest: CustomStringConvertible {
    var nativeVideo = false
    var fallbackReason: String?
    var openSeconds = 0.0
    var firstFrameSeconds = 0.0
    var seekOK = false
    var audioTracks = 0, audioDecodable = 0
    var subtitleTracks = 0, subtitleDecodable = 0
    /// Gap between where the first audio and the first video start, in seconds (big gaps drift out of sync).
    var startGap: Double?
    /// Night mode + audio sync on the first audio track (nil = no audio).
    var nightAudioOK: Bool?
    var description: String {
        "native=\(nativeVideo) fallback=\(fallbackReason ?? "-") open=\(String(format: "%.2f", openSeconds))s " +
        "firstFrame=\(String(format: "%.2f", firstFrameSeconds))s seek=\(seekOK) audio=\(audioDecodable)/\(audioTracks) " +
        "subs=\(subtitleDecodable)/\(subtitleTracks) startGap=\(startGap.map { String(format: "%.3f", $0) } ?? "-") night=\(nightAudioOK.map(String.init) ?? "-")"
    }
}

extension NativeCore {
    /// Huefin Sharp check: runs the first couple of seconds of a clip through the upscaler (1080p screen by default:
    /// the CI simulator's GPU is emulated and far too slow for 4K, while real devices take a few milliseconds).
    static func upscaleSelfTest(path: String, screen: CGSize = CGSize(width: 1920, height: 1080)) -> VideoUpscaler.TestResult? {
        var fmt: UnsafeMutablePointer<AVFormatContext>?
        guard avformat_open_input(&fmt, path, nil, nil) >= 0, let ctx = fmt else { return nil }
        defer { var f: UnsafeMutablePointer<AVFormatContext>? = ctx; avformat_close_input(&f) }
        guard avformat_find_stream_info(ctx, nil) >= 0 else { return nil }
        let vi = av_find_best_stream(ctx, AVMEDIA_TYPE_VIDEO, -1, -1, nil, 0)
        guard vi >= 0, let vs = ctx.pointee.streams[Int(vi)], let prepared = prepareVideo(ctx, vs, vi) else { return nil }
        let core: NativeCore = Thread.isMainThread ? NativeCore() : DispatchQueue.main.sync { NativeCore() }
        guard let format = core.makeVideoFormat(vs, config: prepared.config) else { return nil }
        av_seek_frame(ctx, -1, 0, AVSEEK_FLAG_BACKWARD)
        var samples: [CMSampleBuffer] = []
        let pkt = av_packet_alloc()
        defer { var p = pkt; av_packet_free(&p) }
        var budget = 3000
        while samples.count < 60, budget > 0, let p = pkt, av_read_frame(ctx, p) >= 0 {
            defer { av_packet_unref(p) }
            budget -= 1
            guard p.pointee.stream_index == vi else { continue }
            if let sb = core.videoSample(p, tb: vs.pointee.time_base, format: format, hideBefore: -1) { samples.append(sb) }
        }
        return VideoUpscaler.selfTest(format: format, samples: samples, screen: screen)
    }

    static func selfTest(path: String) -> EngineSelfTest {
        var r = EngineSelfTest()
        let t0 = CACurrentMediaTime()
        var fmt: UnsafeMutablePointer<AVFormatContext>?
        guard avformat_open_input(&fmt, path, nil, nil) >= 0, let ctx = fmt else { r.fallbackReason = "couldn't open"; return r }
        defer { var f: UnsafeMutablePointer<AVFormatContext>? = ctx; avformat_close_input(&f) }
        guard avformat_find_stream_info(ctx, nil) >= 0 else { r.fallbackReason = "couldn't read streams"; return r }
        r.openSeconds = CACurrentMediaTime() - t0

        var videoStart: Double?, audioStart: Double?
        for i in 0..<Int(ctx.pointee.nb_streams) {
            guard let st = ctx.pointee.streams[i], let par = st.pointee.codecpar else { continue }
            let tb = st.pointee.time_base
            let start = st.pointee.start_time == Int64.min ? nil : Double(st.pointee.start_time) * Double(tb.num) / Double(max(1, tb.den))
            switch par.pointee.codec_type {
            case AVMEDIA_TYPE_AUDIO:
                r.audioTracks += 1
                if audioStart == nil { audioStart = start }
                if let dec = avcodec_find_decoder(par.pointee.codec_id) {
                    var cc = avcodec_alloc_context3(dec)
                    if let c = cc, avcodec_parameters_to_context(c, par) >= 0, avcodec_open2(c, dec, nil) >= 0 { r.audioDecodable += 1 }
                    avcodec_free_context(&cc)
                }
            case AVMEDIA_TYPE_SUBTITLE:
                r.subtitleTracks += 1
                if avcodec_find_decoder(par.pointee.codec_id) != nil { r.subtitleDecodable += 1 }
            case AVMEDIA_TYPE_VIDEO:
                if videoStart == nil, st.pointee.disposition & AV_DISPOSITION_ATTACHED_PIC == 0 { videoStart = start }
            default: break
            }
        }
        if let v = videoStart, let a = audioStart { r.startGap = abs(v - a) }

        // Night mode and audio sync: the first audio track must still come out as stereo sound, shifted by the delay.
        let ai = av_find_best_stream(ctx, AVMEDIA_TYPE_AUDIO, -1, -1, nil, 0)
        let audioCheckStart = CACurrentMediaTime()
        if ai >= 0, let ast = ctx.pointee.streams[Int(ai)], let pipe = AudioPipe(stream: ast, allowPassthrough: false, delay: 0.5, night: true) {
            r.nightAudioOK = false
            let pkt = av_packet_alloc()
            var budget = 600
            while budget > 0, let p = pkt, av_read_frame(ctx, p) >= 0 {
                defer { av_packet_unref(p) }
                budget -= 1
                guard p.pointee.stream_index == ai, p.pointee.pts != AV_NOPTS else { continue }
                let raw = Double(p.pointee.pts) * Double(ast.pointee.time_base.num) / Double(max(1, ast.pointee.time_base.den))
                let out = pipe.samples(for: p, tb: ast.pointee.time_base, dropBefore: -1)
                guard let first = out.first, let fd = CMSampleBufferGetFormatDescription(first),
                      let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fd)?.pointee else { continue }
                let shifted = CMSampleBufferGetPresentationTimeStamp(first).seconds - raw
                r.nightAudioOK = asbd.mChannelsPerFrame <= 2 && shifted > 0.3 && shifted < 0.8
                break
            }
            var pk = pkt; av_packet_free(&pk)
            pipe.close()
            av_seek_frame(ctx, -1, 0, AVSEEK_FLAG_BACKWARD)
        }
        // The audio check above is a test, not part of starting a video: leave it out of the start time.
        let audioCheck = CACurrentMediaTime() - audioCheckStart

        let vi = av_find_best_stream(ctx, AVMEDIA_TYPE_VIDEO, -1, -1, nil, 0)
        guard vi >= 0, let vs = ctx.pointee.streams[Int(vi)] else { r.fallbackReason = "no video"; return r }
        guard let prepared = prepareVideo(ctx, vs, vi) else { r.fallbackReason = "mpv: no usable decoder setup"; return r }
        // The core owns a view, so it's made on the main thread (making views elsewhere can stall for seconds).
        let core: NativeCore = Thread.isMainThread ? NativeCore() : DispatchQueue.main.sync { NativeCore() }
        guard let format = core.makeVideoFormat(vs, config: prepared.config) else { r.fallbackReason = "mpv: codec or profile"; return r }
        guard decodesFirstFrame(format, keyframe: prepared.keyframe) else { r.fallbackReason = "mpv: Apple's decoder refused the first frame"; return r }
        r.nativeVideo = true
        r.firstFrameSeconds = CACurrentMediaTime() - t0 - audioCheck

        // Jump to the middle and decode the keyframe found there.
        let duration = ctx.pointee.duration
        if duration > 0, av_seek_frame(ctx, -1, duration / 2, AVSEEK_FLAG_BACKWARD) >= 0 {
            let pkt = av_packet_alloc()
            defer { var p = pkt; av_packet_free(&p) }
            var budget = 2000
            while budget > 0, let p = pkt, av_read_frame(ctx, p) >= 0 {
                defer { av_packet_unref(p) }
                budget -= 1
                guard p.pointee.stream_index == vi, p.pointee.flags & AV_PKT_FLAG_KEY != 0, let d = p.pointee.data else { continue }
                r.seekOK = decodesFirstFrame(format, keyframe: Data(bytes: d, count: Int(p.pointee.size)))
                break
            }
        } else {
            r.seekOK = duration <= 0
        }
        return r
    }
}
/// Collects what FFmpeg itself reports while a stream from the server is being opened, so a failed connection says
/// why (refused, TLS handshake, the server's answer) in the problem report instead of only "Input/output error".
enum FFmpegLogCapture {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var lines: [String] = []
    nonisolated(unsafe) private static var depth = 0

    static func start() {
        lock.lock(); defer { lock.unlock() }
        if depth == 0 { lines = [] }
        depth += 1
        av_log_set_callback { _, level, fmt, args in
            guard level <= AV_LOG_WARNING, let fmt, let args else { return }
            var buf = [CChar](repeating: 0, count: 400)
            _ = vsnprintf(&buf, buf.count, fmt, args)
            let line = String(cString: buf).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { return }
            FFmpegLogCapture.add(line)
        }
    }
    private static func add(_ line: String) {
        lock.lock(); defer { lock.unlock() }
        if lines.last != line { lines.append(line) }
        if lines.count > 12 { lines.removeFirst(lines.count - 12) }
    }
    /// Stops collecting and returns the last few distinct messages.
    static func stop() -> String {
        lock.lock(); defer { lock.unlock() }
        depth = max(0, depth - 1)
        // Back to FFmpeg's normal logging.
        if depth == 0 {
            av_log_set_callback { p, level, fmt, args in
                guard let args else { return }
                av_log_default_callback(p, level, fmt, args)
            }
        }
        var seen = Set<String>()
        return lines.filter { seen.insert($0).inserted }.suffix(5).joined(separator: " | ")
    }
}
#endif

/// Packets already read from the file (while checking the first frame, or finding a keyframe after a seek),
/// kept so they're played instead of downloaded a second time.
final class PacketStash {
    private var packets: [UnsafeMutablePointer<AVPacket>] = []
    var isEmpty: Bool { packets.isEmpty }
    func add(_ p: UnsafeMutablePointer<AVPacket>) { if let c = av_packet_clone(p) { packets.append(c) } }
    /// Moves the oldest kept packet into `pkt` (like av_read_frame; 0 on success).
    func take(into pkt: UnsafeMutablePointer<AVPacket>?) -> Int32 {
        guard let pkt, !packets.isEmpty else { return -1 }
        var first: UnsafeMutablePointer<AVPacket>? = packets.removeFirst()
        av_packet_move_ref(pkt, first!)
        av_packet_free(&first)
        return 0
    }
    func clear() { for p in packets { var q: UnsafeMutablePointer<AVPacket>? = p; av_packet_free(&q) }; packets = [] }
    deinit { clear() }
}


