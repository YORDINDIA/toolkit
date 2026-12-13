import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Native tokens mapped from `DESIGN.md`. Every surface color is dynamic so
/// light and dark share one layout.
enum TKTheme {
    static let lime = Color(tkHex: 0x80CD00)
    static let accentInk = Color.tk(light: 0x457000, dark: 0xA3E635)
    static let focus = Color.tk(light: 0x4B7D00, dark: 0x80CD00)
    static let background = Color.tk(light: 0xFFFFFF, dark: 0x0A0A0A)
    static let card = Color.tk(light: 0xFFFFFF, dark: 0x171717)
    static let secondary = Color.tk(light: 0xF4F4F5, dark: 0x27272A)
    static let muted = Color.tk(light: 0xF5F5F5, dark: 0x1C1C1E)
    static let foreground = Color.tk(light: 0x0A0A0A, dark: 0xFAFAFA)
    static let mutedForeground = Color.tk(light: 0x525252, dark: 0xA1A1AA)
    static let border = Color.tk(light: 0xE5E5E5, dark: 0xFFFFFF, darkAlpha: 0.10)
    static let fieldLine = Color.tk(light: 0x8A8A8A, dark: 0x737373)
    static let warning = Color.tk(light: 0xB45309, dark: 0xFBBF24)
    static let warningInk = Color.tk(light: 0x92400E, dark: 0xFBBF24)
    static let warningSoft = Color.tk(light: 0xFFF7ED, dark: 0x3A2A12)
    static let danger = Color.tk(light: 0xB42318, dark: 0xF97066)
    static let success = Color.tk(light: 0x2F7D46, dark: 0x6FBF8A)
    static let shadow = Color.black.opacity(0.06)
}

enum TKRadius {
    static let card: CGFloat = 16
    static let control: CGFloat = 10
    static let tile: CGFloat = 12
}

enum TKSpacing {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 28
}

extension Color {
    init(tkHex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((tkHex >> 16) & 0xFF) / 255,
            green: Double((tkHex >> 8) & 0xFF) / 255,
            blue: Double(tkHex & 0xFF) / 255,
            opacity: alpha
        )
    }

    init?(tkHexString: String) {
        var value = tkHexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let hex = UInt32(value, radix: 16) else { return nil }
        self.init(tkHex: hex)
    }

    var tkHexString: String {
        #if os(iOS)
        let color = UIColor(self)
        #else
        let color = NSColor(self)
        #endif
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
    }

    static func tk(light: UInt32, dark: UInt32, darkAlpha: Double = 1) -> Color {
        #if os(iOS)
        return Color(UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            let color = UIColor(tkHex: hex)
            return traits.userInterfaceStyle == .dark ? color.withAlphaComponent(darkAlpha) : color
        })
        #else
        return Color(NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let color = NSColor(tkHex: isDark ? dark : light)
            return isDark ? color.withAlphaComponent(darkAlpha) : color
        })
        #endif
    }
}

#if os(iOS)
extension UIColor {
    convenience init(tkHex: UInt32) {
        self.init(
            red: CGFloat((tkHex >> 16) & 0xFF) / 255,
            green: CGFloat((tkHex >> 8) & 0xFF) / 255,
            blue: CGFloat(tkHex & 0xFF) / 255,
            alpha: 1
        )
    }
}
#else
extension NSColor {
    convenience init(tkHex: UInt32) {
        self.init(
            srgbRed: CGFloat((tkHex >> 16) & 0xFF) / 255,
            green: CGFloat((tkHex >> 8) & 0xFF) / 255,
            blue: CGFloat(tkHex & 0xFF) / 255,
            alpha: 1
        )
    }
}
#endif
