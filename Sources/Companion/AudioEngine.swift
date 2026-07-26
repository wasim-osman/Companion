import Foundation
import AVFoundation
import ScreenCaptureKit
import CoreMedia

// Microphone capture (your side).
final class MicSource {
    private let engine = AVAudioEngine()
    private var live = false

    func start(_ onBuffer: @escaping (AVAudioPCMBuffer) -> Void) throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in onBuffer(buffer) }
        engine.prepare()
        try engine.start()
        live = true
    }

    func stop() {
        guard live else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        live = false
    }
}

// System-audio capture via ScreenCaptureKit (the far side of a call).
// Requires Screen Recording permission; captures audio only.
final class SystemSource: NSObject, SCStreamOutput, SCStreamDelegate {
    private var stream: SCStream?
    private var onBuffer: ((AVAudioPCMBuffer) -> Void)?
    private let queue = DispatchQueue(label: "com.wasim.companion.sysaudio")

    func start(limitToBundleContaining bundleMatch: String? = nil,
               _ onBuffer: @escaping (AVAudioPCMBuffer) -> Void) async throws {
        self.onBuffer = onBuffer
        let content = try await SCShareableContent.current
        guard let display = content.displays.first else { throw Failure.noDisplay }

        let filter: SCContentFilter
        if let bundleMatch {
            // Capture only the matching app's audio (e.g. Teams), nothing else.
            let apps = content.applications.filter {
                $0.bundleIdentifier.localizedCaseInsensitiveContains(bundleMatch)
            }
            guard !apps.isEmpty else { throw Failure.appNotFound }
            filter = SCContentFilter(display: display, including: apps, exceptingWindows: [])
        } else {
            filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        }
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 2
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
    }

    func stop() async {
        try? await stream?.stopCapture()
        stream = nil
        onBuffer = nil
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid, let onBuffer, let pcm = sampleBuffer.asPCMBuffer else { return }
        onBuffer(pcm)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        NSLog("Companion system audio stopped: \(error.localizedDescription)")
    }

    enum Failure: LocalizedError {
        case noDisplay, appNotFound
        var errorDescription: String? {
            switch self {
            case .noDisplay:   "No display available for system-audio capture."
            case .appNotFound: "The target app isn't available for audio capture."
            }
        }
    }
}

extension CMSampleBuffer {
    var asPCMBuffer: AVAudioPCMBuffer? {
        guard let desc = CMSampleBufferGetFormatDescription(self),
              var asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee,
              let format = AVAudioFormat(streamDescription: &asbd) else { return nil }
        let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(self))
        guard frames > 0, let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        pcm.frameLength = frames
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            self, at: 0, frameCount: Int32(frames), into: pcm.mutableAudioBufferList)
        return status == noErr ? pcm : nil
    }
}
