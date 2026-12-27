import CryptoKit
import Foundation

struct DownloadProgress: Equatable, Sendable {
    var received: Int64 = 0
    var total: Int64 = 0
    /// At the pace so far; nil while there is no telling.
    var secondsLeft: TimeInterval?
    /// There is no connection; the download goes on by itself when there is one.
    var isWaiting = false

    var fraction: Double { total > 0 ? Double(received) / Double(total) : 0 }
}

/// Brings the voice model to this Mac. What has arrived stays in a file, so a lost connection or a closed app costs nothing.
struct ModelDownload: Sendable {
    struct Source: Sendable {
        let url: URL
        let size: Int64
        let sha256: String
    }

    enum Failure: Error, Equatable {
        /// In bytes.
        case noSpace(missing: Int64)
        case damaged
        case refused
    }

    /// The file comes from the publisher of whisper.cpp.
    static let whisper = Source(
        url: URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin")!,
        size: 574_041_195,
        sha256: "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2")

    /// Left free on the disk, for the Mac to work.
    private static let reserve: Int64 = 300_000_000

    var source = Self.whisper
    var destination = AppPaths.model
    var configuration = URLSessionConfiguration.default
    var retryDelay: Duration = .seconds(3)
    var freeSpace: @Sendable (URL) -> Int64? = {
        try? $0.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
    }

    var isDone: Bool { FileManager.default.fileExists(atPath: destination.path) }
    private var partial: URL { destination.appendingPathExtension("part") }
    private var received: Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: partial.path))?[.size] as? Int64) ?? 0
    }

    /// Keeps trying while the problem is the connection. Throws a `Failure` when only the user can do something about it.
    @concurrent
    func run(onProgress: @escaping @Sendable (DownloadProgress) -> Void) async throws {
        let folder = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: partial.path) { try Data().write(to: partial) }

        while received < source.size {
            let missing = source.size - received + Self.reserve - (freeSpace(folder) ?? .max)
            guard missing <= 0 else { throw Failure.noSpace(missing: missing) }
            do {
                try await receive(onProgress)
            } catch let error as URLError where error.code != .cancelled {
                onProgress(DownloadProgress(received: received, total: source.size, isWaiting: true))
                try await Task.sleep(for: retryDelay)
            }
        }
        guard try digest() == source.sha256 else {
            try FileManager.default.removeItem(at: partial)
            throw Failure.damaged
        }
        try FileManager.default.moveItem(at: partial, to: destination)
    }

    /// One request, for what is still missing.
    private func receive(_ onProgress: @escaping @Sendable (DownloadProgress) -> Void) async throws {
        var request = URLRequest(url: source.url)
        request.setValue("bytes=\(received)-", forHTTPHeaderField: "Range")
        let receiver = try Receiver(file: partial, total: source.size, onProgress: onProgress)
        let session = URLSession(configuration: configuration, delegate: receiver, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: request)
        try await withTaskCancellationHandler {
            try await receiver.run(task)
        } onCancel: {
            task.cancel()
        }
    }

    private func digest() throws -> String {
        let file = try FileHandle(forReadingFrom: partial)
        defer { try? file.close() }
        var hash = SHA256()
        while let piece = try file.read(upToCount: 8_000_000), !piece.isEmpty { hash.update(data: piece) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Adds the answer to one request to the end of a file. URLSession calls it from one queue, one call at a time.
private final class Receiver: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private static let reportInterval: TimeInterval = 0.25

    private let file: FileHandle
    private let total: Int64
    private let onProgress: @Sendable (DownloadProgress) -> Void
    private var received: Int64
    private var start: (date: Date, received: Int64)
    private var lastReport = Date.distantPast
    private var failure: (any Error)?
    private var continuation: CheckedContinuation<Void, any Error>?

    init(file url: URL, total: Int64, onProgress: @escaping @Sendable (DownloadProgress) -> Void) throws {
        file = try FileHandle(forWritingTo: url)
        received = Int64(try file.seekToEnd())
        start = (.now, received)
        self.total = total
        self.onProgress = onProgress
    }

    func run(_ task: URLSessionDataTask) async throws {
        try await withCheckedThrowingContinuation {
            continuation = $0
            task.resume()
        }
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 206:
            completionHandler(.allow)
        case 200:
            // The server sends it all again.
            received = 0
            start = (.now, 0)
            try? file.truncate(atOffset: 0)
            completionHandler(.allow)
        case 429, 500...:
            // Busy: worth another try, like a lost connection.
            failure = URLError(.badServerResponse)
            completionHandler(.cancel)
        default:
            failure = ModelDownload.Failure.refused
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        do {
            try file.write(contentsOf: data)
        } catch {
            failure = ModelDownload.Failure.noSpace(missing: total - received)
            dataTask.cancel()
            return
        }
        received += Int64(data.count)
        guard Date.now.timeIntervalSince(lastReport) >= Self.reportInterval else { return }
        lastReport = .now
        let elapsed = lastReport.timeIntervalSince(start.date)
        let pace = Double(received - start.received) / elapsed
        // The first seconds say little about the pace.
        let secondsLeft = elapsed > 2 && pace > 0 ? Double(total - received) / pace : nil
        onProgress(DownloadProgress(received: received, total: total, secondsLeft: secondsLeft))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        try? file.close()
        if let error = failure ?? error { continuation?.resume(throwing: error) } else { continuation?.resume() }
        continuation = nil
    }
}
