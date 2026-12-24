import AppKit
import ShapeshiftCore
import Observation

/// Recent conversions, kept in UserDefaults, for the menu's Recent list and Undo.
@Observable
final class History {
    struct Entry: Codable, Identifiable, Hashable {
        var id = UUID()
        var date: Date
        var summary: String     // "photo.jpg → PNG · Small"
        var outputs: [String]   // paths
        var undone = false

        var outputURLs: [URL] { outputs.map { URL(fileURLWithPath: $0) } }
        var existingOutputs: [URL] { outputURLs.filter { FileManager.default.fileExists(atPath: $0.path) } }
    }

    private(set) var entries: [Entry] = []
    private let key = "history"
    private let limit = 15

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = saved
        }
    }

    @discardableResult
    func add(summary: String, outputs: [URL]) -> Entry {
        let entry = Entry(date: .now, summary: summary, outputs: outputs.map(\.path))
        entries.insert(entry, at: 0)
        if entries.count > limit { entries.removeLast(entries.count - limit) }
        save()
        return entry
    }

    func entry(id: UUID) -> Entry? { entries.first { $0.id == id } }

    var lastUndoable: Entry? { entries.first { !$0.undone && !$0.existingOutputs.isEmpty } }

    /// Moves an entry's outputs to the Trash (recoverable, never a hard delete).
    func undo(_ id: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        for url in entries[i].existingOutputs {
            try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
        entries[i].undone = true
        save()
    }

    func reveal(_ id: UUID) {
        guard let entry = entry(id: id), !entry.existingOutputs.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(entry.existingOutputs)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) { UserDefaults.standard.set(data, forKey: key) }
    }
}
