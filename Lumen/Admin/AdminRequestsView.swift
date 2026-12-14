import SwiftUI
import UserNotifications

/// Requests waiting for approval (Seerr), right in the Server Dashboard: approve or decline without leaving Huefin.
struct AdminRequestsCard: View {
    @Environment(AppState.self) private var app
    @State private var seerr = Seerr.shared
    @State private var pending: [Seerr.Request] = []
    @State private var recent: [Seerr.Request] = []
    @State private var loaded = false
    @State private var busy: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Requests").font(.sora(.title2).weight(.bold))
                if !pending.isEmpty {
                    Text("\(pending.count)")
                        .font(.sora(.caption).weight(.heavy)).foregroundStyle(.black)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(AdminPalette.orange))
                }
                Spacer()
                NavigationLink { RequestsView() } label: {
                    Text("All requests").font(.sora(.footnote)).foregroundStyle(.secondary)
                }
            }
            if !seerr.isConfigured || !seerr.canManage {
                AdminCard {
                    Text(seerr.isConfigured
                         ? "Your requests account can't approve requests. Give it the Manage Requests permission in Seerr."
                         : "Connect requests (Search → Request it) to approve and decline them here.")
                        .font(.sora(.footnote)).foregroundStyle(.secondary)
                }
            } else if loaded && pending.isEmpty {
                AdminCard {
                    HStack(spacing: 14) {
                        Image(systemName: "checkmark.seal.fill").font(.sora(.title2)).foregroundStyle(AdminPalette.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("All caught up").font(.sora(.headline))
                            Text("No requests are waiting for approval.").font(.sora(.footnote)).foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                ForEach(pending) { r in row(r, actions: true) }
            }
            if seerr.canManage && !recent.isEmpty {
                Text("Recently approved").font(.sora(.headline)).foregroundStyle(.secondary).padding(.top, 4)
                ForEach(recent.prefix(6)) { r in row(r, actions: false) }
            }
        }
        .task(id: seerr.isConfigured) { await load() }
    }

    private func row(_ r: Seerr.Request, actions: Bool) -> some View {
        AdminCard {
            HStack(spacing: 14) {
                AsyncImage(url: r.posterURL) { img in img.resizable().scaledToFill() } placeholder: { Color.white.opacity(0.06) }
                    .frame(width: 54, height: 81)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(r.title ?? "…").font(.sora(.headline)).lineLimit(2)
                    Text(subtitle(r)).font(.sora(.caption)).foregroundStyle(.secondary).lineLimit(2)
                    if !actions { Text(r.stateText).font(.sora(.caption).weight(.semibold)).foregroundStyle(AdminPalette.green) }
                }
                Spacer(minLength: 0)
                if actions {
                    if busy.contains(r.id) { ProgressView() } else {
                        VStack(spacing: 8) {
                            Button { act(r) { try await seerr.approve(r.id) } } label: {
                                Label("Approve", systemImage: "checkmark").font(.sora(.subheadline).weight(.bold))
                                    .padding(.horizontal, 14).padding(.vertical, 8)
                                    .background(Capsule().fill(AdminPalette.green)).foregroundStyle(.black)
                            }
                            Button { act(r) { try await seerr.decline(r.id) } } label: {
                                Label("Decline", systemImage: "xmark").font(.sora(.subheadline).weight(.semibold))
                                    .padding(.horizontal, 14).padding(.vertical, 8)
                                    .background(Capsule().strokeBorder(.white.opacity(0.25))).foregroundStyle(.white)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func subtitle(_ r: Seerr.Request) -> String {
        var parts: [String] = [r.mediaType == "tv" ? "Show" : "Movie"]
        if r.mediaType == "tv" { parts.append(r.seasons.isEmpty ? "All seasons" : (r.seasons.count == 1 ? "Season \(r.seasons[0])" : "Seasons " + r.seasons.map(String.init).joined(separator: ", "))) }
        if !r.requestedBy.isEmpty { parts.append("Asked by \(r.requestedBy)") }
        if let d = r.createdAt { parts.append(d.formatted(.relative(presentation: .named))) }
        return parts.joined(separator: " · ")
    }

    private func act(_ r: Seerr.Request, _ work: @escaping () async throws -> Void) {
        busy.insert(r.id)
        Task {
            try? await work()
            busy.remove(r.id)
            await load()
            await RequestWatcher.shared.check(notify: false)
        }
    }

    private func load() async {
        await seerr.activate(accountKey: app.session?.key, jellyfinURL: app.session?.serverURL, client: app.client)
        guard seerr.isConfigured, seerr.canManage else { loaded = true; return }
        async let p = seerr.requests(filter: "pending", take: 30)
        async let a = seerr.requests(filter: "approved", take: 8)
        pending = await withTitles(p)
        recent = await withTitles(a)
        loaded = true
    }

    private func withTitles(_ list: [Seerr.Request]) async -> [Seerr.Request] {
        await withTaskGroup(of: (Int, String?, String?).self) { group in
            for r in list { group.addTask { let d = await Seerr.shared.details(r); return (r.id, d.title, d.poster) } }
            var found: [Int: (String?, String?)] = [:]
            for await (id, t, p) in group { found[id] = (t, p) }
            return list.map { var r = $0; r.title = found[r.id]?.0; r.posterPath = found[r.id]?.1; return r }
        }
    }
}

/// Watches for new requests (for people who can approve them): keeps the waiting count for the Server Dashboard
/// badge and shows a notification when something new comes in. Checks when Huefin opens or comes back to the front.
@MainActor @Observable
final class RequestWatcher: NSObject, UNUserNotificationCenterDelegate {
    static let shared = RequestWatcher()
    private(set) var pending = 0
    private let seenKey = "huefin.requests.notifiedPending"

    func check(notify: Bool = true) async {
        guard let count = await Seerr.shared.pendingCount() else { pending = 0; return }
        pending = count
        let last = UserDefaults.standard.integer(forKey: seenKey)
        UserDefaults.standard.set(count, forKey: seenKey)
        guard notify, count > last else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        guard (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) == true else { return }
        let content = UNMutableNotificationContent()
        let new = count - last
        content.title = new == 1 ? "New request" : "\(new) new requests"
        content.body = count == 1 ? "1 request is waiting for your approval." : "\(count) requests are waiting for your approval."
        content.sound = .default
        try? await center.add(UNNotificationRequest(identifier: "huefin.requests", content: content, trigger: nil))
    }

    // Show it even while Huefin is open.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
