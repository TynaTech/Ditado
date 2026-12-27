import Foundation

/// The audio files of dictations that didn't become text yet. Each one is deleted once its text is safe.
struct RecoveryFolder {
    static let lifetime: TimeInterval = 7 * 24 * 60 * 60

    var url = AppPaths.recordings

    func newFile() throws -> URL {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return url.appending(path: "\(UUID().uuidString).wav")
    }

    /// Newest first.
    func files() -> [URL] {
        let found = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return found.filter { $0.pathExtension == "wav" }.sorted { modified($0) > modified($1) }
    }

    func delete(_ file: URL) {
        try? FileManager.default.removeItem(at: file)
    }

    func prune(now: Date = .now) {
        for file in files() where now.timeIntervalSince(modified(file)) > Self.lifetime { delete(file) }
    }

    private func modified(_ file: URL) -> Date {
        (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
}
