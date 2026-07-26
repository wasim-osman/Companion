import SwiftUI

struct SidebarView: View {
    @ObservedObject var store: MeetingsStore
    @ObservedObject var recorder: Recorder
    @Binding var selection: Meeting.ID?
    var onCollapse: () -> Void = {}
    var onOpenSettings: () -> Void = {}

    @State private var query = ""

    private var filtered: [Meeting] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return store.meetings }
        return store.meetings.filter {
            $0.displayTitle.lowercased().contains(q) || $0.summary.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Wordmark — clears the floating traffic lights.
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.purple)
                Text("Companion")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Button(action: onCollapse) {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Collapse sidebar")
            }
            .padding(.horizontal, 16)
            .padding(.top, 34)
            .padding(.bottom, 12)

            // New meeting + search
            VStack(spacing: 2) {
                HoverRow(action: newMeeting) {
                    Label("New meeting", systemImage: "plus")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
                searchField
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 10)

            SectionLabel(text: "Meetings")
                .padding(.horizontal, 16)
                .padding(.bottom, 4)

            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(filtered) { meeting in
                        SidebarRow(
                            meeting: meeting,
                            isSelected: selection == meeting.id,
                            isRecording: recorder.activeMeetingID == meeting.id && recorder.isRecording,
                            onSelect: { selection = meeting.id },
                            onDelete: { delete(meeting) }
                        )
                    }
                    if filtered.isEmpty {
                        Text(query.isEmpty ? "No meetings yet" : "No matches")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textTertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                    }
                }
                .padding(.horizontal, 8)
            }
            Spacer(minLength: 0)

            Rectangle().fill(Theme.divider).frame(height: 1)
            Button(action: onOpenSettings) {
                Label("Settings", systemImage: "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.leading, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.sidebar)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
            TextField("Search", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textPrimary)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
    }

    private func newMeeting() {
        let m = store.create()
        selection = m.id
    }

    private func delete(_ meeting: Meeting) {
        if recorder.activeMeetingID == meeting.id { return }
        if selection == meeting.id { selection = nil }
        store.delete(meeting.id)
    }
}

struct SidebarRow: View {
    let meeting: Meeting
    let isSelected: Bool
    let isRecording: Bool
    let onSelect: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HoverRow(isSelected: isSelected, action: onSelect) {
            HStack(spacing: 9) {
                Image(systemName: meeting.type.symbol)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(meeting.displayTitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text(meeting.createdAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if isRecording {
                    Circle().fill(Theme.red).frame(width: 7, height: 7)
                }
            }
        }
        .contextMenu {
            Menu {
                ForEach(ExportFormat.allCases, id: \.self) { fmt in
                    Button { Exporter.save(meeting, as: fmt) } label: {
                        Label(fmt.label, systemImage: fmt.icon)
                    }
                }
            } label: {
                Label("Export transcript", systemImage: "square.and.arrow.up")
            }
            Divider()
            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: "trash")
            }
            .disabled(isRecording)
        }
    }
}
