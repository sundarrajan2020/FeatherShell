import Foundation

/// The parts of Warp's settings that affect how text looks. Read only; Feathershell never writes to Warp's files.
struct WarpSettings: Equatable {
    var followsSystem = false
    var theme: String?
    var lightTheme: String?
    var darkTheme: String?
    var fontName: String?
    var fontSize: Double?

    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".warp")
    static var file: URL {
        #if SELFTEST
        if let p = ProcessInfo.processInfo.environment["FEATHERSHELL_WARP_SETTINGS"] { return URL(fileURLWithPath: p) }
        #endif
        return folder.appendingPathComponent("settings.toml")
    }

    static func load() -> WarpSettings? {
        (try? String(contentsOf: file, encoding: .utf8)).map(WarpSettings.init(toml:))
    }

    init(toml: String) {
        var section = ""
        for raw in toml.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("["), let end = line.firstIndex(of: "]") {
                section = String(line[line.index(after: line.startIndex)..<end])
                continue
            }
            guard !line.hasPrefix("#"), let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            switch (section, key) {
            case ("appearance.themes", "system_theme"): followsSystem = value.hasPrefix("true")
            case ("appearance.themes", "theme"): theme = Self.themeName(value)
            case ("appearance.themes", "selected_system_themes"):
                lightTheme = Self.entry("light", in: value)
                darkTheme = Self.entry("dark", in: value)
            case ("appearance.themes.selected_system_themes", "light"): lightTheme = Self.themeName(value)
            case ("appearance.themes.selected_system_themes", "dark"): darkTheme = Self.themeName(value)
            case ("appearance.text", "font_name"): fontName = Self.quoted(value)
            case ("appearance.text", "font_size"): fontSize = Double(value.prefix { $0.isNumber || $0 == "." })
            default: break
            }
        }
    }

    private static func quoted(_ s: String) -> String? {
        let parts = s.split(separator: "\"", omittingEmptySubsequences: false)
        return parts.count >= 3 && !parts[1].isEmpty ? String(parts[1]) : nil
    }
    /// A built-in theme is a plain name; a custom one carries the path of its file.
    private static func themeName(_ s: String) -> String? {
        if let r = s.range(of: #"path\s*=\s*""#, options: .regularExpression) { return quoted("\"" + s[r.upperBound...]) }
        return quoted(s)
    }
    private static func entry(_ key: String, in s: String) -> String? {
        guard let r = s.range(of: "\\b\(key)\\s*=\\s*", options: .regularExpression) else { return nil }
        return themeName(String(s[r.upperBound...]))
    }
}

/// One set of terminal colours.
struct ColorSet: Equatable {
    var background: Int, text: Int, accent: Int, ansi: [Int]

    var isDark: Bool {
        let r = Double(background >> 16 & 255), g = Double(background >> 8 & 255), b = Double(background & 255)
        return 0.299 * r + 0.587 * g + 0.114 * b < 128
    }

    // Finder's window and text colours, with Apple's higher-contrast system colours for terminal output.
    static let finderDark = ColorSet(background: 0x1E1E1E, text: 0xDFDFDF, accent: 0x409CFF, ansi:
        [0x3A3A3C, 0xFF6961, 0x30DB5B, 0xFFD426, 0x409CFF, 0xDA8FFF, 0x70D7FF, 0xD1D1D6,
         0x8E8E93, 0xFF6961, 0x30DB5B, 0xFFD426, 0x409CFF, 0xDA8FFF, 0x70D7FF, 0xFFFFFF])
    static let finderLight = ColorSet(background: 0xFFFFFF, text: 0x262626, accent: 0x0040DD, ansi:
        [0x1C1C1E, 0xD70015, 0x248A3D, 0x8A6100, 0x0040DD, 0x8944AB, 0x0071A4, 0x6C6C70,
         0x7C7C80, 0xD70015, 0x248A3D, 0x8A6100, 0x0040DD, 0x8944AB, 0x0071A4, 0x8E8E93])
    static let plainDark = ColorSet(background: 0x151617, text: 0xE9EAEC, accent: 0x7CC4FF, ansi:
        [0x2B2E31, 0xFF7B72, 0x8FDC9B, 0xF2CC60, 0x7CC4FF, 0xD2A8FF, 0x76E3EA, 0xD5D8DB,
         0x7D8288, 0xFFA198, 0xAFF0B8, 0xF8E3A1, 0xA5D6FF, 0xE2C5FF, 0xB3F0F5, 0xFFFFFF])
    static let plainLight = ColorSet(background: 0xFFFFFF, text: 0x1B1D1F, accent: 0x0B62C4, ansi:
        [0x1B1D1F, 0xB3261E, 0x1E7B34, 0x7A5900, 0x0B62C4, 0x8B3FC7, 0x0B6E7A, 0x6E7781,
         0x57606A, 0xA40E26, 0x1A7F37, 0x8A6100, 0x0969DA, 0x8250DF, 0x1B7C83, 0x7D8590])

    init(background: Int, text: Int, accent: Int, ansi: [Int]) {
        (self.background, self.text, self.accent, self.ansi) = (background, text, accent, ansi)
    }

    /// A built-in Warp theme name, or the path of a custom theme file.
    init?(warp name: String) {
        if let row = WarpThemes.table[name.lowercased().replacingOccurrences(of: " ", with: "_")] {
            let v = row.split(separator: " ").compactMap { Int($0, radix: 16) }
            guard v.count == 19 else { return nil }
            self.init(background: v[0], text: v[1], accent: v[2], ansi: Array(v[3...]))
            return
        }
        let path = (name as NSString).expandingTildeInPath
        let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : WarpSettings.folder.appendingPathComponent("themes/\(name)")
        guard ["yaml", "yml"].contains(url.pathExtension.lowercased()),
              let yaml = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        self.init(yaml: yaml)
    }

    init?(yaml: String) {
        let names = ["black", "red", "green", "yellow", "blue", "magenta", "cyan", "white"]
        var top: [String: Int] = [:], normal: [String: Int] = [:], bright: [String: Int] = [:]
        var group = "", last = ""
        for line in yaml.split(whereSeparator: \.isNewline) {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces)
            if ["normal", "bright"].contains(key) { group = key } else if line.first != " " { group = "" }
            if ["background", "foreground", "accent"].contains(key) { last = key }
            guard let hash = line[colon...].firstIndex(of: "#"),
                  let value = Int(line[line.index(after: hash)...].prefix(6), radix: 16) else { continue }
            if names.contains(key) {
                if group == "normal" { normal[key] = value } else if group == "bright" { bright[key] = value }
            } else if top[last] == nil { top[last] = value }   // gradients: use the first colour
        }
        let n = names.compactMap { normal[$0] }, b = names.compactMap { bright[$0] ?? normal[$0] }
        guard let bg = top["background"], let fg = top["foreground"], n.count == 8, b.count == 8 else { return nil }
        self.init(background: bg, text: fg, accent: top["accent"] ?? n[4], ansi: n + b)
    }
}
