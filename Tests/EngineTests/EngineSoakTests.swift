import XCTest
@testable import Lumen

/// Plays real clips all the way through the native engine (Apple's renderers, the clock, buffering), the way a
/// person would: start, watch, pause, resume, jump to the middle, switch audio, jump near the end, finish.
/// Catches stalls, frozen clocks, seeks that never land and endings that never arrive.
@MainActor
final class EngineSoakTests: XCTestCase {
    private var clipsDir: URL? {
        ProcessInfo.processInfo.environment["CLIPS_DIR"].map { URL(fileURLWithPath: $0) }
    }

    /// Clips that cover the different paths through the engine.
    private let clips = [
        "native_mp4_h264_avc1_aac.mp4",       // plain MP4
        "native_mkv_h264_multiaudio.mkv",     // audio switching (AAC, AC-3, Opus, FLAC)
        "native_mkv_h264_truehd.mkv",         // lossless audio decoded by Huefin
        "native_mkv_hevc10_srt_ass.mkv",      // 10-bit HEVC with subtitles
        "native_mkv_h264_sd_anamorphic.mkv",  // DVD shape, through Huefin Sharp
        "native_mp4_h264_1080p60.mp4",        // 60 fps
    ]

    /// Runs the main run loop (the engine's clock and callbacks live there) until `done` or the timeout.
    @discardableResult
    private func spin(_ seconds: Double, until done: () -> Bool = { false }) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if done() { return true }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        return done()
    }

    func testPlayLikeAPerson() throws {
        guard let dir = clipsDir else { throw XCTSkip("CLIPS_DIR not set") }
        var report: [String] = []
        for name in clips {
            let path = dir.appendingPathComponent(name).path
            guard FileManager.default.fileExists(atPath: path) else { report.append("\(name): missing"); continue }
            report.append("\(name): " + soak(path: path, name: name))
        }
        let text = report.joined(separator: "\n")
        print("SOAK REPORT\n" + text)
        let a = XCTAttachment(string: text); a.name = "engine-soak.txt"; a.lifetime = .keepAlways; add(a)
    }

    /// A file cut short (header says 8 s, data stops ~60% in) must end where the data ends, quickly, and not be
    /// mistaken for a dropped connection that never comes back.
    func testCutShortFileEnds() throws {
        guard let dir = clipsDir else { throw XCTSkip("CLIPS_DIR not set") }
        let path = dir.appendingPathComponent("native_mkv_h264_truncated.mkv").path
        guard FileManager.default.fileExists(atPath: path) else { throw XCTSkip("no truncated clip") }
        let core = NativeCore()
        var ended: EngineEnd?
        core.onEnd = { ended = $0 }
        defer { core.destroy() }
        core.load(URL(fileURLWithPath: path), start: 0)
        XCTAssertTrue(spin(25, until: { core.isPlaying || ended != nil }), "cut-short file never started")
        let t0 = Date()
        XCTAssertTrue(spin(30, until: { ended != nil }), "cut-short file never ended (at \(core.time) of \(core.duration))")
        if case .finished? = ended {} else { XCTFail("cut-short file ended badly: \(String(describing: ended))") }
        print(String(format: "SOAK REPORT cut-short: ended at %.1f s of %.1f, %.1f s after starting", core.time, core.duration, Date().timeIntervalSince(t0)))
    }

    private func soak(path: String, name: String) -> String {
        let core = NativeCore()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 640, height: 360))
        core.videoView.frame = window.bounds
        window.addSubview(core.videoView)
        window.isHidden = false
        var ended: EngineEnd?
        core.onEnd = { ended = $0 }
        defer { core.destroy(); window.isHidden = true }
        var steps: [String] = []
        func failed() -> String? {
            switch ended {
            case .failed(let why)?: return "failed: \(why)"
            case .fallback(let at)?: return "handed to mpv at \(at)s"
            default: return nil
            }
        }

        // 1. Start.
        let t0 = Date()
        core.load(URL(fileURLWithPath: path), start: 0)
        guard spin(25, until: { core.isPlaying || ended != nil }), core.isPlaying else {
            XCTFail("\(name): never started (\(failed() ?? "timed out"))"); return "NEVER STARTED"
        }
        let startTime = Date().timeIntervalSince(t0)
        XCTAssertLessThan(startTime, 6, "\(name): took \(startTime) s to start playing")
        steps.append(String(format: "start %.1fs", startTime))

        // 2. The clock moves while playing (allow for the slow CI machine buffering).
        var before = core.time
        spin(3)
        let moved = core.time - before
        XCTAssertGreaterThan(moved, 0.8, "\(name): clock barely moved while playing (\(moved) s in 3 s)")
        XCTAssertLessThan(moved, 3.6, "\(name): clock ran fast (\(moved) s in 3 s)")
        steps.append(String(format: "ran %.1fs/3s", moved))

        // 3. Pause holds still; play resumes.
        core.pause()
        spin(0.3)
        before = core.time
        spin(1.5)
        XCTAssertLessThan(abs(core.time - before), 0.1, "\(name): kept moving while paused")
        core.play()
        before = core.time
        spin(2)
        XCTAssertGreaterThan(core.time - before, 0.5, "\(name): didn't resume after pause")
        steps.append("pause ok")

        // 4. Jump to the middle: lands there and keeps playing.
        let duration = core.duration
        XCTAssertGreaterThan(duration, 1, "\(name): no duration")
        let middle = duration / 2
        core.seek(to: middle)
        let landed = spin(15, until: { core.isPlaying && abs(core.time - middle) < 1.5 })
        XCTAssertTrue(landed, "\(name): seek to \(middle) didn't land (at \(core.time), playing \(core.isPlaying))")
        before = core.time
        spin(1.5)
        XCTAssertGreaterThan(core.time - before, 0.3, "\(name): stuck after seeking")
        steps.append(String(format: "seek→%.1f ok", core.time))

        // 5. Switch audio (files with several tracks).
        let audio = core.tracks("audio")
        if audio.count > 1, let other = audio.first(where: { !$0.selected }) {
            core.selectAudio(other.id)
            let back = spin(12, until: { core.isPlaying && core.tracks("audio").first(where: { $0.selected })?.id == other.id })
            XCTAssertTrue(back, "\(name): didn't come back after switching audio to \(other.name)")
            before = core.time
            spin(1.5)
            XCTAssertGreaterThan(core.time - before, 0.3, "\(name): stuck after switching audio")
            steps.append("audio→\(other.name) ok")
        }

        // 6. Near the end: finishes on its own.
        core.seek(to: max(0, duration - 1.5))
        let finished = spin(20, until: { ended != nil })
        if case .finished? = ended {
            steps.append("finished")
        } else {
            XCTFail("\(name): didn't finish (\(failed() ?? "no end after 20 s, at \(core.time) of \(duration)"))")
            steps.append(finished ? (failed() ?? "?") : "NO END")
        }
        if let f = failed() { XCTFail("\(name): \(f)") }
        // Frames that reach the screen after their moment are dropped: the stutter people see. The CI machine is
        // slow, so allow some, but a starving feeder (like the 1080p-Sharp bug) drops most of them.
        let st = core.frameStats
        steps.append("late \(st.late)/\(st.handed)")
        XCTAssertLessThanOrEqual(Double(st.late), Double(st.handed) * 0.2 + 3, "\(name): \(st.late) of \(st.handed) frames arrived too late to show")
        return steps.joined(separator: " · ")
    }
}
