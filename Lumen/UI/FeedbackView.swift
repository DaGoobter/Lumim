import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

extension JellyfinClient {
    /// Sends feedback (a bug, a comment, anything) to whoever runs this server. It lands on the Feedback list of the
    /// Huefin DJ plugin's page in the server's dashboard, with the app, version and device so problems are easy to trace.
    func sendFeedback(_ text: String, screen: String? = nil) async throws {
        #if os(tvOS)
        let app = "Huefin for Apple TV"
        #else
        let app = UIDevice.current.userInterfaceIdiom == .pad ? "Huefin for iPad" : "Huefin for iPhone"
        #endif
        _ = try await send("HuefinDJ/Feedback", body: [
            "Text": text, "App": app, "Version": Self.version, "Device": deviceName, "Screen": screen ?? "",
        ])
    }
}

/// "Send Feedback": type anything (a bug, an idea, a comment) and it goes to the server's admin.
struct FeedbackView: View {
    let client: JellyfinClient
    @State private var text = ""
    @State private var sending = false
    @State private var result: String?

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                TextField("Found a bug? Have an idea? Anything goes.", text: $text, axis: .vertical)
                    .lineLimit(5...12)
            } footer: {
                Text("This goes to whoever runs this Jellyfin server. Huefin adds the app version and device, so a problem is easier to track down.")
            }
            Section {
                Button(sending ? "Sending…" : "Send") { Task { await send() } }
                    .disabled(trimmed.isEmpty || sending)
            }
            if let result {
                Section { Text(result) }
            }
        }
        .navigationTitle("Send Feedback")
    }

    private func send() async {
        sending = true
        defer { sending = false }
        do {
            try await client.sendFeedback(trimmed)
            result = "Thanks! Your feedback was sent."
            text = ""
        } catch {
            result = "Couldn't send it. The server needs the Huefin DJ plugin (the admin can add it under Dashboard → Plugins)."
        }
    }
}
