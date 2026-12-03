import SwiftUI

/// Lyrics for the song playing. Synced lyrics light up the line being sung and keep it in the middle; plain
/// lyrics are shown as they are (on Apple TV, where nothing can be scrolled by hand, they follow the song along).
struct LyricsView: View {
    let lyrics: Lyrics
    /// Where the song is, in seconds.
    let time: Double
    var duration: Double = 0
    var fontSize: CGFloat = 26
    var lineSpacing: CGFloat = 18
    /// Tap a synced line to jump there (iPhone/iPad).
    var onSeek: ((Double) -> Void)? = nil

    private var current: Int? { lyrics.currentIndex(at: time) }

    /// Plain lyrics on Apple TV: roughly where in the text the song is.
    private var estimated: Int? {
        #if os(tvOS)
        guard !lyrics.isSynced, duration > 0, !lyrics.lines.isEmpty else { return nil }
        let i = Int((time / duration) * Double(lyrics.lines.count))
        return lyrics.lines[min(max(0, i), lyrics.lines.count - 1)].id
        #else
        return nil
        #endif
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: lineSpacing) {
                    ForEach(Array(lyrics.lines.enumerated()), id: \.element.id) { i, line in
                        row(line, index: i)
                    }
                }
                .padding(.vertical, 120)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .mask(LinearGradient(stops: [
                .init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                .init(color: .black, location: 0.88), .init(color: .clear, location: 1),
            ], startPoint: .top, endPoint: .bottom))
            .onAppear { follow(proxy, animated: false) }
            .onChange(of: current) { _, _ in follow(proxy, animated: true) }
            .onChange(of: estimated) { _, _ in follow(proxy, animated: true) }
            .onChange(of: lyrics) { _, _ in follow(proxy, animated: false) }
        }
    }

    @ViewBuilder
    private func row(_ line: Lyrics.Line, index: Int) -> some View {
        let text = Text(line.text.isEmpty ? (lyrics.isSynced ? "♪" : " ") : line.text)
            .font(.system(size: fontSize, weight: lyrics.isSynced ? .bold : .semibold))
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(line.id)
        if lyrics.isSynced {
            let isCurrent = index == current
            let past = current.map { index < $0 } ?? false
            text
                .foregroundStyle(.white.opacity(isCurrent ? 1 : (past ? 0.35 : 0.45)))
                .scaleEffect(isCurrent ? 1.03 : 1, anchor: .leading)
                .animation(.easeOut(duration: 0.25), value: isCurrent)
                .contentShape(Rectangle())
                .onTapGesture { if let t = line.time, let onSeek { onSeek(t) } }
        } else {
            text.foregroundStyle(.white.opacity(0.85))
        }
    }

    private func follow(_ proxy: ScrollViewProxy, animated: Bool) {
        let target: Int?
        if lyrics.isSynced {
            target = current.map { lyrics.lines[$0].id } ?? lyrics.lines.first?.id
        } else {
            target = estimated
        }
        guard let target else { return }
        if animated {
            withAnimation(.easeInOut(duration: 0.45)) { proxy.scrollTo(target, anchor: UnitPoint(x: 0.5, y: 0.4)) }
        } else {
            proxy.scrollTo(target, anchor: UnitPoint(x: 0.5, y: 0.4))
        }
    }
}
