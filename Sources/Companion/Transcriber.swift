import Foundation
import Speech
import AVFoundation

// One on-device transcription channel (Apple SpeechAnalyzer, macOS 26).
// Companion runs two live — one per audio side — for speaker attribution.
actor Transcriber {

    struct Partial: Sendable {
        let text: String
        let isFinal: Bool
        let side: AudioSide
    }

    let side: AudioSide
    private let onPartial: @Sendable (Partial) async -> Void

    private var analyzer: SpeechAnalyzer?
    private var transcriber: SpeechTranscriber?
    private var format: AVAudioFormat?
    private var feed: AsyncStream<AnalyzerInput>.Continuation?
    private var pump: Task<Void, Never>?
    private var converters: [AVAudioFormat: AVAudioConverter] = [:]

    init(side: AudioSide, onPartial: @escaping @Sendable (Partial) async -> Void) {
        self.side = side
        self.onPartial = onPartial
    }

    // Resolves and installs the on-device model for a locale.
    static func ensureModel(for locale: Locale) async throws -> Locale {
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw Failure.unsupportedLocale(locale.identifier)
        }
        let probe = SpeechTranscriber(locale: supported,
                                      transcriptionOptions: [],
                                      reportingOptions: [],
                                      attributeOptions: [])
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [probe]) {
            try await request.downloadAndInstall()
        }
        return supported
    }

    func begin(locale: Locale) async throws {
        let t = SpeechTranscriber(locale: locale,
                                  transcriptionOptions: [],
                                  reportingOptions: [.volatileResults],
                                  attributeOptions: [.audioTimeRange])
        transcriber = t
        let a = SpeechAnalyzer(modules: [t])
        analyzer = a
        format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t])

        let (seq, cont) = AsyncStream<AnalyzerInput>.makeStream()
        feed = cont

        pump = Task { [side, onPartial] in
            do {
                for try await result in t.results {
                    await onPartial(Partial(text: String(result.text.characters),
                                            isFinal: result.isFinal, side: side))
                }
            } catch { /* stream ended */ }
        }
        try await a.start(inputSequence: seq)
    }

    func push(_ buffer: AVAudioPCMBuffer) {
        guard let feed, let format, let converted = convert(buffer, to: format) else { return }
        feed.yield(AnalyzerInput(buffer: converted))
    }

    func end() async {
        feed?.finish(); feed = nil
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        pump?.cancel()
        analyzer = nil; transcriber = nil
    }

    private func convert(_ buffer: AVAudioPCMBuffer, to target: AVAudioFormat) -> AVAudioPCMBuffer? {
        if buffer.format == target { return buffer }
        let converter: AVAudioConverter
        if let c = converters[buffer.format] {
            converter = c
        } else {
            guard let c = AVAudioConverter(from: buffer.format, to: target) else { return nil }
            converters[buffer.format] = c
            converter = c
        }
        let ratio = target.sampleRate / buffer.format.sampleRate
        let cap = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: cap) else { return nil }
        var done = false
        var err: NSError?
        converter.convert(to: out, error: &err) { _, status in
            if done { status.pointee = .noDataNow; return nil }
            done = true; status.pointee = .haveData; return buffer
        }
        return (err == nil && out.frameLength > 0) ? out : nil
    }

    enum Failure: LocalizedError {
        case unsupportedLocale(String)
        var errorDescription: String? {
            switch self {
            case .unsupportedLocale(let id): "On-device transcription isn't available for \"\(id)\"."
            }
        }
    }
}

// One-shot transcription of an existing audio file, returning finalized lines.
// Feeds the file through the analyzer as buffers (same path as live capture).
enum FileTranscription {
    static func run(url: URL) async throws -> [String] {
        let locale = try await Transcriber.ensureModel(for: .current)
        let transcriber = SpeechTranscriber(locale: locale,
                                            transcriptionOptions: [],
                                            reportingOptions: [],
                                            attributeOptions: [])
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])

        var lines: [String] = []
        let collector = Task {
            do {
                for try await result in transcriber.results {
                    lines.append(String(result.text.characters))
                }
            } catch { /* ended */ }
        }

        let (seq, cont) = AsyncStream<AnalyzerInput>.makeStream()
        try await analyzer.start(inputSequence: seq)

        let file = try AVAudioFile(forReading: url)
        let readFormat = file.processingFormat
        let converter = format.flatMap { AVAudioConverter(from: readFormat, to: $0) }

        while true {
            guard let inBuf = AVAudioPCMBuffer(pcmFormat: readFormat, frameCapacity: 16_384) else { break }
            try file.read(into: inBuf)
            if inBuf.frameLength == 0 { break }

            if let target = format, let converter {
                let ratio = target.sampleRate / readFormat.sampleRate
                let cap = AVAudioFrameCount(Double(inBuf.frameLength) * ratio) + 1024
                guard let outBuf = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: cap) else { continue }
                var done = false
                var err: NSError?
                converter.convert(to: outBuf, error: &err) { _, status in
                    if done { status.pointee = .noDataNow; return nil }
                    done = true; status.pointee = .haveData; return inBuf
                }
                if err == nil, outBuf.frameLength > 0 { cont.yield(AnalyzerInput(buffer: outBuf)) }
            } else {
                cont.yield(AnalyzerInput(buffer: inBuf))
            }
        }
        cont.finish()
        try? await analyzer.finalizeAndFinishThroughEndOfInput()
        _ = await collector.result
        return lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}
