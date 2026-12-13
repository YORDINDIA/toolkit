import Foundation

public enum GraphicsCorePackage {
    public static func engines() -> [String: any ToolEngine] {
        let slugs = [
            "app-icon-generator", "avif-to-jpg", "avif-to-png", "batch-compress", "batch-convert",
            "batch-crop", "batch-images", "batch-resize", "batch-rotate", "bmp-to-png",
            "circle-crop", "color-extractor", "contact-sheet", "favicon-generator", "gif-frames",
            "gif-to-png", "green-screen-remover", "image-border", "image-combine", "image-compare",
            "image-compress", "image-convert", "image-crop", "image-dimensions", "image-flip",
            "image-metadata", "image-palette", "image-resize", "image-rotate", "image-split",
            "image-to-ascii", "image-to-base64", "image-to-ico", "image-transform", "image-viewer",
            "image-watermark", "jpg-to-png", "jpg-to-webp", "png-to-jpg", "png-to-webp",
            "remove-background", "remove-metadata", "remove-white-background", "rounded-corners",
            "screenshot-stitch-horizontal", "screenshot-stitch-vertical", "signature-extractor",
            "sprite-sheet-generator", "svg-inspector", "svg-optimizer", "svg-to-png", "svg-tools",
            "webp-to-jpg", "webp-to-png",
        ]
        var out: [String: any ToolEngine] = [:]
        for slug in slugs { out[slug] = GCImageEngine(slug: slug) }
        return out
    }
}
