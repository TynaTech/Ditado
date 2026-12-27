import Foundation

/// Decides when a dictation ends by itself, from what the voice detector says about each piece of audio.
struct SilenceTracker {
    enum Verdict: Equatable {
        case keepRecording
        /// Speech, then silence for the whole limit: transcribe it.
        case finish
        /// Nobody spoke at all: close without doing anything.
        case giveUp
    }

    static let limit: TimeInterval = 10

    private(set) var heardSpeech = false
    private var silence: TimeInterval = 0

    mutating func advance(by duration: TimeInterval, hasSpeech: Bool) -> Verdict {
        if hasSpeech {
            heardSpeech = true
            silence = 0
            return .keepRecording
        }
        silence += duration
        guard silence >= Self.limit else { return .keepRecording }
        return heardSpeech ? .finish : .giveUp
    }
}
