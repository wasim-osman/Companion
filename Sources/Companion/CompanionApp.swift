import SwiftUI
import AppKit

extension Notification.Name {
    static let companionNewMeeting = Notification.Name("companionNewMeeting")
    static let companionPreviewOverlay = Notification.Name("companionPreviewOverlay")
    static let companionOpenSettings = Notification.Name("companionOpenSettings")
}

@main
struct CompanionApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .frame(minWidth: 900, minHeight: 600)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultSize(width: 1180, height: 840)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Meeting") {
                    NotificationCenter.default.post(name: .companionNewMeeting, object: nil)
                }
                .keyboardShortcut("n", modifiers: .command)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    NotificationCenter.default.post(name: .companionOpenSettings, object: nil)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

// Two-pane Notion layout: warm-gray sidebar + document page.
// Sidebar is resizable + collapsible.
struct RootView: View {
    @StateObject private var store = MeetingsStore()
    @StateObject private var recorder = Recorder()
    @StateObject private var watcher = MeetingWatcher()
    @StateObject private var overlay = OverlayController()

    @State private var selection: Meeting.ID?
    @State private var showSettings = false
    @State private var dragStartWidth: Double?
    @State private var suppressedName: String?
    @State private var expired = ExpiryGuard.isExpired

    var body: some View {
        Group {
            if expired { ExpiredView() } else { mainView }
        }
        .task {
            await ExpiryGuard.seedFromNetwork()
            expired = ExpiryGuard.isExpired
        }
    }

    @AppStorage("appearance") private var appearanceRaw = Appearance.system.rawValue
    @AppStorage("sidebarWidth") private var sidebarWidth = 268.0
    @AppStorage("sidebarCollapsed") private var collapsed = false
    @AppStorage("teamsOverlay") private var teamsOverlay = true

    private var mainView: some View {
        HStack(spacing: 0) {
            if !collapsed {
                SidebarView(store: store, recorder: recorder, selection: $selection,
                            onCollapse: { withAnimation(.easeInOut(duration: 0.2)) { collapsed = true } },
                            onOpenSettings: { showSettings = true })
                    .frame(width: sidebarWidth)
                resizeHandle
            }
            detailContent
        }
        .background(Theme.page)
        .ignoresSafeArea()
        .preferredColorScheme(Appearance(rawValue: appearanceRaw)?.colorScheme ?? nil)
        .overlay { if showSettings { settingsOverlay } }
        .onAppear {
            if selection == nil { selection = store.meetings.first?.id }
            watcher.start()
        }
        .onReceive(NotificationCenter.default.publisher(for: .companionNewMeeting)) { _ in newMeeting() }
        .onReceive(NotificationCenter.default.publisher(for: .companionOpenSettings)) { _ in showSettings = true }
        .onReceive(NotificationCenter.default.publisher(for: .companionPreviewOverlay)) { _ in previewOverlay() }
        .onChange(of: watcher.detectedName) { _, _ in refreshOverlay() }
        .onChange(of: recorder.phase) { _, _ in refreshOverlay() }
        .onChange(of: teamsOverlay) { _, _ in refreshOverlay() }
        .onChange(of: recorder.callEndedSignal) { _, _ in
            if recorder.isRecording { Task { await finishActiveRecording() } }
        }
    }

    @ViewBuilder private var detailContent: some View {
        ZStack(alignment: .topLeading) {
            Group {
                if let id = selection, let binding = store.binding(for: id) {
                    MeetingPageView(meeting: binding, store: store, recorder: recorder).id(id)
                } else {
                    EmptyState { newMeeting() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.page)

            if collapsed {
                Button { withAnimation(.easeInOut(duration: 0.2)) { collapsed = false } } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(8)
                        .background(Theme.block)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Show sidebar")
                .padding(.leading, 80)   // clear the traffic-light buttons
                .padding(.top, 10)
            }
        }
    }

    // Settings as a dismiss-on-tap-outside overlay (not a modal sheet, so ⌘Q
    // still quits and clicking the scrim closes it).
    @ViewBuilder private var settingsOverlay: some View {
        ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .onTapGesture { showSettings = false }
            SettingsView(store: store, onClose: { showSettings = false })
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1))
                .shadow(color: .black.opacity(0.35), radius: 30, y: 10)
        }
        .transition(.opacity)
    }

    private var resizeHandle: some View {
        ZStack {
            Rectangle().fill(Theme.border).frame(width: 1)
            Rectangle().fill(Color.clear).frame(width: 10).contentShape(Rectangle())
                .onHover { $0 ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { v in
                            if dragStartWidth == nil { dragStartWidth = sidebarWidth }
                            sidebarWidth = min(420, max(210, (dragStartWidth ?? sidebarWidth) + v.translation.width))
                        }
                        .onEnded { _ in dragStartWidth = nil }
                )
        }
    }

    private func newMeeting() {
        let m = store.create()
        selection = m.id
    }

    // ── Teams overlay ───────────────────────────────────────────────────────
    private func refreshOverlay() {
        let name = watcher.detectedName
        if name == nil { suppressedName = nil }
        guard teamsOverlay, recorder.phase == .idle, let name, name != suppressedName else {
            overlay.hide(); return
        }
        overlay.show(name: name,
                     onStart: { startFromOverlay(name) },
                     onDismiss: { suppressedName = name })
    }

    private func previewOverlay() {
        overlay.show(name: "Preview meeting",
                     onStart: { overlay.hide() },
                     onDismiss: { overlay.hide() })
    }

    private func startFromOverlay(_ name: String) {
        overlay.hide()
        var m = store.create()
        m.title = name
        store.update(m)
        selection = m.id
        Task { await recorder.start(meeting: m.id, teamsMode: true) }
    }

    // Called when a Teams call ends mid-recording: stop, persist, and summarize.
    private func finishActiveRecording() async {
        guard let id = recorder.activeMeetingID else { return }
        let r = await recorder.stop()
        guard var m = store.meetings.first(where: { $0.id == id }) else { return }
        m.utterances = r.utterances
        m.duration = r.duration
        if m.title.isEmpty, let f = r.utterances.first(where: { !$0.text.isEmpty }) {
            m.title = String(f.text.prefix(50))
        }
        store.update(m)
        guard AISummarizer.isAvailable, !r.utterances.isEmpty else { return }
        let transcript = r.utterances.map { "\($0.side.label): \($0.text)" }.joined(separator: "\n")
        if let final = try? await AISummarizer.generate(transcript: transcript, notes: m.notes,
                                                        type: m.type, onToken: { _ in }) {
            if var m2 = store.meetings.first(where: { $0.id == id }) {
                m2.summary = final
                store.update(m2)
            }
        }
    }
}

struct ExpiredView: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "hourglass.bottomhalf.filled")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Theme.textTertiary)
            Text("This beta has expired")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text("Companion (beta) expired on \(ExpiryGuard.expiryText).\nPlease contact the developer for an updated build.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.page)
        .ignoresSafeArea()
    }
}

struct EmptyState: View {
    let onNew: () -> Void
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Theme.purple)
            Text("No meeting selected")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text("Create a meeting and press Record — Companion transcribes\nboth sides of the call on-device and writes the notes for you.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            Button(action: onNew) {
                Label("New meeting", systemImage: "plus")
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Theme.blue)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
