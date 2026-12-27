import AppKit
import Synchronization
import Testing

@MainActor
struct DictationControllerTests {
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private let model = AppModel()
    private let recorder = FakeRecorder()
    private let whisper = FakeWhisper()
    private let pasteboard = NSPasteboard.withUniqueName()
    private let panel = FakePanel()
    private let output = FakeOutput()
    private let screen = FakeScreen()
    private let history: HistoryStore
    private let recovery: RecoveryFolder
    private let controller: DictationController

    init() {
        history = HistoryStore(file: folder.appending(path: "history.json"))
        recovery = RecoveryFolder(url: folder.appending(path: "Recordings"))
        controller = DictationController(
            model: model,
            recorder: recorder,
            detector: FakeDetector(),
            whisper: whisper,
            paster: Paster(
                pasteboard: pasteboard, canPaste: { true }, frontmostApp: { 1 },
                sendPaste: { [panel] in panel.pastes += 1 }, sendReturn: { [panel] in panel.returns += 1 }),
            history: history,
            dictionary: DictionaryStore(file: folder.appending(path: "d.txt"), localCopy: folder.appending(path: "c.txt")),
            recovery: recovery,
            beep: { [output] in output.beeps += 1 },
            outputMute: OutputMute(output: output, defaults: UserDefaults(suiteName: "ditado-\(UUID().uuidString)")!),
            panel: panel,
            isMicrophoneAllowed: { true },
            isScreenLocked: { [screen] in screen.isLocked }
        )
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(condition())
    }

    @Test func twoTapsStartAndOnePastes() async throws {
        #expect(!controller.handleTaps(1))
        #expect(controller.handleTaps(2))
        #expect(model.isDictating)
        #expect(panel.isVisible)
        #expect(controller.handleTaps(1))
        try await wait { !model.isDictating }
        #expect(panel.pastes == 1)
        #expect(pasteboard.string(forType: .string) == "texto")
        #expect(history.recent.first?.text == "texto")
        #expect(recovery.files().isEmpty)
        #expect(!panel.isVisible)
    }

    @Test func cancelWhileTranscribingPastesNothing() async throws {
        whisper.delay = .milliseconds(200)
        _ = controller.handleTaps(2)
        _ = controller.handleTaps(1)
        controller.cancel()
        #expect(!model.isDictating)
        try await Task.sleep(for: .milliseconds(400))
        #expect(panel.pastes == 0)
        #expect(history.entries.isEmpty)
        #expect(recovery.files().isEmpty)
    }

    @Test func failureKeepsTheAudio() async throws {
        whisper.fails = true
        _ = controller.handleTaps(2)
        _ = controller.handleTaps(1)
        try await wait { !model.isDictating }
        #expect(panel.pastes == 0)
        #expect(recovery.files().count == 1)
        #expect(model.hasRecoverableAudio)
    }

    @Test func tenSecondsOfSilenceAfterSpeechPastes() async throws {
        _ = controller.handleTaps(2)
        recorder.send(seconds: 1, value: 1)
        for _ in 0..<21 { recorder.send(seconds: 0.5, value: 0) }
        try await wait { panel.pastes == 1 }
    }

    @Test func tenSecondsWithoutSpeechJustCloses() async throws {
        _ = controller.handleTaps(2)
        for _ in 0..<21 { recorder.send(seconds: 0.5, value: 0) }
        try await wait { !model.isDictating }
        #expect(panel.pastes == 0)
        #expect(!panel.isVisible)
        #expect(recovery.files().isEmpty)
    }

    @Test func escapeIsCapturedOnlyWhileDictating() async throws {
        var captures: [Bool] = []
        controller.onEscapeNeeded = { captures.append($0) }
        _ = controller.handleTaps(2)
        #expect(captures.last == true)
        controller.cancel()
        #expect(captures.last == false)
    }

    /// Closing the Esc filter destroys a ⌘V still inside it, and then nothing is pasted anywhere.
    @Test func escapeIsReleasedBeforePasting() async throws {
        var pastesBeforeRelease: Int?
        controller.onEscapeNeeded = { [panel] captures in
            if !captures, pastesBeforeRelease == nil { pastesBeforeRelease = panel.pastes }
        }
        _ = controller.handleTaps(2)
        _ = controller.handleTaps(1)
        try await wait { panel.pastes == 1 }
        #expect(pastesBeforeRelease == 0)
    }

    @Test func liveTextShowsWhatWasSaid() async throws {
        _ = controller.handleTaps(2)
        recorder.send(seconds: 1, value: 1)
        recorder.send(seconds: 0.5, value: 0)
        try await wait { panel.pill?.liveText.sure == "texto" }
        #expect(model.isDictating)
    }

    @Test func swapsReachThePastedText() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "texto = Texto Certo".write(to: folder.appending(path: "d.txt"), atomically: true, encoding: .utf8)
        _ = controller.handleTaps(2)
        try await wait { FileManager.default.fileExists(atPath: folder.appending(path: "c.txt").path) }
        try await Task.sleep(for: .milliseconds(50))
        _ = controller.handleTaps(1)
        try await wait { panel.pastes == 1 }
        #expect(pasteboard.string(forType: .string) == "Texto Certo")
        #expect(history.recent.first?.text == "Texto Certo")
    }

    @Test func beepsAndSilencesTheMacWhileRecording() async throws {
        _ = controller.handleTaps(2)
        #expect(output.beeps == 1)
        try await wait { output.isSilent }
        _ = controller.handleTaps(1)
        #expect(!output.isSilent)
    }

    @Test func cancellingGivesTheSoundBack() async throws {
        _ = controller.handleTaps(2)
        try await wait { output.isSilent }
        controller.cancel()
        #expect(!output.isSilent)
    }

    @Test(arguments: [false, true])
    func returnIsPressedOnlyWhenTheOptionIsOn(isOn: Bool) async throws {
        model.options.pressesReturn = isOn
        _ = controller.handleTaps(2)
        _ = controller.handleTaps(1)
        try await wait { panel.pastes == 1 }
        try await Task.sleep(for: Paster.returnDelay * 2)
        #expect(panel.returns == (isOn ? 1 : 0))
    }

    @Test func silenceNeverPressesReturn() async throws {
        model.options.pressesReturn = true
        _ = controller.handleTaps(2)
        recorder.send(seconds: 1, value: 1)
        for _ in 0..<21 { recorder.send(seconds: 0.5, value: 0) }
        try await wait { panel.pastes == 1 }
        try await Task.sleep(for: Paster.returnDelay * 2)
        #expect(panel.returns == 0)
    }

    @Test func aLockedScreenStartsNothing() {
        screen.isLocked = true
        _ = controller.handleTaps(2)
        #expect(!model.isDictating)
        #expect(output.beeps == 0)
    }

    @Test func withoutTheModelTheSetupOpens() {
        var asked = 0
        controller.onSetupNeeded = { asked += 1 }
        model.engine = .downloading(DownloadProgress())
        _ = controller.handleTaps(2)
        #expect(asked == 1)
        #expect(!model.isDictating)
    }

    @Test func optionsTurnedOffDoNothing() async throws {
        model.options = Options(showsLiveText: false, beeps: false, mutesMac: false)
        _ = controller.handleTaps(2)
        recorder.send(seconds: 1, value: 1)
        recorder.send(seconds: 0.5, value: 0)
        try await Task.sleep(for: .milliseconds(300))
        #expect(output.beeps == 0)
        #expect(!output.isSilent)
        #expect(panel.pill?.liveText.isEmpty == true)
    }
}

@MainActor
private final class FakePanel: PillShowing {
    var isVisible = false
    var pastes = 0
    var returns = 0
    private(set) var pill: PillModel?
    func show(model: PillModel, on screen: NSScreen) {
        pill = model
        isVisible = true
    }
    func hide() { isVisible = false }
}

@MainActor
private final class FakeScreen {
    var isLocked = false
}

@MainActor
final class FakeOutput: SoundOutput {
    var beeps = 0
    var isSilent = false
    var canBeMuted = true
    var isMicrophoneUsedByOthers = false
    let currentDevice: String? = "speakers"
    func isMuted(_ device: String) -> Bool? { canBeMuted ? isSilent : nil }
    func setMuted(_ muted: Bool, _ device: String) { isSilent = muted }
}

private final class FakeRecorder: AudioRecording {
    private let onSamples = Mutex<(@Sendable ([Float]) -> Void)?>(nil)
    private let recorded = Mutex<[Float]>([])

    func start(microphoneID: String?, recoveryFile: URL, onSamples: @escaping @Sendable ([Float]) -> Void) throws {
        try Data([0]).write(to: recoveryFile)
        self.onSamples.withLock { $0 = onSamples }
    }

    func stop() -> [Float] { recorded.withLock { $0.isEmpty ? [0.5] : $0 } }

    func send(seconds: Double, value: Float) {
        let chunk = [Float](repeating: value, count: Int(seconds * Double(AudioFormat.sampleRate)))
        recorded.withLock { $0 += chunk }
        onSamples.withLock { $0 }?(chunk)
    }
}

/// How likely someone speaks in a frame is the value of its samples.
actor FakeDetector: SpeechDetecting {
    func reset() {}
    func speechProbabilities(_ samples: [Float]) -> [Float] {
        stride(from: 0, to: samples.count, by: AudioFormat.speechFrame).map { samples[$0] }
    }
}

@MainActor
private final class FakeWhisper: Transcribing {
    var delay: Duration = .zero
    var fails = false

    func load() async throws {}
    func transcribe(
        _ samples: [Float], terms: [String], after previous: String, language: String?, isPreview: Bool
    ) async throws -> Transcription {
        try await Task.sleep(for: delay)
        if fails { throw VoiceError.transcriptionFailed }
        return Transcription(segments: [SpokenSegment(text: " texto", end: 1)], language: language)
    }
    func fittingTerms(_ terms: [String]) async -> Int { terms.count }
}
