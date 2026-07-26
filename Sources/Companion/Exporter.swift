import Foundation
import AppKit

enum ExportFormat: String, CaseIterable {
    case md, txt, docx, json
    var ext: String { rawValue }
    var label: String {
        switch self {
        case .md: "Markdown (.md)"; case .txt: "Text (.txt)"
        case .docx: "Word (.docx)"; case .json: "JSON (.json)"
        }
    }
    var icon: String {
        switch self {
        case .md: "textformat"; case .txt: "doc.plaintext"
        case .docx: "doc.richtext"; case .json: "curlybraces"
        }
    }
    // Formats offered for transcript / summary exports (no JSON).
    static var document: [ExportFormat] { [.md, .txt, .docx] }
}

enum Exporter {
    // ── Whole meeting (sidebar) ───────────────────────────────────────────────
    static func data(for meeting: Meeting, as format: ExportFormat) throws -> Data {
        switch format {
        case .json: try jsonData(meeting)
        case .md:   Data(meetingMarkdown(meeting).utf8)
        case .txt:  Data(meetingText(meeting).utf8)
        case .docx: try meetingDocx(meeting)
        }
    }

    // ── Transcript only ───────────────────────────────────────────────────────
    static func transcriptData(_ m: Meeting, as f: ExportFormat) throws -> Data {
        switch f {
        case .md:   Data(transcriptMarkdown(m).utf8)
        case .txt:  Data(transcriptText(m).utf8)
        case .docx: try transcriptDocx(m)
        case .json: try jsonData(m)
        }
    }

    // ── Summary only ──────────────────────────────────────────────────────────
    static func summaryData(_ m: Meeting, as f: ExportFormat) throws -> Data {
        switch f {
        case .md:   Data(summaryMarkdown(m).utf8)
        case .txt:  Data(summaryText(m).utf8)
        case .docx: try summaryDocx(m)
        case .json: try jsonData(m)
        }
    }

    // ── JSON ────────────────────────────────────────────────────────────────
    static func jsonData(_ m: Meeting) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return try enc.encode(m)
    }

    // ── Markdown ──────────────────────────────────────────────────────────────
    private static func header(_ m: Meeting) -> String {
        var s = "\(m.type.rawValue) · \(m.createdAt.formatted(date: .long, time: .shortened))"
        if m.duration > 0 { s += " · \(clock(m.duration))" }
        return s
    }

    static func transcriptMarkdown(_ m: Meeting) -> String {
        var s = "# \(m.displayTitle) — Transcript\n\n_\(header(m))_\n\n"
        for u in m.utterances { s += "**\(u.side.label)** (\(clock(u.at))): \(u.text)\n\n" }
        return s
    }
    static func summaryMarkdown(_ m: Meeting) -> String {
        "# \(m.displayTitle) — Meeting notes\n\n_\(header(m))_\n\n" + m.summary
    }
    static func meetingMarkdown(_ m: Meeting) -> String {
        var s = "# \(m.displayTitle)\n\n_\(header(m))_\n\n"
        if !m.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { s += "## Notes\n\n\(m.notes)\n\n" }
        if m.hasSummary { s += "## Meeting notes\n\n\(m.summary)\n\n" }
        s += "## Transcript\n\n"
        for u in m.utterances { s += "**\(u.side.label)** (\(clock(u.at))): \(u.text)\n\n" }
        return s
    }

    // ── Plain text ────────────────────────────────────────────────────────────
    static func transcriptText(_ m: Meeting) -> String {
        var s = "\(m.displayTitle) — Transcript\n\(header(m))\n\n"
        for u in m.utterances { s += "[\(clock(u.at))] \(u.side.label): \(u.text)\n" }
        return s
    }
    static func summaryText(_ m: Meeting) -> String {
        "\(m.displayTitle) — Meeting notes\n\(header(m))\n\n\(m.summary)"
    }
    static func meetingText(_ m: Meeting) -> String {
        var s = "\(m.displayTitle)\n\(header(m))\n\n"
        if !m.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { s += "NOTES\n\(m.notes)\n\n" }
        if m.hasSummary { s += "MEETING NOTES\n\(m.summary)\n\n" }
        s += "TRANSCRIPT\n"
        for u in m.utterances { s += "[\(clock(u.at))] \(u.side.label): \(u.text)\n" }
        return s
    }

    // ── Word (.docx via OfficeOpenXML) ──────────────────────────────────────
    static func transcriptDocx(_ m: Meeting) throws -> Data {
        let doc = NSMutableAttributedString()
        appendTitle(doc, m, subtitle: "Transcript")
        appendTranscript(doc, m)
        return try docxData(doc)
    }
    static func summaryDocx(_ m: Meeting) throws -> Data {
        let doc = NSMutableAttributedString()
        appendTitle(doc, m, subtitle: "Meeting notes")
        appendMarkdown(doc, m.summary)
        return try docxData(doc)
    }
    static func meetingDocx(_ m: Meeting) throws -> Data {
        let doc = NSMutableAttributedString()
        appendTitle(doc, m, subtitle: nil)
        if !m.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            append(doc, "Notes", .head); append(doc, m.notes, .body); append(doc, "", .body)
        }
        if m.hasSummary { append(doc, "Meeting notes", .head); appendMarkdown(doc, m.summary); append(doc, "", .body) }
        append(doc, "Transcript", .head); appendTranscript(doc, m)
        return try docxData(doc)
    }

    private enum Style { case title, meta, head, body }
    private static func attrs(_ s: Style) -> [NSAttributedString.Key: Any] {
        switch s {
        case .title: [.font: NSFont.systemFont(ofSize: 20, weight: .bold)]
        case .meta:  [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.secondaryLabelColor]
        case .head:  [.font: NSFont.systemFont(ofSize: 14, weight: .semibold)]
        case .body:  [.font: NSFont.systemFont(ofSize: 12)]
        }
    }
    private static func append(_ doc: NSMutableAttributedString, _ text: String, _ style: Style) {
        doc.append(NSAttributedString(string: text + "\n", attributes: attrs(style)))
    }
    private static func appendTitle(_ doc: NSMutableAttributedString, _ m: Meeting, subtitle: String?) {
        append(doc, subtitle == nil ? m.displayTitle : "\(m.displayTitle) — \(subtitle!)", .title)
        append(doc, header(m), .meta)
        append(doc, "", .body)
    }
    private static func appendTranscript(_ doc: NSMutableAttributedString, _ m: Meeting) {
        for u in m.utterances {
            let who = NSMutableAttributedString(string: "\(u.side.label) ",
                attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                             .foregroundColor: u.side == .you ? NSColor.systemBlue : NSColor.systemGreen])
            who.append(NSAttributedString(string: "[\(clock(u.at))]  ",
                attributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.tertiaryLabelColor]))
            who.append(NSAttributedString(string: u.text + "\n", attributes: attrs(.body)))
            doc.append(who)
        }
    }
    private static func appendMarkdown(_ doc: NSMutableAttributedString, _ md: String) {
        for raw in md.components(separatedBy: "\n") {
            let l = raw.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("### ") { append(doc, String(l.dropFirst(4)), .head) }
            else if l.hasPrefix("## ") { append(doc, String(l.dropFirst(3)), .head) }
            else if l.hasPrefix("# ") { append(doc, String(l.dropFirst(2)), .head) }
            else if l.hasPrefix("- [x]") || l.hasPrefix("- [X]") { append(doc, "☑ " + String(l.dropFirst(5)).trimmingCharacters(in: .whitespaces), .body) }
            else if l.hasPrefix("- [ ]") { append(doc, "☐ " + String(l.dropFirst(5)).trimmingCharacters(in: .whitespaces), .body) }
            else if l.hasPrefix("- ") || l.hasPrefix("* ") { append(doc, "• " + String(l.dropFirst(2)), .body) }
            else if l == "---" { append(doc, "", .body) }
            else if !l.isEmpty { append(doc, l, .body) }
        }
    }
    private static func docxData(_ doc: NSMutableAttributedString) throws -> Data {
        try doc.data(from: NSRange(location: 0, length: doc.length),
                     documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
    }

    // ── Save panels ───────────────────────────────────────────────────────────
    @MainActor
    static func save(_ meeting: Meeting, as format: ExportFormat) {
        panel(name: safeName(meeting.displayTitle), ext: format.ext, title: "Export — \(format.label)") {
            try data(for: meeting, as: format)
        }
    }
    @MainActor
    static func saveTranscript(_ meeting: Meeting, as format: ExportFormat) {
        panel(name: "\(safeName(meeting.displayTitle)) - transcript", ext: format.ext,
              title: "Export transcript — \(format.label)") { try transcriptData(meeting, as: format) }
    }
    @MainActor
    static func saveSummary(_ meeting: Meeting, as format: ExportFormat) {
        panel(name: "\(safeName(meeting.displayTitle)) - notes", ext: format.ext,
              title: "Export notes — \(format.label)") { try summaryData(meeting, as: format) }
    }

    @MainActor
    private static func panel(name: String, ext: String, title: String, produce: @escaping () throws -> Data) {
        let p = NSSavePanel()
        p.canCreateDirectories = true
        p.nameFieldStringValue = "\(name).\(ext)"
        p.title = title
        p.begin { resp in
            guard resp == .OK, let url = p.url else { return }
            do { try produce().write(to: url) }
            catch { NSLog("Companion export failed: \(error.localizedDescription)") }
        }
    }

    @MainActor
    static func exportAllJSON(_ meetings: [Meeting]) {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.prompt = "Export Here"
        p.message = "Choose a folder — each meeting is written as its own .json file."
        p.begin { resp in
            guard resp == .OK, let dir = p.url else { return }
            for m in meetings {
                let name = "\(safeName(m.displayTitle))-\(m.id.uuidString.prefix(8)).json"
                if let d = try? jsonData(m) { try? d.write(to: dir.appendingPathComponent(name)) }
            }
        }
    }

    private static func safeName(_ s: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned = s.components(separatedBy: invalid).joined(separator: "-").trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "meeting" : String(cleaned.prefix(60))
    }
}
