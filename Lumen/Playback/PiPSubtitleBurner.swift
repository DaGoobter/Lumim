#if os(iOS) && canImport(Libavcodec) && canImport(Libavutil)
import Foundation
import CoreMedia
import CoreVideo
import CoreGraphics
import CoreText
import QuartzCore
import Libavcodec
import Libavutil

/// Subtitles inside the picture, for the Huefin Engine's Picture in Picture.
///
/// Why: the little window shows only the video layer, so the subtitles Huefin draws on top of it disappear there.
/// The PiP button hands over to Apple's player instead (which can carry them), but swiping home starts PiP straight
/// from the engine, with no time to hand over. So while it floats, this decodes the video itself and paints the
/// subtitle onto each picture. It has to use FFmpeg's own (software) decoder: iOS doesn't let an app use the
/// hardware decoder from the background, which is exactly where swipe-home PiP runs. Big videos are halved (the
/// window is small anyway) to keep the work and memory down. If the device can't keep up, it gives up and the
/// video carries on as before, without subtitles.
final class PiPSubtitleBurner {
    /// Which subtitle shows at a moment of the video, in seconds (called on the video feed's queue).
    private let subtitleAt: (Double) -> EngineSubtitle?
    /// Called (once) if decoding fails or can't keep up; the engine then goes back to the normal path.
    var onGiveUp: (() -> Void)?

    private var dec: UnsafeMutablePointer<AVCodecContext>?
    private let frame = av_frame_alloc()
    private let pkt = av_packet_alloc()
    private var pool: CVPixelBufferPool?
    private var poolKey = (w: 0, h: 0, format: OSType(0))
    private var outFormat: CMVideoFormatDescription?
    private var attachments: [(CFString, CFTypeRef)] = []
    /// How bright subtitle white is, as a share of the signal: full white for SDR, about 203 nits for HDR10 and HLG
    /// (the usual level for graphics), so subtitles aren't blinding on an HDR picture.
    private let peak: Double
    private let bt2020: Bool
    private var gaveUp = false
    private var slowFrames = 0
    private var failures = 0
    private var overlay: Overlay?
    private var overlayFor: (sub: EngineSubtitle, w: Int, h: Int)?

    private static let noPTS: Int64 = .min
    private static let eagain: Int32 = -35   // AVERROR(EAGAIN) on Apple platforms

    init?(format: CMVideoFormatDescription, subtitleAt: @escaping (Double) -> EngineSubtitle?) {
        self.subtitleAt = subtitleAt
        let codecType = CMFormatDescriptionGetMediaSubType(format)
        let id: AVCodecID, atom: String
        switch codecType {
        case kCMVideoCodecType_H264: id = AV_CODEC_ID_H264; atom = "avcC"
        case kCMVideoCodecType_HEVC, 0x68657631 /* hev1 */, kCMVideoCodecType_DolbyVisionHEVC, 0x64766865 /* dvhe */:
            id = AV_CODEC_ID_HEVC; atom = "hvcC"
        default: return nil
        }
        // The same setup data Apple's decoder gets, so the packets can be fed as they are.
        guard let atoms = CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms)
                as? [String: Any], let config = atoms[atom] as? Data, !config.isEmpty,
              let codec = avcodec_find_decoder(id), let c = avcodec_alloc_context3(codec) else { return nil }
        var ctx: UnsafeMutablePointer<AVCodecContext>? = c
        guard let extra = av_mallocz(config.count + 64) else { avcodec_free_context(&ctx); return nil }
        config.withUnsafeBytes { extra.copyMemory(from: $0.baseAddress!, byteCount: config.count) }
        c.pointee.extradata = extra.assumingMemoryBound(to: UInt8.self)
        c.pointee.extradata_size = Int32(config.count)
        // A few threads: enough to keep up, without holding many decoded 4K pictures in memory at once.
        c.pointee.thread_count = Int32(min(4, max(1, ProcessInfo.processInfo.activeProcessorCount)))
        c.pointee.thread_type = 3   // frame + slice threads
        c.pointee.pkt_timebase = AVRational(num: 1, den: 1_000_000)
        guard avcodec_open2(c, codec, nil) >= 0 else { avcodec_free_context(&ctx); return nil }

        // The picture's colour description goes along with every painted picture, so HDR still shows as HDR.
        let pairs: [(CFString, CFString)] = [
            (kCMFormatDescriptionExtension_ColorPrimaries, kCVImageBufferColorPrimariesKey),
            (kCMFormatDescriptionExtension_TransferFunction, kCVImageBufferTransferFunctionKey),
            (kCMFormatDescriptionExtension_YCbCrMatrix, kCVImageBufferYCbCrMatrixKey),
            (kCMFormatDescriptionExtension_MasteringDisplayColorVolume, kCVImageBufferMasteringDisplayColorVolumeKey),
            (kCMFormatDescriptionExtension_ContentLightLevelInfo, kCVImageBufferContentLightLevelInfoKey),
            (kCMFormatDescriptionExtension_PixelAspectRatio, kCVImageBufferPixelAspectRatioKey),
        ]
        var atts: [(CFString, CFTypeRef)] = []
        for (from, to) in pairs {
            if let v = CMFormatDescriptionGetExtension(format, extensionKey: from) { atts.append((to, v)) }
        }
        let transfer = CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String
        let white: Double
        if transfer == (kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String) { white = 0.58 }
        else if transfer == (kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String) { white = 0.75 }
        else { white = 1 }
        let matrix = CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_YCbCrMatrix) as? String
        dec = c
        attachments = atts
        peak = white
        bt2020 = matrix == (kCMFormatDescriptionYCbCrMatrix_ITU_R_2020 as String)
    }

    deinit {
        avcodec_free_context(&dec)
        var f = frame; av_frame_free(&f)
        var p = pkt; av_packet_free(&p)
    }

    /// After a seek: forget pictures from before.
    func reset() {
        if let dec { avcodec_flush_buffers(dec) }
        overlay = nil; overlayFor = nil
    }

    /// Takes one compressed frame (as handed to Apple's display layer); returns the painted pictures ready to show.
    func process(_ sb: CMSampleBuffer) -> [CMSampleBuffer] {
        guard let dec, let pkt, !gaveUp, let bb = CMSampleBufferGetDataBuffer(sb) else { return [] }
        let started = CACurrentMediaTime()
        let len = CMBlockBufferGetDataLength(bb)
        guard len > 0, av_new_packet(pkt, Int32(len)) >= 0, let data = pkt.pointee.data else { return [] }
        defer { av_packet_unref(pkt) }
        guard CMBlockBufferCopyDataBytes(bb, atOffset: 0, dataLength: len, destination: data) == kCMBlockBufferNoErr else { return [] }
        let pts = CMSampleBufferGetPresentationTimeStamp(sb)
        pkt.pointee.pts = pts.isValid ? Int64(pts.seconds * 1_000_000) : Self.noPTS
        var key = true, hide = false
        if let atts = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[String: Any]], let first = atts.first {
            if first[kCMSampleAttachmentKey_NotSync as String] as? Bool == true { key = false }
            if first[kCMSampleAttachmentKey_DoNotDisplay as String] as? Bool == true { hide = true }
        }
        if key { pkt.pointee.flags |= AV_PKT_FLAG_KEY }
        // Frames before a seek's landing spot are decoded (later frames need them) but not shown.
        if hide { pkt.pointee.flags |= 0x0004 /* AV_PKT_FLAG_DISCARD */ }

        var out: [CMSampleBuffer] = []
        var r = avcodec_send_packet(dec, pkt)
        if r == Self.eagain { out += receive(); r = avcodec_send_packet(dec, pkt) }
        if r < 0 && r != Self.eagain {
            failures += 1
            if failures >= 8 { giveUp() }
        } else {
            failures = 0
        }
        out += receive()

        // Keep well inside the frame's time; a device that can't, stops painting (the video still plays).
        let ms = (CACurrentMediaTime() - started) * 1000
        let dur = CMSampleBufferGetDuration(sb)
        let budget = (dur.isValid && dur.seconds > 0 ? dur.seconds : 1 / 24.0) * 1000 * 0.9
        slowFrames = ms > budget ? slowFrames + 1 : max(0, slowFrames - 1)
        if slowFrames > 72 { giveUp() }
        return out
    }

    /// The end of the file: send out what's still held.
    func drain() -> [CMSampleBuffer] {
        guard let dec, !gaveUp else { return [] }
        avcodec_send_packet(dec, nil)
        return receive()
    }

    private func giveUp() {
        guard !gaveUp else { return }
        gaveUp = true
        onGiveUp?()
    }

    private func receive() -> [CMSampleBuffer] {
        guard let dec, let frame else { return [] }
        var out: [CMSampleBuffer] = []
        while avcodec_receive_frame(dec, frame) >= 0 {
            defer { av_frame_unref(frame) }
            if let sb = paint(frame) { out.append(sb) }
        }
        return out
    }

    // MARK: - Pictures

    private func paint(_ f: UnsafeMutablePointer<AVFrame>) -> CMSampleBuffer? {
        let fmt = AVPixelFormat(rawValue: f.pointee.format)
        let tenBit: Bool, fullRange: Bool
        if fmt == AV_PIX_FMT_YUV420P { tenBit = false; fullRange = false }
        else if fmt == AV_PIX_FMT_YUVJ420P { tenBit = false; fullRange = true }
        else if fmt == AV_PIX_FMT_YUV420P10LE { tenBit = true; fullRange = false }
        else { giveUp(); return nil }   // a layout this doesn't paint: leave it to the normal path
        let sw = Int(f.pointee.width), sh = Int(f.pointee.height)
        guard sw > 1, sh > 1, let sy = f.pointee.data.0, let su = f.pointee.data.1, let sv = f.pointee.data.2 else { return nil }
        // Halve big pictures: the little window can't show 4K, and it's a quarter of the work and memory.
        let half = sw > 2000
        let ow = (half ? sw / 2 : sw) & ~1, oh = (half ? sh / 2 : sh) & ~1
        let pf: OSType = tenBit ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
            : (fullRange ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        guard let pb = makeBuffer(ow, oh, pf) else { return nil }
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let dyRaw = CVPixelBufferGetBaseAddressOfPlane(pb, 0), let dcRaw = CVPixelBufferGetBaseAddressOfPlane(pb, 1) else { return nil }
        let dyStride = CVPixelBufferGetBytesPerRowOfPlane(pb, 0), dcStride = CVPixelBufferGetBytesPerRowOfPlane(pb, 1)
        let syStride = Int(f.pointee.linesize.0), suStride = Int(f.pointee.linesize.1), svStride = Int(f.pointee.linesize.2)
        let step = half ? 2 : 1

        if tenBit {
            // FFmpeg's 10-bit samples sit in the low bits; Apple's (P010) in the high bits.
            for y in 0..<oh {
                let src = UnsafeRawPointer(sy + y * step * syStride).assumingMemoryBound(to: UInt16.self)
                let dst = (dyRaw + y * dyStride).assumingMemoryBound(to: UInt16.self)
                if half {
                    let src2 = UnsafeRawPointer(sy + (y * 2 + 1) * syStride).assumingMemoryBound(to: UInt16.self)
                    for x in 0..<ow {
                        let s = UInt32(src[2 * x]) + UInt32(src[2 * x + 1]) + UInt32(src2[2 * x]) + UInt32(src2[2 * x + 1])
                        dst[x] = UInt16(truncatingIfNeeded: (s >> 2) << 6)
                    }
                } else {
                    for x in 0..<ow { dst[x] = src[x] << 6 }
                }
            }
            for y in 0..<(oh / 2) {
                let u = UnsafeRawPointer(su + y * step * suStride).assumingMemoryBound(to: UInt16.self)
                let v = UnsafeRawPointer(sv + y * step * svStride).assumingMemoryBound(to: UInt16.self)
                let dst = (dcRaw + y * dcStride).assumingMemoryBound(to: UInt16.self)
                for x in 0..<(ow / 2) { dst[2 * x] = u[x * step] << 6; dst[2 * x + 1] = v[x * step] << 6 }
            }
        } else {
            for y in 0..<oh {
                let dst = (dyRaw + y * dyStride).assumingMemoryBound(to: UInt8.self)
                if half {
                    let a = sy + (y * 2) * syStride, b = sy + (y * 2 + 1) * syStride
                    for x in 0..<ow {
                        let s = UInt16(a[2 * x]) + UInt16(a[2 * x + 1]) + UInt16(b[2 * x]) + UInt16(b[2 * x + 1])
                        dst[x] = UInt8(truncatingIfNeeded: s >> 2)
                    }
                } else {
                    memcpy(dst, sy + y * syStride, ow)
                }
            }
            for y in 0..<(oh / 2) {
                let u = su + y * step * suStride, v = sv + y * step * svStride
                let dst = (dcRaw + y * dcStride).assumingMemoryBound(to: UInt8.self)
                for x in 0..<(ow / 2) { dst[2 * x] = u[x * step]; dst[2 * x + 1] = v[x * step] }
            }
        }

        let ts = f.pointee.best_effort_timestamp != Self.noPTS ? f.pointee.best_effort_timestamp : f.pointee.pts
        guard ts != Self.noPTS else { return nil }
        let seconds = Double(ts) / 1_000_000
        if let sub = subtitleAt(seconds), let o = overlay(for: sub, w: ow, h: oh, tenBit: tenBit, fullRange: fullRange) {
            blend(o, y: dyRaw, yStride: dyStride, c: dcRaw, cStride: dcStride, tenBit: tenBit)
        }
        for (k, v) in attachments { CVBufferSetAttachment(pb, k, v, .shouldPropagate) }
        return wrap(pb, pts: CMTime(value: ts, timescale: 1_000_000))
    }

    private func makeBuffer(_ w: Int, _ h: Int, _ pf: OSType) -> CVPixelBuffer? {
        if pool == nil || poolKey.w != w || poolKey.h != h || poolKey.format != pf {
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: pf,
                kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            ]
            var p: CVPixelBufferPool?
            CVPixelBufferPoolCreate(kCFAllocatorDefault, [kCVPixelBufferPoolMinimumBufferCountKey as String: 4] as CFDictionary,
                                    attrs as CFDictionary, &p)
            pool = p; poolKey = (w, h, pf); outFormat = nil
        }
        guard let pool else { return nil }
        var pb: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pb) == kCVReturnSuccess else { return nil }
        return pb
    }

    private func wrap(_ image: CVPixelBuffer, pts: CMTime) -> CMSampleBuffer? {
        if outFormat == nil || !CMVideoFormatDescriptionMatchesImageBuffer(outFormat!, imageBuffer: image) {
            var f: CMVideoFormatDescription?
            CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: image, formatDescriptionOut: &f)
            outFormat = f
        }
        guard let fmt = outFormat else { return nil }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: pts, decodeTimeStamp: .invalid)
        var sb: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: image, formatDescription: fmt,
                                                 sampleTiming: &timing, sampleBufferOut: &sb)
        return sb
    }

    // MARK: - The subtitle, ready to paint

    /// The subtitle as picture values, worked out once per line: brightness and opacity per pixel, colour and
    /// opacity per 2×2 block (colour is stored at half size in these pictures).
    private struct Overlay {
        let x: Int, y: Int, w: Int, h: Int        // even, inside the picture
        let luma: [UInt16], alpha: [UInt8]       // w × h
        let chroma: [UInt16], chromaAlpha: [UInt8] // (w/2 × h/2) × 2 (Cb, Cr) and w/2 × h/2
    }

    private func overlay(for sub: EngineSubtitle, w: Int, h: Int, tenBit: Bool, fullRange: Bool) -> Overlay? {
        if let k = overlayFor, k.sub == sub, k.w == w, k.h == h { return overlay }
        overlayFor = (sub, w, h)
        overlay = makeOverlay(sub, w: w, h: h, tenBit: tenBit, fullRange: fullRange)
        return overlay
    }

    private func makeOverlay(_ sub: EngineSubtitle, w: Int, h: Int, tenBit: Bool, fullRange: Bool) -> Overlay? {
        guard let drawn = render(sub, w: w, h: h) else { return nil }
        let rgba = drawn.0, rect = drawn.1
        // Fit to even edges inside the picture.
        let x0 = max(0, Int(rect.minX)) & ~1, y0 = max(0, Int(rect.minY)) & ~1
        let x1 = min(w, Int(rect.maxX.rounded(.up))) & ~1, y1 = min(h, Int(rect.maxY.rounded(.up))) & ~1
        let ow = x1 - x0, oh = y1 - y0
        guard ow >= 2, oh >= 2 else { return nil }
        let iw = rgba.width, ih = rgba.height
        let (kr, kb): (Double, Double) = bt2020 ? (0.2627, 0.0593) : (0.2126, 0.0722)
        let kg = 1 - kr - kb
        let scale: Double = tenBit ? 4 : 1
        let yLow = fullRange ? 0 : 16 * scale, yRange = (fullRange ? 255 : 219) * scale
        let cMid = 128 * scale, cRange = (fullRange ? 255 : 224) * scale
        var luma = [UInt16](repeating: 0, count: ow * oh), alpha = [UInt8](repeating: 0, count: ow * oh)
        var cb = [Double](repeating: 0, count: (ow / 2) * (oh / 2)), cr = cb, ca = cb
        rgba.pixels.withUnsafeBufferPointer { px in
            for yy in 0..<oh {
                // Where this row of the picture falls in the drawn subtitle (it may be drawn at another size).
                let sy = min(ih - 1, Int(Double(y0 + yy) - rect.minY) * ih / max(1, Int(rect.height)))
                guard sy >= 0 else { continue }
                for xx in 0..<ow {
                    let sx = min(iw - 1, Int(Double(x0 + xx) - rect.minX) * iw / max(1, Int(rect.width)))
                    guard sx >= 0 else { continue }
                    let i = (sy * iw + sx) * 4
                    let a = Double(px[i + 3]) / 255
                    guard a > 0.002 else { continue }
                    // Drawn colours are premultiplied by their opacity.
                    let r = Double(px[i]) / 255 / a, g = Double(px[i + 1]) / 255 / a, b = Double(px[i + 2]) / 255 / a
                    let yv = (kr * r + kg * g + kb * b) * peak
                    let cbv = (b * peak - yv) / (2 * (1 - kb)), crv = (r * peak - yv) / (2 * (1 - kr))
                    let o = yy * ow + xx
                    luma[o] = UInt16(max(0, min(yLow + yRange, yLow + yv * yRange)))
                    alpha[o] = UInt8(min(255, a * 255))
                    let c = (yy / 2) * (ow / 2) + xx / 2
                    cb[c] += cbv * a; cr[c] += crv * a; ca[c] += a
                }
            }
        }
        var chroma = [UInt16](repeating: 0, count: (ow / 2) * (oh / 2) * 2), chromaAlpha = [UInt8](repeating: 0, count: (ow / 2) * (oh / 2))
        for c in 0..<ca.count where ca[c] > 0 {
            chroma[2 * c] = UInt16(max(0, min(2 * cMid, cMid + cb[c] / ca[c] * cRange)))
            chroma[2 * c + 1] = UInt16(max(0, min(2 * cMid, cMid + cr[c] / ca[c] * cRange)))
            chromaAlpha[c] = UInt8(min(255, ca[c] / 4 * 255))
        }
        return Overlay(x: x0, y: y0, w: ow, h: oh, luma: luma, alpha: alpha, chroma: chroma, chromaAlpha: chromaAlpha)
    }

    private func blend(_ o: Overlay, y: UnsafeMutableRawPointer, yStride: Int, c: UnsafeMutableRawPointer, cStride: Int, tenBit: Bool) {
        for row in 0..<o.h {
            for col in 0..<o.w {
                let i = row * o.w + col
                let a = UInt32(o.alpha[i])
                guard a > 0 else { continue }
                if tenBit {
                    let p = (y + (o.y + row) * yStride).assumingMemoryBound(to: UInt16.self) + o.x + col
                    let old = UInt32(p.pointee >> 6)
                    p.pointee = UInt16(truncatingIfNeeded: ((old * (255 - a) + UInt32(o.luma[i]) * a) / 255) << 6)
                } else {
                    let p = (y + (o.y + row) * yStride).assumingMemoryBound(to: UInt8.self) + o.x + col
                    p.pointee = UInt8(truncatingIfNeeded: (UInt32(p.pointee) * (255 - a) + UInt32(o.luma[i]) * a) / 255)
                }
            }
        }
        let cw = o.w / 2
        for row in 0..<(o.h / 2) {
            for col in 0..<cw {
                let i = row * cw + col
                let a = UInt32(o.chromaAlpha[i])
                guard a > 0 else { continue }
                for k in 0..<2 {
                    let v = UInt32(o.chroma[2 * i + k])
                    if tenBit {
                        let p = (c + (o.y / 2 + row) * cStride).assumingMemoryBound(to: UInt16.self) + (o.x / 2 + col) * 2 + k
                        let old = UInt32(p.pointee >> 6)
                        p.pointee = UInt16(truncatingIfNeeded: ((old * (255 - a) + v * a) / 255) << 6)
                    } else {
                        let p = (c + (o.y / 2 + row) * cStride).assumingMemoryBound(to: UInt8.self) + (o.x / 2 + col) * 2 + k
                        p.pointee = UInt8(truncatingIfNeeded: (UInt32(p.pointee) * (255 - a) + v * a) / 255)
                    }
                }
            }
        }
    }

    /// RGBA pixels of the subtitle and where they go in the picture (in picture pixels, top-left origin).
    private func render(_ sub: EngineSubtitle, w: Int, h: Int) -> ((pixels: [UInt8], width: Int, height: Int), CGRect)? {
        switch sub {
        case .image(let img, let frac):
            let rect = CGRect(x: frac.minX * Double(w), y: frac.minY * Double(h), width: frac.width * Double(w), height: frac.height * Double(h))
            let iw = max(1, Int(rect.width.rounded())), ih = max(1, Int(rect.height.rounded()))
            guard let px = draw(iw, ih, { ctx in ctx.interpolationQuality = .high; ctx.draw(img, in: CGRect(x: 0, y: 0, width: iw, height: ih)) })
            else { return nil }
            return ((px, iw, ih), rect)
        case .text(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let size = max(14, Double(h) * 0.055)
            let font = CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
            let bold = CTFontCreateCopyWithSymbolicTraits(font, size, nil, .traitBold, .traitBold) ?? font
            var align = CTTextAlignment.center
            let para: CTParagraphStyle = withUnsafePointer(to: &align) { p in
                var setting = CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: p)
                return CTParagraphStyleCreate(&setting, 1)
            }
            let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1), black = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.9)
            func attributed(stroke: Bool) -> CFAttributedString {
                var attrs: [NSAttributedString.Key: Any] = [
                    NSAttributedString.Key(kCTFontAttributeName as String): bold,
                    NSAttributedString.Key(kCTParagraphStyleAttributeName as String): para,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): stroke ? black : white,
                ]
                if stroke {
                    attrs[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = black
                    attrs[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = 14.0   // % of the font size, outline only
                }
                return NSAttributedString(string: trimmed, attributes: attrs) as CFAttributedString
            }
            let maxWidth = Double(w) * 0.9
            let fill = CTFramesetterCreateWithAttributedString(attributed(stroke: false))
            let outline = CTFramesetterCreateWithAttributedString(attributed(stroke: true))
            let fit = CTFramesetterSuggestFrameSizeWithConstraints(fill, CFRange(location: 0, length: 0), nil,
                                                                   CGSize(width: maxWidth, height: Double(h) * 0.5), nil)
            let pad = size * 0.2
            let iw = Int((fit.width + pad * 2).rounded(.up)), ih = Int((fit.height + pad * 2).rounded(.up))
            guard iw > 0, ih > 0 else { return nil }
            let box = CGRect(x: pad, y: pad, width: fit.width + 1, height: fit.height + 1)
            guard let px = draw(iw, ih, { ctx in
                for setter in [outline, fill] {
                    let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), CGPath(rect: box, transform: nil), nil)
                    CTFrameDraw(frame, ctx)
                }
            }) else { return nil }
            // Centred near the bottom, like the subtitles Huefin draws in the full-screen player.
            let rect = CGRect(x: (Double(w) - Double(iw)) / 2, y: Double(h) * 0.94 - Double(ih), width: Double(iw), height: Double(ih))
            return ((px, iw, ih), rect)
        }
    }

    private func draw(_ w: Int, _ h: Int, _ body: (CGContext) -> Void) -> [UInt8]? {
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ok = px.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            body(ctx)
            return true
        }
        return ok ? px : nil
    }
}
#endif
