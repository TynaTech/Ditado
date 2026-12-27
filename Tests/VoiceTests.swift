import AVFoundation
import Testing

private let testModel = URL.homeDirectory.appending(path: ".cache/whisper-cpp/ggml-large-v3-turbo-q5_0.bin")

private let silence = [Float](repeating: 0, count: 4 * AudioFormat.sampleRate)

private let faintNoise: [Float] = {
    var generator = SeededGenerator(state: 7)
    return (0..<4 * AudioFormat.sampleRate).map { _ in Float.random(in: -0.003...0.003, using: &generator) }
}()

private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = (state ^ (state >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

private func speech(_ text: String, voice: String) throws -> [Float] {
    let folder = FileManager.default.temporaryDirectory.appending(path: "ditado-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appending(path: "speech.wav")
    let say = Process()
    say.executableURL = URL(filePath: "/usr/bin/say")
    say.arguments = ["-v", voice, "-o", url.path, "--data-format=LEI16@16000", text]
    try say.run()
    say.waitUntilExit()
    try #require(say.terminationStatus == 0)

    let file = try AVAudioFile(forReading: url)
    let buffer = try #require(
        AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
    try file.read(into: buffer)
    let channel = try #require(buffer.floatChannelData?[0])
    return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
}

/// Feeds the detector half-second chunks, as a recording does.
private func detectsSpeech(_ detector: SpeechDetector, in samples: [Float]) async -> Bool {
    await detector.reset()
    var timeline = SpeechTimeline()
    for start in stride(from: 0, to: samples.count, by: AudioFormat.sampleRate / 2) {
        let end = min(start + AudioFormat.sampleRate / 2, samples.count)
        timeline.append(await detector.speechProbabilities(Array(samples[start..<end])))
    }
    return timeline.speechEnd > 0
}

@Test func speechIsDetected() async throws {
    let detector = SpeechDetector()
    let samples = try speech("Bom dia, preciso marcar uma reunião para amanhã.", voice: "Luciana")
    #expect(await detectsSpeech(detector, in: samples))
}

@Test func silenceAndFaintNoiseAreNotSpeech() async {
    let detector = SpeechDetector()
    #expect(await detectsSpeech(detector, in: silence) == false)
    #expect(await detectsSpeech(detector, in: faintNoise) == false)
}

@Test func truncatedRecoveryFileIsStillRead() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "ditado-\(UUID().uuidString).wav")
    defer { try? FileManager.default.removeItem(at: url) }
    let samples = (0..<1000).map { Float($0) / 1000 }

    let file = try RecoveryFile(url: url)
    file.append(Array(samples[..<600]))
    file.append(Array(samples[600...]))
    // Not closed yet, as after a crash.
    #expect(try AudioRecorder.samples(inRecoveryFile: url) == samples)
    file.close()
    #expect(try AudioRecorder.samples(inRecoveryFile: url) == samples)
    #expect(try AVAudioFile(forReading: url).length == 1000)

    // Cut in the middle of a sample.
    let handle = try FileHandle(forWritingTo: url)
    try handle.truncate(atOffset: 44 + 500 * 4 + 2)
    try handle.close()
    #expect(try AudioRecorder.samples(inRecoveryFile: url) == Array(samples[..<500]))
}

@Test func audioLevelMapsDecibels() {
    func level(decibels: Float) -> Float {
        AudioLevel.level(of: [Float](repeating: pow(10, decibels / 20), count: 800))
    }
    #expect(AudioLevel.level(of: []) == 0)
    #expect(AudioLevel.level(of: silence) == 0)
    #expect(level(decibels: -60) == 0)
    #expect(abs(level(decibels: -50)) < 0.001)
    #expect(abs(level(decibels: -31) - 0.5) < 0.001)
    #expect(abs(level(decibels: -12) - 1) < 0.001)
    #expect(level(decibels: 0) == 1)
}

@Test func missingModelThrows() async {
    let engine = WhisperEngine(modelURL: URL(filePath: "/nonexistent/model.bin"))
    await #expect(throws: VoiceError.modelMissing) { try await engine.load() }
}

@Suite(.serialized, .enabled(if: FileManager.default.fileExists(atPath: testModel.path)))
struct TranscriptionTests {
    private static let engine = WhisperEngine(modelURL: testModel)

    @Test func portuguese() async throws {
        let samples = try speech("Bom dia, preciso marcar uma reunião para amanhã à tarde.", voice: "Luciana")
        let text = try await Self.engine.transcribe(samples, terms: [], language: "pt")
        #expect(text.localizedCaseInsensitiveContains("reunião"), "\(text)")
        #expect(text.localizedCaseInsensitiveContains("amanhã"), "\(text)")
    }

    @Test func englishStaysEnglish() async throws {
        let samples = try speech("Please send me the report before the meeting tomorrow morning.", voice: "Samantha")
        let text = try await Self.engine.transcribe(samples, terms: [], language: "pt")
        #expect(text.localizedCaseInsensitiveContains("report"), "\(text)")
        #expect(text.localizedCaseInsensitiveContains("meeting"), "\(text)")
    }

    @Test func termsAreSpelledAsGiven() async throws {
        let samples = try speech("Abre o Tyna Hub e cria um ticket para o cliente.", voice: "Luciana")
        let text = try await Self.engine.transcribe(samples, terms: ["Tyna Hub", "Grafana", "Kubernetes", "Postgres", "pull request", "deploy", "GitHub"], language: "pt")
        #expect(text.contains("Tyna Hub"), "\(text)")
    }

    @Test func longSpeechLosesNoSentence() async throws {
        let subjects = ["do orçamento", "do servidor", "do contrato", "da reunião", "do relatório", "da viagem",
                        "do telefone", "da impressora", "do calendário", "do pagamento", "da garagem", "do aeroporto"]
        let samples = try speech(
            subjects.map { "Agora eu quero falar um pouco \($0), porque isso ficou parado desde a semana passada." }
                .joined(separator: " "),
            voice: "Luciana")
        #expect(samples.count > 45 * AudioFormat.sampleRate)
        let whole = try await Self.engine.transcribe(samples, terms: ["Tyna Hub"], language: "pt")
        let inPieces = try await readWhileSpeaking(samples)
        for text in [whole, inPieces] {
            for subject in subjects {
                #expect(text.localizedCaseInsensitiveContains(subject), "\(subject) missing in: \(text)")
            }
            #expect(text.components(separatedBy: "Agora eu quero").count == subjects.count + 1, "\(text)")
        }
    }

    /// As in a dictation, but faster: each reading ends before more is said.
    @MainActor
    private func readWhileSpeaking(_ samples: [Float]) async throws -> String {
        let transcript = RunningTranscript(detector: SpeechDetector(), whisper: Self.engine, terms: { ["Tyna Hub"] }, language: "pt", onText: nil)
        for start in stride(from: 0, to: samples.count, by: AudioFormat.sampleRate / 10) {
            _ = await transcript.add(Array(samples[start..<min(start + AudioFormat.sampleRate / 10, samples.count)]))
            while transcript.isReading { try await Task.sleep(for: .milliseconds(5)) }
        }
        return try await transcript.finish(samples)
    }

    @Test(arguments: [
        ("Bom dia, preciso marcar uma reunião para amanhã à tarde.", "Luciana", "pt"),
        ("Please send me the report before the meeting tomorrow morning.", "Samantha", "en"),
    ])
    func theLanguageIsFound(text: String, voice: String, expected: String) async throws {
        let read = try await Self.engine.transcribe(speech(text, voice: voice), terms: [], after: "", language: nil, isPreview: false)
        #expect(read.language == expected)
        #expect(!read.segments.isEmpty)
    }

    @Test func aCancelledReadingStops() async throws {
        let samples = try speech("Esta frase não vai ser lida até o fim, porque alguém desistiu dela no meio.", voice: "Luciana")
        let reading = Task { try await Self.engine.transcribe(samples, terms: [], after: "", language: "pt", isPreview: false) }
        try await Task.sleep(for: .milliseconds(100))
        reading.cancel()
        await #expect(throws: CancellationError.self) { try await reading.value }
        #expect(try await Self.engine.transcribe(samples, terms: [], language: "pt") != "")
    }

    // Speech first: a run that finds none must not return the previous text.
    @Test func silenceAndFaintNoiseGiveNoText() async throws {
        let samples = try speech("Esta frase vem antes do silêncio.", voice: "Luciana")
        #expect(try await Self.engine.transcribe(samples, terms: [], language: "pt") != "")
        #expect(try await Self.engine.transcribe(silence, terms: ["Tyna Hub"], language: "pt") == "")
        #expect(try await Self.engine.transcribe(samples, terms: [], language: "pt") != "")
        #expect(try await Self.engine.transcribe(faintNoise, terms: ["Tyna Hub"], language: "pt") == "")
    }

    @Test func longTermListIsCut() async {
        let terms = (1...500).map { "Termo \($0)" }
        let fitting = await Self.engine.fittingTerms(terms)
        #expect(fitting > 0 && fitting < terms.count)
        #expect(await Self.engine.fittingTerms(["Tyna Hub"]) == 1)
    }
}
