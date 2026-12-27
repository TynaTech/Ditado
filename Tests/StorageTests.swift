import Foundation
import Testing

@MainActor
struct StorageTests {
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)

    @Test func historyDropsOldEntriesAndSurvivesARestart() throws {
        let file = folder.appending(path: "history.json")
        let store = HistoryStore(file: file)
        let now = Date.now
        try store.add("velho", at: now.addingTimeInterval(-HistoryStore.lifetime - 60))
        try store.add("recente", at: now.addingTimeInterval(-3600))
        for number in 1...12 { try store.add("texto \(number)", at: now) }

        let reopened = HistoryStore(file: file)
        #expect(reopened.entries.count == 13)
        #expect(reopened.recent.count == 10)
        #expect(reopened.recent.first?.text == "texto 12")
        #expect(!reopened.entries.contains { $0.text == "velho" })
    }

    @Test func dictionaryIgnoresCommentsBlanksAndRepeats() {
        #expect(DictionaryStore.parse("# nota\nTyna Hub\n\n  Grafana \r\nTyna Hub\n").terms == ["Tyna Hub", "Grafana"])
    }

    @Test func aLocalDictionaryIsItsOwnCopy() async throws {
        let file = folder.appending(path: "dicionario.txt")
        let store = DictionaryStore(file: file, localCopy: file)
        try "Postgres\n".write(to: store.fileForEditing(header: ""), atomically: true, encoding: .utf8)
        await store.refresh().value
        #expect(store.terms == ["Postgres"])
    }

    /// Or macOS would ask whoever has Dropbox for access to it.
    @Test func withoutTheSettingTheDictionaryIsLocal() {
        #expect(AppPaths.dictionary == AppPaths.localDictionary)
    }

    @Test func dictionaryTellsTermsFromSwaps() {
        let (terms, replacements) = DictionaryStore.parse("Grafana\ncloud code = Claude Code\n= nada\nnada =\n")
        #expect(terms == ["Grafana"])
        #expect(replacements == Replacements(["cloud code = Claude Code"]))
    }

    @Test func dictionaryUsesTheLocalCopyWhenDropboxIsGone() async throws {
        let file = folder.appending(path: "Dropbox/dicionario.txt")
        let copy = folder.appending(path: "copy.txt")
        let store = DictionaryStore(file: file, localCopy: copy)
        let created = try store.fileForEditing(header: "# início\n")
        try "Postgres\n".write(to: created, atomically: true, encoding: .utf8)
        await store.refresh().value
        #expect(store.terms == ["Postgres"])

        try FileManager.default.removeItem(at: file)
        let offline = DictionaryStore(file: file, localCopy: copy)
        await offline.refresh().value
        #expect(offline.terms == ["Postgres"])
    }
}

struct ReplacementsTests {
    private let swaps = Replacements([
        "cloud code = Claude Code", "git hub = GitHub", "github = GitHub", "git hub app = o app GitHub", "sao = São"])

    @Test(arguments: [
        ("Abre o Cloud Code.", "Abre o Claude Code."),
        ("CLOUD-CODE, por favor", "Claude Code, por favor"),
        ("no Git Hub e no github", "no GitHub e no GitHub"),
        ("o git hub app caiu", "o o app GitHub caiu"),
        ("em são Paulo", "em São Paulo"),
    ])
    func swapsWholeWords(said: String, expected: String) {
        #expect(swaps.apply(to: said) == expected)
    }

    @Test(arguments: ["cloud codes", "cloud. Code", "git, hub", "sãos", ""])
    func leavesTheRestAlone(text: String) {
        #expect(swaps.apply(to: text) == text)
    }
}

@MainActor
struct OutputMuteTests {
    private let output = FakeOutput()
    private let defaults = UserDefaults(suiteName: "ditado-\(UUID().uuidString)")!

    private func muteAndWait() async throws -> OutputMute {
        let mute = OutputMute(output: output, defaults: defaults)
        mute.mute(after: .zero)
        try await Task.sleep(for: .milliseconds(50))
        return mute
    }

    @Test func givesTheSoundBack() async throws {
        let mute = try await muteAndWait()
        #expect(output.isSilent)
        mute.restore()
        #expect(!output.isSilent)
    }

    @Test func givesTheSoundBackAfterACrash() async throws {
        _ = try await muteAndWait()
        #expect(output.isSilent)
        _ = OutputMute(output: output, defaults: defaults)
        #expect(!output.isSilent)
    }

    @Test func leavesACallAlone() async throws {
        output.isMicrophoneUsedByOthers = true
        _ = try await muteAndWait()
        #expect(!output.isSilent)
    }

    @Test func leavesASilentMacSilent() async throws {
        output.isSilent = true
        try await muteAndWait().restore()
        #expect(output.isSilent)
    }

    @Test func aQuickEndNeverMutes() async throws {
        let mute = OutputMute(output: output, defaults: defaults)
        mute.mute(after: .milliseconds(50))
        mute.restore()
        try await Task.sleep(for: .milliseconds(100))
        #expect(!output.isSilent)
    }
}

struct SilenceTrackerTests {
    @Test func finishesTenSecondsAfterTheLastWord() {
        var tracker = SilenceTracker()
        #expect(tracker.advance(by: 9.5, hasSpeech: false) == .keepRecording)
        #expect(tracker.advance(by: 0.5, hasSpeech: true) == .keepRecording)
        #expect(tracker.advance(by: 9.5, hasSpeech: false) == .keepRecording)
        #expect(tracker.advance(by: 0.5, hasSpeech: false) == .finish)
    }

    @Test func givesUpWhenNobodySpeaks() {
        var tracker = SilenceTracker()
        #expect(tracker.advance(by: 10, hasSpeech: false) == .giveUp)
    }
}
