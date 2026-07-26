import Foundation
import SwiftUI

// Persists meetings to a single JSON file in Application Support and publishes
// them for the sidebar. Newest first.
@MainActor
final class MeetingsStore: ObservableObject {
    @Published var meetings: [Meeting] = []

    private let fileURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Companion", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("meetings.json")
        load()
    }

    @discardableResult
    func create(type: MeetingType = .general) -> Meeting {
        let meeting = Meeting(type: type)
        meetings.insert(meeting, at: 0)
        save()
        return meeting
    }

    func update(_ meeting: Meeting) {
        guard let i = meetings.firstIndex(where: { $0.id == meeting.id }) else { return }
        meetings[i] = meeting
        save()
    }

    func delete(_ id: Meeting.ID) {
        meetings.removeAll { $0.id == id }
        save()
    }

    func deleteAll() {
        meetings.removeAll()
        save()
    }

    // Binding that resolves by id on every access (indices shift as meetings
    // are inserted at the front).
    func binding(for id: Meeting.ID) -> Binding<Meeting>? {
        guard meetings.contains(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { self.meetings.first { $0.id == id } ?? Meeting() },
            set: { newValue in
                if let i = self.meetings.firstIndex(where: { $0.id == id }) {
                    self.meetings[i] = newValue
                }
            }
        )
    }

    func save() {
        do {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            enc.dateEncodingStrategy = .iso8601
            try enc.encode(meetings).write(to: fileURL, options: .atomic)
        } catch {
            NSLog("Companion: save failed — \(error.localizedDescription)")
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let decoded = try? dec.decode([Meeting].self, from: data) {
            meetings = decoded
        }
    }
}
