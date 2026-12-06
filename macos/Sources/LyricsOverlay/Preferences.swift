import AppKit
import Foundation
import Observation
import SwiftUI

enum OverlayStyle: String, CaseIterable, Identifiable {
    /// Liquid Glass on macOS 26 and later; falls back to `.blur` before that.
    case glass
    /// Frosted blur of whatever is behind the overlay.
    case blur
    /// Text with a shadow and no card.
    case minimal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .glass: "Glass"
        case .blur: "Blur"
        case .minimal: "Text only"
        }
    }
}

/// How the overlay moves from one lyric line to the next.
enum LineAnimation: String, CaseIterable, Identifiable {
    /// The next line slides up and grows into the main line's place.
    case scroll
    /// The old line blurs out as the new one blurs in.
    case fade
    /// Lines swap instantly.
    case none

    var id: String { rawValue }

    var title: String {
        switch self {
        case .scroll: "Scroll up"
        case .fade: "Fade"
        case .none: "None"
        }
    }
}

/// Whether clicks on the overlay reach it or the window underneath.
enum ClickThroughMode: String, CaseIterable, Identifiable {
    /// The overlay takes clicks: drag it anywhere, right-click for the menu.
    case off
    /// Every click goes to the window underneath.
    case on
    /// Clicks go through the lyrics, but a small handle above them can be
    /// dragged and right-clicked.
    case handle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: "Off"
        case .on: "On"
        case .handle: "On, with drag handle"
        }
    }
}

/// Where the card's colour comes from.
enum BackgroundColorMode: String, CaseIterable, Identifiable {
    /// Dark behind light text, light behind dark text.
    case neutral
    /// Taken from the current song's album artwork, like Spotify's lyrics view.
    case artwork
    /// A colour the user picks.
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .neutral: "Neutral"
        case .artwork: "Match song"
        case .custom: "Custom"
        }
    }
}

enum FontWeightOption: String, CaseIterable, Identifiable {
    case regular, medium, semibold, bold, heavy

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var weight: Font.Weight {
        switch self {
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        }
    }
}

/// The built-in fonts offered ahead of installed font families. Stored in
/// preferences by `id`; any other stored value is a font family name.
enum SystemFontChoice: String, CaseIterable, Identifiable {
    case rounded = "system:rounded"
    case standard = "system:default"
    case serif = "system:serif"
    case monospaced = "system:monospaced"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rounded: "SF Pro Rounded"
        case .standard: "SF Pro"
        case .serif: "New York"
        case .monospaced: "SF Mono"
        }
    }

    var design: Font.Design {
        switch self {
        case .rounded: .rounded
        case .standard: .default
        case .serif: .serif
        case .monospaced: .monospaced
        }
    }
}

/// User settings, persisted in UserDefaults as they change.
@MainActor @Observable
final class Preferences {
    // MARK: Text
    /// A `SystemFontChoice` id, or an installed font family name.
    var fontFamily: String {
        didSet { defaults.set(fontFamily, forKey: Key.fontFamily) }
    }
    var fontWeight: FontWeightOption {
        didSet { defaults.set(fontWeight.rawValue, forKey: Key.fontWeight) }
    }
    var fontSize: Double {
        didSet { defaults.set(fontSize, forKey: Key.fontSize) }
    }
    /// sRGB hex, e.g. "FFFFFF". Use `textColor` from views.
    var textColorHex: String {
        didSet { defaults.set(textColorHex, forKey: Key.textColorHex) }
    }
    /// 0 = no shadow, 1 = strong outline-like shadow.
    var textShadow: Double {
        didSet { defaults.set(textShadow, forKey: Key.textShadow) }
    }
    var showNextLine: Bool {
        didSet { defaults.set(showNextLine, forKey: Key.showNextLine) }
    }
    var lineAnimation: LineAnimation {
        didSet { defaults.set(lineAnimation.rawValue, forKey: Key.lineAnimation) }
    }

    // MARK: Card
    var style: OverlayStyle {
        didSet { defaults.set(style.rawValue, forKey: Key.style) }
    }
    var overlayWidth: Double {
        didSet { defaults.set(overlayWidth, forKey: Key.overlayWidth) }
    }
    /// Space between the lyrics and the card's edge, in points.
    var padding: Double {
        didSet { defaults.set(padding, forKey: Key.padding) }
    }
    /// 0 = invisible card, 1 = fully opaque card.
    var backgroundOpacity: Double {
        didSet { defaults.set(backgroundOpacity, forKey: Key.backgroundOpacity) }
    }
    /// How strongly the card shows its colour (see `backgroundColorMode`). 0 = none.
    var backgroundTint: Double {
        didSet { defaults.set(backgroundTint, forKey: Key.backgroundTint) }
    }
    var backgroundColorMode: BackgroundColorMode {
        didSet {
            defaults.set(backgroundColorMode.rawValue, forKey: Key.backgroundColorMode)
            // A light tint suits the neutral card, but a colour needs a strong one
            // to look like that colour rather than a hint of it.
            if oldValue == .neutral, backgroundColorMode != .neutral, backgroundTint < 0.7 {
                backgroundTint = 0.85
            }
        }
    }
    /// sRGB hex for `.custom` mode.
    var customBackgroundHex: String {
        didSet { defaults.set(customBackgroundHex, forKey: Key.customBackgroundHex) }
    }

    // MARK: Behaviour
    /// Positive values show lyrics earlier, negative later.
    var timingOffsetMs: Int {
        didSet { defaults.set(timingOffsetMs, forKey: Key.timingOffsetMs) }
    }
    var clickThrough: ClickThroughMode {
        didSet { defaults.set(clickThrough.rawValue, forKey: Key.clickThroughMode) }
    }
    var hideWhenNotPlaying: Bool {
        didSet { defaults.set(hideWhenNotPlaying, forKey: Key.hideWhenNotPlaying) }
    }

    var textColor: Color {
        get { Color(hex: textColorHex) ?? .white }
        set { textColorHex = newValue.hexString ?? Default.textColorHex }
    }

    var customBackgroundColor: Color {
        get { Color(hex: customBackgroundHex) ?? .black }
        set { customBackgroundHex = newValue.hexString ?? Default.customBackgroundHex }
    }

    /// Whether the text colour is light, so backgrounds and shadows should be dark.
    var textIsLight: Bool {
        (Color(hex: textColorHex) ?? .white).luminance > 0.5
    }

    /// The lyrics font at `size` points, in the chosen family and weight.
    /// A family that has since been uninstalled falls back to the system font.
    func font(size: Double) -> Font {
        if let system = SystemFontChoice(rawValue: fontFamily) {
            return .system(size: size, weight: fontWeight.weight, design: system.design)
        }
        return .custom(fontFamily, size: size).weight(fontWeight.weight)
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.fontFamily: Default.fontFamily,
            Key.fontWeight: Default.fontWeight.rawValue,
            Key.backgroundColorMode: Default.backgroundColorMode.rawValue,
            Key.customBackgroundHex: Default.customBackgroundHex,
            Key.fontSize: Default.fontSize,
            Key.textColorHex: Default.textColorHex,
            Key.textShadow: Default.textShadow,
            Key.showNextLine: Default.showNextLine,
            Key.lineAnimation: Default.lineAnimation.rawValue,
            Key.style: Default.style.rawValue,
            Key.overlayWidth: Default.overlayWidth,
            Key.padding: Default.padding,
            Key.backgroundOpacity: Default.backgroundOpacity,
            Key.backgroundTint: Default.backgroundTint,
            Key.timingOffsetMs: 0,
            Key.hideWhenNotPlaying: false,
        ])
        fontFamily = defaults.string(forKey: Key.fontFamily) ?? Default.fontFamily
        fontWeight = FontWeightOption(rawValue: defaults.string(forKey: Key.fontWeight) ?? "") ?? Default.fontWeight
        backgroundColorMode = BackgroundColorMode(rawValue: defaults.string(forKey: Key.backgroundColorMode) ?? "")
            ?? Default.backgroundColorMode
        customBackgroundHex = defaults.string(forKey: Key.customBackgroundHex) ?? Default.customBackgroundHex
        fontSize = defaults.double(forKey: Key.fontSize)
        textColorHex = defaults.string(forKey: Key.textColorHex) ?? Default.textColorHex
        textShadow = defaults.double(forKey: Key.textShadow)
        showNextLine = defaults.bool(forKey: Key.showNextLine)
        lineAnimation = LineAnimation(rawValue: defaults.string(forKey: Key.lineAnimation) ?? "") ?? Default.lineAnimation
        style = OverlayStyle(rawValue: defaults.string(forKey: Key.style) ?? "") ?? Default.style
        overlayWidth = defaults.double(forKey: Key.overlayWidth)
        padding = defaults.double(forKey: Key.padding)
        backgroundOpacity = defaults.double(forKey: Key.backgroundOpacity)
        backgroundTint = defaults.double(forKey: Key.backgroundTint)
        timingOffsetMs = defaults.integer(forKey: Key.timingOffsetMs)
        // Earlier builds stored click-through as a plain on/off flag.
        clickThrough = ClickThroughMode(rawValue: defaults.string(forKey: Key.clickThroughMode) ?? "")
            ?? (defaults.bool(forKey: Key.legacyClickThrough) ? .on : .off)
        hideWhenNotPlaying = defaults.bool(forKey: Key.hideWhenNotPlaying)
    }

    /// Puts every text and card setting back to its default. Leaves timing and behaviour alone.
    func resetAppearance() {
        fontFamily = Default.fontFamily
        fontWeight = Default.fontWeight
        backgroundColorMode = Default.backgroundColorMode
        customBackgroundHex = Default.customBackgroundHex
        fontSize = Default.fontSize
        textColorHex = Default.textColorHex
        textShadow = Default.textShadow
        showNextLine = Default.showNextLine
        lineAnimation = Default.lineAnimation
        style = Default.style
        overlayWidth = Default.overlayWidth
        padding = Default.padding
        backgroundOpacity = Default.backgroundOpacity
        backgroundTint = Default.backgroundTint
    }

    private enum Default {
        static let fontFamily = SystemFontChoice.rounded.rawValue
        static let fontWeight = FontWeightOption.semibold
        static let backgroundColorMode = BackgroundColorMode.neutral
        static let customBackgroundHex = "2A2A2A"
        static let fontSize = 26.0
        static let textColorHex = "FFFFFF"
        static let textShadow = 0.6
        static let showNextLine = true
        static let lineAnimation = LineAnimation.fade
        static let style = OverlayStyle.glass
        static let overlayWidth = 620.0
        static let padding = 24.0
        static let backgroundOpacity = 1.0
        static let backgroundTint = 0.4
    }

    private enum Key {
        static let fontFamily = "fontFamily"
        static let fontWeight = "fontWeight"
        static let backgroundColorMode = "backgroundColorMode"
        static let customBackgroundHex = "customBackgroundColor"
        static let fontSize = "fontSize"
        static let textColorHex = "textColor"
        static let textShadow = "textShadow"
        static let showNextLine = "showNextLine"
        static let lineAnimation = "lineAnimation"
        static let style = "overlayStyle"
        static let overlayWidth = "overlayWidth"
        static let padding = "padding"
        static let backgroundOpacity = "backgroundOpacity"
        static let backgroundTint = "backgroundTint"
        static let timingOffsetMs = "timingOffsetMs"
        static let clickThroughMode = "clickThroughMode"
        static let legacyClickThrough = "clickThrough"
        static let hideWhenNotPlaying = "hideWhenNotPlaying"
    }
}

extension Color {
    /// Parses "RRGGBB" or "#RRGGBB" as sRGB.
    init?(hex: String) {
        var digits = hex.trimmingCharacters(in: .whitespaces)
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    var hexString: String? {
        guard let rgb = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        func byte(_ component: CGFloat) -> Int { Int((min(max(component, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent))
    }

    /// Perceived brightness from 0 (black) to 1 (white).
    var luminance: Double {
        guard let rgb = NSColor(self).usingColorSpace(.sRGB) else { return 1 }
        return 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent
    }
}
