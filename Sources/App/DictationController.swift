import AppKit
import AVFoundation
import os

@MainActor
protocol PillShowing {
    func show(model: PillModel, on screen: NSScreen)
    func hide()
}

extension PillPanel: PillShowing {}

/// Runs a dictation from the first tap to the pasted text. Only one runs at a time.
@MainActor
final class DictationController {
    private struct Session {
        let id = UUID()
        let file: URL
        let chunks: AsyncStream<[Float]>.Continuation
        /// Keeps macOS from slowing the app down (App Nap) while it has no window in front.
        let activity: any NSObjectProtocol
        /// nil for an old recording, which is read at once.
        var transcript: RunningTranscript?
        var tracker = SilenceTracker()
    }

    private enum State {
        case idle
        case recording(Session)
        case transcribing(Session)

        var session: Session? {
            switch self {
            case .idle: nil
            case .recording(let session), .transcribing(let session): session
            }
        }
    }

    /// What ended a recording, for the log.
    private enum Ending: String { case tap, button, menu, silence }

    /// The beep plays before the Mac goes silent.
    private static let beepLength: Duration = .milliseconds(150)
    private static let messageDuration: Duration = .seconds(2)
    private static let log = Logger(subsystem: "tech.tyna.ditado", category: "dictation")

    private let model: AppModel
    private let recorder: any AudioRecording
    private let detector: any SpeechDetecting
    private let whisper: any Transcribing
    private let paster: Paster
    private let history: HistoryStore
    private let dictionary: DictionaryStore
    private let recovery: RecoveryFolder
    private let beep: () -> Void
    private let outputMute: OutputMute

    private let pill = PillModel()
    private let panel: any PillShowing
    private let isMicrophoneAllowed: () -> Bool
    private let isScreenLocked: () -> Bool
    private var closing: Task<Void, Never>?
    private var transcribing: Task<Void, Never>?
    private var state: State = .idle {
        didSet { stateChanged(from: oldValue) }
    }

    /// Told when the pill starts and stops taking Esc.
    var onEscapeNeeded: (Bool) -> Void = { _ in }
    /// Told when the user wants to dictate and a permission or the model is missing.
    var onSetupNeeded: () -> Void = {}
    private(set) var lastUse = Date.distantPast

    init(
        model: AppModel,
        recorder: any AudioRecording,
        detector: any SpeechDetecting,
        whisper: any Transcribing,
        paster: Paster,
        history: HistoryStore,
        dictionary: DictionaryStore,
        recovery: RecoveryFolder = RecoveryFolder(),
        beep: @escaping () -> Void,
        outputMute: OutputMute,
        panel: any PillShowing = PillPanel(),
        isMicrophoneAllowed: @escaping () -> Bool = { Permission.microphone.isGranted },
        isScreenLocked: @escaping () -> Bool = {
            (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
        }
    ) {
        self.model = model
        self.recorder = recorder
        self.detector = detector
        self.whisper = whisper
        self.paster = paster
        self.history = history
        self.dictionary = dictionary
        self.recovery = recovery
        self.beep = beep
        self.outputMute = outputMute
        self.panel = panel
        self.isMicrophoneAllowed = isMicrophoneAllowed
        self.isScreenLocked = isScreenLocked
        pill.onCancel = { [weak self] in self?.cancel() }
        pill.onConfirm = { [weak self] in self?.finish(by: .button) }
        recovery.prune()
        try? history.prune()
        refreshModel()
    }

    // MARK: - Commands

    /// Two taps start, one ends. Returns whether the taps did something.
    func handleTaps(_ count: Int) -> Bool {
        switch state {
        case .idle where count >= 2: start()
        case .recording: finish(by: .tap)
        default: return false
        }
        return true
    }

    func toggle() {
        switch state {
        case .idle: start()
        case .recording: finish(by: .menu)
        case .transcribing: break
        }
    }

    func cancel() {
        switch state {
        case .idle:
            return
        case .recording(let session):
            _ = recorder.stop()
            outputMute.restore()
            session.transcript?.cancel()
            recovery.delete(session.file)
        case .transcribing(let session):
            transcribing?.cancel()
            session.transcript?.cancel()
            recovery.delete(session.file)
        }
        state = .idle
        closePill()
    }

    /// Transcribes the newest audio left by a crash or a failure, and copies its text.
    func recoverAudio() {
        guard case .idle = state, let file = recovery.files().first else { return }
        guard let samples = try? AudioRecorder.samples(inRecoveryFile: file), !samples.isEmpty else {
            recovery.delete(file)
            refreshModel()
            showMessage(model.strings.unreadableAudio)
            return
        }
        let session = Session(file: file, chunks: AsyncStream.makeStream().continuation, activity: beginActivity())
        openPill(.transcribing)
        transcribe(for: session) { [whisper, dictionary, model] in
            try await whisper.transcribe(samples, terms: dictionary.terms, language: model.speechLanguage.code)
        } deliver: { [paster, model] text in
            paster.copy(text)
            return model.strings.recovered
        }
    }

    // MARK: - Recording

    private func start() {
        // A locked screen hides the other keys from the apps, but not right ⌘ alone.
        guard !isScreenLocked() else { return }
        guard isMicrophoneAllowed(), model.hasModel else {
            onSetupNeeded()
            return
        }

        dictionary.refresh()
        let (stream, chunks) = AsyncStream<[Float]>.makeStream()
        do {
            let file = try recovery.newFile()
            try recorder.start(microphoneID: model.selectedMicrophoneID, recoveryFile: file) { chunks.yield($0) }
            let transcript = RunningTranscript(
                detector: detector, whisper: whisper, terms: { [dictionary] in dictionary.terms },
                language: model.speechLanguage.code,
                onText: model.options.showsLiveText ? { [weak self] in self?.showLiveText($0) } : nil)
            let session = Session(file: file, chunks: chunks, activity: beginActivity(), transcript: transcript)
            state = .recording(session)
            refreshModel()
            openPill(.recording)
            if model.options.beeps { beep() }
            if model.options.mutesMac { outputMute.mute(after: model.options.beeps ? Self.beepLength : .zero) }
            Task { await listen(to: stream, for: transcript, id: session.id) }
        } catch {
            Self.log.error("recording did not start: \(error)")
            showMessage(error as? VoiceError == .noInputDevice ? model.strings.noMicrophone : model.strings.microphoneFailed)
        }
    }

    /// Moves the bars, feeds the transcript and watches for the silence that ends the dictation.
    private func listen(to stream: AsyncStream<[Float]>, for transcript: RunningTranscript, id: UUID) async {
        await detector.reset()
        for await chunk in stream {
            guard case .recording(let session) = state, session.id == id else { return }
            pill.level = AudioLevel.level(of: chunk)
            guard let heard = await transcript.add(chunk) else { continue }

            guard case .recording(var session) = state, session.id == id else { return }
            let verdict = session.tracker.advance(by: heard.duration, hasSpeech: heard.hasSpeech)
            switch verdict {
            case .keepRecording: state = .recording(session)
            case .finish: finish(by: .silence)
            case .giveUp: cancel()
            }
        }
    }

    private func finish(by ending: Ending) {
        guard case .recording(let session) = state else { return }
        Self.log.notice("recording ended by \(ending.rawValue, privacy: .public)")
        let end = ContinuousClock.now
        // Ten seconds of silence may be the user thinking: the text waits for them to send it.
        let pressesReturn = model.options.pressesReturn && ending != .silence
        let samples = recorder.stop()
        outputMute.restore()
        pill.phase = .transcribing
        transcribe(for: session) {
            try await session.transcript?.finish(samples) ?? ""
        } deliver: { [paster, model] text in
            let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "no app"
            let outcome = paster.paste(text, pressingReturn: pressesReturn)
            let wait = (ContinuousClock.now - end) / .seconds(1)
            Self.log.notice("text \(outcome.rawValue, privacy: .public) after \(wait, format: .fixed(precision: 2)) s with \(app, privacy: .public) in front")
            return outcome == .pasted ? nil : model.strings.copied
        }
    }

    private func showLiveText(_ text: LiveText) {
        let swaps = dictionary.replacements
        pill.liveText = LiveText(sure: swaps.apply(to: text.sure), unsure: swaps.apply(to: text.unsure))
    }

    // MARK: - Transcription

    /// `deliver` hands the text over and returns a message for the pill, or nil to just close it.
    private func transcribe(
        for session: Session, _ read: @escaping () async throws -> String, deliver: @escaping (String) -> String?
    ) {
        state = .transcribing(session)
        transcribing = Task {
            let result: Result<String, any Error>
            do { result = .success(dictionary.replacements.apply(to: try await read())) } catch { result = .failure(error) }
            guard case .transcribing(let current) = state, current.id == session.id else { return }
            // Before `deliver`: it closes the Esc filter, which destroys the keys still inside it, our own ⌘V included.
            state = .idle

            var message: String?
            switch result {
            case .success(let text) where text.isEmpty:
                // The detector heard someone but Whisper wrote nothing: keep the audio.
                if !session.tracker.heardSpeech { recovery.delete(session.file) }
                message = model.strings.nothingHeard
            case .success(let text):
                do {
                    try history.add(text)
                    recovery.delete(session.file)
                } catch {
                    Self.log.error("history not saved: \(error)")
                }
                message = deliver(text)
            case .failure(let error):
                Self.log.error("transcription failed: \(error)")
                message = model.strings.transcriptionFailed
            }
            refreshModel()
            if let message { showMessage(message) } else { closePill() }
            await refreshIgnoredTerms()
        }
    }

    func refreshIgnoredTerms() async {
        let terms = dictionary.terms
        model.ignoredTermCount = terms.count - (await whisper.fittingTerms(terms))
    }

    // MARK: - Pill

    private func openPill(_ phase: PillModel.Phase) {
        closing?.cancel()
        pill.level = 0
        pill.liveText = LiveText()
        pill.strings = model.strings
        pill.phase = phase
        if let screen = NSScreen.focused { panel.show(model: pill, on: screen) }
    }

    private func closePill() {
        closing?.cancel()
        panel.hide()
    }

    private func showMessage(_ text: String) {
        openPill(.message(text))
        closing = Task {
            try? await Task.sleep(for: Self.messageDuration)
            if !Task.isCancelled { panel.hide() }
        }
    }

    // MARK: - State

    /// Releases what the previous state held and tells the rest of the app.
    private func stateChanged(from old: State) {
        if case .recording = state { return }
        old.session?.chunks.finish()
        if case .idle = state, let ended = old.session {
            ProcessInfo.processInfo.endActivity(ended.activity)
            lastUse = .now
        }
        refreshModel()
    }

    private func beginActivity() -> any NSObjectProtocol {
        ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Ditado em andamento")
    }

    private func refreshModel() {
        if case .idle = state { model.isDictating = false } else { model.isDictating = true }
        model.recentHistory = history.recent
        onEscapeNeeded(model.isDictating)
        model.hasRecoverableAudio = !model.isDictating && !recovery.files().isEmpty
    }
}
