import Foundation
import XCTest
@testable import ToolKitCore

final class AudioTests: XCTestCase {
    private var engines: [String: any ToolEngine] { AudioPackage.engines() }

    // 8000 Hz keeps FFT/stretch fast. 0.5 s of sine.
    private func makeWAV(freqs: [Double] = [440], seconds: Double = 0.5, rate: Int = 8000, amplitude: Double = 0.5) -> Data {
        let frames = Int(seconds * Double(rate))
        var data = Data(capacity: 44 + frames * 2 * freqs.count)
        func ascii(_ s: String) { data.append(contentsOf: s.utf8) }
        func u32(_ v: Int) { for i in 0..<4 { data.append(UInt8((v >> (8 * i)) & 0xff)) } }
        func u16(_ v: Int) { data.append(UInt8(v & 0xff)); data.append(UInt8((v >> 8) & 0xff)) }
        let blockAlign = 2 * freqs.count
        ascii("RIFF"); u32(36 + frames * blockAlign); ascii("WAVE"); ascii("fmt ")
        u32(16); u16(1); u16(freqs.count); u32(rate); u32(rate * blockAlign); u16(blockAlign); u16(16)
        ascii("data"); u32(frames * blockAlign)
        for i in 0..<frames {
            for f in freqs {
                let v = sin(2 * Double.pi * f * Double(i) / Double(rate)) * amplitude
                let s = Int16(max(-1, min(1, v)) * 32767)
                u16(Int(UInt16(bitPattern: s)))
            }
        }
        return data
    }

    private func fileInput(slug: String, data: Data? = nil, name: String = "tone.wav", options: [String: OptionValue] = [:]) -> ToolInput {
        ToolInput(slug: slug, files: [NamedBytes(name: name, data: data ?? makeWAV())], options: OptionBag(values: options))
    }

    private func run(_ slug: String, _ input: ToolInput) async throws -> ToolOutput {
        let engine = try XCTUnwrap(engines[slug])
        return try await engine.run(input)
    }

    private func assertWAV(_ out: ToolOutput, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(out.files.count, 1, file: file, line: line)
        guard let f = out.files.first else { return }
        XCTAssertTrue(f.name.hasSuffix(".wav"), "\(f.name)", file: file, line: line)
        XCTAssertEqual(String(bytes: Array(f.data.prefix(4)), encoding: .ascii), "RIFF", file: file, line: line)
        XCTAssertEqual(out.preview?.kind, .audio, file: file, line: line)
        XCTAssertFalse(f.data.isEmpty, file: file, line: line)
    }

    func testEngineCount19() {
        let expected = [
            "audio-converter", "audio-fade", "audio-inspector", "audio-joiner", "audio-pitch",
            "audio-spectrogram", "audio-speed", "audio-tempo", "audio-trimmer", "audio-volume",
            "audio-waveform", "binaural-beats", "dtmf-generator", "extract-audio", "frequency-sweep",
            "normalize-audio", "remove-silence", "reverse-audio", "stereo-to-mono",
        ]
        XCTAssertEqual(engines.count, 19)
        XCTAssertEqual(Set(engines.keys), Set(expected))
    }

    func testAudioTrimmer() async throws {
        let out = try await run("audio-trimmer", fileInput(slug: "audio-trimmer", options: ["start": .number(0.1), "end": .number(0.3)]))
        assertWAV(out)
        XCTAssertEqual(out.files.first?.name, "tone-trim.wav")
        XCTAssertEqual(out.metadata["duration"], .number(0.2))
    }

    func testAudioConverter() async throws {
        let out = try await run("audio-converter", fileInput(slug: "audio-converter"))
        assertWAV(out)
        XCTAssertEqual(out.files.first?.name, "tone.wav")
        XCTAssertEqual(out.metadata["sampleRate"], .number(8000))
    }

    func testAudioVolume() async throws {
        let out = try await run("audio-volume", fileInput(slug: "audio-volume", options: ["gain": .number(2), "fadeIn": .number(0.1)]))
        assertWAV(out)
        XCTAssertEqual(out.metadata["gain"], .number(2))
    }

    func testAudioFade() async throws {
        let out = try await run("audio-fade", fileInput(slug: "audio-fade"))
        assertWAV(out)
        XCTAssertEqual(out.metadata["fadeIn"], .number(0.5)) // default 2s clamped to the 0.5s duration
    }

    func testAudioSpeed() async throws {
        let out = try await run("audio-speed", fileInput(slug: "audio-speed", options: ["speed": .number(2)]))
        assertWAV(out)
        XCTAssertEqual(out.metadata["duration"], .number(0.25))
        XCTAssertTrue(out.notice?.contains("speed and pitch") ?? false)
    }

    func testAudioTempo() async throws {
        let out = try await run("audio-tempo", fileInput(slug: "audio-tempo", options: ["speed": .number(2)]))
        assertWAV(out)
        XCTAssertTrue(out.notice?.contains("pitch") ?? false)
    }

    func testAudioPitch() async throws {
        let out = try await run("audio-pitch", fileInput(slug: "audio-pitch", options: ["semitones": .number(12)]))
        assertWAV(out)
        XCTAssertEqual(out.metadata["semitones"], .number(12))
        XCTAssertEqual(out.metadata["duration"], .number(0.5))
    }

    func testReverseAudio() async throws {
        let out = try await run("reverse-audio", fileInput(slug: "reverse-audio"))
        assertWAV(out)
        XCTAssertEqual(out.files.first?.name, "tone-reversed.wav")
    }

    func testNormalizeAudio() async throws {
        let out = try await run("normalize-audio", fileInput(slug: "normalize-audio", options: ["targetDb": .number(-6)]))
        assertWAV(out)
        XCTAssertEqual(out.metadata["targetDb"], .number(-6))
        XCTAssertEqual(out.metadata["afterPeakDb"], .number(-6))
    }

    func testRemoveSilence() async throws {
        let out = try await run("remove-silence", fileInput(slug: "remove-silence", options: ["minSilenceMs": .number(50)]))
        assertWAV(out)
        XCTAssertEqual(out.metadata["removedSegments"], .number(0))
    }

    func testRemoveSilenceCutsLeadingSilence() async throws {
        // 0.25s silence + 0.25s tone at 8000 Hz
        var frames: [Int16] = []
        for i in 0..<2000 { frames.append(0) }
        for i in 0..<2000 { frames.append(Int16(sin(2 * Double.pi * 440 * Double(i) / 8000) * 0.5 * 32767)) }
        var data = Data()
        func ascii(_ s: String) { data.append(contentsOf: s.utf8) }
        func u32(_ v: Int) { for i in 0..<4 { data.append(UInt8((v >> (8 * i)) & 0xff)) } }
        func u16(_ v: Int) { data.append(UInt8(v & 0xff)); data.append(UInt8((v >> 8) & 0xff)) }
        ascii("RIFF"); u32(36 + frames.count * 2); ascii("WAVE"); ascii("fmt ")
        u32(16); u16(1); u16(1); u32(8000); u32(16000); u16(2); u16(16)
        ascii("data"); u32(frames.count * 2)
        for s in frames { u16(Int(UInt16(bitPattern: s))) }
        let out = try await run("remove-silence", fileInput(slug: "remove-silence", data: data, options: ["minSilenceMs": .number(50)]))
        assertWAV(out)
        XCTAssertEqual(out.metadata["remainingSeconds"], .number(0.25))
        XCTAssertEqual(out.metadata["removedSegments"], .number(1))
    }

    func testStereoToMono() async throws {
        let out = try await run("stereo-to-mono", fileInput(slug: "stereo-to-mono", data: makeWAV(freqs: [440, 880]), options: ["mode": .string("mono")]))
        assertWAV(out)
        XCTAssertEqual(out.metadata["outputChannels"], .number(1))
        XCTAssertEqual(out.metadata["inputChannels"], .number(2))
    }

    func testStereoSwapInvalidMode() async {
        do {
            _ = try await run("stereo-to-mono", fileInput(slug: "stereo-to-mono", options: ["mode": .string("bogus")]))
            XCTFail("expected throw")
        } catch let e as EngineError {
            XCTAssertEqual(e, .invalidInput(slug: "stereo-to-mono", message: "Use mono, stereo, swap, left or right."))
        } catch { XCTFail("wrong error \(error)") }
    }

    func testAudioJoiner() async throws {
        let input = ToolInput(slug: "audio-joiner", files: [
            NamedBytes(name: "a.wav", data: makeWAV()),
            NamedBytes(name: "b.wav", data: makeWAV(freqs: [880])),
        ], options: OptionBag(values: ["gapSeconds": .number(0.1)]))
        let out = try await run("audio-joiner", input)
        assertWAV(out)
        XCTAssertEqual(out.files.first?.name, "joined-audio.wav")
        XCTAssertEqual(out.metadata["duration"], .number(1.1))
    }

    func testAudioJoinerNeedsTwoFiles() async {
        do {
            _ = try await run("audio-joiner", fileInput(slug: "audio-joiner"))
            XCTFail("expected throw")
        } catch let e as EngineError {
            XCTAssertEqual(e, .invalidInput(slug: "audio-joiner", message: "Choose at least two audio files."))
        } catch { XCTFail("wrong error \(error)") }
    }

    func testExtractAudio() async throws {
        // Audio-only WAV stands in for a video soundtrack fixture.
        let out = try await run("extract-audio", fileInput(slug: "extract-audio", name: "clip.mp4", options: ["start": .number(0.1), "end": .number(0.4)]))
        assertWAV(out)
        XCTAssertEqual(out.metadata["duration"], .number(0.3))
    }

    func testAudioInspector() async throws {
        let out = try await run("audio-inspector", fileInput(slug: "audio-inspector"))
        XCTAssertTrue(out.text?.contains("Duration: 0.500 s") ?? false)
        XCTAssertTrue(out.text?.contains("Sample rate: 8000 Hz") ?? false)
        XCTAssertEqual(out.metadata["channels"], .number(1))
        XCTAssertEqual(out.preview?.kind, .image)
        XCTAssertEqual(out.files.count, 2)
    }

    func testAudioWaveform() async throws {
        let out = try await run("audio-waveform", fileInput(slug: "audio-waveform", options: ["width": .number(400), "height": .number(200)]))
        XCTAssertEqual(out.files.first?.name, "tone-waveform.png")
        XCTAssertEqual(Array((out.files.first?.data.prefix(4))!), [0x89, 0x50, 0x4E, 0x47])
        XCTAssertEqual(out.preview?.width, 400)
    }

    func testAudioSpectrogram() async throws {
        let out = try await run("audio-spectrogram", fileInput(slug: "audio-spectrogram"))
        XCTAssertEqual(out.files.first?.name, "tone-spectrogram.png")
        XCTAssertEqual(Array((out.files.first?.data.prefix(4))!), [0x89, 0x50, 0x4E, 0x47])
        let dom = out.metadata["dominantFrequencyHz"]
        guard case .number(let v) = dom else { XCTFail("missing dominant"); return }
        XCTAssertTrue(abs(v - 440) < 40, "dominant \(v)")
    }

    func testBinauralBeats() async throws {
        let out = try await run("binaural-beats", ToolInput(slug: "binaural-beats", options: OptionBag(values: [
            "leftFrequency": .number(200), "beatFrequency": .number(10), "duration": .number(0.2), "sampleRate": .string("44100"),
        ])))
        assertWAV(out)
        XCTAssertEqual(out.metadata["channels"], .number(2))
        XCTAssertEqual(out.metadata["rightFrequency"], .number(210))
    }

    func testDTMFGenerator() async throws {
        let out = try await run("dtmf-generator", ToolInput(slug: "dtmf-generator", options: OptionBag(values: [
            "digits": .string("12#"), "sampleRate": .string("22050"),
        ])))
        assertWAV(out)
        XCTAssertEqual(out.files.first?.name, "dtmf-tones.wav")
        XCTAssertTrue(out.text?.contains("\"digits\": \"12#\"") ?? false)
    }

    func testDTMFInvalidDigits() async {
        do {
            _ = try await run("dtmf-generator", ToolInput(slug: "dtmf-generator", options: OptionBag(values: ["digits": .string("xyz")])))
            XCTFail("expected throw")
        } catch let e as EngineError {
            XCTAssertEqual(e, .invalidInput(slug: "dtmf-generator", message: "Enter DTMF digits 0-9, A-D, * or #."))
        } catch { XCTFail("wrong error \(error)") }
    }

    func testFrequencySweep() async throws {
        let out = try await run("frequency-sweep", ToolInput(slug: "frequency-sweep", options: OptionBag(values: [
            "start": .number(100), "end": .number(1000), "duration": .number(0.5), "logarithmic": .bool(true),
        ])))
        assertWAV(out)
        XCTAssertEqual(out.metadata["frames"], .number(22050))
    }

    func testMissingFileRejected() async {
        do {
            _ = try await run("audio-trimmer", ToolInput(slug: "audio-trimmer"))
            XCTFail("expected throw")
        } catch let e as EngineError {
            XCTAssertEqual(e, .invalidInput(slug: "audio-trimmer", message: "Choose an audio file."))
        } catch { XCTFail("wrong error \(error)") }
    }

    func testGarbageRejectedAsInvalid() async {
        do {
            _ = try await run("audio-trimmer", fileInput(slug: "audio-trimmer", data: Data("not audio at all".utf8), name: "junk.wav"))
            XCTFail("expected throw")
        } catch let e as EngineError {
            guard case .invalidInput = e else { XCTFail("expected invalidInput, got \(e)"); return }
        } catch { XCTFail("wrong error \(error)") }
    }

    func testWebMUnsupported() async {
        var data = Data([0x1A, 0x45, 0xDF, 0xA3])
        data.append(Data(repeating: 0, count: 64))
        do {
            _ = try await run("audio-converter", fileInput(slug: "audio-converter", data: data, name: "clip.webm"))
            XCTFail("expected throw")
        } catch let e as EngineError {
            guard case .unsupported = e else { XCTFail("expected unsupported, got \(e)"); return }
        } catch { XCTFail("wrong error \(error)") }
    }

    func testOversizeRejected() async {
        let big = Data(count: 500 * 1024 * 1024 + 1)
        do {
            _ = try await run("audio-trimmer", fileInput(slug: "audio-trimmer", data: big))
            XCTFail("expected throw")
        } catch let e as EngineError {
            guard case .tooLarge = e else { XCTFail("expected tooLarge, got \(e)"); return }
        } catch { XCTFail("wrong error \(error)") }
    }
}
