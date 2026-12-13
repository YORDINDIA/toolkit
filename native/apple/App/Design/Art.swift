import SwiftUI
#if os(iOS)
import UIKit
typealias TKPlatformImage = UIImage
#else
import AppKit
typealias TKPlatformImage = NSImage
#endif

/// Loads the same WebP art the website ships. The `art` and `icons` folders
/// are bundle references, so there is one source of truth in `public/`.
enum TKArt {
    private static let iconCache = NSCache<NSString, TKPlatformImage>()

    static func art(_ name: String) -> TKPlatformImage? {
        load(name, subdirectory: "art")
    }

    static func categoryArt(_ id: String) -> TKPlatformImage? {
        art("category-\(id)")
    }

    static func toolIcon(_ slug: String) -> TKPlatformImage? {
        if let cached = iconCache.object(forKey: slug as NSString) { return cached }
        guard let image = load(slug, subdirectory: "icons") else { return nil }
        iconCache.setObject(image, forKey: slug as NSString)
        return image
    }

    private static func load(_ name: String, subdirectory: String) -> TKPlatformImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "webp", subdirectory: subdirectory) else {
            return nil
        }
        #if os(iOS)
        return UIImage(contentsOfFile: url.path)
        #else
        return NSImage(contentsOf: url)
        #endif
    }
}

extension Image {
    init(tkImage: TKPlatformImage) {
        #if os(iOS)
        self.init(uiImage: tkImage)
        #else
        self.init(nsImage: tkImage)
        #endif
    }
}
