import Foundation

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

    /// Removes keys and tokens from anything that looks like an address.
    private static let secrets = try? NSRegularExpression(pattern: "(api_key|apikey|x-emby-token|token|authorization)=[^&\\s\",)]*",
                                                          options: [.caseInsensitive])
    static func clean(_ s: String) -> String {
        guard let re = secrets else { return s }
        return re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "$1=…")
    }
}
