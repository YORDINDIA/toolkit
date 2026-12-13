import SwiftUI

/// One color pair and SF Symbol per catalog category. Accent values are
/// chosen to keep icon strokes readable on both the light tint and the dark
/// card surface.
struct TKCategoryStyle {
    let symbol: String
    let lightAccent: UInt32
    let darkAccent: UInt32
    let lightTint: UInt32

    var accent: Color { .tk(light: lightAccent, dark: darkAccent) }
    var tint: Color { .tk(light: lightTint, dark: darkAccent, darkAlpha: 0.16) }
}

enum TKCategory {
    static let fallback = TKCategoryStyle(
        symbol: "wrench.and.screwdriver",
        lightAccent: 0x5B6470, darkAccent: 0x9AA3AF, lightTint: 0xECEFEF
    )

    static let styles: [String: TKCategoryStyle] = [
        "images": .init(symbol: "photo.on.rectangle.angled", lightAccent: 0xE86A4A, darkAccent: 0xF08A6A, lightTint: 0xFFF1EB),
        "pdf": .init(symbol: "doc.richtext", lightAccent: 0xC2415F, darkAccent: 0xE58AA3, lightTint: 0xFDECEF),
        "data": .init(symbol: "tablecells", lightAccent: 0x0E7C86, darkAccent: 0x4FB3BD, lightTint: 0xE5F5F5),
        "developer": .init(symbol: "curlybraces.square", lightAccent: 0x2F6FEB, darkAccent: 0x7FA8FF, lightTint: 0xE9F1FD),
        "text": .init(symbol: "text.alignleft", lightAccent: 0x6D4AD8, darkAccent: 0xA58AF0, lightTint: 0xF1ECFD),
        "design": .init(symbol: "paintpalette", lightAccent: 0xA96A12, darkAccent: 0xD9A24B, lightTint: 0xFBF1DF),
        "career": .init(symbol: "person.text.rectangle", lightAccent: 0x5B6470, darkAccent: 0x9AA3AF, lightTint: 0xEFEEEB),
        "files": .init(symbol: "folder", lightAccent: 0x5B6470, darkAccent: 0x9AA3AF, lightTint: 0xECEFEF),
        "utilities": .init(symbol: "wrench.and.screwdriver", lightAccent: 0x2F7D46, darkAccent: 0x6FBF8A, lightTint: 0xE7F4EB),
        "business": .init(symbol: "briefcase", lightAccent: 0xC2621A, darkAccent: 0xE39A5C, lightTint: 0xFDF0E5),
        "social": .init(symbol: "bubble.left.and.bubble.right", lightAccent: 0xC2417A, darkAccent: 0xE58AB4, lightTint: 0xFDECF4),
        "security": .init(symbol: "lock.shield", lightAccent: 0xC0392B, darkAccent: 0xE07A6E, lightTint: 0xFBEAE8),
        "media": .init(symbol: "play.rectangle", lightAccent: 0x4A4AA8, darkAccent: 0x8F8FE0, lightTint: 0xEBEAFB),
    ]

    static func style(_ id: String) -> TKCategoryStyle {
        styles[id] ?? fallback
    }

    static func label(_ id: String, in catalog: CatalogFile?) -> String {
        catalog?.categories.first { $0.id == id }?.label ?? id.capitalized
    }
}
