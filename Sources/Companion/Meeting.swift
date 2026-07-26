import Foundation

// Where a transcript line's audio came from — used for speaker attribution
// (your mic vs. the far side of a call) without diarization.
enum AudioSide: String, Codable {
    case you        // microphone
    case guest      // system audio (the other participants)

    // The mic side is labelled with the Mac's account name; the far side is
    // "Others" until a meeting integration (e.g. Teams) supplies real names.
    var label: String {
        switch self {
        case .you:
            let custom = UserDefaults.standard.string(forKey: "userDisplayName")?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let custom, !custom.isEmpty { return custom }
            let name = NSFullUserName()
            return name.isEmpty ? "You" : name
        case .guest:
            return "Others"
        }
    }
}

// A finalized line of transcript.
struct Utterance: Codable, Identifiable, Hashable {
    var id = UUID()
    var side: AudioSide
    var text: String
    var at: TimeInterval        // seconds from the start of the meeting
    var resolvedName: String?   // real name resolved via Teams OCR (guest side)

    // Prefers a resolved real name, else the source label ("You" / "Others").
    var displayName: String { resolvedName ?? side.label }
}

// Meeting flavour — steers the AI notes, mirroring how Notion adapts to the
// kind of meeting.
enum MeetingType: String, Codable, CaseIterable, Identifiable {
    case general    = "Meeting"
    case oneOnOne   = "1:1"
    case standup    = "Standup"
    case sales      = "Sales call"
    case client     = "Client call"
    case brainstorm = "Brainstorm"
    case interview  = "Interview"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .general:    "bubble.left.and.bubble.right"
        case .oneOnOne:   "person.2"
        case .standup:    "figure.stand.line.dotted.figure.stand"
        case .sales:      "dollarsign.circle"
        case .client:     "briefcase"
        case .brainstorm: "lightbulb"
        case .interview:  "quote.bubble"
        }
    }

    var guidance: String {
        switch self {
        case .general:    "A general meeting."
        case .oneOnOne:   "A 1:1 — emphasise personal commitments, feedback, and each person's follow-ups."
        case .standup:    "A standup — organise around progress, plans, and blockers."
        case .sales:      "A sales call — capture the prospect's needs, objections, budget/timeline, and next sales steps."
        case .client:     "A client call — capture requests, commitments to the client, and deliverables."
        case .brainstorm: "A brainstorm — capture ideas, the ones favoured, and open questions."
        case .interview:  "An interview — capture strengths, concerns, and any hiring recommendation."
        }
    }
}

// A meeting document.
struct Meeting: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String = ""
    var type: MeetingType = .general
    var createdAt: Date = .now
    var duration: TimeInterval = 0

    var notes: String = ""              // human-written agenda / context
    var utterances: [Utterance] = []    // the transcript
    var summary: String = ""            // AI meeting notes (markdown)
    var speakerRenames: [String: String] = [:]   // diarized "Speaker N" → user-given name

    var displayTitle: String { title.isEmpty ? "New meeting" : title }
    var hasTranscript: Bool { !utterances.isEmpty }
    var hasSummary: Bool { !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    // Display name for an utterance, applying any speaker rename.
    func displayName(for u: Utterance) -> String {
        if let r = u.resolvedName { return speakerRenames[r] ?? r }
        return u.side.label
    }

    // Speaker-labelled transcript for the AI.
    var transcriptText: String {
        utterances.map { "\(displayName(for: $0)): \($0.text)" }.joined(separator: "\n")
    }
}
