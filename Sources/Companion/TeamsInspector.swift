import Foundation
import AppKit
import ApplicationServices

// Diagnostic spike: dumps Microsoft Teams' accessibility tree so we can see
// whether participant names and the active-speaker state are readable via the
// Accessibility API. Run during a live Teams meeting.
enum TeamsInspector {

    struct Status {
        let teamsRunning: Bool
        let teamsName: String?
        let trusted: Bool
    }

    static func status() -> Status {
        let app = findTeams()
        return Status(teamsRunning: app != nil, teamsName: app?.localizedName, trusted: AXIsProcessTrusted())
    }

    static func findTeams() -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first { app in
            let id = app.bundleIdentifier ?? ""
            let name = app.localizedName ?? ""
            return id.contains("com.microsoft.teams") || name.localizedCaseInsensitiveContains("teams")
        }
    }

    /// Shows the system Accessibility permission prompt (adds Companion to the list).
    static func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as NSString
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // Teams is Electron/Chromium, which only builds its accessibility tree on
    // demand. Setting AXManualAccessibility exposes the web content (participant
    // names, mic/Join/Leave buttons) — without it the tree is just window chrome.
    private static func setManualA11y(_ el: AXUIElement) {
        AXUIElementSetAttributeValue(el, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(el, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
    }

    static func enableWebAccessibility() {
        guard AXIsProcessTrusted(), let app = findTeams() else { return }
        setManualA11y(AXUIElementCreateApplication(app.processIdentifier))
    }

    // ── Meeting-activity detection (single pass, needs AX trust) ─────────────
    // Distinguishes an actual meeting from just browsing Teams: a meeting is
    // "active" only when the pre-join lobby is up ("Join now") or a call is in
    // progress (a "Leave" control is present).
    struct Scan {
        var preJoinName: String?
        var anyName: String?
        var hasJoinNow = false
        var hasLeave = false
        var muteState: Bool?          // true = muted, false = live, nil = no mic toggle
        var isActive: Bool { preJoinName != nil || hasJoinNow || hasLeave }
        var name: String? { isActive ? (preJoinName ?? anyName ?? "Meeting") : nil }
    }

    static func scan() -> Scan? {
        guard AXIsProcessTrusted(), let app = findTeams() else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        setManualA11y(root)
        var s = Scan()
        for w in axWindows(root) {
            guard let t = string(w, kAXTitleAttribute) else { continue }
            if t.lowercased().hasPrefix("meeting join") { s.preJoinName = meetingName(from: t) ?? "Meeting" }
            if s.anyName == nil { s.anyName = meetingName(from: t) }
        }
        var count = 0
        scanControls(root, depth: 0, count: &count, into: &s)
        return s
    }

    // A meeting name only when a meeting is actually active (else nil).
    static func currentMeetingName() -> String? { scan()?.name }

    static func meetingName(from title: String) -> String? {
        let t = title.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        // App/section chrome that is never the event name.
        let generic: Set<String> = ["chat", "calendar", "activity", "teams", "calls", "files",
                                    "microsoft teams", "home", "people", "apps", "meeting join",
                                    "meeting", "calls and meetings", ""]
        func clean(_ raw: String) -> String? {
            var v = raw.trimmingCharacters(in: .whitespaces)
            // Strip a leading unread-count badge like "(3) ".
            if v.hasPrefix("("), let close = v.firstIndex(of: ")"),
               Int(v[v.index(after: v.startIndex)..<close]) != nil {
                v = String(v[v.index(after: close)...]).trimmingCharacters(in: .whitespaces)
            }
            // Strip a trailing status parenthetical like " (Meeting)".
            if v.hasSuffix(")"), let open = v.lastIndex(of: "(") {
                let inside = v[v.index(after: open)..<v.index(before: v.endIndex)].lowercased()
                if ["meeting", "working", "preview", "call", "in a call", "in progress"].contains(inside) {
                    v = String(v[..<open]).trimmingCharacters(in: .whitespaces)
                }
            }
            return (v.isEmpty || generic.contains(v.lowercased())) ? nil : v
        }
        // The window title is a "|"-separated breadcrumb (e.g. "Meeting join | busy"
        // or "busy | Microsoft Teams"); keep only the single meaningful segment.
        return t.components(separatedBy: "|").compactMap(clean).first
    }

    // Single-pass control scan: join-now / leave / mic-toggle state.
    private static func scanControls(_ el: AXUIElement, depth: Int, count: inout Int, into s: inout Scan) {
        if depth > 70 || count > 6000 { return }
        count += 1
        let role = string(el, kAXRoleAttribute) ?? ""
        if role == "AXButton" || role == "AXCheckBox" {
            let label = [string(el, kAXTitleAttribute), string(el, kAXDescriptionAttribute), string(el, kAXHelpAttribute)]
                .compactMap { $0 }.joined(separator: " ").lowercased()
            if label.contains("join now") { s.hasJoinNow = true }
            if label.contains("leave") || label.contains("hang up") { s.hasLeave = true }
            if s.muteState == nil {
                if label.contains("unmute") { s.muteState = true }       // "unmute" ⊃ "mute" — test first
                else if label.contains("mute") { s.muteState = false }
            }
        }
        for child in children(el) {
            scanControls(child, depth: depth + 1, count: &count, into: &s)
            if count > 6000 { return }
        }
    }

    private static func axWindows(_ app: AXUIElement) -> [AXUIElement] {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &v) == .success,
              let arr = v as? [AXUIElement] else { return [] }
        return arr
    }

    // Runs the dump, writes it next to the meetings store, and reveals it.
    // Returns a short status line for the UI.
    @MainActor
    static func runDiagnostic() -> String {
        guard let teams = findTeams() else { return "Microsoft Teams isn't running — open a Teams meeting first." }
        guard AXIsProcessTrusted() else { return "Accessibility permission not granted yet." }

        let text = dump(app: teams)
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Companion", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("teams-ax-dump.txt")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return "Saved dump → \(url.path)"
        } catch {
            return "Couldn't write dump: \(error.localizedDescription)"
        }
    }

    // Writes the dump without revealing it (used for the launch auto-capture).
    @MainActor
    @discardableResult
    static func writeDumpSilently() -> Bool {
        guard AXIsProcessTrusted(), let teams = findTeams() else { return false }
        let text = dump(app: teams)
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Companion", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("teams-ax-dump.txt")
        return (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil
    }

    // ── AX tree walk ─────────────────────────────────────────────────────────
    private static let maxNodes = 4000
    private static let maxDepth = 70

    private static func dump(app: NSRunningApplication) -> String {
        var out = "Companion — Teams accessibility dump\n"
        out += "App: \(app.localizedName ?? "?")  bundle: \(app.bundleIdentifier ?? "?")  pid: \(app.processIdentifier)\n"
        out += "Only nodes carrying text (title/value/description) or speaking/selected hints are shown.\n"
        out += String(repeating: "─", count: 60) + "\n\n"

        let root = AXUIElementCreateApplication(app.processIdentifier)
        setManualA11y(root)
        var count = 0
        walk(root, depth: 0, out: &out, count: &count)
        if count >= maxNodes { out += "\n… truncated at \(maxNodes) nodes.\n" }
        out += "\n\(count) node(s) with content emitted."
        return out
    }

    private static func walk(_ el: AXUIElement, depth: Int, out: inout String, count: inout Int) {
        if count >= maxNodes || depth > maxDepth { return }

        let role = string(el, kAXRoleAttribute) ?? ""
        let subrole = string(el, kAXSubroleAttribute)
        let title = string(el, kAXTitleAttribute)
        let value = string(el, kAXValueAttribute)
        let desc = string(el, kAXDescriptionAttribute)
        let help = string(el, kAXHelpAttribute)
        let selected = bool(el, "AXSelected")
        let focused = bool(el, kAXFocusedAttribute)

        let hasContent = [title, value, desc, help].contains { $0 != nil }
            || selected == true || focused == true

        if hasContent {
            let indent = String(repeating: "  ", count: min(depth, 20))
            var line = "\(indent)[\(role)\(subrole.map { "/\($0)" } ?? "")]"
            if let title { line += " title=\"\(clip(title))\"" }
            if let value { line += " value=\"\(clip(value))\"" }
            if let desc { line += " desc=\"\(clip(desc))\"" }
            if let help { line += " help=\"\(clip(help))\"" }
            if selected == true { line += " SELECTED" }
            if focused == true { line += " FOCUSED" }
            if let f = frame(el) {
                line += String(format: " @(%.0f,%.0f %.0fx%.0f)", f.origin.x, f.origin.y, f.size.width, f.size.height)
            }
            out += line + "\n"
            count += 1
        }

        for child in children(el) {
            walk(child, depth: depth + 1, out: &out, count: &count)
            if count >= maxNodes { return }
        }
    }

    // ── AX helpers ─────────────────────────────────────────────────────────
    private static func string(_ el: AXUIElement, _ attr: String) -> String? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success else { return nil }
        if let s = v as? String { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : t }
        if let n = v as? NSNumber { return n.stringValue }
        return nil
    }

    private static func bool(_ el: AXUIElement, _ attr: String) -> Bool? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success else { return nil }
        return (v as? NSNumber)?.boolValue
    }

    private static func children(_ el: AXUIElement) -> [AXUIElement] {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &v) == .success,
              let arr = v as? [AXUIElement] else { return [] }
        return arr
    }

    private static func frame(_ el: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef, let sizeVal = sizeRef,
              CFGetTypeID(posVal) == AXValueGetTypeID(), CFGetTypeID(sizeVal) == AXValueGetTypeID()
        else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        AXValueGetValue(posVal as! AXValue, .cgPoint, &p)
        AXValueGetValue(sizeVal as! AXValue, .cgSize, &s)
        return CGRect(origin: p, size: s)
    }

    private static func clip(_ s: String) -> String {
        let one = s.replacingOccurrences(of: "\n", with: " ")
        return one.count > 120 ? String(one.prefix(120)) + "…" : one
    }
}
