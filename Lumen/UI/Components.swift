import SwiftUI
import CoreText

enum Theme {
    // Huefin palette: Cinema OLED Neutral surfaces with curated accents and Liquid Glass controls.
    static let red = Color(red: 1.0, green: 0.30, blue: 0.43)        // #FF4D6D
    static let orange = Color(red: 1.0, green: 0.65, blue: 0.17)     // #FFA62B
    static let yellow = Color(red: 1.0, green: 0.89, blue: 0.36)     // #FFE45C
    static let green = Color(red: 0.24, green: 0.94, blue: 0.63)     // #3EF0A0
    static let blue = Color(red: 0.24, green: 0.66, blue: 1.0)       // #3DA9FF
    static let violet = Color(red: 0.61, green: 0.36, blue: 1.0)     // #9B5CFF

    static let accent = red                                             // default when no section hue applies
    static let accent2 = red

    /// Light value for the Huefin look, dark value for Night.
    static func look(_ light: UIColor, _ dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
    private static func hex(_ v: UInt32, _ a: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: a)
    }

    static let background = look(hex(0x000000), hex(0x000000))          // True OLED Cinema black
    static let card = look(hex(0x14151A), hex(0x14151A))                // Inset grouped OLED card
    static let midnight = look(hex(0x1C1C1E), hex(0x1C1C1E))            // iOS secondary grouped surface
    static let ink = Color(red: 0.035, green: 0.039, blue: 0.051)        // #090A0D, text on light/Cloud pills
    static let paper = Color(red: 0.961, green: 0.961, blue: 0.969)      // #F5F5F7 Apple Cloud White
    /// Subtle hairline border for OLED cards and glass rims.
    static let hairline = look(UIColor.white.withAlphaComponent(0.10), UIColor.white.withAlphaComponent(0.10))
    /// Clear outline in OLED Cinema mode.
    static let outline = look(.clear, .clear)
    /// Quiet fills behind rows and chips.
    static let wash = look(UIColor.white.withAlphaComponent(0.08), UIColor.white.withAlphaComponent(0.08))
    static let secondaryText = look(hex(0x98989D), hex(0x98989D))       // Apple secondary label gray

    /// Each section's hue (used when "Section colours on tabs" is enabled).
    static let home = red, library = blue, live = yellow, downloads = green, search = orange, music = violet

    /// The full rainbow: progress, highlights, the brand mark.
    static let spectrum = LinearGradient(colors: [red, orange, yellow, green, blue, violet],
                                         startPoint: .leading, endPoint: .trailing)
    /// Cool side of the spectrum: fills that carry white text stay readable.
    static let gradient = LinearGradient(colors: [blue, violet, red],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Native Apple SF Pro by default, or bundled Sora when opted into in Settings.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold, relativeTo style: Font.TextStyle = .title) -> Font {
        if !HuefinLayoutPrefs.useSystemFont && HuefinFont.available {
            return .custom(HuefinFont.family, size: size, relativeTo: style).weight(weight)
        }
        return .system(size: size, weight: weight, design: .default)
    }
}

/// The chosen look: always dark OLED cinema.
enum Appearance {
    static let key = "huefin.appearance"
    static var isNight: Bool { true }
}

/// Registers Sora (in Lumen/Fonts) so the app can use it.
enum HuefinFont {
    static let family = "Sora"
    static let available: Bool = {
        for style in ["Regular", "SemiBold", "Bold", "ExtraBold"] {
            if let url = Bundle.main.url(forResource: "Sora-\(style)", withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
        return !UIFont.fontNames(forFamilyName: family).isEmpty
    }()
}

// MARK: - Liquid Glass & Outline

extension View {
    /// Applies Apple's native iOS 26 Liquid Glass where supported, falling back cleanly to `.ultraThinMaterial` on iOS 17–18 and Xcode 16 toolchains.
    @ViewBuilder
    func huefinGlass<S: InsettableShape>(in shape: S, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
        }
        #else
        self
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
        #endif
    }
}

/// Cards, posters and tiles: crisp 0.5pt hairline border and calm OLED shadow.
struct Outlined: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var radius: CGFloat = 12
    var line: CGFloat = 0.5
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if scheme == .dark {
            content
                .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.35), radius: 10, y: 5)
        } else {
            content
                .overlay(shape.strokeBorder(Theme.ink.opacity(0.9), lineWidth: line))
                .shadow(color: Theme.ink.opacity(0.12), radius: 10, y: 5)
        }
    }
}

/// Subtle hairline border for secondary pills.
struct Sticker: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var radius: CGFloat = 16
    var depth: CGFloat = 2
    var pressed = false
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if scheme == .dark {
            content.overlay(shape.strokeBorder(Theme.hairline, lineWidth: 0.5))
        } else {
            content
                .overlay(shape.strokeBorder(Theme.ink.opacity(0.9), lineWidth: 1.75))
                .background(shape.fill(Theme.ink.opacity(0.9)).offset(x: pressed ? 0 : depth, y: pressed ? 0 : depth))
                .offset(x: pressed ? depth / 2 : 0, y: pressed ? depth / 2 : 0)
        }
    }
}

extension View {
    func outlined(_ radius: CGFloat = 12, line: CGFloat = 0.5) -> some View { modifier(Outlined(radius: radius, line: line)) }
    func sticker(_ radius: CGFloat = 16, depth: CGFloat = 2, pressed: Bool = false) -> some View {
        modifier(Sticker(radius: radius, depth: depth, pressed: pressed))
    }
}

// MARK: - Section hue

private struct HueKey: EnvironmentKey { static let defaultValue: Color = Theme.red }
extension EnvironmentValues {
    /// The hue of the section you're in when Section colours are enabled.
    var hue: Color {
        get { self[HueKey.self] }
        set { self[HueKey.self] = newValue }
    }
}

extension View {
    /// Colors this part of the app when Section colours are enabled; otherwise uses the user's chosen accent.
    func sectionHue(_ color: Color) -> some View {
        modifier(SectionHueModifier(color: color))
    }
}

/// The user's chosen accent across controls (or section hue if "Section colours on tabs" is enabled).
private struct SectionHueModifier: ViewModifier {
    let color: Color
    @AppStorage(Accent.key) private var accent = Accent.defaultID
    @AppStorage(Accent.sectionColorsKey) private var sectionColors = false
    func body(content: Content) -> some View {
        let a = Accent.color(for: accent)
        content.environment(\.hue, sectionColors ? color : a).tint(a).accentColor(a)
    }
}

/// Calm elevation shadow and subtle press scale for primary actions.
struct HueLift: ViewModifier {
    var pressed: Bool
    func body(content: Content) -> some View {
        content
            .shadow(color: .black.opacity(pressed ? 0.20 : 0.40), radius: pressed ? 6 : 12, y: 4)
            .scaleEffect(pressed ? 0.97 : 1)
    }
}

// MARK: - Images

struct RemoteImage: View {
    let url: URL?

    var body: some View {
        CachedImage(url: url, contentMode: .fill) { Rectangle().fill(Theme.card) }
    }
}

/// Artwork scaled to fit, never cropped.
struct FitImage: View {
    let url: URL?

    var body: some View {
        CachedImage(url: url, contentMode: .fit)
    }
}

/// Full, uncropped backdrop. Fills the width on phones; on wide screens (iPad, landscape)
/// it's capped in height and centered, with the ambient glow filling the sides.
struct ArtHeader: View {
    let url: URL?
    let width: CGFloat
    let maxHeight: CGFloat

    private var height: CGFloat { max(1, min(width * 9 / 16, maxHeight)) }

    var body: some View {
        FitImage(url: url)
            .frame(width: width, height: height)
            .mask(
                LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: 0.9),
                    .init(color: .black.opacity(0), location: 1),
                ], startPoint: .top, endPoint: .bottom)
            )
            .shadow(color: .black.opacity(0.35), radius: 20, y: 10)
    }
}

/// A subtle, blurred wash of the artwork behind the top of the page for calm cinema depth.
struct AmbientGlow: View {
    let url: URL?
    let size: CGSize

    var body: some View {
        RemoteImage(url: url)
            .frame(width: size.width, height: size.height * 0.8)
            .blur(radius: 70)
            .opacity(0.22)
            .clipped()
            .mask(LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom))
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

/// Shows a title logo when the server has one, otherwise falls back to text.
struct LogoOrTitle: View {
    let url: URL?
    let title: String
    var maxHeight: CGFloat = 90

    var body: some View {
        if let url {
            AsyncImage(url: url) { phase in
                if case .success(let image) = phase {
                    image.resizable().scaledToFit()
                        .frame(maxWidth: 300, maxHeight: maxHeight, alignment: .leading)
                        .shadow(color: .black.opacity(0.5), radius: 10)
                } else {
                    titleText
                }
            }
        } else {
            titleText
        }
    }

    private var titleText: some View {
        Text(title).font(Theme.display(32, .bold, relativeTo: .largeTitle)).lineLimit(2)
            .shadow(color: .black.opacity(0.5), radius: 8)
    }
}

// MARK: - Cards

struct PosterCard: View {
    @Environment(AppState.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    let item: BaseItem
    /// When false the card fills its grid cell.
    var fixedWidth = true

    private var subtitleLine: String {
        let parts = [item.productionYear.map(String.init), item.mediaSources?.first?.badges.first].compactMap { $0 }
        return parts.isEmpty ? " " : parts.joined(separator: " · ")
    }

    var body: some View {
        let width: CGFloat = sizeClass == .regular ? 180 : 128
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(2 / 3, contentMode: .fit)
                .overlay { RemoteImage(url: app.client?.posterURL(for: item)) }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(alignment: .topTrailing) { WatchedBadge(item: item) }
                .outlined(12)
            Text(item.displayTitle).font(.sora(.caption).weight(.semibold)).lineLimit(1)
            Text(subtitleLine).font(.sora(.caption2)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: fixedWidth ? width : nil)
    }
}

struct LandscapeCard: View {
    @Environment(AppState.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    let item: BaseItem
    /// Show the title artwork (Thumb) instead of the episode still — used on Home.
    var titleArt = false

    private var eyebrow: String? {
        if item.progress != nil {
            return item.timeLeftText.map { "CONTINUE · \($0.uppercased())" } ?? "CONTINUE"
        }
        if item.episodeLabel != nil {
            return "UP NEXT"
        }
        return nil
    }

    var body: some View {
        let width: CGFloat = sizeClass == .regular ? 380 : 290
        VStack(alignment: .leading, spacing: 3) {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay { RemoteImage(url: titleArt ? app.client?.thumbCardURL(for: item) : app.client?.landscapeURL(for: item)) }
                .overlay {
                    LinearGradient(colors: [.black.opacity(0.45), .clear, .black.opacity(0.75)],
                                   startPoint: .top, endPoint: .bottom)
                        .allowsHitTesting(false)
                }
                .overlay(alignment: .topLeading) {
                    if let eyebrow {
                        Text(eyebrow)
                            .font(.sora(.caption2).weight(.bold))
                            .tracking(0.6)
                            .foregroundStyle(Accent.current)
                            .shadow(color: .black.opacity(0.65), radius: 4)
                            .padding(.horizontal, 12).padding(.top, 10)
                    }
                }
                .overlay(alignment: .bottom) {
                    if let p = item.progress {
                        ProgressBar(value: p).padding(.horizontal, 12).padding(.bottom, 10)
                            .shadow(color: .black.opacity(0.5), radius: 4)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .outlined(14)
                .padding(.bottom, 6)
            if let top = item.episodeLabel ?? item.productionYear.map(String.init) {
                Text(top).font(.sora(.caption).weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
            }
            Text(item.displayTitle).font(.sora(.subheadline).weight(.bold)).lineLimit(1)
            if let left = item.timeLeftText {
                Text(left).font(.sora(.caption).weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(width: width)
    }
}

struct ProgressBar: View {
    let value: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22))
                AccentProgressFill().frame(width: geo.size.width * value)
            }
        }
        .frame(height: 3)
    }
}

struct WatchedBadge: View {
    @AppStorage(Accent.key) private var accent = Accent.defaultID
    let item: BaseItem
    var body: some View {
        let fill = Accent.color(for: accent)
        let fg = Accent.foreground(for: accent)
        if item.userData?.played == true {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(fg)
                .frame(width: 22, height: 22)
                .background(fill, in: Circle())
                .shadow(color: .black.opacity(0.35), radius: 4)
                .padding(6)
        } else if let n = item.userData?.unplayedItemCount, n > 0 {
            Text("\(n)")
                .font(.sora(.caption2).weight(.bold))
                .foregroundStyle(fg)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(fill, in: Capsule())
                .shadow(color: .black.opacity(0.35), radius: 4)
                .padding(6)
        }
    }
}

struct Badge: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.sora(.caption2).weight(.semibold))
            .foregroundStyle(Color(red: 0.90, green: 0.90, blue: 0.92))
            .padding(.horizontal, 7).padding(.vertical, 3.5)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75))
    }
}

// MARK: - Layout

struct Shelf<Content: View>: View {
    let title: String
    var showChevron = false
    let content: Content

    init(_ title: String, showChevron: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.showChevron = showChevron
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ShelfTitle(title, showChevron: showChevron).padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) { content }
                    .scrollTargetLayout()
                    .padding(.horizontal, 20)
            }
            .scrollTargetBehavior(.viewAligned)
        }
    }
}

struct ShelfTitle: View {
    let title: String
    var showChevron = false
    init(_ title: String, showChevron: Bool = false) {
        self.title = title
        self.showChevron = showChevron
    }
    var body: some View {
        HStack(spacing: 5) {
            Text(title).font(Theme.display(20, .bold, relativeTo: .title3))
            if showChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct ErrorBanner: View {
    let message: String
    var retry: (() -> Void)?
    var body: some View {
        VStack(spacing: 10) {
            Label(message, systemImage: "wifi.exclamationmark").font(.sora(.footnote))
            if let retry { Button("Try again", action: retry).buttonStyle(SecondaryButtonStyle()) }
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
        .padding(.horizontal)
    }
}

// MARK: - Buttons

/// A pill filled with the user's chosen accent and high-contrast ink text.
struct PrimaryButtonStyle: ButtonStyle {
    @AppStorage(Accent.key) private var accent = Accent.defaultID
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.display(16, .semibold, relativeTo: .headline))
            .padding(.horizontal, 22).padding(.vertical, 13)
            .background(Accent.color(for: accent), in: Capsule())
            .foregroundStyle(Accent.foreground(for: accent))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

/// The main "Play": Cloud White pill with optional Solar Eclipse prism aura.
struct PlayButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.display(16, .bold, relativeTo: .headline))
            .padding(.horizontal, 24).padding(.vertical, 13)
            .background(Theme.paper, in: Capsule())
            .foregroundStyle(Theme.ink)
            .solarEclipse(slot: .heroPlay, in: Capsule())
            .modifier(HueLift(pressed: configuration.isPressed))
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Cards lift slightly and shrink on press, like tvOS focus.
struct CardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .brightness(configuration.isPressed ? 0.04 : 0)
            .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.display(15, .semibold, relativeTo: .subheadline))
            .padding(.horizontal, 18).padding(.vertical, 12)
            .huefinGlass(in: Capsule(), interactive: true)
            .foregroundStyle(.primary)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Circular Liquid Glass icon button style used for Apple TV action clusters.
struct GlassCircleButtonStyle: ButtonStyle {
    var size: CGFloat = 44
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 18, weight: .semibold))
            .frame(width: size, height: size)
            .huefinGlass(in: Circle(), interactive: true)
            .foregroundStyle(.primary)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.24, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Decides where tapping an item goes.
struct ItemRouter: View {
    let item: BaseItem
    var body: some View {
        switch item.type ?? "" {
        case "CollectionFolder" where item.collectionType == "music",
             "UserView" where item.collectionType == "music":
            MusicLibraryView(library: item)
        case "CollectionFolder" where item.collectionType == "books",
             "UserView" where item.collectionType == "books":
            BooksLibraryView(library: item)
        case "CollectionFolder" where item.collectionType == "livetv",
             "UserView" where item.collectionType == "livetv":
            LiveTVView()
        case "Book", "AudioBook":
            BookDetailView(book: item)
        case "MusicAlbum":
            AlbumView(album: item)
        case "Playlist" where item.mediaType == "Audio":
            AlbumView(album: item)
        case "MusicArtist":
            ArtistView(artist: item)
        case "CollectionFolder", "Folder", "BoxSet", "UserView", "Playlist":
            LibraryGridView(parent: item)
        case "Season" where item.seriesId != nil:
            // A season (e.g. "Season 1" on Home's Latest row) opens its show's page on that season, not a page
            // whose Play button would ask the server to play the season itself.
            ItemDetailView(itemId: item.seriesId ?? item.id, preview: nil, startSeason: item.id)
        default:
            ItemDetailView(itemId: item.id, preview: item)
        }
    }
}
