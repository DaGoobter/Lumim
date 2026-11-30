import SwiftUI

/// A short tour shown once, right after the first sign-in.
struct WelcomeTour: View {
    static let seenKey = "huefin.tourSeen"
    @Environment(\.dismiss) private var dismiss
    @AppStorage(WelcomeTour.seenKey) private var seen = false
    @State private var page = 0

    private struct Page { let symbol: String; let hue: Color; let title: String; let text: String }
    private let pages: [Page] = [
        Page(symbol: "play.rectangle.on.rectangle.fill", hue: Theme.red, title: "Plays almost anything",
             text: "The Huefin Engine plays MKV, TrueHD, DTS, Dolby Vision and anime subtitles straight from your server, untouched. No converting, no waiting."),
        Page(symbol: "sparkles", hue: Theme.yellow, title: "Picks up where you left off",
             text: "Continue Watching, Next Up and your favourite audio and subtitle choices follow you between iPhone, iPad and Apple TV."),
        Page(symbol: "appletvremote.gen4.fill", hue: Theme.blue, title: "Your phone runs the TV",
             text: "Tap the TV button on any title to play it on your Apple TV, then use Remote in Settings to pause, skip or type a search."),
        Page(symbol: "person.2.fill", hue: Theme.green, title: "Watch together, look back",
             text: "Start Watch Together from the player to stay in sync with friends, and open Huefin Rewind in Settings for your year in watching."),
    ]

    var body: some View {
        VStack(spacing: 24) {
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { i in
                    let p = pages[i]
                    VStack(spacing: 22) {
                        Spacer()
                        Image(systemName: p.symbol)
                            .font(.system(size: 54, weight: .bold)).foregroundStyle(Theme.ink)
                            .frame(width: 120, height: 120)
                            .background(RoundedRectangle(cornerRadius: 32, style: .continuous).fill(p.hue))
                            .sticker(32, depth: 3)
                            .accessibilityHidden(true)
                        Text(p.title).font(Theme.display(30)).multilineTextAlignment(.center)
                        Text(p.text).font(.sora(.body)).foregroundStyle(Theme.secondaryText)
                            .multilineTextAlignment(.center).frame(maxWidth: 440)
                        Spacer()
                    }
                    .padding(.horizontal, 28)
                    .tag(i)
                    .accessibilityElement(children: .combine)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            Button {
                if page < pages.count - 1 { withAnimation { page += 1 } } else { finish() }
            } label: {
                Text(page < pages.count - 1 ? "Next" : "Start watching").font(.sora(.headline))
                    .frame(maxWidth: 420).padding(.vertical, 16)
            }
            .buttonStyle(PlayButtonStyle())
            .padding(.horizontal, 28)
            Button("Skip") { finish() }.font(.sora(.subheadline)).foregroundStyle(Theme.secondaryText)
                .opacity(page < pages.count - 1 ? 1 : 0)
        }
        .padding(.bottom, 24)
        .background(Theme.background.ignoresSafeArea())
    }

    private func finish() { seen = true; dismiss() }
}
