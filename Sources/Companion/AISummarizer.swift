import Foundation
import FoundationModels

// On-device meeting notes via Apple Intelligence. Produces Notion-style notes
// (Summary, discussion, decisions, action items) informed by the meeting type
// and the human's own notes. Streams tokens for a live preview.
enum AISummarizer {

    // Summarizing meeting transcripts is a content-transformation task, so use
    // Apple's permissive guardrail mode — the default guardrails frequently
    // false-positive on ordinary meeting words ("kill the build", security/
    // medical/legal topics, profanity, names) and block the summary entirely.
    private static let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)

    static var isAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }

    private static func isBlocked(_ error: Error) -> Bool {
        guard let e = error as? LanguageModelSession.GenerationError else { return false }
        if case .guardrailViolation = e { return true }
        if case .refusal = e { return true }
        return false
    }

    enum SummaryError: LocalizedError {
        case blocked
        var errorDescription: String? {
            "Apple Intelligence blocked this summary — its on-device safety filter flagged some of the meeting content (often a false positive). Try Regenerate; if it persists, the transcript may contain wording the filter objects to."
        }
    }

    static var unavailableReason: String? {
        if case .unavailable(let reason) = SystemLanguageModel.default.availability {
            return "Apple Intelligence unavailable: \(reason)"
        }
        return isAvailable ? nil : "Apple Intelligence is not available on this Mac."
    }

    // Conservative budgets for the on-device model's ~4k-token context window.
    // Characters, not tokens (~4 chars/token) — kept well under so prompt +
    // input + generated output all fit.
    // Budgets tuned to the on-device model's ~4k-token window, which counts
    // INPUT + OUTPUT together. We keep input moderate and cap output (below) so
    // the two together can't overflow — while still feeding far more transcript
    // than the old ultra-conservative limits.
    private static let directLimit   = 4_000   // feed the WHOLE transcript if it fits
    private static let reduceTarget  = 3_600   // else condense down to this
    private static let mapChunkChars = 5_000   // input per extraction call (short output)
    private static let maxNotesChars = 800
    private static let mapConcurrency = 4      // parallel chunk summaries
    private static let maxNotesOutTokens = 1_100   // cap generated notes length
    private static let maxExtractTokens  = 700     // cap chunk-extraction length

    static func generate(
        transcript: String,
        notes: String,
        type: MeetingType,
        onToken: @MainActor @escaping (String) -> Void
    ) async throws -> String {
        let trimmedNotes = String(notes.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNotesChars))
        let notesBlock = trimmedNotes.isEmpty ? "" : """

        The organizer wrote these notes/agenda items — weave them in and treat them as important context:
        \"\"\"
        \(trimmedNotes)
        \"\"\"
        """

        // Feed the full transcript when it fits the window; only condense
        // (lossy) when a meeting genuinely can't fit — this preserves detail
        // for normal-length meetings instead of summarizing a summary.
        let body: String
        if transcript.count <= directLimit {
            body = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            body = try await condense(transcript)
        }

        // Thin transcripts: a plain 1–2 sentence summary. The structured prompt
        // makes small models invent content, so we avoid it here entirely.
        if body.count < 450 {
            return try await run("""
            Summarize this short meeting transcript in 1–2 factual sentences under a single "## Summary" heading.
            Use ONLY what is actually said. Do NOT invent names, tasks, decisions, times, numbers, or topics, and do not add any other sections.

            Transcript:
            \(body)
            """, maxTokens: 300, onToken: onToken)
        }

        func finalPrompt(_ text: String) -> String {
            """
            You are an expert meeting note-taker. \(type.guidance)
            The transcript is labelled by speaker: the organizer appears under their own name; other participants appear as "Others".
            Write meeting notes in markdown, grouped by topic, based STRICTLY on the transcript below.
            \(notesBlock)
            Hard rules — follow exactly:
            - Use ONLY information explicitly stated in the transcript. NEVER invent names, numbers, times, tasks, decisions, or topics. If it was not said, leave it out.
            - If there are clear action items, list them first under "## Action Items" as a checkbox list ("- [ ] …"). If there are none, omit this section — do not fabricate tasks.
            - Group the rest under a few "##" topic headings whose wording is drawn from what was actually discussed. Use "- " bullets and indented "  - " sub-bullets. Bold key terms with **…**.
            - If the transcript is thin, output only "## Summary" with one or two sentences. Do not pad with empty sections or invented detail.
            - Never output placeholder, sample, or example content of any kind.

            Transcript:

            \(text)
            """
        }

        do {
            return try await run(finalPrompt(body), maxTokens: maxNotesOutTokens, onToken: onToken)
        } catch {
            // Last-resort guard if we somehow still overflow: shrink input further and retry.
            if isContextOverflow(error) {
                let shorter = String(body.prefix(2_400))
                return try await run(finalPrompt(shorter), maxTokens: 900, onToken: onToken)
            }
            if isBlocked(error) { throw SummaryError.blocked }
            throw error
        }
    }

    // Reduce arbitrary-length text to <= reduceTarget chars by repeated
    // bullet-point extraction, so it always fits the model's window. Each pass
    // summarizes its chunks in parallel (up to mapConcurrency at once).
    private static func condense(_ text: String) async throws -> String {
        var current = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var pass = 0
        while current.count > reduceTarget {
            pass += 1
            let chunks = chunk(current, size: mapChunkChars)
            let parts = try await mapSummarize(chunks)
            let combined = parts.joined(separator: "\n")
            // If a pass didn't shrink (or we've looped enough), truncate to stay safe.
            if combined.count >= current.count || pass >= 5 {
                current = String(combined.prefix(reduceTarget)); break
            }
            current = combined
        }
        return current
    }

    // Summarizes chunks concurrently (order preserved), keeping at most
    // `mapConcurrency` model calls in flight to use the machine fully.
    private static func mapSummarize(_ chunks: [String]) async throws -> [String] {
        guard chunks.count > 1 else {
            guard let only = chunks.first else { return [] }
            return [try await extract(only)]
        }
        var results = Array(repeating: "", count: chunks.count)
        try await withThrowingTaskGroup(of: (Int, String).self) { group in
            var next = 0
            func launch(_ i: Int) { let c = chunks[i]; group.addTask { (i, try await extract(c)) } }
            while next < min(mapConcurrency, chunks.count) { launch(next); next += 1 }
            while let (i, text) = try await group.next() {
                results[i] = text
                if next < chunks.count { launch(next); next += 1 }
            }
        }
        return results
    }

    private static func extract(_ chunk: String) async throws -> String {
        try Task.checkCancellation()
        do {
            let bullets = try await run("""
            Extract the concrete facts, decisions, action items, and open questions from this meeting excerpt as short bullet points.
            Keep specifics verbatim — names, numbers, IDs, dates, times, and exact commitments. Do NOT generalize or invent. No headers, no preamble.

            \(chunk)
            """, maxTokens: maxExtractTokens, onToken: nil)
            return bullets.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            // Skip a flagged chunk rather than failing the whole summary.
            if isBlocked(error) { return "" }
            throw error
        }
    }

    private static func isContextOverflow(_ error: Error) -> Bool {
        let m = String(describing: error).lowercased()
        return m.contains("context window") || m.contains("context length") || m.contains("exceeded")
    }

    // ── Streaming helper ──────────────────────────────────────────────────
    private static func run(_ prompt: String,
                            maxTokens: Int = 1_100,
                            onToken: (@MainActor (String) -> Void)?) async throws -> String {
        let session = LanguageModelSession(model: model)
        let options = GenerationOptions(maximumResponseTokens: maxTokens)
        var acc = ""
        for try await snapshot in session.streamResponse(to: prompt, options: options) {
            try Task.checkCancellation()
            let full = snapshot.content
            let delta = String(full.dropFirst(acc.count))
            if !delta.isEmpty {
                acc = full
                if let onToken { await onToken(delta) }
            }
        }
        return acc
    }

    // Splits text into chunks each guaranteed to be <= `size` characters.
    // Prefers line boundaries; hard-slices any single line longer than `size`
    // (this is the case a transcript hits — long lines joined by newlines with
    // few ". " boundaries — which previously produced one oversized chunk).
    private static func chunk(_ text: String, size: Int) -> [String] {
        var out: [String] = []
        var cur = ""
        func flush() {
            let t = cur.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { out.append(cur) }
            cur = ""
        }
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = String(rawLine)
            // Hard-slice a single line that alone exceeds the size cap.
            while line.count > size {
                flush()
                let cut = line.index(line.startIndex, offsetBy: size)
                out.append(String(line[..<cut]))
                line = String(line[cut...])
            }
            if cur.count + line.count + 1 > size, !cur.isEmpty { flush() }
            cur += cur.isEmpty ? line : "\n" + line
        }
        flush()
        return out
    }
}
