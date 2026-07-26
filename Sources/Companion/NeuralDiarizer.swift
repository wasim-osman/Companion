import Foundation
import AVFoundation
import FluidAudio

// Neural speaker diarization via FluidAudio (Pyannote segmentation + WeSpeaker
// embeddings, on-device Core ML). Models download once (~100MB) on first use.
actor NeuralDiarizer {
    struct Segment { let id: String; let start: Double; let end: Double }

    private var manager: DiarizerManager?
    private var ready = false

    func ensureReady() async throws {
        guard !ready else { return }
        let models = try await DiarizerModels.downloadIfNeeded()
        let m = DiarizerManager()
        m.initialize(models: models)
        manager = m
        ready = true
    }

    // Diarizes 16 kHz mono Float32 samples into speaker-labelled time segments.
    func diarize(_ samples: [Float]) async -> [Segment] {
        do {
            try await ensureReady()
            guard let m = manager else { return [] }
            let result = try m.performCompleteDiarization(samples)
            return result.segments.map {
                Segment(id: $0.speakerId, start: Double($0.startTimeSeconds), end: Double($0.endTimeSeconds))
            }
        } catch {
            NSLog("Companion diarization failed: \(error.localizedDescription)")
            return []
        }
    }
}

// Accumulates the guest audio as 16 kHz mono Float32 for post-meeting diarization.
// Thread-safe: ingest() runs on the audio thread, snapshot() on the main actor.
final class GuestAudioBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Float] = []
    private var converter: AVAudioConverter?
    private var sourceFormat: AVAudioFormat?
    private let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000,
                                       channels: 1, interleaved: false)!
    private let maxSamples = 16_000 * 60 * 180   // ~3 hours cap

    func reset() {
        lock.lock(); samples.removeAll(keepingCapacity: false)
        converter = nil; sourceFormat = nil; lock.unlock()
    }

    func ingest(_ buffer: AVAudioPCMBuffer) {
        // (Re)build the converter if the input format changed.
        if converter == nil || sourceFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
            sourceFormat = buffer.format
        }
        guard let conv = converter else { return }
        let ratio = target.sampleRate / buffer.format.sampleRate
        let cap = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 16
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: cap) else { return }
        var err: NSError?
        var fed = false
        conv.convert(to: out, error: &err) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true; status.pointee = .haveData; return buffer
        }
        guard err == nil, out.frameLength > 0, let ch = out.floatChannelData else { return }
        let n = Int(out.frameLength)
        lock.lock()
        if samples.count < maxSamples {
            samples.append(contentsOf: UnsafeBufferPointer(start: ch[0], count: n))
        }
        lock.unlock()
    }

    func snapshot() -> [Float] { lock.lock(); defer { lock.unlock() }; return samples }
}
