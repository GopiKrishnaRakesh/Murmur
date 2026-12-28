import Foundation
import Combine

enum TranscriptSource: String, Codable {
    case dictation, meeting
    var label: String { self == .meeting ? "Meeting" : "Dictation" }
}

struct TranscriptSession: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var text: String
    var summary: String = ""
    var createdAt = Date()
    var updatedAt = Date()
    var duration: TimeInterval = 0
    var source: TranscriptSource = .meeting
    var isFavorite: Bool = false
    var isTrashed: Bool = false
    var trashedAt: Date? = nil
    /// Timings and file name of a transcribed file. Optional, so notes from earlier versions load,
    /// and earlier versions ignore them.
    var segments: [TranscriptSegment]? = nil
    var fileName: String? = nil

    var sourceLabel: String { fileName == nil ? source.label : "File" }

    var snippet: String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        return String(flat.prefix(90))
    }
}

enum LibraryTab: String, CaseIterable, Identifiable {
    case allNotes, recordings, favorites, trash
    var id: String { rawValue }
    var title: String {
        switch self {
        case .allNotes: return "All Notes"
        case .recordings: return "Recordings & Files"
        case .favorites: return "Favorites"
        case .trash: return "Trash"
        }
    }
    var icon: String {
        switch self {
        case .allNotes: return "doc.text"
        case .recordings: return "mic"
        case .favorites: return "star"
        case .trash: return "trash"
        }
    }
}

/// Loads/saves transcript sessions as JSON in Application Support.
final class TranscriptStore: ObservableObject {
    @Published private(set) var sessions: [TranscriptSession] = []

    private let fileURL: URL

    convenience init() {
        let dir = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Murmur", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.init(fileURL: dir.appendingPathComponent("transcripts.json"), seedIfEmpty: true)
    }

    /// Designated initializer — takes an explicit storage location so tests can
    /// point at an isolated temp file instead of the real Application Support
    /// directory. `seedIfEmpty` controls whether a fresh store gets the welcome
    /// note (tests pass false to keep fixtures predictable).
    init(fileURL: URL, seedIfEmpty: Bool) {
        self.fileURL = fileURL
        let existed = FileManager.default.fileExists(atPath: fileURL.path)
        load()
        purgeExpiredTrash()
        if seedIfEmpty && !existed && sessions.isEmpty { seedWelcome() }
    }

    /// Number of days deleted items are kept before automatic removal.
    static let trashRetentionDays = 7

    /// Permanently remove trashed items older than the retention window.
    func purgeExpiredTrash() {
        let cutoff = Date().addingTimeInterval(-Double(Self.trashRetentionDays) * 86_400)
        let before = sessions.count
        sessions.removeAll { $0.isTrashed && ($0.trashedAt ?? .distantFuture) < cutoff }
        if sessions.count != before { save() }
    }

    /// Days left before a trashed item is auto-deleted (nil if not trashed).
    func daysLeftInTrash(_ s: TranscriptSession) -> Int? {
        guard s.isTrashed, let at = s.trashedAt else { return nil }
        let elapsed = Date().timeIntervalSince(at) / 86_400
        return max(0, Self.trashRetentionDays - Int(elapsed))
    }

    func emptyTrash() {
        let before = sessions.count
        sessions.removeAll { $0.isTrashed }
        if sessions.count != before { save() }
    }

    private func seedWelcome() {
        let welcome = TranscriptSession(
            title: "Welcome to Murmur Notes",
            text: """
            This is your transcript library.

            • Hit "New Transcription" to record a meeting or conversation — Murmur captures your mic and audio from other apps, and transcribes it here in real time.
            • Everything is transcribed on-device with Whisper — private and offline.
            • Edit a note with the Edit button, Copy or Export it, and mark Favorites.
            • If Apple Intelligence is on, use Summarize for an AI summary and action items.

            You can safely delete this welcome note.
            """,
            source: .dictation
        )
        add(welcome)
    }

    func filtered(_ query: String, tab: LibraryTab = .allNotes) -> [TranscriptSession] {
        var items = sessions.sorted { $0.updatedAt > $1.updatedAt }
        switch tab {
        case .allNotes: items = items.filter { !$0.isTrashed }
        case .recordings: items = items.filter { !$0.isTrashed && $0.source == .meeting }
        case .favorites: items = items.filter { !$0.isTrashed && $0.isFavorite }
        case .trash: items = items.filter { $0.isTrashed }
        }
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return items }
        return items.filter { $0.title.lowercased().contains(q) || $0.text.lowercased().contains(q) }
    }

    func count(for tab: LibraryTab) -> Int { filtered("", tab: tab).count }

    func toggleFavorite(_ id: UUID) {
        guard let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[idx].isFavorite.toggle()
        save()
    }

    func trash(_ id: UUID) {
        guard let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[idx].isTrashed = true
        sessions[idx].trashedAt = Date()
        save()
    }

    func restore(_ id: UUID) {
        guard let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[idx].isTrashed = false
        sessions[idx].trashedAt = nil
        save()
    }

    @discardableResult
    func add(_ session: TranscriptSession) -> TranscriptSession {
        sessions.append(session)
        save()
        return session
    }

    func update(_ session: TranscriptSession) {
        guard let idx = sessions.firstIndex(where: { $0.id == session.id }) else { return }
        var s = session
        s.updatedAt = Date()
        sessions[idx] = s
        save()
    }

    func delete(_ id: UUID) {
        sessions.removeAll { $0.id == id }
        save()
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        if let decoded = try? JSONDecoder().decode([TranscriptSession].self, from: data) {
            sessions = decoded
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(sessions)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            Log.write("TranscriptStore: save error \(error)")
        }
    }
}
