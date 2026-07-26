import SwiftUI

// App appearance preference, shared via AppStorage("appearance").
enum Appearance: String, CaseIterable {
    case system, light, dark
    var label: String { rawValue.capitalized }
    var colorScheme: ColorScheme? {
        switch self { case .system: nil; case .light: .light; case .dark: .dark }
    }
}

struct SettingsView: View {
    @ObservedObject var store: MeetingsStore
    @AppStorage("appearance") private var appearanceRaw = Appearance.system.rawValue
    @AppStorage("teamsOverlay") private var teamsOverlay = true
    @AppStorage("diarization") private var diarization = true
    @AppStorage("userDisplayName") private var userName = ""
    var onClose: () -> Void = {}
    @State private var teamsStatus = TeamsInspector.status()
    @State private var diagResult = ""
    @State private var detectedNow: String?
    @State private var permTick = 0
    @State private var confirmDeleteAll = false

    private func refresh() {
        teamsStatus = TeamsInspector.status()
        detectedNow = TeamsInspector.currentMeetingName()
        permTick += 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Settings")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Button { onClose() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(6).background(Theme.hover).clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 18)

            VStack(alignment: .leading, spacing: 0) {
                appearanceSection
                divider
                identitySection
                divider
                permissionsSection
                divider
                dataSection
                divider
                teamsSection
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 2) {
                Text("Companion · on-device transcription & notes")
                Text("Developed by Wasim Osman · 2026")
                Text("Version: 0.1 (beta)")
                Text("Beta expires \(ExpiryGuard.expiryText) · \(ExpiryGuard.daysRemaining) days remaining")
                    .foregroundStyle(Theme.red)
            }
            .font(.system(size: 11))
            .foregroundStyle(Theme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 14)
        }
        .padding(24)
        .frame(width: 470)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.page)
        .onAppear { refresh() }
    }

    private var divider: some View {
        Rectangle().fill(Theme.divider).frame(height: 1).padding(.vertical, 18)
    }

    // ── Appearance ────────────────────────────────────────────────────────────
    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Appearance")
            HStack(spacing: 0) {
                Picker("", selection: $appearanceRaw) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // ── Your name ─────────────────────────────────────────────────────────────
    private var identitySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Your name")
            TextField(NSFullUserName().isEmpty ? "Your name" : NSFullUserName(), text: $userName)
                .textFieldStyle(.roundedBorder)
                .frame(width: 260)
            Text("Used as the speaker label for your microphone in transcripts.")
                .font(.system(size: 11)).foregroundStyle(Theme.textTertiary)

            Toggle("Separate other speakers by voice (Speaker 1 / 2 / 3)", isOn: $diarization)
                .font(.system(size: 12)).toggleStyle(.switch).padding(.top, 8)
            Text("On-device and approximate — best when voices differ. Tap the pencil next to a speaker in the transcript to rename them.")
                .font(.system(size: 11)).foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // ── Permissions ───────────────────────────────────────────────────────────
    private var permissionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(text: "Permissions")
                Spacer()
                Button { refresh() } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 11))
                }.buttonStyle(.plain).foregroundStyle(Theme.textTertiary)
            }
            Text("Companion runs entirely on-device. It needs these macOS permissions to work fully:")
                .font(.system(size: 11)).foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 10) {
                ForEach(AppPermission.allCases) { perm in
                    HStack(spacing: 10) {
                        statusDot(perm.granted)
                        Image(systemName: perm.icon).font(.system(size: 13))
                            .foregroundStyle(Theme.textSecondary).frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(perm.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.textPrimary)
                            Text(perm.detail).font(.system(size: 11)).foregroundStyle(Theme.textTertiary)
                        }
                        Spacer(minLength: 8)
                        if perm.granted {
                            Text("Granted").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.green)
                        } else {
                            Button { perm.requestAndOpen() } label: {
                                Text("Grant…").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.blue)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .id(permTick)
            Text("Ad-hoc signed builds may need permissions re-granted after each update (remove Companion from the list in System Settings and add it again).")
                .font(.system(size: 10)).foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // ── Data ────────────────────────────────────────────────────────────────
    private var dataSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: "Data")
            Button { Exporter.exportAllJSON(store.meetings) } label: {
                Label("Export all meetings as JSON…", systemImage: "square.and.arrow.up.on.square")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.blue)
            }
            .buttonStyle(.plain).disabled(store.meetings.isEmpty)

            Button(role: .destructive) { confirmDeleteAll = true } label: {
                Label("Delete all meetings…", systemImage: "trash")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.red)
            }
            .buttonStyle(.plain).disabled(store.meetings.isEmpty)

            Text("\(store.meetings.count) meeting\(store.meetings.count == 1 ? "" : "s") stored on this Mac.")
                .font(.system(size: 11)).foregroundStyle(Theme.textTertiary)
        }
        .alert("Delete all meetings?", isPresented: $confirmDeleteAll) {
            Button("Cancel", role: .cancel) { }
            Button("Delete All", role: .destructive) { store.deleteAll() }
        } message: {
            Text("This permanently removes all \(store.meetings.count) meeting\(store.meetings.count == 1 ? "" : "s") and their transcripts from this Mac. This cannot be undone.")
        }
    }

    // ── Teams (experimental) ─────────────────────────────────────────────────
    private var teamsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Teams meetings (experimental)")
            Toggle("Show a “Start transcribing” overlay when a Teams meeting starts", isOn: $teamsOverlay)
                .font(.system(size: 12)).toggleStyle(.switch)

            HStack(spacing: 8) {
                statusDot(teamsStatus.teamsRunning)
                Text(teamsStatus.teamsRunning ? "Teams is running" : "Teams not running")
                    .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                statusDot(detectedNow != nil).padding(.leading, 8)
                Text(detectedNow.map { "Detected meeting: “\($0)”" } ?? "No Teams meeting detected")
                    .font(.system(size: 12)).foregroundStyle(Theme.textSecondary).lineLimit(1)
            }

            HStack(spacing: 14) {
                Button {
                    diagResult = TeamsInspector.runDiagnostic(); refresh()
                } label: { Text("Inspect Teams window").font(.system(size: 13, weight: .medium)) }
                .buttonStyle(.plain)
                .foregroundStyle(teamsStatus.trusted ? Theme.blue : Theme.textTertiary)
                .disabled(!teamsStatus.trusted)

                Button {
                    NotificationCenter.default.post(name: .companionPreviewOverlay, object: nil)
                } label: { Text("Preview overlay").font(.system(size: 13, weight: .medium)) }
                .buttonStyle(.plain).foregroundStyle(Theme.blue)
            }
            if !diagResult.isEmpty {
                Text(diagResult).font(.system(size: 11)).foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func statusDot(_ ok: Bool) -> some View {
        Circle().fill(ok ? Theme.green : Theme.textTertiary).frame(width: 7, height: 7)
    }
}
