import SwiftUI

/// The colour you pick in Settings → Appearance: progress bars, the playhead, sliders and switches.
/// Each section keeps its own colour on its tab and headings unless "Section colours" is off (then the accent too).
enum Accent {
    static let key = "huefin.accent"
    static let sectionColorsKey = "huefin.sectionColors"

    struct Choice: Identifiable { let id: String; let name: String; let color: Color }
    static let choices: [Choice] = [
        Choice(id: "sky", name: "Sky", color: Color(red: 0.239, green: 0.663, blue: 1.0)),       // #3DA9FF
        Choice(id: "mint", name: "Mint", color: Color(red: 0.243, green: 0.941, blue: 0.627)),    // #3EF0A0
        Choice(id: "coral", name: "Coral", color: Color(red: 1.0, green: 0.302, blue: 0.427)),    // #FF4D6D
        Choice(id: "violet", name: "Violet", color: Color(red: 0.608, green: 0.361, blue: 1.0)),  // #9B5CFF
        Choice(id: "amber", name: "Amber", color: Color(red: 1.0, green: 0.651, blue: 0.169)),    // #FFA62B
        Choice(id: "sun", name: "Sun", color: Color(red: 1.0, green: 0.894, blue: 0.361)),        // #FFE45C
    ]
    static func color(for id: String) -> Color { choices.first { $0.id == id }?.color ?? choices[0].color }
    static var current: Color { color(for: UserDefaults.standard.string(forKey: key) ?? "sky") }
}

/// A progress line in the accent colour (cards, the hero, music).
struct AccentProgressFill: View {
    @AppStorage(Accent.key) private var accent = "sky"
    var body: some View {
        let c = Accent.color(for: accent)
        Capsule().fill(c).shadow(color: c.opacity(0.7), radius: 5)
    }
}

/// "huefin": white letters with all six colours glowing softly beneath them (no stripe).
struct HuefinWordmark: View {
    var size: CGFloat
    private let hues: [Color] = [Color(red: 1, green: 0.302, blue: 0.427), Color(red: 1, green: 0.651, blue: 0.169),
                                 Color(red: 0.243, green: 0.941, blue: 0.627), Color(red: 0.239, green: 0.663, blue: 1),
                                 Color(red: 0.608, green: 0.361, blue: 1)]
    var body: some View {
        Text("huefin")
            .font(HuefinType.available ? .custom("Sora", size: size).weight(.heavy) : .system(size: size, weight: .heavy))
            .tracking(-size * 0.035)
            .foregroundStyle(.white)
            .shadow(color: .white.opacity(0.45), radius: size / 8)
            .background(
                HStack(spacing: -size * 0.25) {
                    ForEach(hues.indices, id: \.self) { i in Circle().fill(hues[i]).frame(width: size * 0.75, height: size * 0.75) }
                }
                .blur(radius: size * 0.33)
                .opacity(0.75)
            )
    }
}
