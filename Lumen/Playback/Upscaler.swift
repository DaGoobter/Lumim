import AVFoundation
import CoreVideo
import Metal
import UIKit
import VideoToolbox

/// Settings for Huefin's upscaler.
enum UpscalePrefs {
    static let key = "huefin.upscale"
    /// On unless turned off in Settings.
    static var enabled: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    /// The screen's size in pixels, landscape (read on the main thread).
    static var screenPixels: CGSize {
        let read: @MainActor () -> CGSize = {
            let b = UIScreen.main.nativeBounds.size
            return CGSize(width: max(b.width, b.height), height: min(b.width, b.height))
        }
        if Thread.isMainThread { return MainActor.assumeIsolated { read() } }
        return DispatchQueue.main.sync { MainActor.assumeIsolated { read() } }
    }
}

/// Huefin Sharp: makes SD and 720p video look crisp on big, high-resolution screens.
///
/// For those videos the Huefin Engine decodes the frames itself (Apple's hardware decoder), and this stage
/// enlarges each one on the GPU before it's handed to the same display layer, with the same timing, so sound and
/// picture stay in step exactly as before. Brightness detail (where the eye sees sharpness) gets a Lanczos filter
/// with ringing control and contrast-adaptive sharpening; colour is scaled smoothly. HDR and Dolby Vision are left
/// alone. If a device can't keep up, it quietly stops enlarging and shows the decoded frames as they are.
final class VideoUpscaler {
    struct Plan: Equatable {
        let source: CGSize; let output: CGSize
        /// HEVC is often 10-bit: keep 10 bits through the enlarging so skies and shadows don't band.
        var tenBit = false
    }

    /// Whether to enlarge this video, and to what size. nil = play it the normal way.
    static func plan(format: CMVideoFormatDescription, screen: CGSize, enabled: Bool = UpscalePrefs.enabled) -> Plan? {
        guard enabled else { return nil }
        let codec = CMFormatDescriptionGetMediaSubType(format)
        guard codec == kCMVideoCodecType_H264 || codec == kCMVideoCodecType_HEVC else { return nil }
        let ext = CMFormatDescriptionGetExtensions(format) as? [String: Any] ?? [:]
        // HDR keeps its own path (the TV does its own HDR handling; this stage is 8-bit SDR).
        if let tf = ext[kCVImageBufferTransferFunctionKey as String] as? String,
           tf == (kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ as String) || tf == (kCVImageBufferTransferFunction_ITU_R_2100_HLG as String) {
            return nil
        }
        let d = CMVideoFormatDescriptionGetDimensions(format)
        let w = Double(d.width), h = Double(d.height)
        // Never above 720p: 1080p and up are left exactly as they are.
        guard w > 0, h > 0, h <= 720, w <= 1280 else { return nil }
        // Anamorphic DVDs (720×480 shown as 16:9): bake the shape into the enlarged picture.
        var par = 1.0
        if let p = ext[kCMFormatDescriptionExtension_PixelAspectRatio as String] as? [String: Any],
           let hs = (p[kCMFormatDescriptionKey_PixelAspectRatioHorizontalSpacing as String] as? NSNumber)?.doubleValue,
           let vs = (p[kCMFormatDescriptionKey_PixelAspectRatioVerticalSpacing as String] as? NSNumber)?.doubleValue,
           hs > 0, vs > 0 { par = hs / vs }
        let displayW = w * par
        let screenH = min(Double(screen.height), 2160), screenW = min(Double(screen.width), 3840)
        guard screenH > 0, screenW > 0 else { return nil }
        // Fit inside the screen.
        let scale = min(screenH / h, screenW / displayW)
        guard scale >= 1.4 else { return nil }   // too little to gain
        func even(_ v: Double) -> Double { (v / 2).rounded() * 2 }
        return Plan(source: CGSize(width: w, height: h), output: CGSize(width: even(displayW * scale), height: even(h * scale)),
                    tenBit: codec == kCMVideoCodecType_HEVC)
    }

    let plan: Plan
    /// Enlarging was switched off because this device couldn't keep up; decoded frames still play.
    private(set) var scaling = true
    var label: String {
        let s = "\(Int(plan.source.width))×\(Int(plan.source.height))", o = "\(Int(plan.output.width))×\(Int(plan.output.height))"
        if decodeOnly { return "decoded ahead by Huefin" }
        return scaling ? "Huefin Sharp \(s) → \(o)" : "Huefin Sharp off (device busy), \(s)"
    }
    /// What came attached to the first decoded picture (for reports: is the Dolby Vision data there?).
    private(set) var firstAttachments: String?
    /// Test mode C: decode ahead with Apple's hardware and hand the screen finished pictures (no enlarging).
    private(set) var decodeOnly = false
    static func decodeAhead(format: CMVideoFormatDescription) -> VideoUpscaler? {
        let d = CMVideoFormatDescriptionGetDimensions(format)
        let codec = CMFormatDescriptionGetMediaSubType(format)
        // Dolby Vision video is labelled as its own format ('dvh1' / 'dvhe'), HEVC underneath.
        let dv = codec == kCMVideoCodecType_DolbyVisionHEVC || codec == 0x64766865 /* 'dvhe' */
        guard codec == kCMVideoCodecType_H264 || codec == kCMVideoCodecType_HEVC || dv, d.width > 0 else { return nil }
        let size = CGSize(width: Int(d.width), height: Int(d.height))
        guard let v = VideoUpscaler(format: format, plan: Plan(source: size, output: size,
                                                               tenBit: codec == kCMVideoCodecType_HEVC || dv)) else { return nil }
        v.scaling = false
        v.decodeOnly = true
        return v
    }

    private let device: MTLDevice
    private let pixelFormat: OSType
    private let lumaFormat: MTLPixelFormat
    private let chromaFormat: MTLPixelFormat
    private let queue: MTLCommandQueue
    private let lumaPass: MTLComputePipelineState
    private let sharpenPass: MTLComputePipelineState
    private let chromaPass: MTLComputePipelineState
    private var textures: CVMetalTextureCache
    private var pool: CVPixelBufferPool
    private let middle: MTLTexture
    /// Brightness sharpened at the video's own size, before enlarging (where sharpening actually shows).
    private let source: MTLTexture
    private var session: VTDecompressionSession?
    private let inputFormat: CMVideoFormatDescription
    private var outFormat: CMVideoFormatDescription?
    private var passFormat: CMVideoFormatDescription?

    private let lock = NSLock()
    /// Decoded frames waiting to go out in presentation order.
    private var held: [(pts: CMTime, duration: CMTime, buffer: CVPixelBuffer)] = []
    private let reorderDepth = 6
    private var slowFrames = 0
    private var failures = 0
    /// Called (once) if decoding keeps failing; the engine then goes back to the normal path.
    var onGiveUp: (() -> Void)?
    private var gaveUp = false
    /// GPU milliseconds per frame, for the stats.
    private(set) var lastMilliseconds = 0.0

    /// Stop enlarging on a device that can't keep up (off in tests, where the GPU is emulated).
    var adaptive = true
    /// Huefin's sharpness, 0 (soft) … 1 (crisp).
    var sharpness: Float = 0.55
    /// Sharpening at the video's own size (stronger for big enlargements).
    private(set) var preSharpness: Float = 0.5

    init?(format: CMVideoFormatDescription, plan: Plan) {
        guard let gpu = Self.gpu, let queue = gpu.device.makeCommandQueue() else { return nil }
        self.device = gpu.device; self.queue = queue; self.plan = plan; self.inputFormat = format
        lumaPass = gpu.luma; sharpenPass = gpu.sharpen; chromaPass = gpu.chroma
        var cache: CVMetalTextureCache?
        guard CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache) == kCVReturnSuccess, let cache else { return nil }
        textures = cache
        let ow = Int(plan.output.width), oh = Int(plan.output.height)
        let pf: OSType = plan.tenBit ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        pixelFormat = pf
        lumaFormat = plan.tenBit ? .r16Unorm : .r8Unorm
        chromaFormat = plan.tenBit ? .rg16Unorm : .rg8Unorm
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: pf,
            kCVPixelBufferWidthKey as String: ow, kCVPixelBufferHeightKey as String: oh,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
        var p: CVPixelBufferPool?
        guard CVPixelBufferPoolCreate(kCFAllocatorDefault, [kCVPixelBufferPoolMinimumBufferCountKey as String: 4] as CFDictionary,
                                      attrs as CFDictionary, &p) == kCVReturnSuccess, let p else { return nil }
        pool = p
        let md = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: ow, height: oh, mipmapped: false)
        md.usage = [.shaderRead, .shaderWrite]; md.storageMode = .private
        guard let mid = device.makeTexture(descriptor: md) else { return nil }
        middle = mid
        let sd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: Int(plan.source.width),
                                                          height: Int(plan.source.height), mipmapped: false)
        sd.usage = [.shaderRead, .shaderWrite]; sd.storageMode = .private
        guard let src = device.makeTexture(descriptor: sd) else { return nil }
        source = src
        // The bigger the enlargement, the more the source needs crisping first (416×320 on a 4K TV is ×6.75).
        let factor = Float(plan.output.height / plan.source.height)
        preSharpness = min(1, 0.45 + 0.12 * max(0, factor - 1.5))
        sharpness = factor >= 3 ? 0.35 : 0.55
        guard makeSession() else { return nil }
    }

    /// The GPU programs, compiled once per launch (compiling them for every video delayed the first picture).
    private struct GPU { let device: MTLDevice; let luma, sharpen, chroma: MTLComputePipelineState }
    private static let gpu: GPU? = {
        guard let device = MTLCreateSystemDefaultDevice(),
              let lib = try? device.makeLibrary(source: shaders, options: nil),
              let l = lib.makeFunction(name: "huefinLuma"), let s = lib.makeFunction(name: "huefinSharpen"),
              let c = lib.makeFunction(name: "huefinChroma"),
              let lp = try? device.makeComputePipelineState(function: l),
              let sp = try? device.makeComputePipelineState(function: s),
              let cp = try? device.makeComputePipelineState(function: c) else { return nil }
        return GPU(device: device, luma: lp, sharpen: sp, chroma: cp)
    }()
    /// Compile ahead (call at launch, off the main thread) so the first video doesn't wait for it.
    static func warmUp() { _ = gpu }

    deinit { if let session { VTDecompressionSessionInvalidate(session) } }

    private func makeSession() -> Bool {
        let dest: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: pixelFormat,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
        var s: VTDecompressionSession?
        guard VTDecompressionSessionCreate(allocator: kCFAllocatorDefault, formatDescription: inputFormat, decoderSpecification: nil,
                                           imageBufferAttributes: dest as CFDictionary, outputCallback: nil,
                                           decompressionSessionOut: &s) == noErr, let s else { return false }
        // Keep each frame's HDR / Dolby Vision display data attached to the decoded picture (Apple's default for
        // Dolby Vision, set explicitly), so the screen can still show it as Dolby Vision.
        VTSessionSetProperty(s, key: kVTDecompressionPropertyKey_PropagatePerFrameHDRDisplayMetadata, value: kCFBooleanTrue)
        session = s
        return true
    }

    /// After a seek: forget frames from before.
    func reset() {
        if let session { VTDecompressionSessionWaitForAsynchronousFrames(session) }
        lock.lock(); held = []; lock.unlock()
    }

    /// Takes one compressed frame; returns the enlarged frames that are ready to show (in order).
    func process(_ sb: CMSampleBuffer) -> [CMSampleBuffer] {
        guard let session, !gaveUp else { return [] }
        var hide = false
        if let atts = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[String: Any]],
           let first = atts.first, first[kCMSampleAttachmentKey_DoNotDisplay as String] as? Bool == true { hide = true }
        let pts = CMSampleBufferGetPresentationTimeStamp(sb), dur = CMSampleBufferGetDuration(sb)
        let status = VTDecompressionSessionDecodeFrame(session, sampleBuffer: sb, flags: [._EnableTemporalProcessing],
                                                       infoFlagsOut: nil) { [weak self] st, _, image, framePTS, frameDur in
            guard let self, st == noErr, let image, !hide else { return }
            if self.firstAttachments == nil {
                let keys = (CVBufferCopyAttachments(image, .shouldPropagate) as? [String: Any])?.keys.sorted() ?? []
                self.firstAttachments = keys.joined(separator: ", ")
            }
            self.lock.lock()
            self.held.append((framePTS.isValid ? framePTS : pts, frameDur.isValid ? frameDur : dur, image))
            self.lock.unlock()
        }
        if status != noErr {
            failures += 1
            if failures >= 8, !gaveUp { gaveUp = true; onGiveUp?() }
        } else {
            failures = 0
        }
        return release(all: false)
    }

    /// The end of the file: send out what's still held.
    func drain() -> [CMSampleBuffer] {
        if let session { VTDecompressionSessionFinishDelayedFrames(session); VTDecompressionSessionWaitForAsynchronousFrames(session) }
        return release(all: true)
    }

    private func release(all: Bool) -> [CMSampleBuffer] {
        lock.lock()
        held.sort { $0.pts < $1.pts }
        var out: [(CMTime, CMTime, CVPixelBuffer)] = []
        while !held.isEmpty && (all || held.count > reorderDepth) {
            let f = held.removeFirst(); out.append((f.pts, f.duration, f.buffer))
        }
        lock.unlock()
        return out.compactMap { pts, dur, image in
            let t0 = CACurrentMediaTime()
            let result = scaling ? enlarge(image) : nil
            let ms = (CACurrentMediaTime() - t0) * 1000
            if scaling { lastMilliseconds = ms }
            if scaling && adaptive {
                // Keep well inside the frame's time; a device that can't, stops enlarging (picture still plays).
                let budget = (dur.isValid && dur.seconds > 0 ? dur.seconds : 1 / 30.0) * 1000 * 0.6
                slowFrames = ms > budget ? slowFrames + 1 : max(0, slowFrames - 1)
                if slowFrames > 45 { scaling = false }
            }
            return wrap(result ?? image, pts: pts, duration: dur, enlarged: result != nil)
        }
    }

    private func texture(_ buffer: CVPixelBuffer, plane: Int, format: MTLPixelFormat) -> MTLTexture? {
        let w = CVPixelBufferGetWidthOfPlane(buffer, plane), h = CVPixelBufferGetHeightOfPlane(buffer, plane)
        var t: CVMetalTexture?
        let usage: [String: Any] = [kCVMetalTextureUsage as String: MTLTextureUsage([.shaderRead, .shaderWrite]).rawValue]
        guard CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, textures, buffer, usage as CFDictionary,
                                                        format, w, h, plane, &t) == kCVReturnSuccess, let t
        else { return nil }
        return CVMetalTextureGetTexture(t)
    }

    private func enlarge(_ image: CVPixelBuffer) -> CVPixelBuffer? {
        var outBuf: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &outBuf) == kCVReturnSuccess, let outBuf,
              let inY = texture(image, plane: 0, format: lumaFormat), let inC = texture(image, plane: 1, format: chromaFormat),
              let outY = texture(outBuf, plane: 0, format: lumaFormat), let outC = texture(outBuf, plane: 1, format: chromaFormat),
              let cb = queue.makeCommandBuffer(), let enc = cb.makeComputeCommandEncoder()
        else { return nil }
        var sharp = sharpness
        func run(_ pipe: MTLComputePipelineState, _ ins: [MTLTexture], over out: MTLTexture) {
            enc.setComputePipelineState(pipe)
            for (i, t) in ins.enumerated() { enc.setTexture(t, index: i) }
            enc.setTexture(out, index: ins.count)
            enc.setBytes(&sharp, length: MemoryLayout<Float>.size, index: 0)
            let tw = pipe.threadExecutionWidth, th = max(1, pipe.maxTotalThreadsPerThreadgroup / tw)
            enc.dispatchThreadgroups(MTLSize(width: (out.width + tw - 1) / tw, height: (out.height + th - 1) / th, depth: 1),
                                     threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1))
        }
        var pre = preSharpness
        enc.setComputePipelineState(sharpenPass)
        enc.setTexture(inY, index: 0); enc.setTexture(source, index: 1)
        enc.setBytes(&pre, length: MemoryLayout<Float>.size, index: 0)
        do {
            let pipe = sharpenPass, tw = pipe.threadExecutionWidth, th = max(1, pipe.maxTotalThreadsPerThreadgroup / tw)
            enc.dispatchThreadgroups(MTLSize(width: (source.width + tw - 1) / tw, height: (source.height + th - 1) / th, depth: 1),
                                     threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1))
        }
        run(lumaPass, [source], over: middle)
        run(sharpenPass, [middle], over: outY)
        run(chromaPass, [inC], over: outC)
        enc.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        guard cb.status == .completed else { return nil }
        // Same colour description as the decoded frame (BT.601 for SD, BT.709 for HD).
        CVBufferPropagateAttachments(image, outBuf)
        // The enlarged picture already has the right shape and no borders to crop.
        CVBufferRemoveAttachment(outBuf, kCVImageBufferPixelAspectRatioKey)
        CVBufferRemoveAttachment(outBuf, kCVImageBufferCleanApertureKey)
        return outBuf
    }

    private func wrap(_ image: CVPixelBuffer, pts: CMTime, duration: CMTime, enlarged: Bool) -> CMSampleBuffer? {
        var fmt = enlarged ? outFormat : passFormat
        if fmt == nil || !CMVideoFormatDescriptionMatchesImageBuffer(fmt!, imageBuffer: image) {
            var f: CMVideoFormatDescription?
            CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: image, formatDescriptionOut: &f)
            fmt = f
            if enlarged { outFormat = f } else { passFormat = f }
        }
        guard let fmt else { return nil }
        var timing = CMSampleTimingInfo(duration: duration, presentationTimeStamp: pts, decodeTimeStamp: .invalid)
        var sb: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: image, formatDescription: fmt,
                                                 sampleTiming: &timing, sampleBufferOut: &sb)
        return sb
    }

    // MARK: - GPU passes

    private static let shaders = """
    #include <metal_stdlib>
    using namespace metal;

    static float lanczos2(float x) {
        x = fabs(x);
        if (x < 1e-4) return 1.0;
        if (x >= 2.0) return 0.0;
        float px = M_PI_F * x;
        return 2.0 * sin(px) * sin(px * 0.5) / (px * px);
    }

    // Brightness: Lanczos-2 (4×4 taps), pulled back toward the nearest four pixels' range to stop halos.
    kernel void huefinLuma(texture2d<float, access::read> src [[texture(0)]],
                           texture2d<float, access::write> dst [[texture(1)]],
                           constant float &sharp [[buffer(0)]],
                           uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) return;
        int2 size = int2(src.get_width(), src.get_height());
        float2 scale = float2(size) / float2(dst.get_width(), dst.get_height());
        float2 pos = (float2(gid) + 0.5) * scale - 0.5;
        float2 base = floor(pos);
        float2 f = pos - base;
        float sum = 0.0, wsum = 0.0, lo = 1.0, hi = 0.0;
        for (int j = -1; j <= 2; j++) {
            float wy = lanczos2(float(j) - f.y);
            for (int i = -1; i <= 2; i++) {
                int2 c = clamp(int2(base) + int2(i, j), int2(0), size - 1);
                float v = src.read(uint2(c)).r;
                if (i >= 0 && i <= 1 && j >= 0 && j <= 1) { lo = min(lo, v); hi = max(hi, v); }
                float w = lanczos2(float(i) - f.x) * wy;
                sum += v * w; wsum += w;
            }
        }
        float v = sum / max(wsum, 1e-4);
        v = mix(v, clamp(v, lo, hi), 0.75);
        dst.write(float4(v, 0.0, 0.0, 1.0), gid);
    }

    // Contrast-adaptive sharpening (after AMD FidelityFX CAS): sharpens soft detail, leaves strong edges alone.
    kernel void huefinSharpen(texture2d<float, access::read> src [[texture(0)]],
                              texture2d<float, access::write> dst [[texture(1)]],
                              constant float &sharp [[buffer(0)]],
                              uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) return;
        int2 size = int2(src.get_width(), src.get_height());
        int2 p = int2(gid);
        float b = src.read(uint2(clamp(p + int2(0, -1), int2(0), size - 1))).r;
        float d = src.read(uint2(clamp(p + int2(-1, 0), int2(0), size - 1))).r;
        float e = src.read(uint2(p)).r;
        float f = src.read(uint2(clamp(p + int2(1, 0), int2(0), size - 1))).r;
        float h = src.read(uint2(clamp(p + int2(0, 1), int2(0), size - 1))).r;
        float mn = min(min(min(d, e), min(f, b)), h);
        float mx = max(max(max(d, e), max(f, b)), h);
        float amp = sqrt(saturate(min(mn, 1.0 - mx) / max(mx, 1e-4)));
        float peak = -1.0 / mix(8.0, 5.0, saturate(sharp));
        float w = amp * peak;
        float v = (b * w + d * w + f * w + h * w + e) / (1.0 + 4.0 * w);
        dst.write(float4(saturate(v), 0.0, 0.0, 1.0), gid);
    }

    // Colour: smooth (bilinear) — the eye sees sharpness in brightness, not in colour.
    kernel void huefinChroma(texture2d<float, access::sample> src [[texture(0)]],
                             texture2d<float, access::write> dst [[texture(1)]],
                             constant float &sharp [[buffer(0)]],
                             uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) return;
        constexpr sampler s(coord::normalized, filter::linear, address::clamp_to_edge);
        float2 uv = (float2(gid) + 0.5) / float2(dst.get_width(), dst.get_height());
        float2 c = src.sample(s, uv).rg;
        dst.write(float4(c, 0.0, 1.0), gid);
    }
    """
}

// MARK: - Self-test (engine tests)

extension VideoUpscaler {
    struct TestResult: CustomStringConvertible {
        var planned: Plan?
        var frames = 0
        var size = CGSize.zero
        var inOrder = true
        var averageMs = 0.0
        var tenBit = false
        var detail = 0.0     // average brightness change between neighbours: higher = more detail survived
        var description: String {
            "plan=\(planned.map { "\(Int($0.source.width))x\(Int($0.source.height))→\(Int($0.output.width))x\(Int($0.output.height))" } ?? "none") " +
            "tenBit=\(tenBit) frames=\(frames) size=\(Int(size.width))x\(Int(size.height)) ordered=\(inOrder) gpu=\(String(format: "%.1f", averageMs))ms detail=\(String(format: "%.4f", detail))"
        }
    }

    /// Runs compressed frames through the upscaler as the engine would, for the given screen size.
    static func selfTest(format: CMVideoFormatDescription, samples: [CMSampleBuffer], screen: CGSize) -> TestResult {
        var r = TestResult()
        guard let plan = plan(format: format, screen: screen, enabled: true) else { return r }
        r.planned = plan
        r.tenBit = plan.tenBit
        guard let up = VideoUpscaler(format: format, plan: plan) else { return r }
        up.adaptive = false
        var out: [CMSampleBuffer] = []
        var ms = 0.0, n = 0
        for s in samples {
            out += up.process(s)
            if up.lastMilliseconds > 0 { ms += up.lastMilliseconds; n += 1 }
        }
        out += up.drain()
        r.frames = out.count
        r.averageMs = n > 0 ? ms / Double(n) : 0
        var last = CMTime.negativeInfinity
        for s in out {
            let t = CMSampleBufferGetPresentationTimeStamp(s)
            if t < last { r.inOrder = false }
            last = t
        }
        if let img = out.last.flatMap({ CMSampleBufferGetImageBuffer($0) }) {
            r.size = CGSize(width: CVPixelBufferGetWidth(img), height: CVPixelBufferGetHeight(img))
            CVPixelBufferLockBaseAddress(img, .readOnly)
            if let base = CVPixelBufferGetBaseAddressOfPlane(img, 0) {
                let w = CVPixelBufferGetWidthOfPlane(img, 0), h = CVPixelBufferGetHeightOfPlane(img, 0)
                let row = CVPixelBufferGetBytesPerRowOfPlane(img, 0)
                let tenBit = CVPixelBufferGetPixelFormatType(img) == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
                var sum = 0.0, sq = 0.0, count = 0.0
                for y in stride(from: 0, to: h, by: 7) {
                    for x in stride(from: 0, to: w, by: 5) {
                        let v = tenBit
                            ? Double(base.advanced(by: y * row).assumingMemoryBound(to: UInt16.self)[x] >> 6) / 1023
                            : Double(base.advanced(by: y * row).assumingMemoryBound(to: UInt8.self)[x]) / 255
                        sum += v; sq += v * v; count += 1
                    }
                }
                let mean = count > 0 ? sum / count : 0
                r.detail = count > 0 ? (sq / count - mean * mean).squareRoot() : 0
            }
            CVPixelBufferUnlockBaseAddress(img, .readOnly)
        }
        return r
    }
}
