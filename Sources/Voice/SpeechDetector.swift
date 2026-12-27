import Foundation
import whisper

/// The Silero model shipped as a resource, and the logging switch both users of it share.
enum SileroModel {
    private final class BundleMarker {}

    static var path: String? {
        Bundle(for: BundleMarker.self).path(forResource: "ggml-silero-v6.2.0", ofType: "bin")
    }

    /// whisper.cpp logs every detection to stderr unless told otherwise.
    static let silenceLogs: Void = whisper_log_set({ _, _, _ in }, nil)
}

actor SpeechDetector: SpeechDetecting {
    private let context: OpaquePointer?

    init() {
        SileroModel.silenceLogs
        var params = whisper_vad_default_context_params()
        params.use_gpu = false
        context = SileroModel.path.flatMap { whisper_vad_init_from_file_with_params($0, params) }
    }

    isolated deinit {
        if let context { whisper_vad_free(context) }
    }

    func reset() {
        if let context { whisper_vad_reset_state(context) }
    }

    func speechProbabilities(_ samples: [Float]) -> [Float] {
        guard !samples.isEmpty else { return [] }
        // Without a detector, assume speech: better than throwing away what someone said.
        guard let context,
              whisper_vad_detect_speech_no_reset(context, samples, Int32(samples.count)),
              let probabilities = whisper_vad_probs(context)
        else {
            let frames = (samples.count + AudioFormat.speechFrame - 1) / AudioFormat.speechFrame
            return [Float](repeating: 1, count: frames)
        }
        return Array(UnsafeBufferPointer(start: probabilities, count: Int(whisper_vad_n_probs(context))))
    }
}
