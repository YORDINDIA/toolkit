import Foundation
import ImageIO
import CoreImage
import Vision
import UniformTypeIdentifiers

// MARK: - Image decode helpers

enum CaptureImage {
    static func dimensions(data: Data, slug: String) throws -> (width: Int, height: Int) {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0
        else {
            throw EngineError.invalidInput(slug: slug, message: "The supplied file is not a readable image.")
        }
        return (w, h)
    }

    static func cgImage(data: Data, slug: String) throws -> CGImage {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else {
            throw EngineError.invalidInput(slug: slug, message: "The supplied file is not a readable image.")
        }
        return img
    }

    static func encode(_ image: CIImage, format: String, quality: Double) -> Data? {
        let uti: CFString
        var props: [CFString: Any] = [:]
        switch format {
        case "jpeg", "jpg":
            uti = UTType.jpeg.identifier as CFString
            props[kCGImageDestinationLossyCompressionQuality] = min(1, max(0.05, quality))
        case "heic":
            uti = UTType.heic.identifier as CFString
            props[kCGImageDestinationLossyCompressionQuality] = min(1, max(0.05, quality))
        default:
            uti = UTType.png.identifier as CFString
        }
        return encodeToNewData(image: image, uti: uti, props: props)
    }

    private static func encodeToNewData(image: CIImage, uti: CFString, props: [CFString: Any]) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, uti, 1, nil) else { return nil }
        let ctx = CIContext()
        guard let cg = ctx.createCGImage(image, from: image.extent) else { return nil }
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        guard CGImageDestinationFinalize(dest), data.length > 0 else { return nil }
        return data as Data
    }
}

// MARK: - QR scanner

public struct QrScannerEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        if progress.isCancelled { throw EngineError.cancelled }
        let slug = "qr-scanner"

        // Text handoff: classify a supplied payload string. This is not image
        // detection; metadata records the source honestly.
        if input.files.isEmpty {
            if let text = input.text, !text.isEmpty {
                try CaptureLimits.validateTextBytes(text.utf8.count, slug: slug)
                let parsed = QRPayloadParser.parse(text)
                return ToolOutput(
                    text: text,
                    preview: PreviewPayload(kind: .table, text: "1. [\(parsed.kind.rawValue)] \(parsed.raw)"),
                    metadata: ["count": .number(1), "source": .string("text"), "kind": .string(parsed.kind.rawValue)])
            }
            throw EngineError.unsupported(slug: slug, reason: "device surface required: point the camera at a QR code, or supply an image file to scan.")
        }

        var payloads: [String] = []
        for file in input.files {
            if progress.isCancelled { throw EngineError.cancelled }
            let dims = try CaptureImage.dimensions(data: file.data, slug: slug)
            try CaptureLimits.validatePixels(width: dims.width, height: dims.height, slug: slug)
            let cg = try CaptureImage.cgImage(data: file.data, slug: slug)
            payloads.append(contentsOf: try Self.detectQR(in: cg, slug: slug))
        }

        if payloads.isEmpty {
            return ToolOutput(
                text: "No QR code was found.",
                preview: PreviewPayload(kind: .table, text: "No QR code was found."),
                files: [NamedBytes(name: "qr-scanner.txt", data: Data("No QR code was found.".utf8), typeIdentifier: "text/plain")],
                metadata: ["count": .number(0), "source": .string("image")],
                notice: "Try a sharper image or point the camera directly at the code.")
        }

        let parsed = payloads.map(QRPayloadParser.parse)
        let table = parsed.enumerated().map { "\($0.offset + 1). [\($0.element.kind.rawValue)] \($0.element.raw)" }
            .joined(separator: "\n")
        let kinds = parsed.map(\.kind.rawValue).joined(separator: ",")
        return ToolOutput(
            text: payloads.joined(separator: "\n"),
            preview: PreviewPayload(kind: .table, text: table),
            files: [NamedBytes(name: "qr-scanner.txt", data: Data(payloads.joined(separator: "\n").utf8), typeIdentifier: "text/plain")],
            metadata: ["count": .number(Double(payloads.count)), "source": .string("image"), "kinds": .string(kinds)])
    }

    static func detectQR(in cg: CGImage, slug: String) throws -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        do { try handler.perform([request]) }
        catch { throw EngineError.ioFailure(message: "QR detection failed: \(error.localizedDescription)") }
        var out: [String] = []
        for obs in request.results ?? [] {
            if let s = obs.payloadStringValue, !s.isEmpty { out.append(s) }
        }
        if out.isEmpty {
            // Vision can miss tightly cropped codes; CIDetector is the fallback.
            let ci = CIImage(cgImage: cg)
            let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
            for feature in detector?.features(in: ci) ?? [] {
                if let f = feature as? CIQRCodeFeature, let s = f.messageString, !s.isEmpty { out.append(s) }
            }
        }
        return out
    }
}

// MARK: - Webcam photo

public struct WebcamPhotoEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        if progress.isCancelled { throw EngineError.cancelled }
        let slug = "webcam-photo"
        guard let file = input.files.first else {
            throw EngineError.unsupported(slug: slug, reason: "device surface required: camera capture with countdown is owned by the camera surface. Supply a captured frame image to process.")
        }
        try CaptureLimits.validateMediaBytes(file.data.count, slug: slug)
        let dims = try CaptureImage.dimensions(data: file.data, slug: slug)
        try CaptureLimits.validatePixels(width: dims.width, height: dims.height, slug: slug)
        let cg = try CaptureImage.cgImage(data: file.data, slug: slug)

        let formatRaw = capString(input, "format", "png").lowercased()
        let format: String
        switch formatRaw {
        case "png": format = "png"
        case "jpeg", "jpg": format = "jpeg"
        case "heic": format = "heic"
        case "same": format = "png"
        default:
            throw EngineError.unsupported(slug: slug, reason: "Unsupported photo format '\(formatRaw)'. Use PNG, JPEG, or HEIC.")
        }
        var quality = capDouble(input, "quality", 0.92)
        if quality > 1 { quality /= 100 } // accept 1-100 web-style quality too

        var ci = CIImage(cgImage: cg)
        // Center-crop to a requested aspect (free/1:1/4:5/16:9/4:3/3:4/9:16).
        let aspectRaw = capString(input, "aspect", capString(input, "cropAspect", "free"))
        if aspectRaw != "free", !aspectRaw.isEmpty {
            ci = try Self.centerCrop(ci, aspect: aspectRaw, slug: slug)
        }
        if capBool(input, "flip", false) || capBool(input, "mirror", false)
            || capString(input, "flip", "").lowercased() == "horizontal" {
            let w = ci.extent.width
            ci = ci.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: w, ty: 0))
        }

        guard let data = CaptureImage.encode(ci, format: format, quality: quality) else {
            throw EngineError.ioFailure(message: "Photo encoding to \(format.uppercased()) failed.")
        }
        let outW = Int(ci.extent.width.rounded())
        let outH = Int(ci.extent.height.rounded())
        let ext = format == "jpeg" ? "jpg" : format
        let name = "\(capBaseName(file.name))-photo.\(ext)"
        let mime = format == "png" ? "image/png" : format == "jpeg" ? "image/jpeg" : "image/heic"
        let summary = "Photo \(dims.width)x\(dims.height) -> \(outW)x\(outH) (\(format.uppercased()), \(data.count) bytes)."
        return ToolOutput(
            text: summary,
            preview: PreviewPayload(kind: .image, data: data, mime: mime, width: outW, height: outH, caption: name),
            files: [NamedBytes(name: name, data: data, typeIdentifier: mime)],
            metadata: ["width": .number(Double(outW)), "height": .number(Double(outH)), "format": .string(format), "source": .string("image")],
            notice: "Live camera capture is owned by the camera surface; this run processed the supplied frame.")
    }

    static func centerCrop(_ image: CIImage, aspect: String, slug: String) throws -> CIImage {
        let parts = aspect.split(separator: ":")
        guard parts.count == 2, let aw = Double(parts[0]), let ah = Double(parts[1]), aw > 0, ah > 0 else {
            throw EngineError.invalidInput(slug: slug, message: "Aspect must look like 16:9, or 'free'.")
        }
        let target = aw / ah
        let orig = image.extent
        var w = orig.width, h = orig.height
        if orig.width / orig.height > target { w = orig.height * target } else { h = orig.width / target }
        let x = orig.minX + (orig.width - w) / 2
        let y = orig.minY + (orig.height - h) / 2
        return image.cropped(to: CGRect(x: x, y: y, width: w, height: h))
    }
}
