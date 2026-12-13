import Foundation
import ImageIO
import UniformTypeIdentifiers
import CoreGraphics

/// ImageIO-backed EXIF viewer/remover. Viewer flattens the ImageIO property
/// dictionary into `Field | Value` rows; remover re-encodes through
/// CGImageDestination with no properties so no EXIF/GPS survives.
enum ExifSupport {
    static func imageSource(_ data: Data) -> CGImageSource? {
        CGImageSourceCreateWithData(data as CFData, nil)
    }

    static func formatValue(_ value: Any) -> String? {
        if let date = value as? Date {
            let fmt = ISO8601DateFormatter()
            return fmt.string(from: date)
        }
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        if let array = value as? [Any] {
            let parts = array.compactMap { formatValue($0) }
            return parts.isEmpty ? nil : "[" + parts.joined(separator: ", ") + "]"
        }
        return nil
    }

    /// Flatten nested property dictionaries. GPS keys are prefixed like exifr (`GPSLatitude`),
    /// other nested sections keep their bare key names (Make, Orientation, DateTimeOriginal, ...).
    static func flattened(_ data: Data) -> [(String, String)] {
        guard let source = imageSource(data),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        else { return [] }
        var out: [String: String] = [:]
        // Match the web exifr options (tiff/exif/gps): only those sections become rows.
        // Top-level ImageIO keys (PixelWidth, ColorModel, ...) are not metadata fields.
        let wantedSections: Set<String> = ["{TIFF}", "{Exif}", "{GPS}"]
        func walk(_ dict: [String: Any], section: String) {
            for (key, value) in dict {
                if let nested = value as? [String: Any] {
                    walk(nested, section: key)
                } else if wantedSections.contains(section), let text = formatValue(value) {
                    // ImageIO synthesizes these dimension fields even for images with no metadata.
                    if ["PixelXDimension", "PixelYDimension", "ColorSpace"].contains(key) { continue }
                    out[section == "{GPS}" ? "GPS" + key : key] = text
                }
            }
        }
        walk(props, section: "")
        return out.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    static func strippedImage(_ data: Data) throws -> (data: Data, utType: String) {
        guard let source = imageSource(data),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw EngineError.invalidInput(slug: "exif-remover", message: "This image could not be opened.")
        }
        let sourceType = (CGImageSourceGetType(source) as String?) ?? UTType.png.identifier
        let destinationType = UTType(sourceType) != nil ? sourceType : UTType.png.identifier
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, destinationType as CFString, 1, nil) else {
            throw EngineError.invalidInput(slug: "exif-remover", message: "This image could not be opened.")
        }
        CGImageDestinationAddImage(destination, image, [:] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw EngineError.invalidInput(slug: "exif-remover", message: "This image could not be opened.")
        }
        var result = Data(output)
        if destinationType == UTType.jpeg.identifier || destinationType == "public.jpeg" {
            result = stripJpegSegments(result)
        } else if destinationType == UTType.png.identifier || destinationType == "public.png" {
            result = stripPngChunks(result)
        }
        return (result, destinationType)
    }

    /// Drop PNG metadata chunks (mirrors the web stripPng chunk list).
    static func stripPngChunks(_ bytes: Data) -> Data {
        let b = Array(bytes)
        let sig: [UInt8] = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]
        guard b.count > 8, Array(b[0..<8]) == sig else { return bytes }
        var out: [UInt8] = sig
        var pos = 8
        while pos + 12 <= b.count {
            let len = (Int(b[pos]) << 24) | (Int(b[pos + 1]) << 16) | (Int(b[pos + 2]) << 8) | Int(b[pos + 3])
            guard pos + 12 + len <= b.count else { break }
            let type = String(bytes: b[(pos + 4)..<(pos + 8)], encoding: .ascii) ?? ""
            if !["eXIf", "tEXt", "iTXt", "zTXt", "tIME"].contains(type) {
                out.append(contentsOf: b[pos..<(pos + 12 + len)])
            }
            pos += 12 + len
            if type == "IEND" { break }
        }
        return out.count > 8 ? Data(out) : bytes
    }

    /// ImageIO synthesizes a basic EXIF segment when writing JPEG even with no
    /// properties; drop APP1/APP13/COM segments so the output carries no EXIF at all.
    static func stripJpegSegments(_ bytes: Data) -> Data {
        let b = Array(bytes)
        guard b.count > 4, b[0] == 0xff, b[1] == 0xd8 else { return bytes }
        var out: [UInt8] = [0xff, 0xd8]
        var pos = 2
        while pos + 4 <= b.count {
            if b[pos] != 0xff { break }
            var marker = b[pos + 1]
            var p = pos
            while marker == 0xff, p + 1 < b.count { p += 1; marker = b[p + 1] }
            if marker == 0xd8 || marker == 0x01 || (marker >= 0xd0 && marker <= 0xd7) {
                out.append(contentsOf: b[p..<(p + 2)])
                pos = p + 2
                continue
            }
            if marker == 0xda || marker == 0xd9 {
                out.append(contentsOf: b[p...])
                return Data(out)
            }
            let len = (Int(b[p + 2]) << 8) | Int(b[p + 3])
            guard len >= 2, p + 2 + len <= b.count else { break }
            let drop = marker == 0xe1 || marker == 0xed || marker == 0xfe
            if !drop { out.append(contentsOf: b[p..<(p + 2 + len)]) }
            pos = p + 2 + len
        }
        return out.count > 2 ? Data(out) : bytes
    }

    static var hasMetadataProperties: (Data) -> Bool = { data in
        !flattened(data).isEmpty
    }
}

public struct ExifEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let slug = input.slug
        let file = try PrivacyLimits.firstFile(input, message: "Drop an image to inspect.")
        if progress.isCancelled { throw EngineError.cancelled }
        guard ExifSupport.imageSource(file.data) != nil else {
            throw EngineError.invalidInput(slug: slug, message: "This image could not be opened.")
        }
        let remove = slug == "exif-remover" || input.options.string("mode") == "remove"
        let entries = ExifSupport.flattened(file.data)
        let table: String = {
            var lines = ["| Field | Value |", "| --- | --- |"]
            if entries.isEmpty {
                lines.append("| none | No EXIF found |")
            } else {
                for (k, v) in entries { lines.append("| \(k) | \(v) |") }
            }
            return lines.joined(separator: "\n")
        }()

        if remove {
            var stripped: (data: Data, utType: String)
            do {
                stripped = try ExifSupport.strippedImage(file.data)
            } catch let error as EngineError {
                // Re-label with the actual slug.
                switch error {
                case .invalidInput(_, let message):
                    throw EngineError.invalidInput(slug: slug, message: message)
                default: throw error
                }
            }
            let base = (file.name as NSString).deletingPathExtension
            let originalExt = (file.name as NSString).pathExtension
            let ext: String
            if stripped.utType == UTType.png.identifier {
                ext = "png"
            } else if !originalExt.isEmpty {
                ext = originalExt
            } else {
                ext = UTType(stripped.utType)?.preferredFilenameExtension ?? "png"
            }
            return ToolOutput(
                text: "Metadata removed. Method: Re-encoded without properties.",
                files: [NamedBytes(name: "clean-\(base).\(ext)", data: stripped.data, typeIdentifier: stripped.utType)],
                metadata: [
                    "fields": .number(Double(entries.count)),
                    "removed": .bool(true),
                ],
                notice: "This format was re-encoded to remove metadata, which can change pixel values."
            )
        }

        let hasGPS = entries.contains { $0.0.lowercased().contains("gps") || $0.0.lowercased().contains("latitude") || $0.0.lowercased().contains("longitude") }
        return ToolOutput(
            text: table,
            preview: PreviewPayload(kind: .text, text: table),
            metadata: [
                "fields": .number(Double(entries.count)),
                "hasGps": .bool(hasGPS),
            ],
            notice: hasGPS ? "This image contains location fields. Use EXIF Remover before sharing." : nil
        )
    }
}
