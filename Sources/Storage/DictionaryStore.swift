import Foundation

/// The names Whisper should get right and the swaps for what it still gets wrong, one per line in a file.
/// The file may be on Dropbox, slow or absent, so dictation always uses the terms already read, never waiting for it.
@MainActor
final class DictionaryStore {
    private let file: URL
    private let localCopy: URL
    private var refreshing: Task<Void, Never>?
    private(set) var terms: [String] = []
    private(set) var replacements = Replacements([])

    init(file: URL = AppPaths.dictionary, localCopy: URL = AppPaths.localDictionary) {
        self.file = file
        self.localCopy = localCopy
        if let text = try? String(contentsOf: localCopy, encoding: .utf8) { use(text) }
    }

    /// Reads the file again in the background.
    @discardableResult
    func refresh() -> Task<Void, Never> {
        if let refreshing { return refreshing }
        let task = Task {
            let text = await Self.read(file, copyingTo: localCopy)
            if let text { use(text) }
            refreshing = nil
        }
        refreshing = task
        return task
    }

    /// Returns the file for the user to edit, made with this start when it doesn't exist.
    func fileForEditing(header: String) throws -> URL {
        if !FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(header.utf8).write(to: file, options: .withoutOverwriting)
        }
        return file
    }

    private func use(_ text: String) {
        (terms, replacements) = Self.parse(text)
    }

    nonisolated static func parse(_ text: String) -> (terms: [String], replacements: Replacements) {
        var seen = Set<String>()
        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") && seen.insert($0).inserted }
        return (lines.filter { !$0.contains("=") }, Replacements(lines.filter { $0.contains("=") }))
    }

    @concurrent
    private nonisolated static func read(_ file: URL, copyingTo localCopy: URL) async -> String? {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        guard file != localCopy else { return text }
        try? FileManager.default.createDirectory(at: localCopy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.write(to: localCopy, atomically: true, encoding: .utf8)
        return text
    }
}
