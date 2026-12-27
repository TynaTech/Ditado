import Foundation
import Testing

@MainActor
struct RunningTranscriptTests {
    private let whisper = ScriptedWhisper()

    private func makeTranscript(language: String? = "pt", onText: ((LiveText) -> Void)? = nil) -> RunningTranscript {
        RunningTranscript(detector: FakeDetector(), whisper: whisper, terms: { ["Grafana"] }, language: language, onText: onText)
    }

    /// Adds sound in pieces of 0.1 s, letting a reading that takes no time end after each one.
    private func add(_ seconds: Double, of value: Float, to transcript: RunningTranscript, _ recording: inout [Float]) async throws {
        for _ in 0..<Int((seconds * 10).rounded()) {
            let chunk = [Float](repeating: value, count: AudioFormat.sampleRate / 10)
            recording += chunk
            _ = await transcript.add(chunk)
            while whisper.delay == .zero, transcript.isReading { await Task.yield() }
        }
    }

    @Test func whatWasReadInThePauseIsReused() async throws {
        let transcript = makeTranscript()
        var recording: [Float] = []
        try await add(2, of: 1, to: transcript, &recording)
        #expect(whisper.readings.isEmpty)
        try await add(1, of: 0, to: transcript, &recording)
        #expect(whisper.readings.count == 1)
        #expect(try await transcript.finish(recording) == "lido")
        #expect(whisper.readings.count == 1)
    }

    @Test func softSpeechAfterTheLastReadingIsNotLost() async throws {
        let transcript = makeTranscript()
        var recording: [Float] = []
        try await add(2, of: 1, to: transcript, &recording)
        try await add(0.5, of: 0, to: transcript, &recording)
        try await add(0.2, of: 0.3, to: transcript, &recording)
        _ = try await transcript.finish(recording)
        #expect(whisper.readings.count == 2)
        #expect(whisper.readings.last?.count == recording.count)
    }

    @Test func previewsShowOnlyWhatCameAfterTheLastReading() async throws {
        whisper.answer = { samples, _ in [SpokenSegment(text: " \(samples.count / AudioFormat.sampleRate) s", end: 1)] }
        var shown: [LiveText] = []
        let transcript = makeTranscript { shown.append($0) }
        var recording: [Float] = []
        try await add(3, of: 1, to: transcript, &recording)
        #expect(!whisper.readings.contains { !$0.isPreview })
        #expect(shown.last?.sure == "")
        #expect(shown.count >= 2)

        try await add(0.5, of: 0, to: transcript, &recording)
        #expect(shown.last == LiveText(sure: "3 s"))
        try await add(1.5, of: 1, to: transcript, &recording)
        #expect(shown.last == LiveText(sure: "3 s", unsure: "1 s"))
        #expect(whisper.readings.last?.previous == "3 s")
        #expect(try await transcript.finish(recording) == "5 s")
        #expect(whisper.readings.last?.isPreview == false)
    }

    @Test func aPreviewIsDroppedAtTheEnd() async throws {
        whisper.delay = .milliseconds(200)
        let transcript = makeTranscript { _ in }
        var recording: [Float] = []
        try await add(2, of: 1, to: transcript, &recording)
        #expect(transcript.isReading)
        _ = try await transcript.finish(recording)
        #expect(whisper.cancelled == 1)
        #expect(whisper.readings.last?.count == recording.count)
    }

    @Test func aReadingThatHasTheLastWordsIsWaitedFor() async throws {
        whisper.delay = .milliseconds(200)
        let transcript = makeTranscript()
        var recording: [Float] = []
        try await add(2, of: 1, to: transcript, &recording)
        try await add(0.3, of: 0, to: transcript, &recording)
        #expect(transcript.isReading)
        #expect(try await transcript.finish(recording) == "lido")
        #expect(whisper.readings.count == 1)
    }

    @Test func sentencesWithSpeechAfterThemAreReadOnlyOnce() async throws {
        whisper.answer = { samples, _ in
            samples.count > AudioFormat.samples(in: 12)
                ? [SpokenSegment(text: " Primeira frase.", end: 10.2), SpokenSegment(text: " Segunda.", end: 14.4)]
                : [SpokenSegment(text: " Segunda.", end: 4)]
        }
        let transcript = makeTranscript()
        var recording: [Float] = []
        try await add(10, of: 1, to: transcript, &recording)
        try await add(0.1, of: 0, to: transcript, &recording)
        try await add(0.3, of: 0, to: transcript, &recording)
        try await add(4, of: 1, to: transcript, &recording)
        try await add(0.5, of: 0, to: transcript, &recording)
        try await add(1, of: 1, to: transcript, &recording)
        #expect(try await transcript.finish(recording) == "Primeira frase. Segunda.")
        let last = try #require(whisper.readings.last)
        #expect(last.count < AudioFormat.samples(in: 7))
        #expect(last.previous == "Primeira frase.")
    }

    @Test func aFailureReadsTheWholeRecording() async throws {
        whisper.answer = { samples, _ in
            [SpokenSegment(text: " Primeira frase.", end: 10.2), SpokenSegment(text: " Segunda.", end: 14.4)]
        }
        let transcript = makeTranscript()
        var recording: [Float] = []
        try await add(10, of: 1, to: transcript, &recording)
        try await add(0.4, of: 0, to: transcript, &recording)
        try await add(4, of: 1, to: transcript, &recording)
        try await add(0.5, of: 0, to: transcript, &recording)
        try await add(1, of: 1, to: transcript, &recording)
        let whole = recording.count
        whisper.answer = { samples, _ in
            guard samples.count == whole else { throw VoiceError.transcriptionFailed }
            return [SpokenSegment(text: " Tudo de novo.", end: 15)]
        }
        #expect(try await transcript.finish(recording) == "Tudo de novo.")
    }

    @Test func theLanguageIsFoundOnlyOnce() async throws {
        whisper.spoken = "es"
        let transcript = makeTranscript(language: nil) { _ in }
        var recording: [Float] = []
        // Too short to trust.
        try await add(1.2, of: 1, to: transcript, &recording)
        #expect(whisper.languages == [nil])
        try await add(1.8, of: 1, to: transcript, &recording)
        try await add(0.5, of: 0, to: transcript, &recording)
        try await add(1, of: 1, to: transcript, &recording)
        _ = try await transcript.finish(recording)
        let found = try #require(whisper.languages.firstIndex { $0 != nil })
        #expect(whisper.languages[found...].allSatisfy { $0 == "es" })
    }

    @Test func aChosenLanguageIsNeverLookedFor() async throws {
        whisper.spoken = "es"
        let transcript = makeTranscript(language: "pt") { _ in }
        var recording: [Float] = []
        try await add(4, of: 1, to: transcript, &recording)
        _ = try await transcript.finish(recording)
        #expect(whisper.languages.allSatisfy { $0 == "pt" })
    }

    @Test func aCancelledTranscriptShowsNothingMore() async throws {
        whisper.delay = .milliseconds(100)
        var shown: [LiveText] = []
        let transcript = makeTranscript { shown.append($0) }
        var recording: [Float] = []
        try await add(1.2, of: 1, to: transcript, &recording)
        #expect(transcript.isReading)
        transcript.cancel()
        try await Task.sleep(for: .milliseconds(200))
        #expect(shown.isEmpty)
    }

    @Test(arguments: [
        ([" Uma frase.", " Outra."], 1),
        ([" Uma frase...", " Outra."], nil),
        ([" Uma parte,", " outra."], nil),
        ([" Só uma."], nil),
    ])
    func onlyFinishedSentencesAreClosed(texts: [String], expected: Int?) {
        var timeline = SpeechTimeline()
        let second = AudioFormat.sampleRate / AudioFormat.speechFrame
        timeline.append([Float](repeating: 1, count: 5 * second) + [Float](repeating: 0, count: second) + [Float](repeating: 1, count: 5 * second))
        let segments = texts.enumerated().map { SpokenSegment(text: $1, end: 5.3 + Double($0) * 5) }
        #expect(RunningTranscript.closing(segments, from: 0, in: timeline)?.count == expected)
    }
}

struct SpeechTimelineTests {
    private var timeline = SpeechTimeline()

    @Test mutating func findsTheMiddleOfTheNearestSilence() throws {
        timeline.append([Float](repeating: 1, count: 100) + [Float](repeating: 0, count: 10) + [Float](repeating: 1, count: 100))
        let cut = try #require(timeline.silence(near: 98 * AudioFormat.speechFrame))
        #expect(cut == 105 * AudioFormat.speechFrame)
        #expect(timeline.silence(near: 30 * AudioFormat.speechFrame) == nil)
    }

    @Test mutating func aShortGapIsNoPlaceToCut() {
        timeline.append([Float](repeating: 1, count: 50) + [0, 0, 0] + [Float](repeating: 1, count: 50))
        #expect(timeline.silence(near: 51 * AudioFormat.speechFrame) == nil)
    }

    @Test mutating func softSpeechIsNotSilenceButAClickIs() {
        let hasSpeech = timeline.append([0.9, 0.1, 0.25, 0.1, 0.1])
        #expect(hasSpeech)
        #expect(timeline.speechEnd == AudioFormat.speechFrame)
        #expect(timeline.isSilent(from: AudioFormat.speechFrame))
        timeline.append([0.3, 0.3])
        #expect(!timeline.isSilent(from: AudioFormat.speechFrame))
        #expect(timeline.speechEnd == AudioFormat.speechFrame)
    }
}

@MainActor
private final class ScriptedWhisper: Transcribing {
    var delay: Duration = .zero
    var answer: ([Float], String) throws -> [SpokenSegment] = { _, _ in [SpokenSegment(text: " lido", end: 1)] }
    private(set) var readings: [(count: Int, previous: String, isPreview: Bool)] = []
    private(set) var languages: [String?] = []
    private(set) var cancelled = 0
    /// What it finds when asked to.
    var spoken = "pt"

    func load() async throws {}
    func transcribe(
        _ samples: [Float], terms: [String], after previous: String, language: String?, isPreview: Bool
    ) async throws -> Transcription {
        readings.append((samples.count, previous, isPreview))
        languages.append(language)
        do { try await Task.sleep(for: delay) } catch {
            cancelled += 1
            throw error
        }
        return Transcription(segments: try answer(samples, previous), language: language ?? spoken)
    }
    func fittingTerms(_ terms: [String]) async -> Int { terms.count }
}
