import CryptoKit
import Foundation
import Synchronization
import Testing

struct ModelDownloadTests {
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private let content = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
    private let url = URL(string: "https://\(UUID().uuidString).test/model.bin")!

    private func makeDownload(sha256: String? = nil, freeSpace: Int64? = nil) -> ModelDownload {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeServer.self]
        let hash = SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined()
        return ModelDownload(
            source: .init(url: url, size: Int64(content.count), sha256: sha256 ?? hash),
            destination: folder.appending(path: "model.bin"), configuration: configuration, retryDelay: .milliseconds(5),
            freeSpace: { _ in freeSpace })
    }

    @Test func arrivesWhole() async throws {
        FakeServer.serve(content, at: url)
        let download = makeDownload()
        #expect(!download.isDone)
        try await download.run { _ in }
        #expect(download.isDone)
        #expect(try Data(contentsOf: download.destination) == content)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["model.bin"])
    }

    @Test func goesOnFromWhereTheConnectionWasLost() async throws {
        FakeServer.serve(content, at: url, failures: [120_000, 50_000])
        let waits = Mutex(0)
        let download = makeDownload()
        try await download.run { progress in if progress.isWaiting { waits.withLock { $0 += 1 } } }
        #expect(try Data(contentsOf: download.destination) == content)
        #expect(FakeServer.offsets(at: url) == [0, 120_000, 170_000])
        #expect(waits.withLock { $0 } == 2)
    }

    @Test func goesOnFromWhatAClosedAppLeft() async throws {
        FakeServer.serve(content, at: url)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try content.prefix(200_000).write(to: folder.appending(path: "model.bin.part"))
        let download = makeDownload()
        try await download.run { _ in }
        #expect(FakeServer.offsets(at: url) == [200_000])
        #expect(try Data(contentsOf: download.destination) == content)
    }

    @Test func aServerThatCantResumeStartsOver() async throws {
        FakeServer.serve(content, at: url, failures: [120_000], resumes: false)
        let download = makeDownload()
        try await download.run { _ in }
        #expect(try Data(contentsOf: download.destination) == content)
    }

    @Test func aDamagedFileIsThrownAway() async throws {
        FakeServer.serve(content, at: url)
        let download = makeDownload(sha256: "0000")
        await #expect(throws: ModelDownload.Failure.damaged) { try await download.run { _ in } }
        #expect(!download.isDone)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func aFullDiskIsToldBeforeDownloading() async throws {
        FakeServer.serve(content, at: url)
        let download = makeDownload(freeSpace: 100_000_000)
        await #expect(throws: ModelDownload.Failure.noSpace(missing: 200_300_000)) { try await download.run { _ in } }
        #expect(FakeServer.offsets(at: url).isEmpty)
    }

    @Test func aRefusalIsNotTriedAgain() async throws {
        FakeServer.serve(content, at: url, status: 404)
        await #expect(throws: ModelDownload.Failure.refused) { try await makeDownload().run { _ in } }
        #expect(FakeServer.offsets(at: url) == [0])
    }
}

@MainActor
struct UpdaterTests {
    @Test(arguments: [nil, ""])
    func aCopyWithoutAnAddressNeverUpdates(feed: String?) {
        #expect(Updater(feed: feed) { true } == nil)
    }

    @Test func theUpdateWaitsUntilNobodyNeedsTheApp() async throws {
        var isIdle = false, installs = 0
        let updater = try #require(Updater(feed: "https://example.com/appcast.xml") { isIdle })
        let waiting = updater.whenIdle(checkingEvery: .milliseconds(10)) { installs += 1 }
        try await Task.sleep(for: .milliseconds(60))
        #expect(installs == 0)
        isIdle = true
        await waiting.value
        #expect(installs == 1)
    }
}

/// Answers as a web server that can lose the connection on the way.
private final class FakeServer: URLProtocol, @unchecked Sendable {
    private struct Site {
        let content: Data
        /// How many bytes each of the first answers sends before the connection is lost.
        var failures: [Int]
        let resumes: Bool
        let status: Int?
        var offsets: [Int] = []
    }

    private static let sites = Mutex<[URL: Site]>([:])

    static func serve(_ content: Data, at url: URL, failures: [Int] = [], resumes: Bool = true, status: Int? = nil) {
        sites.withLock { $0[url] = Site(content: content, failures: failures, resumes: resumes, status: status) }
    }

    /// Where each request asked to begin.
    static func offsets(at url: URL) -> [Int] { sites.withLock { $0[url]?.offsets ?? [] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let asked = Int(request.value(forHTTPHeaderField: "Range")?.dropFirst("bytes=".count).dropLast() ?? "") ?? 0
        let (site, failure) = Self.sites.withLock { sites -> (Site, Int?) in
            sites[url]!.offsets.append(asked)
            let failure = sites[url]!.failures.isEmpty ? nil : sites[url]!.failures.removeFirst()
            return (sites[url]!, failure)
        }
        let status = site.status ?? (site.resumes ? 206 : 200)
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        guard status < 300 else { return client!.urlProtocolDidFinishLoading(self) }
        let rest = site.content.dropFirst(site.resumes ? asked : 0)
        client?.urlProtocol(self, didLoad: Data(rest.prefix(failure ?? rest.count)))
        if failure != nil {
            // URLSession drops what it has not handed over yet when an error comes right behind it.
            Thread.sleep(forTimeInterval: 0.05)
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
        } else {
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}
