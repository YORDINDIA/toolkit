import Foundation

func encodeWav16(samples: [Double], sampleRate: Int) -> Data {
    let frames = samples.count
    let dataBytes = frames * 2
    var data = Data(capacity: 44 + dataBytes)
    func ascii(_ s: String) { data.append(contentsOf: s.utf8) }
    func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
    func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
    ascii("RIFF"); u32(UInt32(36 + dataBytes)); ascii("WAVE"); ascii("fmt ")
    u32(16); u16(1); u16(1); u32(UInt32(max(0, sampleRate))); u32(UInt32(max(0, sampleRate) * 2)); u16(2); u16(16)
    ascii("data"); u32(UInt32(dataBytes))
    for sample in samples {
        let v = max(-1.0, min(1.0, sample))
        let int16 = v < 0 ? Int16(v * 0x8000) : Int16(v * 0x7fff)
        withUnsafeBytes(of: int16.littleEndian) { data.append(contentsOf: $0) }
    }
    return data
}

func audioOutput(wav: Data, name: String, caption: String, rows: [(String, UVal)]) -> ToolOutput {
    var out = computedOutput(rows)
    out.files = [NamedBytes(name: name, data: wav, typeIdentifier: "com.microsoft.waveform-audio")]
    out.preview = PreviewPayload(kind: .audio, data: wav, mime: "audio/wav", caption: caption)
    return out
}

func toneEngines() -> [String: any ToolEngine] {
    var engines: [String: any ToolEngine] = [:]
    func sampleRate(_ input: ToolInput) -> Int {
        let sr = uNum(input, "sampleRate", 44100)
        return sr > 0 ? Int(sr) : 44100
    }

    let toneSelf: @Sendable (ToolInput) throws -> ToolOutput = { input in
        let frequency = max(20, min(20000, uNum(input, "frequency", 440)))
        let duration = max(0.05, min(60, uNum(input, "duration", 2)))
        let waveform = uStr(input, "waveform", "sine")
        let amplitude = max(0, min(1, uNum(input, "amplitude", 0.5)))
        let sr = sampleRate(input)
        let frames = Int(floor(duration * Double(sr)))
        var samples = [Double](repeating: 0, count: frames)
        for i in 0..<frames {
            let phase = Double(i) / Double(sr) * frequency
            var value = 0.0
            if waveform == "square" { value = sin(2 * Double.pi * phase) >= 0 ? 1 : -1 }
            else if waveform == "saw" { value = 2 * (phase - floor(phase + 0.5)) }
            else if waveform == "triangle" { value = 2 * abs(2 * (phase - floor(phase + 0.5))) - 1 }
            else { value = sin(2 * Double.pi * phase) }
            let envelope = min(1, Double(i) / (Double(sr) * 0.01), Double(frames - i) / (Double(sr) * 0.01))
            samples[i] = value * amplitude * max(0, envelope)
        }
        let wav = encodeWav16(samples: samples, sampleRate: sr)
        return audioOutput(wav: wav, name: "tone-\(jsDisplayNumber(frequency))hz-\(waveform).wav",
            caption: "\(jsDisplayNumber(frequency)) Hz \(waveform)",
            rows: [("frequency", .n(frequency)), ("duration", .n(duration)), ("waveform", .s(waveform)),
                   ("amplitude", .n(amplitude)), ("sampleRate", .n(Double(sr))), ("frames", .n(Double(frames)))])
    }

    engines["metronome"] = USlugEngine(slug: "metronome") { input, _ in
        let bpm = max(30, min(260, uNum(input, "bpm", 120)))
        let beats = max(1, min(256, Int(jsRoundHalfUp(uNum(input, "beats", 16)))))
        let accentEvery = max(1, min(16, Int(jsRoundHalfUp(uNum(input, "accentEvery", 4)))))
        let sr = sampleRate(input)
        let beatSeconds = 60 / bpm
        let frames = Int(floor(Double(beats) * beatSeconds * Double(sr)))
        var samples = [Double](repeating: 0, count: frames)
        for beat in 0..<beats {
            let accent = (beat + 1) % accentEvery == 0
            let frequency = accent ? 1600.0 : 1000.0
            let from = Int(floor(Double(beat) * beatSeconds * Double(sr)))
            let length = Int(floor(min(0.05, beatSeconds / 4) * Double(sr)))
            for i in 0..<length where from + i < frames {
                let t = Double(i) / Double(sr)
                samples[from + i] = sin(2 * Double.pi * frequency * t) * exp(-t * 70) * (accent ? 0.6 : 0.35)
            }
        }
        let wav = encodeWav16(samples: samples, sampleRate: sr)
        return audioOutput(wav: wav, name: "metronome-\(jsDisplayNumber(bpm))bpm.wav",
            caption: "\(jsDisplayNumber(bpm)) BPM · \(beats) beats",
            rows: [("bpm", .n(bpm)), ("beats", .n(Double(beats))), ("accentEvery", .n(Double(accentEvery))),
                   ("beatSeconds", .n(uRound(beatSeconds, 6))), ("duration", .n(uRound(Double(beats) * beatSeconds, 4))),
                   ("sampleRate", .n(Double(sr)))])
    }

    engines["noise-generator"] = USlugEngine(slug: "noise-generator") { input, progress in
        let kind = uStr(input, "kind", "white")
        let duration = max(0.05, min(120, uNum(input, "duration", 10)))
        let sr = sampleRate(input)
        let frames = Int(floor(duration * Double(sr)))
        var state = UInt32(bitPattern: Int32(uNum(input, "seed", 42)))
        func nextWhite() -> Double {
            state = state &* 1664525 &+ 1013904223
            return Double(state) / 4294967296.0 * 2 - 1
        }
        var samples = [Double](repeating: 0, count: frames)
        var b0 = 0.0, b1 = 0.0, b2 = 0.0, b3 = 0.0, b4 = 0.0, b5 = 0.0, b6 = 0.0, previous = 0.0
        for i in 0..<frames {
            if i % 20000 == 0 {
                if progress.isCancelled { throw EngineError.cancelled }
                await progress.report(Double(i) / Double(max(1, frames)) * 0.8, "Generating noise")
            }
            let white = nextWhite()
            if kind == "pink" {
                b0 = 0.99886 * b0 + white * 0.0555179
                b1 = 0.99332 * b1 + white * 0.0750759
                b2 = 0.969 * b2 + white * 0.153852
                b3 = 0.8665 * b3 + white * 0.3104856
                b4 = 0.55 * b4 + white * 0.5329522
                b5 = -0.7616 * b5 - white * 0.016898
                samples[i] = (b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362) * 0.11
                b6 = white * 0.115926
            } else if kind == "brown" {
                previous = (previous + 0.02 * white) / 1.02
                samples[i] = previous * 3.5
            } else {
                samples[i] = white * 0.5
            }
        }
        let wav = encodeWav16(samples: samples, sampleRate: sr)
        let algorithm = kind == "white" ? "uniform random" : kind == "pink" ? "Paul Kellet filter" : "integrated random walk"
        return audioOutput(wav: wav, name: "\(kind)-noise.wav", caption: "\(kind) noise",
            rows: [("kind", .s(kind)), ("duration", .n(duration)), ("sampleRate", .n(Double(sr))),
                   ("frames", .n(Double(frames))), ("algorithm", .s(algorithm))])
    }

    engines["tone-generator"] = USlugEngine(slug: "tone-generator") { input, _ in
        let mode = uStr(input, "mode", "")
        if mode == "noise-generator", let t = engines["noise-generator"] { return try await t.run(input) }
        if mode == "metronome", let t = engines["metronome"] { return try await t.run(input) }
        if mode == "tone-generator" || mode.isEmpty { return try toneSelf(input) }
        throw EngineError.unsupported(slug: mode, reason: "This tool is not available in the utilities package.")
    }
    return engines
}
