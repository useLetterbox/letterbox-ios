import SwiftUI
import UIKit

/// Your app's look for the chat. Anything you set here wins over the look
/// picked in Letterbox (Settings > Live chat > Mobile app); anything you
/// leave out follows Settings.
///
/// ```swift
/// var theme = LetterboxTheme()
/// theme.accentColor = UIColor(named: "Brand")   // its light and dark versions
/// theme.fontName = "Avenir Next"
/// theme.logo = UIImage(named: "Logo")
/// Letterbox.configure(appKey: "YOUR_APP_KEY", options: .init(theme: theme))
/// ```
public struct LetterboxTheme {
    public enum Appearance: Sendable {
        /// Light or dark, as the phone is set.
        case system, light, dark
    }

    public enum Bubbles: Sendable {
        /// The last message of a run has a tail, like Messages.
        case tails
        /// Plain rounded bubbles.
        case rounded
    }

    /// Their messages, buttons and links. A color from your asset catalog
    /// brings its dark mode version with it.
    public var accentColor: UIColor?
    /// Text on the accent color. Left out, it's white or near-black,
    /// whichever reads better.
    public var onAccentColor: UIColor?
    /// The team's message bubbles.
    public var teamBubbleColor: UIColor?
    /// Text in the team's bubbles.
    public var teamTextColor: UIColor?
    /// Behind the messages and the chat's first screen.
    public var backgroundColor: UIColor?
    /// A font your app includes, by its family name ("Avenir Next"). Text
    /// still grows and shrinks with the phone's text size setting.
    public var fontName: String?
    /// Your logo, from your app, in place of the one uploaded in Settings.
    public var logo: UIImage?
    public var bubbles: Bubbles?
    public var appearance: Appearance?

    public init(
        accentColor: UIColor? = nil,
        onAccentColor: UIColor? = nil,
        teamBubbleColor: UIColor? = nil,
        teamTextColor: UIColor? = nil,
        backgroundColor: UIColor? = nil,
        fontName: String? = nil,
        logo: UIImage? = nil,
        bubbles: Bubbles? = nil,
        appearance: Appearance? = nil
    ) {
        self.accentColor = accentColor
        self.onAccentColor = onAccentColor
        self.teamBubbleColor = teamBubbleColor
        self.teamTextColor = teamTextColor
        self.backgroundColor = backgroundColor
        self.fontName = fontName
        self.logo = logo
        self.bubbles = bubbles
        self.appearance = appearance
    }
}

// MARK: - The look, put together

/// The font the chat uses for every text style.
enum ChatFont {
    static var name: String?

    /// Each text style's size at the default text size; the system scales it.
    static func size(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: return 34
        case .title: return 28
        case .title2: return 22
        case .title3: return 20
        case .headline, .body: return 17
        case .callout: return 16
        case .subheadline: return 15
        case .footnote: return 13
        case .caption: return 12
        case .caption2: return 11
        default: return 17
        }
    }
}

extension Font {
    /// A text style in the app's font, if it set one, else the system's.
    static func chat(_ style: Font.TextStyle) -> Font {
        guard let name = ChatFont.name, !name.isEmpty else { return .system(style) }
        let font = Font.custom(name, size: ChatFont.size(style), relativeTo: style)
        return style == .headline ? font.weight(.semibold) : font
    }
}

extension UIColor {
    /// "#0f766e" or "0f766e".
    convenience init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt64(text, radix: 16) else { return nil }
        self.init(
            red: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }

    /// The light color, and the dark one in dark mode if there is one.
    static func pair(light: String, dark: String?) -> UIColor? {
        guard let lightColor = UIColor(hex: light) else { return nil }
        guard let dark, let darkColor = UIColor(hex: dark) else { return lightColor }
        return UIColor { $0.userInterfaceStyle == .dark ? darkColor : lightColor }
    }

    /// White or near-black text, whichever reads better on this color (the
    /// same rule as Letterbox's web chat), in light and dark mode.
    func readableText() -> UIColor {
        UIColor { traits in
            let base = self.resolvedColor(with: traits)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            guard base.getRed(&r, green: &g, blue: &b, alpha: &a) else { return .white }
            func channel(_ c: CGFloat) -> CGFloat {
                c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            let luminance = 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
            let ink: CGFloat = 0.0091 // #17181a
            let onWhite = 1.05 / (luminance + 0.05)
            let onInk = (luminance + 0.05) / (ink + 0.05)
            return onWhite >= onInk || onWhite >= 3
                ? .white
                : UIColor(red: 0x17 / 255, green: 0x18 / 255, blue: 0x1a / 255, alpha: 1)
        }
    }
}

extension ChatConfig {
    /// Their bubbles, buttons and links: the app's color, else the one in
    /// Settings (with its dark mode version).
    var brand: Color { Color(brandColor) }

    var onBrand: Color {
        if let text = theme.onAccentColor { return Color(text) }
        if theme.accentColor != nil { return Color(brandColor.readableText()) }
        return Color(UIColor.pair(light: textColor, dark: look?.darkTextColor) ?? .white)
    }

    private var brandColor: UIColor {
        theme.accentColor ?? UIColor.pair(light: color, dark: look?.darkColor) ?? .tintColor
    }

    /// The team's bubbles.
    var received: Color { theme.teamBubbleColor.map(Color.init) ?? ChatColors.received }
    var receivedText: Color { theme.teamTextColor.map(Color.init) ?? .primary }

    /// Behind the messages; nil keeps the system's.
    var background: Color? { theme.backgroundColor.map(Color.init) }

    /// Tails on the last bubble of a run, unless they picked plain ones.
    var tails: Bool {
        if let bubbles = theme.bubbles { return bubbles == .tails }
        return look?.bubbles != "rounded"
    }

    /// Light or dark whatever the phone says, if they picked one.
    var colorScheme: ColorScheme? {
        ChatConfig.scheme(theme.appearance) ?? ChatConfig.scheme(look?.appearance)
    }

    static func scheme(_ appearance: LetterboxTheme.Appearance?) -> ColorScheme? {
        switch appearance {
        case .light: return .light
        case .dark: return .dark
        default: return nil
        }
    }

    static func scheme(_ appearance: String?) -> ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}
