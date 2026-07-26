import SwiftUI
import AppKit

// Polls for an active/starting Teams meeting (via Teams' window titles) and
// publishes the detected meeting name. Drives the floating "Start transcribing"
// overlay. Silently no-ops until Accessibility is granted.
@MainActor
final class MeetingWatcher: ObservableObject {
    @Published var detectedName: String?
    private var timer: Timer?

    func start() {
        stop()
        timer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
        poll()
    }

    func stop() { timer?.invalidate(); timer = nil }

    private func poll() {
        let name = TeamsInspector.currentMeetingName()
        if name != detectedName { detectedName = name }
    }
}

// Owns a floating, always-on-top panel that mirrors Notion's "Start AI Meeting
// Note" prompt. Non-activating so it doesn't steal focus from Teams.
@MainActor
final class OverlayController: ObservableObject {
    private var panel: NSPanel?

    func show(name: String, onStart: @escaping () -> Void, onDismiss: @escaping () -> Void) {
        let card = OverlayCard(meetingName: name, onStart: onStart,
                               onDismiss: { [weak self] in self?.hide(); onDismiss() })
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.contentView = NSHostingView(rootView: card)
        reposition(panel)
        panel.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 470, height: 78),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = .floating
        p.isFloatingPanel = true
        p.hidesOnDeactivate = false
        p.isMovableByWindowBackground = true
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return p
    }

    private func reposition(_ p: NSPanel) {
        guard let screen = NSScreen.main else { return }
        let vf = screen.visibleFrame
        let size = p.frame.size
        p.setFrameOrigin(NSPoint(x: vf.midX - size.width / 2, y: vf.maxY - size.height - 6))
    }
}

struct OverlayCard: View {
    let meetingName: String
    let onStart: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Theme.purple.opacity(0.15))
                    .frame(width: 34, height: 34)
                Image(systemName: "sparkles").font(.system(size: 15)).foregroundStyle(Theme.purple)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Start AI Transcription")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(meetingName.isEmpty ? "Transcribe with Companion"
                                          : "Transcribe “\(meetingName)” with Companion")
                    .font(.system(size: 11)).foregroundStyle(Theme.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(action: onStart) {
                Text("Start transcribing")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Theme.blue)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Theme.elevated)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
        .padding(10)   // room for the panel shadow
        .frame(width: 470, height: 78)
    }
}
