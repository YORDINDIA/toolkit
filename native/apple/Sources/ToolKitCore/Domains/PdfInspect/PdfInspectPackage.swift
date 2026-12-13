import Foundation

public enum PdfInspectPackage {
    public static func engines() -> [String: any ToolEngine] {
        var all: [String: any ToolEngine] = [:]
        func reg(_ slug: String, _ body: @escaping @Sendable (ToolInput) async throws -> ToolOutput) {
            all[slug] = PdfInspectFactory.engine(slug, body)
        }

        reg("images-to-pdf") { try await PdfInspectImagesToPdf.run(slug: "images-to-pdf", input: $0) }

        reg("pdf-annotate") { try await PdfInspectAnnotate.run(slug: "pdf-annotate", input: $0) }
        reg("pdf-sign") { try await PdfInspectAnnotate.run(slug: "pdf-sign", input: $0) }

        reg("pdf-compare") { try await PdfInspectCompare.run(slug: "pdf-compare", input: $0) }

        for slug in ["pdf-attachments", "pdf-color-space", "pdf-fonts", "pdf-inspector",
                     "pdf-page-counter", "pdf-page-dimensions", "pdf-remove-metadata",
                     "pdf-size-analyzer", "pdf-structure", "pdf-version"] {
            reg(slug) { input in try await PdfInspectInspector.run(slug: slug, input: input) }
        }

        reg("pdf-redact") { try await PdfInspectRedact.run(slug: "pdf-redact", input: $0) }

        reg("pdf-editor") { try await PdfInspectStudio.run(slug: "pdf-editor", input: $0) }
        reg("pdf-studio") { try await PdfInspectStudio.run(slug: "pdf-studio", input: $0) }
        reg("pdf-viewer") { try await PdfInspectStudio.run(slug: "pdf-viewer", input: $0) }

        reg("pdf-to-text") { try await PdfInspectText.extract("pdf-to-text", $0, mode: "text") }
        reg("pdf-word-counter") { try await PdfInspectText.extract("pdf-word-counter", $0, mode: "word-counter") }

        reg("pdf-change-password") { try await PdfInspectSecurity.encrypt(slug: "pdf-change-password", input: $0, mode: "change-password") }
        reg("pdf-protect") { try await PdfInspectSecurity.encrypt(slug: "pdf-protect", input: $0, mode: "protect") }
        reg("pdf-restrict") { try await PdfInspectSecurity.encrypt(slug: "pdf-restrict", input: $0, mode: "restrict") }
        reg("pdf-unlock") { try await PdfInspectSecurity.unlock(slug: "pdf-unlock", input: $0) }

        reg("docx-to-pdf") { try await PdfInspectGenerate.run(slug: "docx-to-pdf", input: $0, source: "docx") }
        reg("html-to-pdf") { try await PdfInspectGenerate.run(slug: "html-to-pdf", input: $0, source: "html") }
        reg("markdown-to-pdf") { try await PdfInspectGenerate.run(slug: "markdown-to-pdf", input: $0, source: "markdown") }
        reg("pptx-to-pdf") { try await PdfInspectGenerate.run(slug: "pptx-to-pdf", input: $0, source: "pptx") }
        reg("text-to-pdf") { try await PdfInspectGenerate.run(slug: "text-to-pdf", input: $0, source: "text") }

        return all
    }
}
