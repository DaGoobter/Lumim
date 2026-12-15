import SwiftUI

/// The colour you pick in Settings → Appearance: progress bars, the playhead, sliders and switches.
/// Each section keeps its own colour on its tab and headings unless "Section colours" is off (then the accent too).
enum Accent {
    static let key = "huefin.accent"
    static let sectionColorsKey = "huefin.sectionColors"
    static let defaultID = "ice"

    struct Choice: Identifiable { let id: String; let name: String; let color: Color }
    static let choices: [Choice] = [
        Choice(id: "ice", name: "Ice", color: Color(red: 0.961, green: 0.961, blue: 0.969)),         // #F5F5F7
        Choice(id: "azure", name: "Azure", color: Color(red: 0.376, green: 0.647, blue: 0.980)),     // #60A5FA
        Choice(id: "emerald", name: "Emerald", color: Color(red: 0.204, green: 0.827, blue: 0.600)), // #34D399
        Choice(id: "amber", name: "Amber", color: Color(red: 0.984, green: 0.749, blue: 0.141)),     // #FBBF24
        Choice(id: "rose", name: "Rose", color: Color(red: 0.984, green: 0.443, blue: 0.522)),       // #FB7185
        Choice(id: "violet", name: "Violet", color: Color(red: 0.655, green: 0.545, blue: 0.980)),   // #A78BFA
    ]

    static func resolvedID(for id: String) -> String {
        switch id {
        case "sky": return "azure"
        case "mint": return "emerald"
        case "coral": return "rose"
        case "sun": return "amber"
        default: return choices.contains { $0.id == id } ? id : defaultID
        }
    }

    static func color(for id: String) -> Color {
        let resolved = resolvedID(for: id)
        return choices.first { $0.id == resolved }?.color ?? choices[0].color
    }

    static var current: Color { color(for: UserDefaults.standard.string(forKey: key) ?? defaultID) }

    static func foreground(for id: String) -> Color {
        switch resolvedID(for: id) {
        case "azure": return Color(red: 0.024, green: 0.075, blue: 0.145)
        case "emerald": return Color(red: 0.016, green: 0.122, blue: 0.082)
        case "amber": return Color(red: 0.122, green: 0.082, blue: 0.008)
        case "rose": return Color(red: 0.149, green: 0.024, blue: 0.051)
        case "violet": return Color(red: 0.086, green: 0.039, blue: 0.180)
        default: return Color(red: 0.035, green: 0.039, blue: 0.051)
        }
    }

    static var currentForeground: Color { foreground(for: UserDefaults.standard.string(forKey: key) ?? defaultID) }
}

/// User-configurable native iOS layout & typography preferences.
enum HuefinLayoutPrefs {
    static let recentTwoRowKey = "huefin.home.recentTwoRow"
    static let useSystemFontKey = "huefin.type.systemFont"

    static var recentTwoRow: Bool {
        UserDefaults.standard.object(forKey: recentTwoRowKey) as? Bool ?? true
    }

    static var useSystemFont: Bool {
        UserDefaults.standard.object(forKey: useSystemFontKey) as? Bool ?? true
    }
}

/// Where Huefin's orbiting prismatic Solar Eclipse aura appears across native Apple UI elements.
enum SolarEclipsePlacement: String, CaseIterable, Identifiable {
    case heroAndDJ = "hero-dj"
    case profileOrb = "profile-orb"
    case nowPlaying = "now-playing"
    case tabBar = "tab-bar"
    case off = "off"

    static let key = "huefin.solarEclipse"
    static let defaultPlacement: SolarEclipsePlacement = .tabBar
    var id: String { rawValue }

    var title: String {
        switch self {
        case .heroAndDJ: return "Hero Play & Active DJ"
        case .profileOrb: return "Account Avatar Ring"
        case .nowPlaying: return "Now Playing Only"
        case .tabBar: return "Bottom Tab Bar"
        case .off: return "Off"
        }
    }
}

private enum SolarEclipsePalette {
    static let colors: [Color] = [
        Color(red: 1.000, green: 0.463, blue: 0.580), // #FF7694
        Color(red: 1.000, green: 0.831, blue: 0.400), // #FFD466
        Color(red: 0.408, green: 0.910, blue: 0.635), // #68E8A2
        Color(red: 0.376, green: 0.729, blue: 1.000), // #60BAFF
        Color(red: 0.729, green: 0.573, blue: 1.000), // #BA92FF
        Color(red: 1.000, green: 0.463, blue: 0.580), // #FF7694
    ]
}

enum SolarEclipseSlot {
    case heroPlay
    case djCard
    case miniPlayer
    case nowPlayingArt
    case profileOrb
    case playerDiagnostics
}

struct SolarEclipseModifier<S: InsettableShape>: ViewModifier {
    let slot: SolarEclipseSlot
    let shape: S
    var isActive: Bool = true

    @AppStorage(SolarEclipsePlacement.key) private var rawPlacement = SolarEclipsePlacement.defaultPlacement.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var placement: SolarEclipsePlacement {
        SolarEclipsePlacement(rawValue: rawPlacement) ?? .defaultPlacement
    }

    private var shouldGlow: Bool {
        guard isActive else { return false }
        switch placement {
        case .heroAndDJ:
            return slot == .heroPlay || slot == .djCard || slot == .miniPlayer || slot == .nowPlayingArt
        case .profileOrb:
            return slot == .profileOrb
        case .nowPlaying:
            return slot == .djCard || slot == .miniPlayer || slot == .nowPlayingArt || slot == .playerDiagnostics
        case .tabBar, .off:
            return false
        }
    }

    func body(content: Content) -> some View {
        if shouldGlow {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { context in
                let degrees: Double = reduceMotion
                    ? 35
                    : (context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 7.5) / 7.5) * 360.0
                let gradient = AngularGradient(colors: SolarEclipsePalette.colors, center: .center, angle: .degrees(degrees))
                content
                    .background {
                        shape
                            .stroke(gradient, lineWidth: 4)
                            .blur(radius: 8)
                            .opacity(0.60)
                            .allowsHitTesting(false)
                    }
                    .overlay {
                        shape
                            .strokeBorder(gradient, lineWidth: 1.5)
                            .allowsHitTesting(false)
                    }
            }
        } else {
            content
        }
    }
}

/// Pure SwiftUI orbiting prismatic halo positioned behind the compact bottom tab bar without blocking system controls.
struct SolarEclipseTabHalo: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // iOS 26's iPhone dock: 21 pt in from each side, 60 pt tall, about 21 pt above the bottom edge of a Face ID
    // iPhone, with the tabs in a pill and Search in its own circle 8 pt to the right.
    private let side: CGFloat = 21, height: CGFloat = 60, gap: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            let bottomInset = geo.safeAreaInsets.bottom
            let lift = bottomInset > 0 ? max(bottomInset - 13, 8) : 8
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { context in
                let degrees: Double = reduceMotion
                    ? 35
                    : (context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 7.5) / 7.5) * 360.0
                let gradient = AngularGradient(colors: SolarEclipsePalette.colors, center: .center, angle: .degrees(degrees))
                HStack(spacing: gap) {
                    ring(Capsule(), gradient)
                    ring(Circle(), gradient).frame(width: height)
                }
                .frame(height: height)
                .padding(.horizontal, side)
                .padding(.bottom, lift)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .ignoresSafeArea(.keyboard)
        .allowsHitTesting(false)
    }

    private func ring<S: Shape>(_ shape: S, _ gradient: AngularGradient) -> some View {
        ZStack {
            shape.stroke(gradient, lineWidth: 6).blur(radius: 16).opacity(0.65)
            shape.stroke(gradient, lineWidth: 1.75).blur(radius: 2).opacity(0.70)
        }
    }
}

extension View {
    func solarEclipse<S: InsettableShape>(slot: SolarEclipseSlot, in shape: S, isActive: Bool = true) -> some View {
        modifier(SolarEclipseModifier(slot: slot, shape: shape, isActive: isActive))
    }
}

/// A progress line in the accent colour (cards, the hero, music).
struct AccentProgressFill: View {
    @AppStorage(Accent.key) private var accent = Accent.defaultID
    var body: some View {
        let c = Accent.color(for: accent)
        Capsule().fill(c).shadow(color: c.opacity(0.45), radius: 3)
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
