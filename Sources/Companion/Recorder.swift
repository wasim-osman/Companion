import Foundation
import SwiftUI

// Shared flag: set on the main actor (mute poll), read on the audio thread.
final class MicGate: @unchecked Sendable { var muted = false }

// Live recording state machine. Owns the two capture sources + two transcriber
// channels and publishes everything the meeting page needs to render live.
@MainActor
final class Recorder: ObservableObject {
    enum Phase: Equatable { case idle, preparing, recording, importing }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var utterances: [Utterance] = []
    @Published private(set) var youDraft = ""
    @Published private(set) var guestDraft = ""
    @Published var status = ""

    @Published var captureSystemAudio = true
    @Published private(set) var selfMuted = false        // muted in Teams → mic dropped
    @Published private(set) var callEndedSignal = 0      // ticks once when a Teams call ends
    private(set) var teamsMode = false

    private var muteTimer: Timer?
    private let micGate = MicGate()
    private let guestAudio = GuestAudioBuffer()   // 16kHz mono for diarization
    private let neural = NeuralDiarizer()
    private var diarizationOn: Bool { (UserDefaults.standard.object(forKey: "diarization") as? Bool) ?? true }
    private var callSeen = false
    private var callEndAnnounced = false
    private var callMiss = 0

    // Which meeting this recording belongs to (nil when idle).
    private(set) var activeMeetingID: Meeting.ID?

    private var mic: MicSource?
    private var system: SystemSource?
    private var youChannel: Transcriber?
    private var guestChannel: Transcriber?
    private var started: Date?
    private var ticker: Timer?

    var isRecording: Bool { phase == .recording }
    var isBusy: Bool { phase != .idle }

    // ── Live recording ─────────────────────────────────────────────────────
    func start(meeting id: Meeting.ID, teamsMode: Bool = false) async {
        guard phase == .idle else { return }
        self.teamsMode = teamsMode
        phase = .preparing
        status = "Preparing on-device transcription…"
        activeMeetingID = id
        utterances = []; youDraft = ""; guestDraft = ""

        do {
            let locale = try await Transcriber.ensureModel(for: .current)

            let you = Transcriber(side: .you) { [weak self] p in await self?.handle(p) }
            youChannel = you
            try await you.begin(locale: locale)

            if captureSystemAudio || teamsMode {
                let guest = Transcriber(side: .guest) { [weak self] p in await self?.handle(p) }
                guestChannel = guest
                try await guest.begin(locale: locale)
            }

            let mic = MicSource()
            micGate.muted = false; selfMuted = false
            try mic.start { [micGate] buffer in
                // Drop the mic while muted in Teams (only gated when a Teams
                // mute state is detected; otherwise records normally).
                if !micGate.muted { Task { await you.push(buffer) } }
            }
            self.mic = mic

            if (captureSystemAudio || teamsMode), let guest = guestChannel {
                let sys = SystemSource()
                let gAudio = guestAudio   // fed on the audio thread; diarized at stop
                guestAudio.reset()
                do {
                    if teamsMode {
                        // Capture ONLY the Teams app's audio — no other system sound.
                        try await sys.start(limitToBundleContaining: "com.microsoft.teams") { buffer in
                            gAudio.ingest(buffer); Task { await guest.push(buffer) }
                        }
                    } else {
                        try await sys.start { buffer in gAudio.ingest(buffer); Task { await guest.push(buffer) } }
                    }
                    self.system = sys
                } catch {
                    status = teamsMode ? "Teams audio unavailable — recording mic only."
                                       : "Recording mic only — system audio unavailable."
                    guestChannel = nil
                }
            }

            started = Date(); elapsed = 0
            ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let s = self.started else { return }
                    self.elapsed = Date().timeIntervalSince(s)
                }
            }
            // Poll Teams mute state; gate the mic while muted.
            muteTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    let s = TeamsInspector.scan()
                    // Mute-gating only applies to Teams-mode recordings.
                    if self.teamsMode {
                        let muted = (s?.muteState == true)
                        self.micGate.muted = muted
                        if self.selfMuted != muted { self.selfMuted = muted }
                    }
                    // Call-end detection runs for ANY recording (fires only after a
                    // Teams call was actually seen during this recording).
                    self.checkCallEnd(active: s?.isActive ?? false)
                }
            }
            phase = .recording
            if status.isEmpty || status.hasPrefix("Preparing") {
                status = teamsMode ? "Recording the Teams call."
                       : (system != nil ? "Recording — you + guests." : "Recording — microphone.")
            }
        } catch {
            status = "Couldn't start: \(error.localizedDescription)"
            await reset()
        }
    }

    @discardableResult
    func stop() async -> (utterances: [Utterance], duration: TimeInterval) {
        guard phase == .recording || phase == .preparing else { return (utterances, elapsed) }
        ticker?.invalidate(); ticker = nil
        muteTimer?.invalidate(); muteTimer = nil
        mic?.stop()
        await system?.stop()
        await youChannel?.end()
        await guestChannel?.end()

        if diarizationOn { await diarizeGuests() }

        let result = (utterances, elapsed)
        youDraft = ""; guestDraft = ""
        if !status.hasPrefix("Identified") {
            status = utterances.isEmpty ? "Nothing was transcribed." : "Saved \(utterances.count) lines."
        }
        await reset()
        return result
    }

    // Runs neural diarization on the captured guest audio and labels each guest
    // line "Speaker N" by matching its timestamp to a speaker segment.
    private func diarizeGuests() async {
        let samples = guestAudio.snapshot()
        guard samples.count >= 16_000, utterances.contains(where: { $0.side == .guest }) else { return }
        status = "Identifying speakers…"
        let segs = await neural.diarize(samples)
        guard !segs.isEmpty else { return }
        var idMap: [String: Int] = [:]; var next = 1
        func label(for id: String) -> String {
            if let n = idMap[id] { return "Speaker \(n)" }
            let n = next; idMap[id] = n; next += 1; return "Speaker \(n)"
        }
        for i in utterances.indices where utterances[i].side == .guest {
            let t = utterances[i].at
            let seg = segs.first { $0.start <= t && t <= $0.end }
                ?? segs.min { abs(($0.start + $0.end) / 2 - t) < abs(($1.start + $1.end) / 2 - t) }
            if let seg { utterances[i].resolvedName = label(for: seg.id) }
        }
        status = "Identified \(idMap.count) speaker\(idMap.count == 1 ? "" : "s")."
    }

    // ── File import ─────────────────────────────────────────────────────────
    func importFile(_ url: URL, meeting id: Meeting.ID) async -> [Utterance] {
        guard phase == .idle else { return [] }
        phase = .importing
        activeMeetingID = id
        status = "Transcribing \(url.lastPathComponent)…"
        defer { Task { @MainActor in self.phase = .idle; self.activeMeetingID = nil } }
        do {
            let lines = try await FileTranscription.run(url: url)
            status = lines.isEmpty ? "No speech found in file." : "Imported \(lines.count) lines."
            return lines.enumerated().map { Utterance(side: .guest, text: $0.element, at: Double($0.offset)) }
        } catch {
            status = "Import failed: \(error.localizedDescription)"
            return []
        }
    }

    // In Teams mode, ends the recording shortly after the Teams call closes.
    private func checkCallEnd(active: Bool) {
        if active {
            callSeen = true; callMiss = 0
        } else if callSeen && !callEndAnnounced {
            callMiss += 1
            if callMiss >= 4 { callEndAnnounced = true; callEndedSignal += 1 }
        }
    }

    private func reset() async {
        muteTimer?.invalidate(); muteTimer = nil
        guestAudio.reset()
        micGate.muted = false; selfMuted = false
        teamsMode = false; callSeen = false; callEndAnnounced = false; callMiss = 0
        mic = nil; system = nil; youChannel = nil; guestChannel = nil
        started = nil
        phase = .idle
        activeMeetingID = nil
    }

    private func handle(_ p: Transcriber.Partial) {
        let text = p.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if p.isFinal {
            switch p.side { case .you: youDraft = ""; case .guest: guestDraft = "" }
            guard !text.isEmpty else { return }
            // Guests are labelled ("Speaker N") after the meeting by diarization.
            utterances.append(Utterance(side: p.side, text: text,
                                        at: started.map { Date().timeIntervalSince($0) } ?? elapsed,
                                        resolvedName: nil))
        } else {
            switch p.side { case .you: youDraft = text; case .guest: guestDraft = text }
        }
    }
}
