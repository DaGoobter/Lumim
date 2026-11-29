import XCTest
@testable import Lumen

/// Plays every clip in the test pack through the native engine's self test.
/// Clips come from scripts/make-test-clips.sh (synthetic, made fresh in CI) or, on a developer machine,
/// from the private test pack cut from the real library. Folder: CLIPS_DIR environment variable.
final class EngineClipTests: XCTestCase {
    private var clipsDir: URL? {
        ProcessInfo.processInfo.environment["CLIPS_DIR"].map { URL(fileURLWithPath: $0) }
    }

    func testEveryClip() throws {
        guard let dir = clipsDir else { throw XCTSkip("CLIPS_DIR not set") }
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { ["mp4", "m4v", "mov", "mkv", "webm", "avi", "ts"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertFalse(files.isEmpty, "No clips found in \(dir.path)")
        var report: [String] = []
        for file in files {
            let name = file.lastPathComponent
            // Hard limit per clip so a hang fails the build instead of stalling it.
            var result: EngineSelfTest?
            let done = expectation(description: name)
            DispatchQueue.global().async {
                result = NativeCore.selfTest(path: file.path)
                done.fulfill()
            }
            if XCTWaiter().wait(for: [done], timeout: 30) != .completed {
                XCTFail("\(name): engine hung for 30 s"); report.append("\(name): HUNG"); continue
            }
            guard let r = result else { continue }
            report.append("\(name): \(r)")

            // Expectations that must hold for every file.
            XCTAssertEqual(r.audioDecodable, r.audioTracks, "\(name): an audio track can't be decoded")
            XCTAssertEqual(r.subtitleDecodable, r.subtitleTracks, "\(name): a subtitle track can't be read")
            if let gap = r.startGap { XCTAssertLessThan(gap, 1.0, "\(name): audio and video start \(gap) s apart") }

            // Files the native engine must show itself (H.264/HEVC 8–10 bit, including hidden-setup files).
            let mustBeNative = name.hasPrefix("native_")
            if mustBeNative {
                XCTAssertTrue(r.nativeVideo, "\(name): native engine couldn't show the picture (\(r.fallbackReason ?? "?"))")
            }
            if r.nativeVideo {
                XCTAssertTrue(r.seekOK, "\(name): jumping to the middle didn't produce a picture")
                // The simulator decodes in software; odd clips (interlaced) vary a lot there, so they get more room.
                XCTAssertNotEqual(r.nightAudioOK, false, "\(name): night mode / audio sync produced no usable sound")
                // This is a decoder check, not a real start (the CI simulator's media service sometimes restarts in the
                // middle and makes it slow); it only catches hangs. EngineSoakTests times real starts strictly.
                XCTAssertLessThan(r.firstFrameSeconds, 25, "\(name): first picture took \(r.firstFrameSeconds) s (hang)")
            } else {
                XCTAssertNotNil(r.fallbackReason, "\(name): not native and no reason given")
            }
        }
        let text = report.joined(separator: "\n")
        print("ENGINE REPORT\n" + text)
        let attachment = XCTAttachment(string: text)
        attachment.name = "engine-report.txt"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Huefin Sharp: SD and 720p get enlarged for a 4K screen, in order, at the planned size, with detail kept;
    /// HDR is left alone.
    func testHuefinSharp() throws {
        guard let dir = clipsDir else { throw XCTSkip("CLIPS_DIR not set") }
        let hd = CGSize(width: 1920, height: 1080), uhd = CGSize(width: 3840, height: 2160)
        // (clip, screen, expected output size or nil = left alone, 10-bit expected)
        let cases: [(String, CGSize, CGSize?, Bool)] = [
            ("native_mkv_h264_sd_anamorphic.mkv", hd, hd, false),   // 720x480 @ 32:27 → 16:9
            ("native_mp4_h264_avc1_aac.mp4", hd, hd, false),        // 720p ×1.5
            ("native_mkv_hevc10_srt_ass.mkv", hd, hd, true),        // 10-bit HEVC stays 10-bit
            ("native_mp4_h264_1080p60.mp4", uhd, nil, false),       // 1080p: never enlarged
            ("native_mkv_hevc10_hdr10_4k.mkv", uhd, nil, false),    // HDR / 4K: untouched
        ]
        var report: [String] = []
        for (name, screen, expected, tenBit) in cases {
            let path = dir.appendingPathComponent(name).path
            guard FileManager.default.fileExists(atPath: path) else { report.append("\(name): missing"); continue }
            var result: VideoUpscaler.TestResult?
            let done = expectation(description: name)
            DispatchQueue.global().async { result = NativeCore.upscaleSelfTest(path: path, screen: screen); done.fulfill() }
            if XCTWaiter().wait(for: [done], timeout: 120) != .completed { XCTFail("\(name): upscaler hung"); continue }
            guard let r = result else { XCTFail("\(name): couldn't open"); continue }
            report.append("\(name): \(r)")
            guard let expected else { XCTAssertNil(r.planned, "\(name): should not be enlarged"); continue }
            guard let plan = r.planned else { XCTFail("\(name): no upscale plan"); continue }
            XCTAssertEqual(plan.output.width, expected.width, accuracy: 4, "\(name): wrong width \(plan.output)")
            XCTAssertEqual(plan.output.height, expected.height, accuracy: 4, "\(name): wrong height \(plan.output)")
            XCTAssertGreaterThanOrEqual(r.frames, 50, "\(name): only \(r.frames) frames came out")
            XCTAssertTrue(r.inOrder, "\(name): frames came out of order")
            XCTAssertEqual(r.tenBit, tenBit, "\(name): wrong bit depth")
            XCTAssertEqual(r.size.width, plan.output.width, "\(name): frame isn't the planned size")
            XCTAssertGreaterThan(r.detail, 0.08, "\(name): enlarged picture is blank or flat (spread \(r.detail))")
        }
        let text = report.joined(separator: "\n")
        print("HUEFIN SHARP REPORT\n" + text)
        let a = XCTAttachment(string: text); a.name = "huefin-sharp.txt"; a.lifetime = .keepAlways; add(a)
    }
}
