import Foundation

public enum PdfPagesPackage {
    public static func engines() -> [String: any ToolEngine] {
        let slugs = [
            "pdf-add-date", "pdf-bates", "pdf-header-footer", "pdf-page-numbers", "pdf-watermark",
            "pdf-compress",
            "pdf-booklet", "pdf-interleave", "pdf-merge", "pdf-n-up",
            "pdf-presentation",
            "pdf-crop", "pdf-delete-blank", "pdf-delete-pages", "pdf-duplicate",
            "pdf-extract", "pdf-extract-odd-even", "pdf-margins", "pdf-reorder",
            "pdf-resize", "pdf-split", "pdf-rotate", "pdf-reverse",
            "pdf-flatten", "pdf-organizer",
            "pdf-images", "pdf-screenshot", "pdf-to-images", "pdf-to-jpg", "pdf-to-png", "pdf-to-webp",
            "pdf-to-html",
        ]
        var engines: [String: any ToolEngine] = [:]
        for slug in slugs {
            engines[slug] = PdfPagesEngine(slug: slug)
        }
        return engines
    }
}
