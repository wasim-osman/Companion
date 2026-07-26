import SwiftUI
import UniformTypeIdentifiers

struct MeetingPageView: View {
    @Binding var meeting: Meeting
    @ObservedObject var store: MeetingsStore
    @ObservedObject var recorder: Recorder

    @State private var tab = 1                    // 0 = Notes, 1 = Transcript
    @State private var isSummarizing = false
    @State private var summaryDraft = ""
    @State private var summaryError: String?
    @State private var summaryTask: Task<Void, Never>?
    @State private var showImporter = false
    @State private var txOffset: CGFloat = 0
    @State private var txContentHeight: CGFloat = 0
    @State private var renamingKey: String?
    @State private var renameText = ""

    private var isActive: Bool { recorder.activeMeetingID == meeting.id }
    private var isRecording: Bool { isActive && recorder.isRecording }
    private var isPreparing: Bool { isActive && recorder.phase == .preparing }
    private var isImporting: Bool { isActive && recorder.phase == .importing }
    private var liveUtterances: [Utterance] { isActive ? recorder.utterances : meeting.utterances }
    private var canSummarize: Bool { !liveUtterances.isEmpty && !isRecording && !isPreparing }

    var body: some View {
        GeometryReader { geo in
            let viewport = max(260, min(geo.size.height * 0.50, 560))
            VStack(spacing: 0) {
                toolbar
                Rectangle().fill(Theme.divider).frame(height: 1)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        titleField
                        propertiesRow.padding(.top, 10)
                        aiNotesBlock(viewport: viewport).padding(.top, 22)
                        summarySection.padding(.top, 8)
                    }
                    .frame(maxWidth: 720, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.horizontal, 48)
                    .padding(.top, 26)
                    .padding(.bottom, 90)
                }
                .background(Theme.page)
            }
        }
        .background(Theme.page)
        .onDisappear { persist() }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.audio, .mpeg4Audio, .wav, .mp3],
                      allowsMultipleSelection: false) { handleImport($0) }
        .alert("Rename speaker", isPresented: Binding(get: { renamingKey != nil },
                                                      set: { if !$0 { renamingKey = nil } })) {
            TextField("Name", text: $renameText)
            Button("Cancel", role: .cancel) { renamingKey = nil }
            Button("Save") {
                if let k = renamingKey {
                    let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if name.isEmpty { meeting.speakerRenames[k] = nil } else { meeting.speakerRenames[k] = name }
                    store.update(meeting)
                }
                renamingKey = nil
            }
        } message: { Text("This name replaces the speaker label on all of their lines.") }
    }

    // ── Sticky toolbar (persists while scrolling) ─────────────────────────────
    private var toolbar: some View {
        HStack(spacing: 10) {
            Spacer()
            exportMenu
            optionsMenu
            // Always present: solid only while a Teams-mode recording is active;
            // stays bordered (unchanged) during a plain Record-button recording.
            let teamsActive = (isRecording || isPreparing) && recorder.teamsMode
            TeamsRecordButton(solid: teamsActive,
                              action: teamsActive ? toggleRecord : startTeams)
            RecordControl(isRecording: isRecording, isPreparing: isPreparing,
                          elapsed: recorder.elapsed, onToggle: toggleRecord)
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
        .background(Theme.page)
    }

    private var exportMenu: some View {
        Menu {
            Menu("Transcript") {
                ForEach(ExportFormat.document, id: \.self) { f in
                    Button(f.label) { Exporter.saveTranscript(meeting, as: f) }
                }
            }
            Menu("Meeting notes") {
                ForEach(ExportFormat.document, id: \.self) { f in
                    Button(f.label) { Exporter.saveSummary(meeting, as: f) }.disabled(!meeting.hasSummary)
                }
            }
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
                .frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .disabled(!meeting.hasTranscript && !meeting.hasSummary)
    }

    private var optionsMenu: some View {
        Menu {
            Toggle("Capture guest audio (system)", isOn: $recorder.captureSystemAudio).disabled(isRecording)
            Button { showImporter = true } label: { Label("Import audio file…", systemImage: "waveform") }
                .disabled(recorder.isBusy)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
                .frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }

    // ── Title ────────────────────────────────────────────────────────────────
    private var titleField: some View {
        TextField("New meeting", text: $meeting.title, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: 32, weight: .bold))
            .foregroundStyle(Theme.textPrimary)
            .disabled(isRecording)
            .onChange(of: meeting.title) { _, _ in scheduleSave() }
    }

    // ── Properties ─────────────────────────────────────────────────────────
    private var propertiesRow: some View {
        HStack(spacing: 6) {
            Menu {
                ForEach(MeetingType.allCases) { t in
                    Button { meeting.type = t; store.update(meeting) } label: {
                        Label(t.rawValue, systemImage: t.symbol)
                    }
                }
            } label: {
                propertyChip(icon: meeting.type.symbol, text: meeting.type.rawValue)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()

            propertyChip(icon: "calendar", text: meeting.createdAt.formatted(date: .abbreviated, time: .shortened))
            if meeting.duration > 0 && !isRecording {
                propertyChip(icon: "clock", text: clock(meeting.duration))
            }
            Spacer()
        }
    }

    private func propertyChip(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 11))
            Text(text).font(.system(size: 12, weight: .medium))
        }
        .foregroundStyle(Theme.textSecondary)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Theme.hover)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    // ── AI Meeting Notes block ───────────────────────────────────────────────
    private func aiNotesBlock(viewport: CGFloat) -> some View {
        BlockContainer(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").font(.system(size: 14)).foregroundStyle(Theme.purple)
                    Text("AI Meeting Notes")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    if isRecording {
                        HStack(spacing: 5) {
                            Circle().fill(Theme.red).frame(width: 7, height: 7)
                            Text("Recording").font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
                .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 10)

                PillTabs(selection: $tab, titles: ["Notes", "Transcript"]).padding(.horizontal, 10)
                Rectangle().fill(Theme.divider).frame(height: 1).padding(.top, 8)

                if tab == 0 { notesTab.padding(14) } else { transcriptTab(viewport: viewport) }
            }
        }
    }

    private var notesTab: some View {
        ZStack(alignment: .topLeading) {
            if meeting.notes.isEmpty {
                Text("Add an agenda or context — the AI folds these into the notes.")
                    .font(.system(size: 14)).foregroundStyle(Theme.textTertiary)
                    .padding(.top, 1).padding(.leading, 5)
            }
            TextEditor(text: $meeting.notes)
                .font(.system(size: 14)).foregroundStyle(Theme.textPrimary)
                .scrollContentBackground(.hidden).frame(height: 150)
                .onChange(of: meeting.notes) { _, _ in scheduleSave() }
        }
    }

    @ViewBuilder private func transcriptTab(viewport: CGFloat) -> some View {
        let groups = displayGroups()
        if groups.isEmpty && !isRecording && !isPreparing {
            VStack(spacing: 8) {
                Image(systemName: "waveform").font(.system(size: 26)).foregroundStyle(Theme.textTertiary)
                Text(isImporting ? "Transcribing…" : "Press Record to capture and transcribe live.")
                    .font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: viewport, alignment: .center)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(groups) { group in
                            SpeakerBlock(group: group,
                                         onRename: group.key.map { k in { renamingKey = k; renameText = meeting.speakerRenames[k] ?? "" } })
                        }
                        Color.clear.frame(height: 1).id("tail")
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GeometryReader { g in
                        Color.clear
                            .preference(key: TxOffsetKey.self, value: g.frame(in: .named("tx")).minY)
                            .preference(key: TxHeightKey.self, value: g.size.height)
                    })
                }
                .scrollIndicators(.hidden)
                .coordinateSpace(name: "tx")
                .frame(height: viewport)
                .overlay(alignment: .trailing) {
                    SubtleScrollbar(offset: txOffset, contentHeight: txContentHeight, viewport: viewport)
                }
                .onPreferenceChange(TxOffsetKey.self) { txOffset = $0 }
                .onPreferenceChange(TxHeightKey.self) { txContentHeight = $0 }
                .onChange(of: liveUtterances.count) { _, _ in scrollToTail(proxy) }
                .onChange(of: recorder.youDraft) { _, _ in scrollToTail(proxy) }
                .onChange(of: recorder.guestDraft) { _, _ in scrollToTail(proxy) }
                .onAppear { scrollToTail(proxy, animated: false) }
            }
        }
    }

    private func scrollToTail(_ proxy: ScrollViewProxy, animated: Bool = true) {
        if animated { withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo("tail", anchor: .bottom) } }
        else { proxy.scrollTo("tail", anchor: .bottom) }
    }

    private func displayGroups() -> [TxGroup] {
        var items: [(side: AudioSide, id: String, name: String, key: String?, text: String, at: TimeInterval, volatile: Bool)] =
            liveUtterances.map { ($0.side, $0.id.uuidString, meeting.displayName(for: $0), $0.resolvedName, $0.text, $0.at, false) }
        if isRecording {
            if !recorder.youDraft.trimmingCharacters(in: .whitespaces).isEmpty {
                items.append((.you, "draft-you", AudioSide.you.label, nil, recorder.youDraft, recorder.elapsed, true))
            }
            if !recorder.guestDraft.trimmingCharacters(in: .whitespaces).isEmpty {
                items.append((.guest, "draft-guest", AudioSide.guest.label, nil, recorder.guestDraft, recorder.elapsed, true))
            }
        }
        var groups: [TxGroup] = []
        for it in items {
            if let last = groups.last, last.side == it.side, last.name == it.name {
                groups[groups.count - 1].lines.append(TxLine(id: it.id, text: it.text, volatile: it.volatile))
            } else {
                groups.append(TxGroup(id: it.id, side: it.side, name: it.name, key: it.key, start: it.at,
                                      lines: [TxLine(id: it.id, text: it.text, volatile: it.volatile)]))
            }
        }
        return groups
    }

    // ── Summary ──────────────────────────────────────────────────────────────
    @ViewBuilder private var summarySection: some View {
        let text = isSummarizing ? summaryDraft : meeting.summary
        VStack(alignment: .leading, spacing: 10) {
            if canSummarize || meeting.hasSummary || isSummarizing {
                HStack {
                    SectionLabel(text: meeting.hasSummary || isSummarizing ? "Meeting notes" : "")
                    Spacer()
                    if canSummarize {
                        Button(action: summarize) {
                            HStack(spacing: 6) {
                                if isSummarizing { ProgressView().controlSize(.small).scaleEffect(0.6) }
                                else { Image(systemName: "sparkles").font(.system(size: 12)) }
                                Text(isSummarizing ? "Generating…"
                                     : (meeting.hasSummary ? "Regenerate" : "Generate notes"))
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Theme.purple)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain).disabled(isSummarizing)
                    }
                }
                .padding(.top, 14)
            }
            if let summaryError {
                Text(summaryError).font(.system(size: 12)).foregroundStyle(Theme.red)
            }
            if isSummarizing && summaryDraft.isEmpty {
                Text("Reading the transcript…").font(.system(size: 13)).foregroundStyle(Theme.textTertiary)
            } else if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                MarkdownBlocks(markdown: text).textSelection(.enabled)
            }
        }
    }

    // ── Actions ──────────────────────────────────────────────────────────────
    private func toggleRecord() {
        if isRecording || isPreparing { stopRecording() } else { startRecording() }
    }

    private func startRecording() {
        tab = 1
        Task {
            await recorder.start(meeting: meeting.id)
            // Name the meeting after the Teams call if it's still untitled.
            if meeting.title.isEmpty, let name = TeamsInspector.currentMeetingName() {
                meeting.title = name
                store.update(meeting)
            }
        }
    }

    // Teams-only recording: captures just the Teams call audio, drops the mic
    // while you're muted, and auto-stops when the call ends.
    private func startTeams() {
        tab = 1
        Task {
            await recorder.start(meeting: meeting.id, teamsMode: true)
            if meeting.title.isEmpty, let name = TeamsInspector.currentMeetingName() {
                meeting.title = name
                store.update(meeting)
            }
        }
    }

    private func stopRecording() {
        Task {
            let r = await recorder.stop()
            meeting.utterances = r.utterances
            meeting.duration = r.duration
            if meeting.title.isEmpty, let first = r.utterances.first(where: { !$0.text.isEmpty }) {
                meeting.title = String(first.text.prefix(50))
            }
            store.update(meeting)
            if AISummarizer.isAvailable, !r.utterances.isEmpty { summarize() }
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        Task {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            tab = 1
            let utts = await recorder.importFile(url, meeting: meeting.id)
            guard !utts.isEmpty else { return }
            meeting.utterances.append(contentsOf: utts)
            if meeting.title.isEmpty { meeting.title = url.deletingPathExtension().lastPathComponent }
            store.update(meeting)
            if AISummarizer.isAvailable { summarize() }
        }
    }

    private func summarize() {
        guard AISummarizer.isAvailable else { summaryError = AISummarizer.unavailableReason; return }
        let transcript = liveUtterances.map { "\($0.side.label): \($0.text)" }.joined(separator: "\n")
        guard !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        summaryTask?.cancel()
        isSummarizing = true; summaryDraft = ""; summaryError = nil
        let notes = meeting.notes, type = meeting.type
        summaryTask = Task {
            do {
                let final = try await AISummarizer.generate(
                    transcript: transcript, notes: notes, type: type,
                    onToken: { summaryDraft += $0 })
                meeting.summary = final
                store.update(meeting)
            } catch is CancellationError {
            } catch { summaryError = "Couldn't generate notes: \(error.localizedDescription)" }
            isSummarizing = false
        }
    }

    private func scheduleSave() { store.update(meeting) }
    private func persist() { summaryTask?.cancel(); store.update(meeting) }
}

// ── Scroll tracking + subtle scrollbar ───────────────────────────────────────
private struct TxOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
private struct TxHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct SubtleScrollbar: View {
    let offset: CGFloat
    let contentHeight: CGFloat
    let viewport: CGFloat

    var body: some View {
        if contentHeight > viewport + 6 {
            let ratio = viewport / contentHeight
            let thumb = max(30, viewport * ratio)
            let maxScroll = contentHeight - viewport
            let scrolled = min(max(-offset, 0), maxScroll)
            let y = (viewport - thumb) * (maxScroll > 0 ? scrolled / maxScroll : 0)
            Capsule()
                .fill(Theme.textTertiary.opacity(0.22))
                .frame(width: 4, height: thumb)
                .offset(y: y)
                .padding(.trailing, 3)
                .frame(maxHeight: .infinity, alignment: .top)
                .allowsHitTesting(false)
        }
    }
}

// ── Small components ─────────────────────────────────────────────────────────
struct PillTabs: View {
    @Binding var selection: Int
    let titles: [String]
    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(titles.enumerated()), id: \.offset) { i, title in
                Button { selection = i } label: {
                    Text(title)
                        .font(.system(size: 13, weight: selection == i ? .semibold : .regular))
                        .foregroundStyle(selection == i ? Theme.textPrimary : Theme.textSecondary)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(selection == i ? Theme.hover : .clear)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// Wider pill with a Teams-purple border. Pressing it starts a Teams-only
// recording (same effect as pressing Record, scoped to the Teams call).
struct TeamsRecordButton: View {
    var solid: Bool = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "person.wave.2.fill").font(.system(size: 12))
                Text("Teams")
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(solid ? .white : Theme.purple)
            .padding(.horizontal, 18).padding(.vertical, 6)
            .background(solid ? Theme.purple : Theme.elevated)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(solid ? .clear : Theme.purple, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .help("Record only the Teams call — drops your mic while muted, auto-stops when the call ends.")
    }
}

struct RecordControl: View {
    let isRecording: Bool
    let isPreparing: Bool
    let elapsed: TimeInterval
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 7) {
                if isPreparing {
                    ProgressView().controlSize(.small).scaleEffect(0.65)
                    Text("Preparing…")
                } else if isRecording {
                    Circle().fill(.white).frame(width: 8, height: 8)
                    Text(clock(elapsed)).monospacedDigit()
                    Text("Stop")
                } else {
                    Circle().fill(Theme.red).frame(width: 9, height: 9)
                    Text("Record")
                }
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(isRecording ? .white : Theme.textPrimary)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(isRecording ? Theme.red : Theme.elevated)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(isRecording ? .clear : Theme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(isPreparing)
    }
}

// One speaker's turn: avatar + name + timestamp, then indented lines.
private struct TxLine: Identifiable { let id: String; let text: String; let volatile: Bool }
private struct TxGroup: Identifiable {
    let id: String; let side: AudioSide; let name: String; let key: String?; let start: TimeInterval; var lines: [TxLine]
}

private struct SpeakerBlock: View {
    let group: TxGroup
    var onRename: (() -> Void)? = nil
    private var tint: Color { group.side == .you ? Theme.speakerYou : Theme.speakerGuest }
    private var canRename: Bool { group.key != nil && onRename != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                SpeakerAvatar(side: group.side, name: group.name)
                Text(group.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                Text(clock(group.start)).font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.textTertiary)
                if canRename {
                    Button { onRename?() } label: {
                        Image(systemName: "pencil").font(.system(size: 10)).foregroundStyle(Theme.textTertiary)
                    }
                    .buttonStyle(.plain).help("Rename this speaker")
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(group.lines) { line in
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 1).fill(tint.opacity(0.35)).frame(width: 2)
                        Text(line.text)
                            .font(.system(size: 14))
                            .foregroundStyle(line.volatile ? Theme.textSecondary : Theme.textPrimary)
                            .italic(line.volatile)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(.leading, 11)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SpeakerAvatar: View {
    let side: AudioSide
    let name: String
    private var isGeneric: Bool { name == "Others" }
    private var initial: String {
        if name.hasPrefix("Speaker "), let num = name.split(separator: " ").last { return String(num) }
        return String(name.first.map(String.init) ?? "?").uppercased()
    }
    var body: some View {
        ZStack {
            Circle().fill(side == .you ? Theme.speakerYou : (isGeneric ? Theme.selection : Theme.speakerGuest))
            if side == .you || !isGeneric {
                Text(initial).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            } else {
                Image(systemName: "waveform").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(width: 24, height: 24)
    }
}

// Shared time formatter.
func clock(_ t: TimeInterval) -> String {
    let s = Int(t), h = Int(t) / 3600, m = (s % 3600) / 60, sec = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
}
