import Foundation

/// The dictated texts of the last 7 days, on this Mac only.
@MainActor
final class HistoryStore {
    static let lifetime: TimeInterval = 7 * 24 * 60 * 60
    static let recentLimit = 10

    private let file: URL
    /// Newest first.
    private(set) var entries: [HistoryEntry]

    init(file: URL = AppPaths.history) {
        self.file = file
        entries = (try? JSONDecoder().decode([HistoryEntry].self, from: Data(contentsOf: file))) ?? []
    }

    var recent: [HistoryEntry] { Array(entries.prefix(Self.recentLimit)) }

    func add(_ text: String, at date: Date = .now) throws {
        entries.insert(HistoryEntry(id: UUID(), date: date, text: text), at: 0)
        try prune(now: date)
    }

    func prune(now: Date = .now) throws {
        entries.removeAll { now.timeIntervalSince($0.date) > Self.lifetime }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(entries).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
