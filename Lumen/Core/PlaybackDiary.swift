import Foundation
import AVFoundation

/// A short diary of one playback: what was asked for, what each step answered, and how it ended.
/// When playback goes wrong (an error, closing before the picture ever appeared, or repeated stalls),
/// the diary is sent to the person's own Jellyfin server (Dashboard → Logs, "upload_Huefin…"), so problems
/// can be fixed without anyone having to describe them. Nothing is sent anywhere else, and addresses are
/// stripped of keys and tokens first. Settings → "Send problem reports to my server" turns it off.
@MainActor
final class PlaybackDiary {
    static let enabledKey = "huefin.problemReports"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    private let opened = Date()
    private let player: String
    private let title: String
    private var lines: [String] = []
    private var problem: String?
    private var everPlayed = false
    private var stalls = 0
    private var ended = false

    init(player: String, title: String) {
        self.player = player
        self.title = title
        note("opened")
    }

    func note(_ s: String) {
        guard lines.count < 200 else { return }
        lines.append(String(format: "%7.2fs  ", Date().timeIntervalSince(opened)) + Self.clean(s))
    }

    /// The picture (or sound) has started at some point.
    var hasPlayed: Bool { everPlayed }

    func playing() {
        if !everPlayed { note("playing") }
        everPlayed = true
    }

    func stalled(_ detail: String = "") {
        stalls += 1
        note("stall #\(stalls) \(detail)")
    }

    func failed(_ why: String) {
        if problem == nil { problem = why }
        note("problem: \(why)")
    }

    /// Something looked wrong without stopping playback (e.g. frames arriving too late to show): send on close.
    private var flagged: String?
    func flag(_ why: String) {
        if flagged == nil { flagged = why }
        note("flagged: \(why)")
    }

    /// The person pressed "Send a playback report": send what's here now (playback carries on).
    func sendNow(client: JellyfinClient?, extra: String = "") {
        if !extra.isEmpty { note(extra) }
        upload(client: client, why: "sent by you from the player", force: true)
    }

    /// Call once when the player closes. Sends the diary only when something went wrong.
    func end(client: JellyfinClient?, reason: String = "closed") {
        guard !ended else { return }
        ended = true
        note(reason)
        let seconds = Date().timeIntervalSince(opened)
        var why: String?
        if let problem { why = "error: \(problem)" }
        else if !everPlayed && seconds > 1.5 { why = "closed after \(Int(seconds)) s without the picture ever starting" }
        else if stalls >= 3 { why = "\(stalls) stalls" }
        else if let flagged { why = flagged }
        guard let why else { return }
        upload(client: client, why: why, force: false)
    }

    private func upload(client: JellyfinClient?, why: String, force: Bool) {
        guard force || Self.enabled, let client else { return }
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        #if os(tvOS)
        let device = "Apple TV"
        #else
        let device = "iPhone/iPad"
        #endif
        let text = "Huefin problem report · \(device) · build \(build) · \(player)\n" +
            "Title: \(title)\nWhat went wrong: \(why)\n\n" + lines.joined(separator: "\n") + "\n"
        var req = URLRequest(url: client.baseURL.appendingPathComponent("ClientLog/Document"))
        req.httpMethod = "POST"
        req.setValue(client.authorizationHeader, forHTTPHeaderField: "Authorization")
        req.setValue("text/plain", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(text.utf8)
        Task.detached { _ = try? await URLSession.shared.data(for: req) }
    }

    /// Removes keys and tokens from anything that looks like an address (and from a quoted Token="…").
    private static let secrets = try? NSRegularExpression(pattern: "(api_key|apikey|x-emby-token|access_token|token|authorization)=[^&\\s\",)]+",
                                                          options: [.caseInsensitive])
    private static let quotedSecrets = try? NSRegularExpression(pattern: "(api_key|apikey|x-emby-token|access_token|token)=\"[^\"]*\"",
                                                                options: [.caseInsensitive])
    static func clean(_ s: String) -> String {
        var out = s
        if let re = quotedSecrets {
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: "$1=\"…\"")
        }
        if let re = secrets {
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: "$1=…")
        }
        return out
    }

    // MARK: What Apple's player knows

    /// Why Apple's player (AVPlayer) isn't playing, in one line: the player's state, the item's error with the error
    /// underneath it, the last entries of the item's error log (HTTP status, domain, comment, address) and its
    /// access log. Keys and tokens are taken out when the line is noted.
    static func describe(_ item: AVPlayerItem?, player: AVPlayer? = nil) -> String {
        var parts: [String] = []
        if let player {
            let state: String
            switch player.timeControlStatus {
            case .paused: state = "paused"
            case .playing: state = "playing"
            case .waitingToPlayAtSpecifiedRate: state = "waiting (\(player.reasonForWaitingToPlay?.rawValue ?? "no reason given"))"
            @unknown default: state = "unknown"
            }
            parts.append("player \(state)")
            if let e = player.error { parts.append("player error: \(describe(error: e))") }
        }
        guard let item else {
            parts.append("no video item")
            return parts.joined(separator: " · ")
        }
        let status: String
        switch item.status {
        case .readyToPlay: status = "ready"
        case .failed: status = "failed"
        case .unknown: status = "not ready yet"
        @unknown default: status = "unknown"
        }
        parts.append("item \(status)")
        if item.presentationSize != .zero { parts.append("picture \(Int(item.presentationSize.width))×\(Int(item.presentationSize.height))") }
        if let e = item.error { parts.append("item error: \(describe(error: e))") }
        if let events = item.errorLog()?.events, !events.isEmpty {
            let last = events.suffix(3).map { ev -> String in
                var line = "\(ev.errorStatusCode) \(ev.errorDomain)"
                if let c = ev.errorComment, !c.isEmpty { line += " \"\(c)\"" }
                if let server = ev.serverAddress { line += " server \(server)" }
                if let uri = ev.uri { line += " \(uri.prefix(220))" }
                return line
            }
            parts.append("error log (\(events.count)): " + last.joined(separator: " | "))
        } else {
            parts.append("error log empty")
        }
        if let ev = item.accessLog()?.events.last {
            var line = "access log: \(ev.numberOfMediaRequests) requests, \(ev.numberOfBytesTransferred) bytes, \(ev.numberOfStalls) stalls"
            line += String(format: ", startup %.1f s, asked %.1f Mbps, got %.1f Mbps", ev.startupTime,
                           ev.indicatedBitrate / 1_000_000, ev.observedBitrate / 1_000_000)
            if let server = ev.serverAddress { line += ", server \(server)" }
            if let uri = ev.uri { line += ", \(uri.prefix(220))" }
            parts.append(line)
        } else {
            parts.append("access log empty (nothing downloaded yet)")
        }
        return parts.joined(separator: " · ")
    }

    /// An error with its domain and code, and the error underneath it (where the real reason usually is).
    static func describe(error: Error) -> String {
        let ns = error as NSError
        var s = "\(ns.domain) \(ns.code) \(ns.localizedDescription)"
        if let reason = ns.localizedFailureReason { s += " (\(reason))" }
        if let u = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            s += " ← \(u.domain) \(u.code) \(u.localizedDescription)"
            if let deeper = u.userInfo[NSUnderlyingErrorKey] as? NSError { s += " ← \(deeper.domain) \(deeper.code)" }
        }
        return s
    }
}
