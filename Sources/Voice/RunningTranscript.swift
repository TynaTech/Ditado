import Foundation
import os

/// Transcribes a recording while it goes on, so that little is left to do when it ends.
///
/// In each pause it reads what is still open, from the last closed sentence to now. A sentence is closed once there is
/// speech after it, because Whisper punctuates by what follows. The text at the end is the closed sentences plus the
/// last reading, when nobody spoke after it, or else plus a new reading of what is open.
/// Between pauses it only previews the newest words, to show them. A preview is short, so it never holds the end back.
@MainActor
final class RunningTranscript {
    private struct Reading {
        /// The samples it covers.
        var range: Range<Int>
        var segments: [SpokenSegment]
    }

    /// A silence this long may be the end of the dictation, so what was said is read at once.
    private static let pause = AudioFormat.samples(in: 0.15)
    /// Between one reading and a preview.
    private static let renewal = AudioFormat.samples(in: 1)
    /// Under this length nothing is closed: short dictations are read whole, as many times as needed.
    private static let closingLength = AudioFormat.samples(in: 12)
    private static let shortestClosed: TimeInterval = 4
    /// In less than this Whisper mistakes one language for another.
    private static let enoughToTellTheLanguage = AudioFormat.samples(in: 2)
    /// Three frames: pauses are noticed about 0.1 s after they begin to count.
    private static let detectorChunk = 3 * AudioFormat.speechFrame
    private static let log = Logger(subsystem: "tech.tyna.ditado", category: "transcript")

    private let detector: any SpeechDetecting
    private let whisper: any Transcribing
    private let terms: () -> [String]
    /// Told the text so far; nil when nobody looks at it, and then there are no previews.
    private let onText: ((LiveText) -> Void)?
    /// nil until Whisper finds out. It does so while the user speaks, so the end doesn't wait for it.
    private var language: String?

    /// What the detector has judged; `waiting` is what it hasn't.
    private var samples: [Float] = []
    private var waiting: [Float] = []
    private var timeline = SpeechTimeline()
    private var closed: [String] = []
    private var openStart = 0
    private var latest: Reading?
    /// What came after `latest`.
    private var preview = ""
    /// Where the last reading that began ends, whether it worked or not.
    private var readEnd = 0
    /// The same, counting previews.
    private var renewedAt = 0
    private var current: (range: Range<Int>, isPreview: Bool, task: Task<Void, Never>)?
    private var isFinished = false

    init(
        detector: any SpeechDetecting, whisper: any Transcribing, terms: @escaping () -> [String], language: String?,
        onText: ((LiveText) -> Void)?
    ) {
        self.detector = detector
        self.whisper = whisper
        self.terms = terms
        self.language = language
        self.onText = onText
    }

    /// Takes the next chunk of the recording. Once there is enough to judge, returns how long that was and
    /// whether someone spoke in it.
    func add(_ chunk: [Float]) async -> (duration: TimeInterval, hasSpeech: Bool)? {
        waiting += chunk
        guard waiting.count >= Self.detectorChunk else { return nil }
        let judged = Array(waiting.prefix(waiting.count / AudioFormat.speechFrame * AudioFormat.speechFrame))
        let probabilities = await detector.speechProbabilities(judged)
        guard !isFinished else { return nil }
        waiting.removeFirst(judged.count)
        samples += judged
        let hasSpeech = timeline.append(probabilities)
        readIfUseful()
        return (TimeInterval(judged.count) / TimeInterval(AudioFormat.sampleRate), hasSpeech)
    }

    /// The whole text. `recording` is everything the recorder kept, a little more than what `add` received.
    func finish(_ recording: [Float]) async throws -> String {
        isFinished = true
        let rest = Array(recording.dropFirst(samples.count))
        timeline.append(await detector.speechProbabilities(rest))

        if let current {
            let hasEverything = !current.isPreview && timeline.isSilent(from: current.range.upperBound)
            if hasEverything { await current.task.value } else { current.task.cancel() }
        }
        if let latest, timeline.isSilent(from: latest.range.upperBound) {
            Self.log.notice("the last reading had everything")
            return text(with: latest.segments)
        }
        do {
            let open = Array(recording.dropFirst(openStart))
            Self.log.notice("reading the last \(Double(open.count) / Double(AudioFormat.sampleRate), format: .fixed(precision: 1)) s")
            let last = try await whisper.transcribe(
                open, terms: terms(), after: lastWords(closed), language: language, isPreview: false)
            return text(with: last.segments)
        } catch let error where !(error is CancellationError) && openStart > 0 {
            Self.log.error("reading everything again: \(error)")
            return try await whisper.transcribe(recording, terms: terms(), language: language)
        }
    }

    func cancel() {
        isFinished = true
        current?.task.cancel()
    }

    // MARK: - Readings

    var isReading: Bool { current != nil }

    private func readIfUseful() {
        guard current == nil, !isFinished, timeline.speechEnd > readEnd else { return }
        if samples.count - timeline.speechEnd >= Self.pause {
            readEnd = samples.count
            read(openStart..<samples.count, after: closed, isPreview: false)
        } else if onText != nil, samples.count - renewedAt >= Self.renewal {
            read(readEnd..<samples.count, after: closed + [latest?.segments.text ?? ""], isPreview: true)
        }
    }

    private func read(_ range: Range<Int>, after previous: [String], isPreview: Bool) {
        renewedAt = range.upperBound
        let audio = Array(samples[range])
        let task = Task {
            let read = try? await whisper.transcribe(
                audio, terms: terms(), after: lastWords(previous), language: language, isPreview: isPreview)
            current = nil
            // After a failure there is still `finish`, which reads what is open.
            guard let read, !Task.isCancelled else { return }
            if language == nil, range.count >= Self.enoughToTellTheLanguage, !read.segments.isEmpty { language = read.language }
            if isPreview {
                preview = read.segments.text
            } else {
                preview = ""
                latest = Reading(range: range, segments: read.segments)
                closeSentences()
            }
            onText?(LiveText(sure: text(with: latest?.segments ?? []), unsure: preview))
            readIfUseful()
        }
        current = (range, isPreview, task)
    }

    private func closeSentences() {
        guard var reading = latest, reading.range.count >= Self.closingLength,
              let (count, cut) = Self.closing(reading.segments, from: reading.range.lowerBound, in: timeline) else { return }
        closed.append(reading.segments[..<count].text)
        let offset = TimeInterval(cut - reading.range.lowerBound) / TimeInterval(AudioFormat.sampleRate)
        reading.segments = reading.segments[count...].map { SpokenSegment(text: $0.text, end: $0.end - offset) }
        reading.range = cut..<reading.range.upperBound
        latest = reading
        openStart = cut
    }

    /// How many of the segments can be closed, and the silence to cut at: as many as end in a sentence, but the last.
    static func closing(_ segments: [SpokenSegment], from start: Int, in timeline: SpeechTimeline) -> (count: Int, cut: Int)? {
        for (index, segment) in segments.enumerated().dropLast().reversed() where segment.end >= shortestClosed {
            // "..." is how Whisper writes a sentence cut short.
            guard let mark = segment.text.last, ".?!".contains(mark), !segment.text.hasSuffix("...") else { continue }
            if let cut = timeline.silence(near: start + AudioFormat.samples(in: segment.end)) { return (index + 1, cut) }
        }
        return nil
    }

    /// Enough for Whisper to go on from; the terms need the rest of its prompt.
    private func lastWords(_ sentences: [String]) -> String { String((sentences.last { !$0.isEmpty } ?? "").suffix(120)) }

    private func text(with open: [SpokenSegment]) -> String {
        (closed + [open.text]).filter { !$0.isEmpty }.joined(separator: " ")
    }
}
