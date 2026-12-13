import Foundation
import AVFoundation
import CoreGraphics
import CoreMedia
import ImageIO
import UniformTypeIdentifiers

public enum AudioPackage {
    public static func engines() -> [String: any ToolEngine] {
        var out: [String: any ToolEngine] = [:]
        for slug in auSlugs { out[slug] = AuEngine(slug: slug) }
        return out
    }
}

let auSlugs: [String] = [
    "audio-converter", "audio-fade", "audio-inspector", "audio-joiner", "audio-pitch",
    "audio-spectrogram", "audio-speed", "audio-tempo", "audio-trimmer", "audio-volume",
    "audio-waveform", "binaural-beats", "dtmf-generator", "extract-audio", "frequency-sweep",
    "normalize-audio", "remove-silence", "reverse-audio", "stereo-to-mono",
]

struct AuEngine: ToolEngine {
    let slug: String
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        try Task.checkCancellation()
        return try await auRun(slug: slug, input: input, progress: progress)
    }
}

// MARK: - Option helpers (string numbers come from select options)

func auHas(_ input: ToolInput, _ key: String) -> Bool { input.options.values[key] != nil }

func auNopt(_ input: ToolInput, _ key: String, _ fallback: Double) -> Double {
    guard let v = input.options.values[key] else { return fallback }
    switch v {
    case .number(let d): return d.isFinite ? d : fallback
    case .string(let s): return Double(s) ?? fallback
    case .bool(let b): return b ? 1 : 0
    case .list: return fallback
    }
}

func auSopt(_ input: ToolInput, _ key: String, _ fallback: String) -> String {
    if case .string(let s) = input.options.values[key] { return s }
    if case .number(let d) = input.options.values[key] { return auNumString(d) }
    return fallback
}

func auBopt(_ input: ToolInput, _ key: String, _ fallback: Bool) -> Bool {
    guard let v = input.options.values[key] else { return fallback }
    switch v {
    case .bool(let b): return b
    case .string(let s): return s == "true" || s == "1" || s == "yes"
    case .number(let d): return d != 0
    case .list: return fallback
    }
}

func auRound(_ v: Double, _ places: Int) -> Double {
    let f = pow(10.0, Double(places))
    return floor(v * f + 0.5) / f
}

func auNumString(_ v: Double) -> String {
    if v == v.rounded() && abs(v) < 9.0e15 { return String(Int(v)) }
    // JS-style shortest representation for typical values
    var s = String(v)
    return s
}

func auFixed(_ v: Double, _ places: Int) -> String { String(format: "%.\(places)f", v) }

func auMeta(_ pairs: [(String, Double)]) -> [String: MetadataValue] {
    var m: [String: MetadataValue] = [:]
    for (k, v) in pairs { m[k] = .number(v) }
    return m
}

func auJsonText(_ pairs: [(String, MetadataValue)]) -> String {
    let parts = pairs.map { (k, v) -> String in
        switch v {
        case .number(let d): return "\"\(k)\": \(auNumString(d))"
        case .string(let s): return "\"\(k)\": \(auJsonString(s))"
        case .bool(let b): return "\"\(k)\": \(b ? "true" : "false")"
        }
    }
    return "{\(parts.joined(separator: ", "))}"
}

func auJsonString(_ s: String) -> String {
    var out = "\""
    for scalar in s.unicodeScalars {
        switch scalar {
        case "\"": out += "\\\""
        case "\\": out += "\\\\"
        case "\n": out += "\\n"
        case "\r": out += "\\r"
        case "\t": out += "\\t"
        default:
            if scalar.value < 0x20 { out += String(format: "\\u%04x", scalar.value) }
            else { out.unicodeScalars.append(scalar) }
        }
    }
    return out + "\""
}

func auCheckCancelled(_ progress: ProgressSink) throws {
    if progress.isCancelled { throw EngineError.cancelled }
    try Task.checkCancellation()
}

// MARK: - File / limits

let auMaxBytes = 500 * 1024 * 1024
let auMaxDuration: Double = 30 * 60
/// Decoded Float32 PCM is 4 bytes per sample per channel. A 30 minute stereo
/// 48 kHz file would need about 691 MB, which jetsams on a phone.
let auMaxDecodedBytes = 256 * 1024 * 1024

func auRequiredFile(_ input: ToolInput, slug: String, message: String) throws -> NamedBytes {
    guard let f = input.files.first else {
        throw EngineError.invalidInput(slug: slug, message: message)
    }
    if f.data.count > auMaxBytes {
        throw EngineError.tooLarge(slug: slug, message: "File exceeds the 500 MB limit.")
    }
    return f
}

func auCheckFileSize(_ f: NamedBytes, slug: String) throws {
    if f.data.count > auMaxBytes {
        throw EngineError.tooLarge(slug: slug, message: "File exceeds the 500 MB limit.")
    }
}

func auBaseName(_ name: String) -> String {
    let last = (name as NSString).lastPathComponent
    let ext = (last as NSString).pathExtension
    if ext.isEmpty { return last.isEmpty ? "audio" : last }
    return String(last.dropLast((ext as NSString).length + 1))
}

func auIsWebM(_ f: NamedBytes) -> Bool {
    if f.name.lowercased().hasSuffix(".webm") { return true }
    let b = [UInt8](f.data.prefix(4))
    return b == [0x1A, 0x45, 0xDF, 0xA3]
}

// MARK: - Decoded audio

struct AuDecoded {
    var channels: [[Float]]
    var sampleRate: Double
    var frames: Int { channels.first?.count ?? 0 }
    var duration: Double { sampleRate > 0 ? Double(frames) / sampleRate : 0 }
}

func auCheckDuration(_ d: AuDecoded, slug: String) throws {
    if d.duration > auMaxDuration {
        throw EngineError.tooLarge(slug: slug, message: "Audio exceeds the 30 minute limit.")
    }
    if d.frames == 0 {
        throw EngineError.invalidInput(slug: slug, message: "The audio file contains no samples.")
    }
}

func auDecode(_ f: NamedBytes, slug: String, progress: ProgressSink) async throws -> AuDecoded {
    try auCheckCancelled(progress)
    if f.data.isEmpty {
        throw EngineError.invalidInput(slug: slug, message: "The audio file is empty.")
    }
    // Manual WAV path: exact PCM like the web AudioBuffer decode.
    if let wav = auDecodeWAV(f.data) {
        try auCheckDuration(wav, slug: slug)
        return wav
    }
    // AVAudioFile covers mp3/m4a/aiff/caf/flac where the system can decode it.
    if let decoded = try? auDecodeWithAVAudioFile(f, slug: slug, progress: progress) {
        try auCheckDuration(decoded, slug: slug)
        return decoded
    }
    // AVAsset path covers video soundtracks (extract-audio) and containers
    // AVAudioFile rejects.
    if let decoded = try? await auDecodeWithAVAsset(f, slug: slug, progress: progress) {
        try auCheckDuration(decoded, slug: slug)
        return decoded
    }
    if auIsWebM(f) {
        throw EngineError.unsupported(slug: slug, reason: "WebM audio codec is not supported on this device.")
    }
    let ext = (f.name as NSString).pathExtension.lowercased()
    if ext == "ogg" || ext == "oga" || ext == "opus" {
        throw EngineError.unsupported(slug: slug, reason: "Ogg audio codec is not supported on this device.")
    }
    throw EngineError.invalidInput(slug: slug, message: "This device could not decode \(f.name.isEmpty ? "the audio file" : f.name). Try WAV, MP3, M4A or AIFF.")
}

func auTempURL(for f: NamedBytes) throws -> URL {
    var ext = (f.name as NSString).pathExtension.lowercased()
    if ext.isEmpty || !ext.allSatisfy({ $0.isLetter || $0.isNumber }) { ext = "bin" }
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("tk-audio-\(UUID().uuidString).\(ext)")
    try f.data.write(to: url, options: .atomic)
    return url
}

func auDecodeWithAVAudioFile(_ f: NamedBytes, slug: String, progress: ProgressSink) throws -> AuDecoded {
    let url = try auTempURL(for: f)
    defer { try? FileManager.default.removeItem(at: url) }
    let file = try AVAudioFile(forReading: url)
    let fmt = file.fileFormat
    let duration = Double(file.length) / fmt.sampleRate
    if duration > auMaxDuration {
        throw EngineError.tooLarge(slug: slug, message: "Audio exceeds the 30 minute limit.")
    }
    let estimatedBytes = Double(file.length) * Double(max(1, fmt.channelCount)) * 4
    if estimatedBytes > Double(auMaxDecodedBytes) {
        throw EngineError.tooLarge(slug: slug, message: "This audio is too large to process on this device. The decoded audio is over 256 MB.")
    }
    let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: fmt.sampleRate,
                               channels: fmt.channelCount, interleaved: false)!
    var channels = [[Float]](repeating: [], count: Int(fmt.channelCount))
    let chunkFrames = AVAudioFrameCount(16384)
    while file.framePosition < file.length {
        try auCheckCancelled(progress)
        let inBuf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunkFrames)!
        try file.read(into: inBuf)
        if inBuf.frameLength == 0 { break }
        let floats: [[Float]]
        if file.processingFormat == target || (file.processingFormat.commonFormat == .pcmFormatFloat32 && file.processingFormat.sampleRate == target.sampleRate && file.processingFormat.channelCount == target.channelCount) {
            floats = auFloatChannels(from: inBuf, format: file.processingFormat)
        } else if let converter = AVAudioConverter(from: file.processingFormat, to: target) {
            var supplied = false
            let outBuf = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: chunkFrames)!
            var convErr: NSError?
            _ = converter.convert(to: outBuf, error: &convErr) { _, status in
                if supplied { status.pointee = AVAudioConverterInputStatus.endOfStream; return nil }
                supplied = true
                status.pointee = AVAudioConverterInputStatus.haveData
                return inBuf
            }
            if convErr != nil { throw convErr! }
            floats = auFloatChannels(from: outBuf, format: target)
        } else {
            floats = auFloatChannels(from: inBuf, format: file.processingFormat)
        }
        for c in channels.indices {
            if c < floats.count { channels[c].append(contentsOf: floats[c]) }
        }
    }
    return AuDecoded(channels: channels, sampleRate: fmt.sampleRate)
}

func auFloatChannels(from buffer: AVAudioPCMBuffer, format: AVAudioFormat) -> [[Float]] {
    let n = Int(buffer.frameLength)
    let ch = Int(format.channelCount)
    guard let ptr = buffer.floatChannelData else { return [[Float]](repeating: [], count: ch) }
    if format.isInterleaved {
        var out = [[Float]](repeating: [Float](repeating: 0, count: n), count: ch)
        for i in 0..<n {
            for c in 0..<ch { out[c][i] = ptr.pointee[i * ch + c] }
        }
        return out
    }
    var out: [[Float]] = []
    for c in 0..<ch {
        out.append(Array(UnsafeBufferPointer(start: ptr[c], count: n)))
    }
    return out
}

func auDecodeWithAVAsset(_ f: NamedBytes, slug: String, progress: ProgressSink) async throws -> AuDecoded {
    let url = try auTempURL(for: f)
    defer { try? FileManager.default.removeItem(at: url) }
    let asset = AVAsset(url: url)
    let allTracks = try await asset.load(.tracks)
    let audioTracks = allTracks.filter { $0.mediaType == .audio }
    guard let track = audioTracks.first else {
        throw EngineError.invalidInput(slug: slug, message: "The file has no audio track.")
    }
    let dur = try await asset.load(.duration)
    let durationSec = CMTimeGetSeconds(dur)
    if durationSec > auMaxDuration {
        throw EngineError.tooLarge(slug: slug, message: "Audio exceeds the 30 minute limit.")
    }
    var sampleRate = 0.0
    var channelsCount = 0
    if let firstDesc = track.formatDescriptions.first {
        let desc = firstDesc as! CMFormatDescription
        if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc) {
            sampleRate = asbd.pointee.mSampleRate
            channelsCount = Int(asbd.pointee.mChannelsPerFrame)
        }
    }
    let estimatedBytes = durationSec * (sampleRate > 0 ? sampleRate : 44100) * Double(max(1, channelsCount)) * 4
    if estimatedBytes > Double(auMaxDecodedBytes) {
        throw EngineError.tooLarge(slug: slug, message: "This audio is too large to process on this device. The decoded audio is over 256 MB.")
    }
    let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: sampleRate > 0 ? sampleRate : 44100,
        AVNumberOfChannelsKey: max(1, channelsCount),
        AVLinearPCMBitDepthKey: 32,
        AVLinearPCMIsFloatKey: true,
        AVLinearPCMIsNonInterleaved: false,
    ]
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
    reader.add(output)
    guard reader.startReading() else {
        throw EngineError.invalidInput(slug: slug, message: "This device could not decode \(f.name).")
    }
    var channels = [[Float]](repeating: [], count: max(1, channelsCount))
    while let sample = output.copyNextSampleBuffer() {
        try auCheckCancelled(progress)
        var ablSize = 0
        CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(sample, bufferListSizeNeededOut: &ablSize,
                                                                bufferListOut: nil, bufferListSize: 0,
                                                                blockBufferAllocator: nil,
                                                                blockBufferMemoryAllocator: nil, flags: 0,
                                                                blockBufferOut: nil)
        guard ablSize > 0 else { continue }
        let ablRaw = UnsafeMutableRawPointer.allocate(byteCount: ablSize, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { ablRaw.deallocate() }
        let ablPtr = ablRaw.assumingMemoryBound(to: AudioBufferList.self)
        var retained: CMBlockBuffer?
        let ablStatus = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(sample, bufferListSizeNeededOut: nil,
                                                                                bufferListOut: ablPtr, bufferListSize: ablSize,
                                                                                blockBufferAllocator: nil,
                                                                                blockBufferMemoryAllocator: nil, flags: 0,
                                                                                blockBufferOut: &retained)
        guard ablStatus == 0 else { continue }
        _ = retained // retained block buffer keeps ABL pointers valid for this iteration
        let buffers = UnsafeMutableAudioBufferListPointer(ablPtr)
        for (ci, buf) in buffers.enumerated() {
            guard let data = buf.mData, buf.mDataByteSize > 0 else { continue }
            let count = Int(buf.mDataByteSize) / MemoryLayout<Float>.size
            let p = data.bindMemory(to: Float.self, capacity: count)
            channels[ci].append(contentsOf: UnsafeBufferPointer(start: p, count: count))
        }
    }
    let rate = sampleRate > 0 ? sampleRate : 44100
    // Trim to common length
    let minLen = channels.map(\.count).min() ?? 0
    let trimmed = channels.map { Array($0.prefix(minLen)) }
    return AuDecoded(channels: trimmed.isEmpty ? [[]] : trimmed, sampleRate: rate)
}

// MARK: - WAV decode (PCM 8/16/24/32, float32/64, WAVE_FORMAT_EXTENSIBLE)

func auDecodeWAV(_ data: Data) -> AuDecoded? {
    let bytes = [UInt8](data)
    guard bytes.count >= 44, String(bytes: bytes[0..<4], encoding: .ascii) == "RIFF",
          String(bytes: bytes[8..<12], encoding: .ascii) == "WAVE" else { return nil }
    func u16(_ o: Int) -> Int { Int(bytes[o]) | Int(bytes[o + 1]) << 8 }
    func u32(_ o: Int) -> Int { Int(bytes[o]) | Int(bytes[o + 1]) << 8 | Int(bytes[o + 2]) << 16 | Int(bytes[o + 3]) << 24 }
    var format = 0, channels = 0, sampleRate = 0, bits = 0
    var dataStart: Int? = nil, dataLength = 0
    var pos = 12
    while pos + 8 <= bytes.count {
        let id = String(bytes: bytes[pos..<pos + 4], encoding: .ascii) ?? ""
        let size = u32(pos + 4)
        let chunkStart = pos + 8
        if chunkStart + size > bytes.count && id != "data" { break }
        if id == "fmt " && size >= 16 && chunkStart + 16 <= bytes.count {
            format = u16(chunkStart)
            channels = u16(chunkStart + 2)
            sampleRate = u32(chunkStart + 4)
            bits = u16(chunkStart + 14)
            if format == 0xFFFE && size >= 40 && chunkStart + 26 <= bytes.count {
                format = u16(chunkStart + 24) // SubFormat GUID first word
            }
        } else if id == "data" {
            dataStart = chunkStart
            dataLength = min(size, bytes.count - chunkStart)
        }
        pos = chunkStart + size + (size % 2)
        if dataStart != nil && format != 0 { break }
    }
    guard format == 1 || format == 3, channels >= 1, channels <= 8, sampleRate > 0,
          let start = dataStart, bits == 8 || bits == 16 || bits == 24 || bits == 32 || bits == 64 else { return nil }
    let bytesPerSample = bits / 8
    let frameBytes = bytesPerSample * channels
    let frames = dataLength / frameBytes
    var out = [[Float]](repeating: [Float](repeating: 0, count: frames), count: channels)
    for i in 0..<frames {
        let base = start + i * frameBytes
        for c in 0..<channels {
            let o = base + c * bytesPerSample
            let v: Float
            if format == 3 {
                if bits == 32 {
                    let raw = UInt32(bytes[o]) | UInt32(bytes[o + 1]) << 8 | UInt32(bytes[o + 2]) << 16 | UInt32(bytes[o + 3]) << 24
                    v = Float(bitPattern: raw)
                } else {
                    var u: UInt64 = 0
                    for k in 0..<8 { u |= UInt64(bytes[o + k]) << (8 * k) }
                    v = Float(Double(bitPattern: u))
                }
            } else if bits == 8 {
                v = (Float(bytes[o]) - 128) / 128
            } else if bits == 16 {
                let s = Int16(bitPattern: UInt16(bytes[o]) | UInt16(bytes[o + 1]) << 8)
                v = Float(s) / 32768
            } else if bits == 24 {
                var s = Int32(bytes[o]) | Int32(bytes[o + 1]) << 8 | Int32(bytes[o + 2]) << 16
                if s & 0x800000 != 0 { s -= 0x1000000 }
                v = Float(s) / 8388608
            } else {
                let s = Int32(bitPattern: UInt32(bytes[o]) | UInt32(bytes[o + 1]) << 8 | UInt32(bytes[o + 2]) << 16 | UInt32(bytes[o + 3]) << 24)
                v = Float(s) / 2147483648
            }
            out[c][i] = v
        }
    }
    return AuDecoded(channels: out, sampleRate: Double(sampleRate))
}

// MARK: - WAV encode (port of web encodeWav)

func auEncodeWAV(channels: [[Float]], sampleRate: Double, bitDepth: Int = 16) -> Data {
    let depth = bitDepth == 24 ? 24 : bitDepth == 32 ? 32 : 16
    let bytesPerSample = depth / 8
    let blockAlign = channels.count * bytesPerSample
    let frames = channels.first?.count ?? 0
    let dataBytes = frames * blockAlign
    var data = Data(capacity: 44 + dataBytes)
    func ascii(_ s: String) { data.append(contentsOf: s.utf8) }
    func u32le(_ v: Int) { for i in 0..<4 { data.append(UInt8((v >> (8 * i)) & 0xff)) } }
    func u16le(_ v: Int) { data.append(UInt8(v & 0xff)); data.append(UInt8((v >> 8) & 0xff)) }
    ascii("RIFF"); u32le(36 + dataBytes); ascii("WAVE"); ascii("fmt ")
    u32le(16); u16le(depth == 32 ? 3 : 1); u16le(channels.count); u32le(Int(sampleRate))
    u32le(Int(sampleRate) * blockAlign); u16le(blockAlign); u16le(depth)
    ascii("data"); u32le(dataBytes)
    for frame in 0..<frames {
        for channel in channels {
            let value = max(-1.0, min(1.0, Double(channel[frame])))
            if depth == 16 {
                let s = Int16(value < 0 ? value * 0x8000 : value * 0x7fff)
                u16le(Int(UInt16(bitPattern: s)))
            } else if depth == 24 {
                let iv = Int32(round(value < 0 ? value * 0x800000 : value * 0x7fffff))
                data.append(UInt8(iv & 0xff)); data.append(UInt8((iv >> 8) & 0xff)); data.append(UInt8((iv >> 16) & 0xff))
            } else {
                let raw = Float(value).bitPattern
                for i in 0..<4 { data.append(UInt8((raw >> (8 * i)) & 0xff)) }
            }
        }
    }
    return data
}

// MARK: - DSP helpers (ports of web helpers/audio.ts)

func auPeakDb(channels: [[Float]]) -> Double {
    var peak: Float = 0
    for ch in channels { for v in ch { peak = max(peak, abs(v)) } }
    return peak > 0 ? 20 * log10(Double(peak)) : -.infinity
}

func auPeak(channels: [[Float]]) -> Float {
    var peak: Float = 0
    for ch in channels { for v in ch { peak = max(peak, abs(v)) } }
    return peak
}

func auResample(_ channel: [Float], factor: Double) -> [Float] {
    if abs(factor - 1) < 1e-9 { return channel }
    let length = max(1, Int(floor(Double(channel.count) / factor)))
    var out = [Float](repeating: 0, count: length)
    for i in 0..<length {
        let position = Double(i) * factor
        let low = Int(floor(position))
        let high = min(channel.count - 1, low + 1)
        let fraction = position - floor(position)
        let a: Double = low >= 0 && low < channel.count ? Double(channel[low]) : 0
        let b: Double = high >= 0 && high < channel.count ? Double(channel[high]) : 0
        out[i] = Float(a * (1 - fraction) + b * fraction)
    }
    return out
}

func auTimeStretch(_ channel: [Float], factor: Double, progress: ProgressSink? = nil) throws -> [Float] {
    if abs(factor - 1) < 1e-9 { return channel }
    let window = 2048
    let hop = max(1, window / 2)
    let outHop = max(1, Int(round(Double(hop) * factor)))
    var out = [Float](repeating: 0, count: Int(ceil(Double(channel.count) * factor)) + window)
    var written = 0
    var pos = 0
    var iter = 0
    while pos < channel.count {
        if iter % 64 == 0, let progress { try auCheckCancelled(progress) }
        iter += 1
        let target = Int(floor(Double(pos) * factor))
        for i in 0..<window {
            let sourceIndex = pos + i
            let weight = 0.5 - 0.5 * cos((2 * Double.pi * Double(i)) / Double(window - 1))
            let index = target + i
            if index < out.count, sourceIndex < channel.count {
                out[index] += channel[sourceIndex] * Float(weight)
            }
        }
        written = max(written, target + outHop)
        pos += hop
    }
    return Array(out.prefix(min(out.count, max(1, written))))
}

func auFFT(real: inout [Float], imag: inout [Float]) {
    let n = real.count
    guard n >= 2, (n & (n - 1)) == 0 else { return }
    var j = 0
    for i in 1..<n {
        var bit = n >> 1
        while j & bit != 0 { j ^= bit; bit >>= 1 }
        j ^= bit
        if i < j {
            real.swapAt(i, j); imag.swapAt(i, j)
        }
    }
    var len = 2
    while len <= n {
        let angle = (-2 * Double.pi) / Double(len)
        let wr = cos(angle), wi = sin(angle)
        for i in stride(from: 0, to: n, by: len) {
            var cr = 1.0, ci = 0.0
            for k in 0..<(len / 2) {
                let ur = Double(real[i + k]), ui = Double(imag[i + k])
                let vr = Double(real[i + k + len / 2]) * cr - Double(imag[i + k + len / 2]) * ci
                let vi = Double(real[i + k + len / 2]) * ci + Double(imag[i + k + len / 2]) * cr
                real[i + k] = Float(ur + vr); imag[i + k] = Float(ui + vi)
                real[i + k + len / 2] = Float(ur - vr); imag[i + k + len / 2] = Float(ui - vi)
                let nextCr = cr * wr - ci * wi
                ci = cr * wi + ci * wr
                cr = nextCr
            }
        }
        len <<= 1
    }
}

func auDominantFrequency(_ channel: [Float], sampleRate: Double) -> Double {
    let size = 4096
    let start = max(0, Int(floor(Double(channel.count) / 2 - Double(size) / 2)))
    var real = [Float](repeating: 0, count: size)
    var imag = [Float](repeating: 0, count: size)
    for i in 0..<size {
        let idx = start + i
        let sample: Float = idx < channel.count ? channel[idx] : 0
        real[i] = sample * Float(0.5 - 0.5 * cos((2 * Double.pi * Double(i)) / Double(size - 1)))
    }
    auFFT(real: &real, imag: &imag)
    var best = -1.0, bestBin = 1
    for i in 1..<(size / 2) {
        let mag = Double(real[i]) * Double(real[i]) + Double(imag[i]) * Double(imag[i])
        if mag > best { best = mag; bestBin = i }
    }
    return Double(bestBin) * sampleRate / Double(size)
}

func auDetectSilence(_ channel: [Float], thresholdDb: Double, minSilenceMs: Double, sampleRate: Double) -> [(Int, Int)] {
    let threshold = pow(10.0, thresholdDb / 20)
    let minSamples = max(1, Int(floor((minSilenceMs / 1000) * sampleRate)))
    var segments: [(Int, Int)] = []
    var start = -1
    for i in 0..<channel.count {
        if Double(abs(channel[i])) >= threshold {
            if start >= 0 && i - start >= minSamples { segments.append((start, i)) }
            start = -1
        } else if start < 0 { start = i }
    }
    if start >= 0 && channel.count - start >= minSamples { segments.append((start, channel.count)) }
    return segments
}

// MARK: - Trim helpers

func auTrimRange(_ input: ToolInput, decoded: AuDecoded) -> (start: Double, end: Double, channels: [[Float]]) {
    let dur = decoded.duration
    let start = max(0, min(auNopt(input, "start", 0), max(0, dur - 0.01)))
    let end = max(start + 0.01, min(auNopt(input, "end", dur), dur))
    let from = Int(floor(start * decoded.sampleRate))
    let to = Int(floor(end * decoded.sampleRate))
    let channels = decoded.channels.map { Array($0[min(from, $0.count)..<min(max(to, from), $0.count)]) }
    return (start, end, channels)
}

func auTrimIfPresent(_ input: ToolInput, decoded: AuDecoded) -> AuDecoded {
    guard auHas(input, "start") || auHas(input, "end") else { return decoded }
    let r = auTrimRange(input, decoded: decoded)
    return AuDecoded(channels: r.channels, sampleRate: decoded.sampleRate)
}

func auWavOutput(name: String, channels: [[Float]], sampleRate: Double, slug: String,
                 metadata: [(String, Double)], textPairs: [(String, MetadataValue)]? = nil,
                 notice: String? = nil, caption: String? = nil, bitDepth: Int = 16,
                 text: String? = nil) -> ToolOutput {
    let wav = auEncodeWAV(channels: channels, sampleRate: sampleRate, bitDepth: bitDepth)
    let meta = auMeta(metadata + [("bytes", Double(wav.count)), ("sampleRate", sampleRate), ("channels", Double(channels.count))])
    return ToolOutput(
        text: text ?? auJsonText(textPairs ?? metadata.map { ($0.0, MetadataValue.number($0.1)) }),
        preview: PreviewPayload(kind: .audio, data: wav, mime: "audio/wav", caption: caption),
        files: [NamedBytes(name: name, data: wav, typeIdentifier: "com.microsoft.waveform-audio")],
        metadata: meta, notice: notice)
}

// MARK: - PNG rendering

func auHexColor(_ hex: String, fallback: (UInt8, UInt8, UInt8)) -> (UInt8, UInt8, UInt8) {
    var s = hex.trimmingCharacters(in: .whitespaces)
    if s.hasPrefix("#") { s = String(s.dropFirst()) }
    guard s.count == 6, let v = UInt32(s, radix: 16) else { return fallback }
    return (UInt8((v >> 16) & 0xff), UInt8((v >> 8) & 0xff), UInt8(v & 0xff))
}

func auPNG(width: Int, height: Int, draw: (UnsafeMutablePointer<UInt8>, Int) -> Void) -> Data? {
    let bytesPerRow = width * 4
    var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
    pixels.withUnsafeMutableBufferPointer { buf in
        if let base = buf.baseAddress { draw(base, bytesPerRow) }
    }
    guard let provider = CGDataProvider(data: Data(pixels) as CFData),
          let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                              bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                              provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
    let data = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { return nil }
    return data as Data
}

func auWaveformPNG(decoded: AuDecoded, width: Int, height: Int, background: String, color: String) -> Data? {
    let bg = auHexColor(background, fallback: (11, 18, 32))
    let colors = [auHexColor(color, fallback: (34, 211, 238)), (167, 139, 250), (244, 114, 182), (251, 191, 36)]
    return auPNG(width: width, height: height) { ptr, bytesPerRow in
        for i in stride(from: 0, to: width * height * 4, by: 4) {
            ptr[i] = bg.0; ptr[i + 1] = bg.1; ptr[i + 2] = bg.2; ptr[i + 3] = 255
        }
        let channelCount = max(1, decoded.channels.count)
        let band = Double(height) / Double(channelCount)
        let bucket = max(1, decoded.frames / max(1, width))
        for c in 0..<channelCount {
            let col = colors[c % colors.count]
            let channel: [Float] = c < decoded.channels.count ? decoded.channels[c] : []
            for x in 0..<width {
                var mx: Float = 0
                let lo = x * bucket, hi = min((x + 1) * bucket, decoded.frames)
                if lo < hi {
                    for i in lo..<hi { mx = max(mx, abs(channel[i])) }
                }
                let h = max(1.0, Double(mx) * (band / 2) * 0.92)
                let cy = band * Double(c) + band / 2
                let y0 = max(0, Int(cy - h)), y1 = min(height - 1, Int(cy + h))
                for y in y0...y1 {
                    let off = y * bytesPerRow + x * 4
                    ptr[off] = col.0; ptr[off + 1] = col.1; ptr[off + 2] = col.2; ptr[off + 3] = 255
                }
            }
        }
    }
}

func auSpectrogramPNG(decoded: AuDecoded, progress: ProgressSink) async throws -> (png: Data, columns: Int, dominantHz: Double) {
    let size = 1024
    let hop = max(1, size / 2)
    let channel = decoded.channels.first ?? []
    let columns = max(1, min(1600, channel.count / hop))
    let height = size / 2
    var pixels = [UInt8](repeating: 0, count: columns * height * 4)
    var dominantBin = 0
    var dominantMagnitude = -1.0
    func palette(_ value: Double) -> (UInt8, UInt8, UInt8) {
        let t = max(0.0, min(1.0, value))
        return (UInt8(round(255 * min(1, t * 3))), UInt8(round(255 * max(0, min(1, (t - 0.3) * 2.5)))), UInt8(round(255 * max(0, min(1, (t - 0.65) * 3)))))
    }
    for x in 0..<columns {
        if x % 20 == 0 {
            try auCheckCancelled(progress)
            await progress.report(Double(x) / Double(columns) * 0.8, "Computing FFT")
        }
        var real = [Float](repeating: 0, count: size)
        var imag = [Float](repeating: 0, count: size)
        for i in 0..<size {
            let idx = x * hop + i
            let sample: Float = idx < channel.count ? channel[idx] : 0
            real[i] = sample * Float(0.5 - 0.5 * cos((2 * Double.pi * Double(i)) / Double(size - 1)))
        }
        auFFT(real: &real, imag: &imag)
        for y in 0..<height {
            let magnitude = (Double(real[y]) * Double(real[y]) + Double(imag[y]) * Double(imag[y])).squareRoot() / Double(size / 2)
            let db = 20 * log10(max(1e-9, magnitude))
            let value = max(0.0, min(1.0, (db + 90) / 90))
            let (r, g, b) = palette(value)
            let row = height - 1 - y
            let offset = (row * columns + x) * 4
            pixels[offset] = r; pixels[offset + 1] = g; pixels[offset + 2] = b; pixels[offset + 3] = 255
            if magnitude > dominantMagnitude && y > 2 { dominantMagnitude = magnitude; dominantBin = y }
        }
    }
    guard let provider = CGDataProvider(data: Data(pixels) as CFData),
          let image = CGImage(width: columns, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                              bytesPerRow: columns * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                              provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else {
        throw EngineError.ioFailure(message: "Spectrogram export failed.")
    }
    let data = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
        throw EngineError.ioFailure(message: "Spectrogram export failed.")
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { throw EngineError.ioFailure(message: "Spectrogram export failed.") }
    return (data as Data, columns, Double(dominantBin) * decoded.sampleRate / Double(size))
}

// MARK: - Main dispatch

func auRun(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    switch slug {
    // Generators (no file input)
    case "binaural-beats": return try auBinaural(input: input, progress: progress)
    case "dtmf-generator": return try auDTMF(input: input, progress: progress)
    case "frequency-sweep": return try auSweep(input: input, progress: progress)

    case "audio-inspector": return try await auInspector(input: input, progress: progress)
    case "audio-waveform": return try await auWaveformTool(input: input, progress: progress)
    case "audio-spectrogram": return try await auSpectrogramTool(input: input, progress: progress)
    case "audio-joiner": return try await auJoiner(input: input, progress: progress)
    case "extract-audio": return try await auExtract(input: input, progress: progress)

    case "audio-trimmer", "audio-converter", "audio-volume", "audio-fade", "audio-speed",
         "audio-tempo", "audio-pitch", "reverse-audio", "normalize-audio", "remove-silence",
         "stereo-to-mono":
        return try await auFileOp(slug, input: input, progress: progress)
    default:
        throw EngineError.unsupported(slug: slug, reason: "This tool is not available in the native app yet.")
    }
}

func auFileOp(_ slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let file = try auRequiredFile(input, slug: slug, message: "Choose an audio file.")
    let decoded0 = try await auDecode(file, slug: slug, progress: progress)
    let base = auBaseName(file.name)
    await progress.report(0.3, "Decoded audio")

    switch slug {
    case "audio-trimmer":
        let r = auTrimRange(input, decoded: decoded0)
        let dur = Double(r.channels.first?.count ?? 0) / decoded0.sampleRate
        return auWavOutput(name: "\(base)-trim.wav", channels: r.channels, sampleRate: decoded0.sampleRate, slug: slug,
                           metadata: [("start", auRound(r.start, 4)), ("end", auRound(r.end, 4)), ("duration", auRound(dur, 4))],
                           caption: "\(auFixed(r.start, 2))s → \(auFixed(r.end, 2))s")

    case "audio-converter":
        let bitDepthRaw = auNopt(input, "bitDepth", 16)
        let bitDepth = bitDepthRaw == 24 ? 24 : bitDepthRaw == 32 ? 32 : 16
        let targetRate = auNopt(input, "sampleRate", 0)
        let source = auTrimIfPresent(input, decoded: decoded0)
        let channels: [[Float]]
        let rate: Double
        if targetRate > 0 && targetRate != source.sampleRate {
            channels = source.channels.map { auResample($0, factor: source.sampleRate / targetRate) }
            rate = targetRate
        } else {
            channels = source.channels
            rate = source.sampleRate
        }
        let dur = Double(channels.first?.count ?? 0) / rate
        return auWavOutput(name: "\(base).wav", channels: channels, sampleRate: rate, slug: slug,
                           metadata: [("sampleRate", rate), ("bitDepth", Double(bitDepth)), ("duration", auRound(dur, 4))],
                           textPairs: [("source", .string(file.name)), ("sampleRate", .number(rate)), ("bitDepth", .number(Double(bitDepth))), ("channels", .number(Double(channels.count))), ("duration", .number(auRound(dur, 4)))],
                           notice: "Native decoders support WAV, MP3, M4A, AIFF and many video soundtracks. FLAC, Ogg and WebM support depend on the system decoders.",
                           bitDepth: bitDepth)

    case "audio-volume":
        let gain = max(0, min(16, auNopt(input, "gain", auNopt(input, "volume", 1.5))))
        let fadeIn = max(0, auNopt(input, "fadeIn", 0))
        let fadeOut = max(0, auNopt(input, "fadeOut", 0))
        let source = auTrimIfPresent(input, decoded: decoded0)
        let dur = source.duration
        let out = source.channels.map { ch -> [Float] in
            ch.enumerated().map { (i, v) in
                let t = Double(i) / source.sampleRate
                var env = 1.0
                if fadeIn > 0 { env = min(env, t / fadeIn) }
                if fadeOut > 0 { env = min(env, max(0, (dur - t) / fadeOut)) }
                return Float(Double(v) * gain * env)
            }
        }
        return auWavOutput(name: "\(base)-volume.wav", channels: out, sampleRate: source.sampleRate, slug: slug,
                           metadata: [("gain", gain), ("fadeIn", fadeIn), ("fadeOut", fadeOut), ("duration", auRound(dur, 4))])

    case "audio-fade":
        let source = auTrimIfPresent(input, decoded: decoded0)
        let dur = source.duration
        let fadeIn = max(0, min(auNopt(input, "fadeIn", 2), dur))
        let fadeOut = max(0, min(auNopt(input, "fadeOut", 2), max(0, dur - fadeIn)))
        let curve = auSopt(input, "curve", "linear")
        let out = source.channels.map { ch -> [Float] in
            ch.enumerated().map { (i, v) in
                let t = Double(i) / source.sampleRate
                var env = 1.0
                if fadeIn > 0 && t < fadeIn {
                    env = curve == "exponential" ? 0.0001 * pow(10000.0, t / fadeIn) : t / fadeIn
                }
                if fadeOut > 0 && t > dur - fadeOut {
                    let f = (dur - t) / fadeOut
                    env = min(env, curve == "exponential" ? 0.0001 * pow(10000.0, max(0, f)) : max(0, f))
                }
                return Float(Double(v) * env)
            }
        }
        return auWavOutput(name: "\(base)-fade.wav", channels: out, sampleRate: source.sampleRate, slug: slug,
                           metadata: [("fadeIn", fadeIn), ("fadeOut", fadeOut), ("duration", auRound(dur, 4))],
                           textPairs: [("fadeIn", .number(fadeIn)), ("fadeOut", .number(fadeOut)), ("curve", .string(curve)), ("duration", .number(auRound(dur, 4)))])

    case "audio-speed":
        let speed = max(0.25, min(4, auNopt(input, "speed", 1.5)))
        let source = auTrimIfPresent(input, decoded: decoded0)
        let out = source.channels.map { auResample($0, factor: speed) }
        let dur = Double(out.first?.count ?? 0) / source.sampleRate
        return auWavOutput(name: "\(base)-speed-\(auNumString(speed))x.wav", channels: out, sampleRate: source.sampleRate, slug: slug,
                           metadata: [("speed", speed), ("duration", auRound(dur, 4))],
                           textPairs: [("speed", .number(speed)), ("pitchFollows", .bool(true)), ("duration", .number(auRound(dur, 4)))],
                           notice: "Playback rate changes both speed and pitch, like a tape.")

    case "audio-tempo":
        let speed = max(0.25, min(4, auNopt(input, "speed", 1.25)))
        let source = auTrimIfPresent(input, decoded: decoded0)
        var out: [[Float]] = []
        for ch in source.channels { out.append(try auTimeStretch(ch, factor: 1 / speed, progress: progress)) }
        let length = out.map(\.count).max() ?? 0
        out = out.map { $0 + [Float](repeating: 0, count: length - $0.count) }
        return auWavOutput(name: "\(base)-tempo-\(auNumString(speed))x.wav", channels: out, sampleRate: source.sampleRate, slug: slug,
                           metadata: [("speed", speed), ("duration", auRound(Double(length) / source.sampleRate, 4))],
                           textPairs: [("speed", .number(speed)), ("pitchPreserved", .bool(true)), ("duration", .number(auRound(Double(length) / source.sampleRate, 4)))],
                           notice: "Overlap-add time stretch keeps pitch nearly constant. Very short transients may soften.")

    case "audio-pitch":
        let semitones = max(-24, min(24, auNopt(input, "semitones", 2)))
        let factor = pow(2.0, semitones / 12)
        let source = auTrimIfPresent(input, decoded: decoded0)
        var out: [[Float]] = []
        for ch in source.channels {
            var stretched = try auTimeStretch(auResample(ch, factor: 1 / factor), factor: factor, progress: progress)
            if stretched.count > source.frames { stretched = Array(stretched.prefix(source.frames)) } else if stretched.count < source.frames { stretched += [Float](repeating: 0, count: source.frames - stretched.count) }
            out.append(stretched)
        }
        let sign = semitones > 0 ? "+" : ""
        return auWavOutput(name: "\(base)-pitch-\(sign)\(auNumString(semitones))st.wav", channels: out, sampleRate: source.sampleRate, slug: slug,
                           metadata: [("semitones", semitones), ("factor", auRound(factor, 6)), ("duration", auRound(source.duration, 4))])

    case "reverse-audio":
        let source = auTrimIfPresent(input, decoded: decoded0)
        let out = source.channels.map { Array($0.reversed()) }
        return auWavOutput(name: "\(base)-reversed.wav", channels: out, sampleRate: source.sampleRate, slug: slug,
                           metadata: [("duration", auRound(source.duration, 4))],
                           textPairs: [("reversed", .bool(true)), ("duration", .number(auRound(source.duration, 4)))])

    case "normalize-audio":
        let targetDb = max(-60, min(0, auNopt(input, "targetDb", -1)))
        let source = auTrimIfPresent(input, decoded: decoded0)
        let before = auPeakDb(channels: source.channels)
        let peak = auPeak(channels: source.channels)
        let target = pow(10.0, targetDb / 20)
        let gain = peak > 0 ? target / Double(peak) : 1.0
        let out = source.channels.map { ch in ch.map { Float(max(-1, min(1, Double($0) * gain))) } }
        return auWavOutput(name: "\(base)-normalized.wav", channels: out, sampleRate: source.sampleRate, slug: slug,
                           metadata: [("beforePeakDb", auRound(before, 2)), ("targetDb", targetDb), ("afterPeakDb", auRound(auPeakDb(channels: out), 2)), ("gain", auRound(gain, 6))])

    case "remove-silence":
        let thresholdDb = max(-100, min(-5, auNopt(input, "thresholdDb", -45)))
        let minSilenceMs = max(50, auNopt(input, "minSilenceMs", 500))
        let source = auTrimIfPresent(input, decoded: decoded0)
        let segments = auDetectSilence(source.channels.first ?? [], thresholdDb: thresholdDb, minSilenceMs: minSilenceMs, sampleRate: source.sampleRate)
        var keep = [Bool](repeating: true, count: source.frames)
        for (a, b) in segments { for i in a..<min(b, source.frames) { keep[i] = false } }
        let out = source.channels.map { ch in ch.enumerated().compactMap { keep[$0.offset] ? $0.element : nil } }
        let removedSec = Double(segments.reduce(0) { $0 + ($1.1 - $1.0) }) / source.sampleRate
        return auWavOutput(name: "\(base)-denoised.wav", channels: out, sampleRate: source.sampleRate, slug: slug,
                           metadata: [("thresholdDb", thresholdDb), ("minSilenceMs", minSilenceMs), ("removedSegments", Double(segments.count)), ("removedSeconds", auRound(removedSec, 3)), ("remainingSeconds", auRound(Double(out.first?.count ?? 0) / source.sampleRate, 3))])

    case "stereo-to-mono":
        let mode = auSopt(input, "mode", "mono")
        let source = auTrimIfPresent(input, decoded: decoded0)
        let channels = source.channels
        let length = source.frames
        let out: [[Float]]
        switch mode {
        case "mono":
            var mixed = [Float](repeating: 0, count: length)
            for i in 0..<length {
                var sum: Double = 0
                for ch in channels { sum += Double(ch[i]) }
                mixed[i] = Float(sum / Double(max(1, channels.count)))
            }
            out = [mixed]
        case "stereo":
            let left = channels.first ?? [Float](repeating: 0, count: length)
            out = [left, left]
        case "swap":
            out = channels.count > 1 ? [channels[1], channels[0]] : [channels.first ?? []]
        case "left":
            out = [channels.first ?? [Float](repeating: 0, count: length)]
        case "right":
            out = [channels.count > 1 ? channels[1] : [Float](repeating: 0, count: length)]
        default:
            throw EngineError.invalidInput(slug: slug, message: "Use mono, stereo, swap, left or right.")
        }
        return auWavOutput(name: "\(base)-\(mode).wav", channels: out, sampleRate: source.sampleRate, slug: slug,
                           metadata: [("inputChannels", Double(channels.count)), ("outputChannels", Double(out.count))],
                           textPairs: [("mode", .string(mode)), ("inputChannels", .number(Double(channels.count))), ("outputChannels", .number(Double(out.count)))])

    default:
        throw EngineError.unsupported(slug: slug, reason: "This tool is not available in the native app yet.")
    }
}

// MARK: - Inspector / waveform / spectrogram

func auInspector(input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let slug = "audio-inspector"
    let file = try auRequiredFile(input, slug: slug, message: "Choose an audio file to inspect.")
    let decoded = try await auDecode(file, slug: slug, progress: progress)
    let peak = auPeakDb(channels: decoded.channels)
    var rmsSum: Double = 0
    var framesTotal = 0
    for ch in decoded.channels { for v in ch { rmsSum += Double(v) * Double(v); framesTotal += 1 } }
    let rms = framesTotal > 0 ? sqrt(rmsSum / Double(framesTotal)) : 0
    let dominant = auDominantFrequency(decoded.channels.first ?? [], sampleRate: decoded.sampleRate)
    let dur = decoded.duration
    let typeStr = file.typeIdentifier ?? auMimeForExt((file.name as NSString).pathExtension)
    let text = """
    \(file.name)
    Type: \(typeStr)
    Size: \(file.data.count) bytes
    Duration: \(auFixed(dur, 3)) s
    Sample rate: \(auNumString(decoded.sampleRate)) Hz
    Channels: \(decoded.channels.count)
    Peak: \(auFixed(peak, 2)) dBFS
    Dominant pitch: \(auFixed(dominant, 1)) Hz
    """
    let jsonPairs: [(String, MetadataValue)] = [
        ("name", .string(file.name)), ("type", .string(typeStr)), ("bytes", .number(Double(file.data.count))),
        ("durationSeconds", .number(auRound(dur, 4))), ("sampleRate", .number(decoded.sampleRate)),
        ("channels", .number(Double(decoded.channels.count))), ("frames", .number(Double(decoded.frames))),
        ("peakDb", .number(auRound(peak, 2))), ("rmsDb", .number(auRound(20 * log10(max(1e-12, rms)), 2))),
        ("dominantFrequencyHz", .number(auRound(dominant, 2))),
    ]
    let jsonText = auJsonText(jsonPairs)
    let png = auWaveformPNG(decoded: decoded, width: 1000, height: 240,
                            background: auSopt(input, "background", "#0f172a"),
                            color: auSopt(input, "color", "#38bdf8")) ?? Data()
    let base = auBaseName(file.name)
    return ToolOutput(
        text: text,
        preview: PreviewPayload(kind: .image, data: png.isEmpty ? nil : png, mime: "image/png", width: 1000, height: 240, caption: "Waveform"),
        files: [
            NamedBytes(name: "\(base)-report.json", data: Data(jsonText.utf8), typeIdentifier: "public.json"),
            NamedBytes(name: "\(base)-report.txt", data: Data(text.utf8), typeIdentifier: "public.plain-text"),
        ],
        metadata: auMeta([("duration", auRound(dur, 4)), ("sampleRate", decoded.sampleRate), ("channels", Double(decoded.channels.count)), ("bytes", Double(file.data.count)), ("peakDb", auRound(peak, 2)), ("dominantFrequencyHz", auRound(dominant, 2))]))
}

func auMimeForExt(_ ext: String) -> String {
    switch ext.lowercased() {
    case "wav": return "audio/wav"
    case "mp3": return "audio/mpeg"
    case "m4a": return "audio/mp4"
    case "aiff", "aif": return "audio/aiff"
    case "caf": return "audio/x-caf"
    case "flac": return "audio/flac"
    case "ogg": return "audio/ogg"
    case "webm": return "audio/webm"
    case "mp4": return "video/mp4"
    case "mov": return "video/quicktime"
    default: return "unknown"
    }
}

func auWaveformTool(input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let slug = "audio-waveform"
    let file = try auRequiredFile(input, slug: slug, message: "Choose an audio file.")
    let decoded = try await auDecode(file, slug: slug, progress: progress)
    let width = Int(max(200, min(4000, auNopt(input, "width", 1600))))
    let height = Int(max(80, min(1200, auNopt(input, "height", 400))))
    await progress.report(0.8, "Drawing waveform")
    guard let png = auWaveformPNG(decoded: decoded, width: width, height: height,
                                  background: auSopt(input, "background", "#0b1220"),
                                  color: auSopt(input, "color", "#22d3ee")) else {
        throw EngineError.ioFailure(message: "Waveform export failed.")
    }
    let name = "\(auBaseName(file.name))-waveform.png"
    return ToolOutput(
        text: auJsonText([
            ("width", .number(Double(width))),
            ("height", .number(Double(height))),
            ("channels", .number(Double(decoded.channels.count))),
            ("duration", .number(auRound(decoded.duration, 4))),
        ]),
        preview: PreviewPayload(kind: .image, data: png, mime: "image/png", width: width, height: height, caption: "Waveform"),
        files: [NamedBytes(name: name, data: png, typeIdentifier: "public.png")],
        metadata: auMeta([("width", Double(width)), ("height", Double(height)), ("channels", Double(decoded.channels.count)), ("duration", auRound(decoded.duration, 4))]))
}

func auSpectrogramTool(input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let slug = "audio-spectrogram"
    let file = try auRequiredFile(input, slug: slug, message: "Choose an audio file.")
    let decoded = try await auDecode(file, slug: slug, progress: progress)
    let result = try await auSpectrogramPNG(decoded: decoded, progress: progress)
    let name = "\(auBaseName(file.name))-spectrogram.png"
    return ToolOutput(
        text: auJsonText([("columns", .number(Double(result.columns))), ("fftSize", .number(1024)), ("dominantFrequencyHz", .number(auRound(result.dominantHz, 2))), ("duration", .number(auRound(decoded.duration, 4)))]),
        preview: PreviewPayload(kind: .image, data: result.png, mime: "image/png", width: result.columns, height: 512, caption: "Spectrogram (low → high frequency)"),
        files: [NamedBytes(name: name, data: result.png, typeIdentifier: "public.png")],
        metadata: auMeta([("columns", Double(result.columns)), ("fftSize", 1024), ("dominantFrequencyHz", auRound(result.dominantHz, 2)), ("duration", auRound(decoded.duration, 4))]))
}

// MARK: - Joiner / extract

func auJoiner(input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let slug = "audio-joiner"
    guard input.files.count >= 2 else {
        throw EngineError.invalidInput(slug: slug, message: "Choose at least two audio files.")
    }
    let gap = max(0, min(60, auNopt(input, "gapSeconds", 0)))
    let crossfade = max(0, min(30, auNopt(input, "crossfadeSeconds", 0)))
    var decodedList: [AuDecoded] = []
    for (i, f) in input.files.enumerated() {
        try auCheckFileSize(f, slug: slug)
        await progress.report(Double(i) / Double(input.files.count) * 0.7, "Decoding \(i + 1)/\(input.files.count)")
        let d = try await auDecode(f, slug: slug, progress: progress)
        try auCheckCancelled(progress)
        decodedList.append(d)
    }
    let rate = decodedList[0].sampleRate
    let channelCount = decodedList.map { $0.channels.count }.max() ?? 1
    // Resample mismatched rates to the first file's rate (web assumes one rate).
    let normalized = decodedList.map { d -> AuDecoded in
        guard d.sampleRate != rate else { return d }
        return AuDecoded(channels: d.channels.map { auResample($0, factor: d.sampleRate / rate) }, sampleRate: rate)
    }
    let total = normalized.reduce(0.0) { $0 + Double($1.frames) }
        + gap * rate * Double(normalized.count - 1) - crossfade * rate * Double(normalized.count - 1)
    var output = [[Float]](repeating: [Float](repeating: 0, count: max(1, Int(floor(total)))), count: channelCount)
    var cursor = 0
    for (i, buffer) in normalized.enumerated() {
        try auCheckCancelled(progress)
        let fade = i > 0 ? min(crossfade, buffer.duration) : 0
        let fadeFrames = Int(floor(fade * rate))
        for c in 0..<channelCount {
            let source = buffer.channels[min(c, buffer.channels.count - 1)]
            for j in 0..<source.count {
                let index = cursor + j
                if index >= output[c].count { break }
                let weight = j < fadeFrames ? Double(j) / Double(max(1, fadeFrames)) : 1.0
                output[c][index] += Float(Double(source[j]) * weight)
            }
        }
        cursor += buffer.frames + (i < normalized.count - 1 ? Int(gap * rate) - fadeFrames : 0)
    }
    let dur = Double(output.first?.count ?? 0) / rate
    let names = input.files.map(\.name).joined(separator: ", ")
    return auWavOutput(name: "joined-audio.wav", channels: output, sampleRate: rate, slug: slug,
                       metadata: [("gapSeconds", gap), ("crossfadeSeconds", crossfade), ("sampleRate", rate), ("duration", auRound(dur, 4))],
                       textPairs: [("files", .string(names)), ("gapSeconds", .number(gap)), ("crossfadeSeconds", .number(crossfade)), ("sampleRate", .number(rate)), ("duration", .number(auRound(dur, 4)))])
}

func auExtract(input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let slug = "extract-audio"
    let file = try auRequiredFile(input, slug: slug, message: "Choose a video file.")
    let decoded = try await auDecode(file, slug: slug, progress: progress)
    let r = auTrimRange(input, decoded: decoded)
    var channels = r.channels
    let fade = max(0, auNopt(input, "fade", 0))
    if fade > 0 {
        let dur = Double(channels.first?.count ?? 0) / decoded.sampleRate
        channels = channels.map { ch in
            ch.enumerated().map { (i, v) in
                let t = Double(i) / decoded.sampleRate
                var env = 1.0
                if fade > 0 { env = min(env, min(1, t / fade)) }
                if fade > 0 { env = min(env, min(1, max(0, (dur - t) / fade))) }
                return Float(Double(v) * env)
            }
        }
    }
    let dur = Double(channels.first?.count ?? 0) / decoded.sampleRate
    return auWavOutput(name: "\(auBaseName(file.name))-audio.wav", channels: channels, sampleRate: decoded.sampleRate, slug: slug,
                       metadata: [("start", r.start), ("end", r.end), ("fade", fade), ("duration", auRound(dur, 4)), ("sampleRate", decoded.sampleRate)],
                       caption: "\(auFixed(r.start, 2))s → \(auFixed(r.end, 2))s")
}

// MARK: - Generators

func auGeneratorRate(_ input: ToolInput) -> Double {
    let r = auNopt(input, "sampleRate", 44100)
    return [22050.0, 44100.0, 48000.0].contains(r) ? r : max(8000, r)
}

func auBinaural(input: ToolInput, progress: ProgressSink) throws -> ToolOutput {
    let slug = "binaural-beats"
    let left = max(20, min(2000, auHas(input, "leftFrequency") ? auNopt(input, "leftFrequency", 200) : auNopt(input, "baseFrequency", auNopt(input, "frequency", 200))))
    let beat = max(0.5, min(40, auNopt(input, "beatFrequency", 10)))
    let duration = max(0.1, min(120, auNopt(input, "duration", 30)))
    let rate = auGeneratorRate(input)
    let amplitude = max(0, min(1, auNopt(input, "amplitude", 0.4)))
    let frames = Int(floor(duration * rate))
    var l = [Float](repeating: 0, count: frames)
    var r = [Float](repeating: 0, count: frames)
    for i in 0..<frames {
        if i % 65536 == 0 { try auCheckCancelled(progress) }
        let t = Double(i) / rate
        l[i] = Float(sin(2 * Double.pi * left * t) * amplitude)
        r[i] = Float(sin(2 * Double.pi * (left + beat) * t) * amplitude)
    }
    return auWavOutput(name: "binaural-\(auNumString(beat))hz.wav", channels: [l, r], sampleRate: rate, slug: slug,
                       metadata: [("leftFrequency", left), ("rightFrequency", left + beat), ("beatFrequency", beat), ("duration", duration), ("channels", 2)],
                       textPairs: [("leftFrequency", .number(left)), ("rightFrequency", .number(left + beat)), ("beatFrequency", .number(beat)), ("duration", .number(duration)), ("sampleRate", .number(rate)), ("channels", .number(2))],
                       notice: "Binaural beats need stereo headphones; each ear receives a different tone.",
                       caption: "\(auNumString(beat)) Hz binaural beat — use headphones")
}

func auDTMF(input: ToolInput, progress: ProgressSink) throws -> ToolOutput {
    let slug = "dtmf-generator"
    let rows: [Double] = [697, 770, 852, 941]
    let cols: [Double] = [1209, 1336, 1477, 1633]
    let keys: [Character: (Int, Int)] = [
        "1": (0, 0), "2": (0, 1), "3": (0, 2), "A": (0, 3),
        "4": (1, 0), "5": (1, 1), "6": (1, 2), "B": (1, 3),
        "7": (2, 0), "8": (2, 1), "9": (2, 2), "C": (2, 3),
        "*": (3, 0), "0": (3, 1), "#": (3, 2), "D": (3, 3),
    ]
    var digitsRaw = auSopt(input, "digits", "")
    if digitsRaw.isEmpty, let t = input.text, !t.isEmpty { digitsRaw = t }
    if digitsRaw.isEmpty { digitsRaw = "1234567890#" }
    let digits = digitsRaw.uppercased()
    let tone = max(0.02, min(2, auNopt(input, "toneSeconds", 0.2)))
    let gap = max(0, min(2, auNopt(input, "gapSeconds", 0.1)))
    let rate = auGeneratorRate(input)
    let valid = digits.filter { keys[$0] != nil }
    guard !valid.isEmpty else {
        throw EngineError.invalidInput(slug: slug, message: "Enter DTMF digits 0-9, A-D, * or #.")
    }
    let frames = Int(floor(Double(valid.count) * (tone + gap) * rate))
    var data = [Float](repeating: 0, count: frames)
    for (index, digit) in valid.enumerated() {
        try auCheckCancelled(progress)
        guard let (row, column) = keys[digit] else { continue }
        let from = Int(floor(Double(index) * (tone + gap) * rate))
        let to = min(frames, from + Int(floor(tone * rate)))
        for i in from..<to {
            let t = Double(i - from) / rate
            let envelope = max(0.0, min(1, t / 0.01, (tone - t) / 0.01))
            data[i] = Float((sin(2 * Double.pi * rows[row] * t) + sin(2 * Double.pi * cols[column] * t)) * 0.25 * envelope)
        }
    }
    let joined = String(valid)
    return auWavOutput(name: "dtmf-tones.wav", channels: [data], sampleRate: rate, slug: slug,
                       metadata: [("toneSeconds", tone), ("gapSeconds", gap), ("sampleRate", rate), ("frames", Double(frames))],
                       textPairs: [("digits", .string(joined)), ("toneSeconds", .number(tone)), ("gapSeconds", .number(gap)), ("sampleRate", .number(rate)), ("frames", .number(Double(frames)))],
                       caption: "DTMF: \(joined)")
}

func auSweep(input: ToolInput, progress: ProgressSink) throws -> ToolOutput {
    let slug = "frequency-sweep"
    let start = max(20, auNopt(input, "start", 100))
    let end = max(start + 1, auNopt(input, "end", 10000))
    let duration = max(0.1, min(60, auNopt(input, "duration", 5)))
    let rate = auGeneratorRate(input)
    let logarithmic = auBopt(input, "logarithmic", true)
    let amplitude = max(0, min(1, auNopt(input, "amplitude", 0.4)))
    let frames = Int(floor(duration * rate))
    var data = [Float](repeating: 0, count: frames)
    var phase = 0.0
    for i in 0..<frames {
        if i % 65536 == 0 { try auCheckCancelled(progress) }
        let t = frames > 0 ? Double(i) / Double(frames) : 0
        let frequency = logarithmic ? start * pow(end / start, t) : start + (end - start) * t
        phase += (2 * Double.pi * frequency) / rate
        data[i] = Float(sin(phase) * amplitude)
    }
    return auWavOutput(name: "sweep-\(auNumString(start))-\(auNumString(end))hz.wav", channels: [data], sampleRate: rate, slug: slug,
                       metadata: [("start", start), ("end", end), ("duration", duration), ("sampleRate", rate), ("frames", Double(frames))],
                       textPairs: [("start", .number(start)), ("end", .number(end)), ("duration", .number(duration)), ("logarithmic", .bool(logarithmic)), ("sampleRate", .number(rate)), ("frames", .number(Double(frames)))],
                       caption: "\(auNumString(start)) → \(auNumString(end)) Hz")
}
