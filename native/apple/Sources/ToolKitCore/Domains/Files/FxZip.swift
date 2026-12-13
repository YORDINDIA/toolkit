import Foundation
import Compression

enum FxZipMethod: UInt16 {
    case stored = 0
    case deflated = 8
}

struct FxZipEntryInfo {
    var name: String
    var method: UInt16
    var compressedSize: Int
    var uncompressedSize: Int
    var crc: UInt32
    var localHeaderOffset: Int
    var isDirectory: Bool { name.hasSuffix("/") }
    var methodLabel: String { method == 8 ? "Deflated" : (method == 0 ? "Stored" : "Method \(method)") }
}

struct FxZipEntry {
    var name: String
    var data: Data
    var method: UInt16
}

/// Hand-built ZIP reader/writer on the Compression framework.
/// COMPRESSION_ZLIB in that framework is raw DEFLATE (no zlib wrapper),
/// which is exactly the stream ZIP method 8 stores.
enum FxZip {
    // MARK: CRC-32 (IEEE, table-driven)

    private static let crcTable: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 { c = (c & 1) != 0 ? 0xedb8_8320 ^ (c >> 1) : c >> 1 }
            return c
        }
    }()

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xffff_ffff
        for byte in data {
            crc = crcTable[Int((crc ^ UInt32(byte)) & 0xff)] ^ (crc >> 8)
        }
        return crc ^ 0xffff_ffff
    }

    // MARK: Raw deflate via Compression

    static func deflate(_ data: Data) -> Data? {
        if data.isEmpty { return nil }
        let scratchSize = compression_encode_scratch_buffer_size(COMPRESSION_ZLIB)
        var scratch = [UInt8](repeating: 0, count: scratchSize)
        var dst = [UInt8](repeating: 0, count: data.count + 4096)
        let written: Int = data.withUnsafeBytes { src in
            dst.withUnsafeMutableBufferPointer { dstPtr in
                scratch.withUnsafeMutableBufferPointer { scratchPtr in
                    compression_encode_buffer(
                        dstPtr.baseAddress!, dstPtr.count,
                        src.baseAddress!.assumingMemoryBound(to: UInt8.self), data.count,
                        scratchPtr.baseAddress!, COMPRESSION_ZLIB)
                }
            }
        }
        if written == 0 { return nil }
        return Data(dst.prefix(written))
    }

    static func inflate(_ data: Data, expectedSize: Int) -> Data? {
        if expectedSize == 0 { return Data() }
        if data.isEmpty { return nil }
        let scratchSize = compression_decode_scratch_buffer_size(COMPRESSION_ZLIB)
        var scratch = [UInt8](repeating: 0, count: scratchSize)
        var dst = [UInt8](repeating: 0, count: expectedSize)
        let written: Int = data.withUnsafeBytes { src in
            dst.withUnsafeMutableBufferPointer { dstPtr in
                scratch.withUnsafeMutableBufferPointer { scratchPtr in
                    compression_decode_buffer(
                        dstPtr.baseAddress!, dstPtr.count,
                        src.baseAddress!.assumingMemoryBound(to: UInt8.self), data.count,
                        scratchPtr.baseAddress!, COMPRESSION_ZLIB)
                }
            }
        }
        if written != expectedSize { return nil }
        return Data(dst)
    }

    // MARK: Little-endian helpers

    private static func append16(_ data: inout Data, _ value: UInt16) {
        data.append(UInt8(value & 0xff))
        data.append(UInt8((value >> 8) & 0xff))
    }

    private static func append32(_ data: inout Data, _ value: UInt32) {
        for shift in stride(from: 0, through: 24, by: 8) {
            data.append(UInt8((value >> UInt32(shift)) & 0xff))
        }
    }

    private static func read16(_ data: Data, at offset: Int) -> Int? {
        guard offset >= 0, offset + 2 <= data.count else { return nil }
        return Int(data[data.index(data.startIndex, offsetBy: offset)])
            | (Int(data[data.index(data.startIndex, offsetBy: offset + 1)]) << 8)
    }

    private static func read32(_ data: Data, at offset: Int) -> Int? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        var value = 0
        for i in 0..<4 {
            value |= Int(data[data.index(data.startIndex, offsetBy: offset + i)]) << (8 * i)
        }
        return value
    }

    private static func byteRange(_ data: Data, at offset: Int, length: Int) -> Data? {
        guard offset >= 0, length >= 0, offset + length <= data.count else { return nil }
        return Data(data[data.index(data.startIndex, offsetBy: offset)..<data.index(data.startIndex, offsetBy: offset + length)])
    }

    // MARK: Writer

    /// Compression levels mirror the web presets: store, fast, balanced, smallest.
    /// The Compression buffer API exposes no level, so every non-store preset
    /// deflates; incompressible data falls back to stored per entry.
    static func write(entries: [(name: String, data: Data)], compress: Bool, slug: String) throws -> Data {
        guard !entries.isEmpty else {
            throw fxInvalid(slug, "Add files to the archive.")
        }
        let names = fxDedupNames(entries.map { $0.name })
        var out = Data()
        out.reserveCapacity(entries.reduce(0) { $0 + $1.data.count } + 1024)
        struct Central {
            var name: [UInt8]
            var crc: UInt32
            var method: UInt16
            var compressed: UInt32
            var uncompressed: UInt32
            var offset: UInt32
        }
        var centrals: [Central] = []
        for (index, entry) in entries.enumerated() {
            let nameBytes = [UInt8](names[index].utf8)
            guard nameBytes.count <= 0xffff else {
                throw EngineError.tooLarge(slug: slug, message: "A file name is too long for a ZIP archive.")
            }
            let raw = entry.data
            let isDirectory = names[index].hasSuffix("/")
            var method: UInt16 = 0
            var payload = raw
            if compress, !isDirectory, !raw.isEmpty, raw.count <= Int(UInt32.max),
               let deflated = deflate(raw), deflated.count < raw.count {
                method = 8
                payload = deflated
            }
            guard raw.count <= Int(UInt32.max), payload.count <= Int(UInt32.max) else {
                throw EngineError.tooLarge(slug: slug, message: "A file is too large for a ZIP archive.")
            }
            let crc = crc32(raw)
            let offset = UInt32(out.count)
            append32(&out, 0x0403_4b50)
            append16(&out, 20)
            append16(&out, 0x0800)
            append16(&out, method)
            append16(&out, 0)
            append16(&out, 0x21)
            append32(&out, crc)
            append32(&out, UInt32(payload.count))
            append32(&out, UInt32(raw.count))
            append16(&out, UInt16(nameBytes.count))
            append16(&out, 0)
            out.append(contentsOf: nameBytes)
            out.append(payload)
            centrals.append(Central(name: nameBytes, crc: crc, method: method,
                                    compressed: UInt32(payload.count), uncompressed: UInt32(raw.count), offset: offset))
        }
        guard centrals.count <= 0xffff else {
            throw EngineError.tooLarge(slug: slug, message: "Too many files for a ZIP archive.")
        }
        let centralStart = UInt32(out.count)
        for central in centrals {
            append32(&out, 0x0201_4b50)
            append16(&out, 20)
            append16(&out, 20)
            append16(&out, 0x0800)
            append16(&out, central.method)
            append16(&out, 0)
            append16(&out, 0x21)
            append32(&out, central.crc)
            append32(&out, central.compressed)
            append32(&out, central.uncompressed)
            append16(&out, UInt16(central.name.count))
            append16(&out, 0)
            append16(&out, 0)
            append16(&out, 0)
            append16(&out, 0)
            append32(&out, 0)
            append32(&out, central.offset)
            out.append(contentsOf: central.name)
        }
        let centralSize = UInt32(out.count) - centralStart
        append32(&out, 0x0605_4b50)
        append16(&out, 0)
        append16(&out, 0)
        append16(&out, UInt16(centrals.count))
        append16(&out, UInt16(centrals.count))
        append32(&out, centralSize)
        append32(&out, centralStart)
        append16(&out, 0)
        return out
    }

    // MARK: Reader

    static func isZip(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        let b = [UInt8](data.prefix(4))
        return b[0] == 0x50 && b[1] == 0x4b && (b[2] == 0x03 || b[2] == 0x05 || b[2] == 0x07)
    }

    private static func corrupt(_ slug: String) -> EngineError {
        fxInvalid(slug, "This archive could not be opened.")
    }

    /// Finds the End Of Central Directory record by scanning backwards.
    private static func endOfCentralDirectory(_ data: Data, slug: String) throws -> (count: Int, centralSize: Int, centralOffset: Int) {
        guard data.count >= 22 else { throw corrupt(slug) }
        let searchStart = max(0, data.count - (65_538))
        var offset = data.count - 22
        while offset >= searchStart {
            if read32(data, at: offset) == 0x0605_4b50 {
                let count = read16(data, at: offset + 10) ?? 0
                let size = read32(data, at: offset + 12) ?? 0
                let central = read32(data, at: offset + 16) ?? 0
                // ZIP64 sentinel values need the ZIP64 EOCD; reject honestly.
                if count == 0xffff || size == 0xffff_ffff || central == 0xffff_ffff {
                    throw EngineError.unsupported(slug: slug, reason: "ZIP64 archives are not supported.")
                }
                return (count, size, central)
            }
            offset -= 1
        }
        throw corrupt(slug)
    }

    static func listEntries(_ data: Data, slug: String) throws -> [FxZipEntryInfo] {
        let eocd = try endOfCentralDirectory(data, slug: slug)
        guard eocd.count <= FxLimits.maxZipEntries else {
            throw EngineError.tooLarge(slug: slug, message: "This archive has too many entries.")
        }
        guard eocd.centralOffset + eocd.centralSize <= data.count else { throw corrupt(slug) }
        var entries: [FxZipEntryInfo] = []
        entries.reserveCapacity(eocd.count)
        var cursor = eocd.centralOffset
        for _ in 0..<eocd.count {
            guard read32(data, at: cursor) == 0x0201_4b50,
                  let flags = read16(data, at: cursor + 8),
                  let method = read16(data, at: cursor + 10),
                  let crcValue = read32(data, at: cursor + 16),
                  let compressed = read32(data, at: cursor + 20),
                  let uncompressed = read32(data, at: cursor + 24),
                  let nameLength = read16(data, at: cursor + 28),
                  let extraLength = read16(data, at: cursor + 30),
                  let commentLength = read16(data, at: cursor + 32),
                  let localOffset = read32(data, at: cursor + 42)
            else { throw corrupt(slug) }
            if flags & 0x1 != 0 {
                throw EngineError.unsupported(slug: slug, reason: "Encrypted ZIP entries are not supported.")
            }
            if compressed == 0xffff_ffff || uncompressed == 0xffff_ffff || localOffset == 0xffff_ffff {
                throw EngineError.unsupported(slug: slug, reason: "ZIP64 archives are not supported.")
            }
            guard let nameData = byteRange(data, at: cursor + 46, length: nameLength) else { throw corrupt(slug) }
            let name = fxZipEntryName(nameData, flags: flags)
            entries.append(FxZipEntryInfo(
                name: name, method: UInt16(method), compressedSize: compressed,
                uncompressedSize: uncompressed, crc: UInt32(crcValue),
                localHeaderOffset: localOffset))
            cursor += 46 + nameLength + extraLength + commentLength
            guard cursor <= data.count else { throw corrupt(slug) }
        }
        return entries
    }

    static func listNames(_ data: Data) throws -> [String] {
        try listEntries(data, slug: "").map { $0.name }
    }

    private static func fxZipEntryName(_ data: Data, flags: Int) -> String {
        if flags & 0x0800 != 0, let text = String(data: data, encoding: .utf8) {
            return text
        }
        if let text = String(data: data, encoding: .utf8) { return text }
        // CP437 high bytes without the UTF-8 flag: Latin-1 is close enough for
        // display names and keeps ASCII names (the common case) exact.
        return String(decoding: data, as: UTF8.self)
    }

    /// Decompresses one entry using its local header to locate the data.
    static func extract(_ info: FxZipEntryInfo, from data: Data, slug: String) throws -> FxZipEntry {
        guard info.method == 0 || info.method == 8 else {
            throw EngineError.unsupported(slug: slug, reason: "ZIP compression method \(info.method) is not supported in the native app.")
        }
        guard info.uncompressedSize <= FxLimits.maxFileBytes else {
            throw EngineError.tooLarge(slug: slug, message: "An extracted file is larger than 500 MB.")
        }
        guard read32(data, at: info.localHeaderOffset) == 0x0403_4b50,
              let nameLength = read16(data, at: info.localHeaderOffset + 26),
              let extraLength = read16(data, at: info.localHeaderOffset + 28)
        else { throw corrupt(slug) }
        let dataStart = info.localHeaderOffset + 30 + nameLength + extraLength
        guard let payload = byteRange(data, at: dataStart, length: info.compressedSize) else { throw corrupt(slug) }
        let raw: Data
        if info.method == 0 {
            raw = payload
        } else if let inflated = inflate(payload, expectedSize: info.uncompressedSize) {
            raw = inflated
        } else {
            throw corrupt(slug)
        }
        guard raw.count == info.uncompressedSize, crc32(raw) == info.crc else { throw corrupt(slug) }
        return FxZipEntry(name: info.name, data: raw, method: info.method)
    }

    static func extractAll(_ infos: [FxZipEntryInfo], from data: Data, slug: String) throws -> [FxZipEntry] {
        let total = infos.reduce(0) { $0 + $1.uncompressedSize }
        if total > FxLimits.maxExtractedBytes {
            throw EngineError.tooLarge(slug: slug, message: "The extracted files total more than 1 GB.")
        }
        return try infos.map { try extract($0, from: data, slug: slug) }
    }
}
