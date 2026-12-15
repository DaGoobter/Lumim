import SwiftUI

/// Sora for every piece of text, at the sizes Apple's text styles would use (a touch smaller, as Sora runs wider),
/// still following the reader's text-size setting. `.font(.sora(.headline))` in place of `.font(.headline)`.
extension Font {
    static func sora(_ style: Font.TextStyle) -> Font {
        #if !os(tvOS)
        if HuefinLayoutPrefs.useSystemFont {
            return .system(style)
        }
        #endif
        guard HuefinType.available else { return .system(style) }
        let (size, weight) = HuefinType.metrics(style)
        return .custom("Sora", size: size, relativeTo: style).weight(weight)
    }
}

enum HuefinType {
    /// Registers the bundled Sora files once (Lumen/Fonts).
    static let available: Bool = {
        for style in ["Regular", "SemiBold", "Bold", "ExtraBold"] {
            if let url = Bundle.main.url(forResource: "Sora-\(style)", withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
        return !UIFont.fontNames(forFamilyName: "Sora").isEmpty
    }()

    static func metrics(_ style: Font.TextStyle) -> (CGFloat, Font.Weight) {
        let k: CGFloat = 0.94
        #if os(tvOS)
        switch style {
        case .largeTitle: return (76 * k, .heavy)
        case .title: return (57 * k, .bold)
        case .title2: return (48 * k, .bold)
        case .title3: return (38 * k, .semibold)
        case .headline: return (38 * k, .semibold)
        case .subheadline: return (29 * k, .regular)
        case .callout: return (31 * k, .regular)
        case .footnote: return (23 * k, .regular)
        case .caption: return (25 * k, .regular)
        case .caption2: return (23 * k, .regular)
        default: return (29 * k, .regular)
        }
        #else
        switch style {
        case .largeTitle: return (34 * k, .heavy)
        case .title: return (28 * k, .bold)
        case .title2: return (22 * k, .bold)
        case .title3: return (20 * k, .semibold)
        case .headline: return (17 * k, .semibold)
        case .subheadline: return (15 * k, .regular)
        case .callout: return (16 * k, .regular)
        case .footnote: return (13 * k, .regular)
        case .caption: return (12 * k, .regular)
        case .caption2: return (11 * k, .regular)
        default: return (17 * k, .regular)
        }
        #endif
    }
}
