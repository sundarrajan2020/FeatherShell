import AppKit
import SwiftTerm

extension NSColor {
    convenience init(hex: Int) {
        self.init(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                  blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

enum ThemeStyle: String, CaseIterable { case finder = "Native", warp = "Warp Colors" }

enum ThemeMode: String, CaseIterable {
    case system = "Match System", light = "Light", dark = "Dark"

    func colors(_ style: ThemeStyle, _ warp: WarpSettings?, systemDark: Bool) -> ColorSet {
        let dark = self == .system ? systemDark : self == .dark
        if style == .finder { return dark ? .finderDark : .finderLight }
        // Warp can be set to one fixed theme instead of following macOS.
        if self == .system, let warp, !warp.followsSystem, let fixed = ColorSet(warp: warp.theme ?? "dark") { return fixed }
        return (dark ? warp?.darkTheme : warp?.lightTheme).flatMap(ColorSet.init(warp:)) ?? (dark ? .plainDark : .plainLight)
    }
}

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

/// Window colours. The Finder style uses macOS's own colours, so it follows the accent colour and
/// accessibility settings; the Warp style mixes them from the terminal colours.
enum Theme {
    static var colors = ColorSet.finderDark
    static var style = ThemeStyle.finder
    private static var finder: Bool { style == .finder }

    private static func mix(_ amount: Double) -> NSColor {
        func part(_ shift: Int) -> Int {
            let b = Double(colors.background >> shift & 255), t = Double(colors.text >> shift & 255)
            return Int(b + (t - b) * amount) << shift
        }
        return NSColor(hex: part(16) | part(8) | part(0))
    }
    // Plain colours: terminals cannot use ones that change by themselves.
    static var background: NSColor { mix(0) }
    static var terminalText: NSColor { mix(1) }

    /// Laid over the see-through material: Finder's sidebar is only faintly tinted by the desktop.
    static var sidebar: NSColor { finder ? (colors.isDark ? NSColor(hex: 0x2A2A2C) : .white).withAlphaComponent(0.72) : mix(0.06) }
    static var panel: NSColor { finder ? NSColor(hex: colors.isDark ? 0x2C2C2E : 0xFFFFFF) : mix(0.08) }
    /// Light edge around floating panels.
    static var edge: NSColor { finder ? .white.withAlphaComponent(colors.isDark ? 0.1 : 0.9) : mix(0.14) }
    static var control: NSColor { finder ? .labelColor.withAlphaComponent(0.06) : mix(0.12) }
    static var selected: NSColor { finder ? .labelColor.withAlphaComponent(0.11) : mix(0.19) }
    static var line: NSColor { finder ? .separatorColor : mix(0.17) }
    static var idle: NSColor { finder ? .secondaryLabelColor : mix(0.5) }
    static var dim: NSColor { finder ? .secondaryLabelColor : mix(0.7) }
    static var text: NSColor { finder ? .labelColor : mix(1) }
    static var accent: NSColor { finder ? .controlAccentColor : NSColor(hex: colors.accent) }
    /// Finder shows the selected sidebar item in the accent colour.
    /// Shifted lighter or darker so it stays readable on the grey selection.
    static var selectedText: NSColor {
        guard finder else { return text }
        guard let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) else { return text }
        return (colors.isDark ? accent.blended(withFraction: 0.6, of: .white) : accent.blended(withFraction: 0.4, of: .black)) ?? text
    }
    static var icon: NSColor { text }
    static var green: NSColor { finder ? .systemGreen : NSColor(hex: colors.isDark ? 0x8FDC9B : 0x1E7B34) }
    static var orange: NSColor { finder ? .systemOrange : attention }
    /// Orange that stays readable as text.
    static var attention: NSColor { NSColor(hex: colors.isDark ? 0xFFAB70 : 0xB5480B) }

    static var toast: NSColor { finder ? panel : mix(1) }
    static var toastText: NSColor { finder ? .labelColor : mix(0) }
    static var toastDim: NSColor { finder ? .secondaryLabelColor : mix(0.22) }

    static var ansi: [SwiftTerm.Color] {
        colors.ansi.map { c in
            SwiftTerm.Color(red: UInt16(c >> 16 & 255) * 257, green: UInt16(c >> 8 & 255) * 257, blue: UInt16(c & 255) * 257)
        }
    }
}

/// Zoom for the whole window: 1 is normal size.
enum Zoom {
    static let steps: [CGFloat] = [0.7, 0.8, 0.9, 1, 1.1, 1.25, 1.4, 1.6, 1.8, 2]
    static var scale: CGFloat = 1
    static func next(_ direction: Int) -> CGFloat {
        direction > 0 ? steps.first { $0 > scale + 0.01 } ?? steps.last! : steps.last { $0 < scale - 0.01 } ?? steps[0]
    }
}

/// A length at the current zoom.
func u(_ length: CGFloat) -> CGFloat { (length * Zoom.scale).rounded() }

func uiFont(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { .systemFont(ofSize: size * Zoom.scale, weight: weight) }

enum Fonts {
    /// Hack is Warp's default font. It is bundled with this app and visible only to it.
    static func registerBundled() {
        var dir = Bundle.main.resourceURL?.appendingPathComponent("Fonts")
        #if SELFTEST
        dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath + "/Resources/Fonts")
        #endif
        guard let dir, let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for f in files where f.pathExtension == "ttf" { CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil) }
    }

    static func terminal(name: String?, size: CGFloat) -> NSFont {
        for family in [name, "Hack"].compactMap({ $0 }) {
            if let f = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size) ?? NSFont(name: family, size: size) { return f }
        }
        return .monospacedSystemFont(ofSize: size, weight: .regular)
    }
}

func label(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular, color: NSColor? = nil) -> NSTextField {
    let l = NSTextField(labelWithString: text)
    l.font = uiFont(size, weight)
    l.textColor = color ?? Theme.text
    l.lineBreakMode = .byTruncatingTail
    return l
}

func shortPath(_ path: String) -> String {
    let home = NSHomeDirectory()
    return path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
}

func durationText(_ seconds: TimeInterval) -> String {
    let s = Int(seconds.rounded())
    if seconds < 1 { return "under 1s" }
    if s < 60 { return "\(s)s" }
    return s < 3600 ? "\(s / 60)m \(s % 60)s" : "\(s / 3600)h \(s % 3600 / 60)m"
}
