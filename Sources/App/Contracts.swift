import Foundation
import Observation

// The types the modules share. Voice/ implements the protocols, Interface/ draws the models,
// and DictationController connects them.

// MARK: - Voice

/// All audio inside the app is 16 kHz mono Float32, what Whisper and the voice detector expect.
enum AudioFormat {
    static let sampleRate = 16_000
    /// The voice detector judges this many samples at a time: 32 ms.
    static let speechFrame = 512

    static func samples(in seconds: TimeInterval) -> Int { Int(seconds * TimeInterval(sampleRate)) }
}

enum VoiceError: Error, Equatable {
    case noInputDevice
    case captureFailed
    case modelMissing
    case modelLoadFailed
    case transcriptionFailed
}

struct Microphone: Identifiable, Hashable, Sendable {
    /// Core Audio's persistent device UID.
    let id: String
    let name: String
}

protocol AudioRecording: Sendable {
    /// Starts capturing from the microphone with this UID, or the system default when nil or missing.
    /// Samples also go to `recoveryFile` as they arrive, so a crash loses nothing.
    /// When the device disappears, capture goes on with the default one and keeps what it already has.
    /// `onSamples` receives consecutive chunks, off the main thread.
    func start(microphoneID: String?, recoveryFile: URL, onSamples: @escaping @Sendable ([Float]) -> Void) throws
    /// Stops and returns everything captured since `start`.
    func stop() -> [Float]
}

protocol SpeechDetecting: Sendable {
    /// Forgets the previous recording.
    func reset() async
    /// Takes the next chunk of the recording, a whole number of frames unless it is the last one,
    /// and returns how likely someone speaks in each frame, from 0 to 1.
    func speechProbabilities(_ samples: [Float]) async -> [Float]
}

/// The language the user dictates in.
enum SpeechLanguage: String, CaseIterable, Identifiable, Sendable {
    case portuguese = "pt"
    case english = "en"
    /// Whisper finds out, once in each dictation.
    case detected = "auto"

    var id: Self { self }
    /// Whisper's name for it, or nil to find out.
    var code: String? { self == .detected ? nil : rawValue }

    /// The Mac's, when it lists only one. Someone who uses the Mac in English may well dictate in Portuguese.
    static func preferred(among identifiers: [String] = Locale.preferredLanguages) -> SpeechLanguage {
        let codes = Set(identifiers.compactMap { Locale(identifier: $0).language.languageCode?.identifier })
        return codes.count == 1 ? codes.first.flatMap(SpeechLanguage.init) ?? .detected : .detected
    }
}

/// What was said in a stretch of sound.
struct Transcription: Equatable, Sendable {
    var segments: [SpokenSegment] = []
    /// The language it was read in, by Whisper's name.
    var language: String?
}

/// A stretch of a transcription, as Whisper splits it.
struct SpokenSegment: Equatable, Sendable {
    /// Starts with a space when a word does, so segments join as they are.
    var text: String
    /// In seconds from the start of the audio it was read from.
    var end: TimeInterval
}

protocol Transcribing: Sendable {
    /// Loads the model and warms it up; the model then stays in memory.
    func load() async throws
    /// Returns what was said, or nothing when nobody spoke. Stops soon when its task is cancelled.
    /// `terms` are names Whisper should prefer, most important first; the ones beyond its limit are left out.
    /// `previous` is the text said just before, which keeps the punctuation going.
    /// `language` is Whisper's name for what is spoken; nil finds out, which takes 0.5 s more.
    /// A preview takes half the time and gets more words wrong: only to show, never to paste.
    func transcribe(
        _ samples: [Float], terms: [String], after previous: String, language: String?, isPreview: Bool
    ) async throws -> Transcription
    /// How many of `terms`, from the first, fit in Whisper's prompt.
    func fittingTerms(_ terms: [String]) async -> Int
}

extension Transcribing {
    /// The whole trimmed text of a recording, read at once.
    func transcribe(_ samples: [Float], terms: [String], language: String?) async throws -> String {
        try await transcribe(samples, terms: terms, after: "", language: language, isPreview: false).segments.text
    }
}

extension Sequence<SpokenSegment> {
    var text: String { map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines) }
}

// MARK: - Interface

@MainActor @Observable
final class PillModel {
    enum Phase: Equatable {
        case recording
        case transcribing
        /// A short notice, such as "Nada foi ouvido"; the controller closes the pill after it.
        case message(String)
    }

    var phase: Phase = .recording
    var strings = Strings(language: .preferred())
    /// What was said so far; empty when the user doesn't want to see it.
    var liveText = LiveText()
    /// Voice level from 0 to 1, updated about 20 times a second.
    var level: Float = 0
    @ObservationIgnored var onCancel: () -> Void = {}
    @ObservationIgnored var onConfirm: () -> Void = {}
}

/// The words shown while the user speaks: the ones read in full, then a quick preview of the newest ones.
struct LiveText: Equatable {
    var sure = ""
    var unsure = ""
    var isEmpty: Bool { sure.isEmpty && unsure.isEmpty }
}

struct HistoryEntry: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let date: Date
    let text: String
}

enum Permission: CaseIterable, Identifiable, Sendable {
    case microphone, inputMonitoring, accessibility
    var id: Self { self }
}

/// What the user turns on and off in the menu.
struct Options: Equatable {
    var showsLiveText = true
    var beeps = true
    var mutesMac = true
    /// Off until asked for: Return sends the message in most apps.
    var pressesReturn = false
}

/// What the menu and the permissions window show, and the actions they trigger.
@MainActor @Observable
final class AppModel {
    enum Engine: Equatable {
        case downloading(DownloadProgress)
        case downloadFailed(ModelDownload.Failure)
        case loading, ready, failed
    }

    var engine: Engine = .loading
    var hasModel: Bool {
        switch engine {
        case .downloading, .downloadFailed: false
        case .loading, .ready, .failed: true
        }
    }
    var isDictating = false
    var missingPermissions: Set<Permission> = []
    /// Newest first, at most 10.
    var recentHistory: [HistoryEntry] = []
    var microphones: [Microphone] = []
    /// nil follows the system default.
    var selectedMicrophoneID: String?
    var opensAtLogin = false
    var options = Options()
    /// nil follows macOS.
    var language: Language?
    var strings: Strings { Strings(language: language ?? .preferred()) }
    var speechLanguage: SpeechLanguage = .preferred()
    /// False in the copies built without an address for updates.
    var canUpdate = false
    var hasRecoverableAudio = false
    /// How many dictionary terms Whisper ignores because the list is too long.
    var ignoredTermCount = 0

    @ObservationIgnored var actions = Actions()

    struct Actions {
        var toggleDictation: @MainActor () -> Void = {}
        var copy: @MainActor (HistoryEntry) -> Void = { _ in }
        var selectMicrophone: @MainActor (String?) -> Void = { _ in }
        var setOpensAtLogin: @MainActor (Bool) -> Void = { _ in }
        var setOptions: @MainActor (Options) -> Void = { _ in }
        var setLanguage: @MainActor (Language?) -> Void = { _ in }
        var setSpeechLanguage: @MainActor (SpeechLanguage) -> Void = { _ in }
        var editDictionary: @MainActor () -> Void = {}
        var recoverAudio: @MainActor () -> Void = {}
        var grant: @MainActor (Permission) -> Void = { _ in }
        var prepareModel: @MainActor () -> Void = {}
        var showSetup: @MainActor () -> Void = {}
        var checkForUpdates: @MainActor () -> Void = {}
        var showAbout: @MainActor () -> Void = {}
        var quit: @MainActor () -> Void = {}
    }
}
