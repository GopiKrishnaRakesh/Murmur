import Foundation
import Combine

/// One saved dictation: what was typed, when, and into which app.
struct DictationEntry: Identifiable, Codable, Equatable {
    var id = UUID()
    var text: String
    var date = Date()
    var appName: String?
    var bundleID: String?
}

/// Local, searchable history of dictations, stored as JSON in Application
/// Support. Never leaves the Mac. Entries older than the retention window
/// are deleted automatically.
final class DictationHistoryStore: ObservableObject {
    @Published private(set) var entries: [DictationEntry] = []   // newest first

    /// Hard cap so the file never grows without bound.
    static let maxEntries = 5_000

    private let fileURL: URL
    private let now: () -> Date

    convenience init() {
        let dir = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Murmur", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.init(fileURL: dir.appendingPathComponent("dictation-history.json"))
    }

    /// `now` is injectable so tests can control expiry.
    init(fileURL: URL, now: @escaping () -> Date = Date.init) {
        self.fileURL = fileURL
        self.now = now
        load()
    }

    // MARK: - Mutations

    @discardableResult
    func add(_ text: String, appName: String?, bundleID: String?) -> DictationEntry? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let entry = DictationEntry(text: trimmed, date: now(), appName: appName, bundleID: bundleID)
        entries.insert(entry, at: 0)
        if entries.count > Self.maxEntries { entries.removeLast(entries.count - Self.maxEntries) }
        save()
        return entry
    }

    func delete(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        entries.removeAll { ids.contains($0.id) }
        save()
    }

    func deleteAll() {
        entries.removeAll()
        save()
    }

    /// Remove entries older than `days` days. `days <= 0` keeps everything.
    /// Returns how many were removed.
    @discardableResult
    func purge(olderThanDays days: Int) -> Int {
        guard days > 0 else { return 0 }
        let cutoff = now().addingTimeInterval(-Double(days) * 86_400)
        let before = entries.count
        entries.removeAll { $0.date < cutoff }
        let removed = before - entries.count
        if removed > 0 { save() }
        return removed
    }

    // MARK: - Search

    /// Case- and diacritic-insensitive search over the text and app name.
    /// Every whitespace-separated term must match.
    func search(_ query: String) -> [DictationEntry] {
        Self.filter(entries, query: query)
    }

    static func filter(_ entries: [DictationEntry], query: String) -> [DictationEntry] {
        let terms = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !terms.isEmpty else { return entries }
        let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return entries.filter { e in
            let hay = e.text + " " + (e.appName ?? "")
            return terms.allSatisfy { hay.range(of: $0, options: opts) != nil }
        }
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? Self.decoder.decode([DictationEntry].self, from: data) else { return }
        entries = decoded.sorted { $0.date > $1.date }
    }

    private func save() {
        guard let data = try? Self.encoder.encode(entries) else { return }
        try? data.write(to: fileURL, options: [.atomic])
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
