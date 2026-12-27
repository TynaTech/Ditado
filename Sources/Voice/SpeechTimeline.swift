import Foundation

/// Where someone speaks in a recording, judged one frame at a time. Positions are in samples.
struct SpeechTimeline {
    /// Silero's own threshold.
    private static let speech: Float = 0.5
    /// Under this nobody speaks, not even softly.
    private static let silence: Float = 0.2
    /// Fewer frames than this are a click or a breath: the shortest words measured take eight.
    private static let shortestSound = 3
    private static let shortestCut = AudioFormat.samples(in: 0.2)
    private static let cutReach = AudioFormat.samples(in: 0.7)

    private var frames: [Float] = []
    /// The end of the last frame with speech; zero while nobody spoke.
    private(set) var speechEnd = 0

    /// Returns whether someone speaks in the frames added.
    @discardableResult
    mutating func append(_ probabilities: [Float]) -> Bool {
        let start = frames.count
        frames += probabilities
        guard let last = probabilities.lastIndex(where: { $0 >= Self.speech }) else { return false }
        speechEnd = (start + last + 1) * AudioFormat.speechFrame
        return true
    }

    func isSilent(from sample: Int) -> Bool {
        frames.dropFirst(sample / AudioFormat.speechFrame).count { $0 >= Self.silence } < Self.shortestSound
    }

    /// The middle of the longest silence around a moment, where a recording can be cut between two words.
    func silence(near sample: Int) -> Int? {
        let low = max(0, (sample - Self.cutReach) / AudioFormat.speechFrame)
        let high = min(frames.count, (sample + Self.cutReach) / AudioFormat.speechFrame)
        guard low < high else { return nil }
        var longest = 0..<0
        var start = low
        for index in low...high where index == high || frames[index] >= Self.speech {
            if index - start > longest.count { longest = start..<index }
            start = index + 1
        }
        guard longest.count * AudioFormat.speechFrame >= Self.shortestCut else { return nil }
        return (longest.lowerBound + longest.upperBound) / 2 * AudioFormat.speechFrame
    }
}
