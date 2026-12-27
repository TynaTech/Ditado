import Foundation
import Synchronization
import whisper

/// Tells a reading under way, from any thread, that nobody wants it any more.
private final class StopFlag: Sendable {
    private let raised = Atomic(false)
    var isRaised: Bool { raised.load(ordering: .relaxed) }
    func raise() { raised.store(true, ordering: .relaxed) }
}

actor WhisperEngine: Transcribing {
    /// Whisper looks at 1500 positions, 30 s of sound, however short the recording. Half of them take half the time,
    /// but names come out wrong twice as often.
    private static let previewPositions: Int32 = 768
    private static let longestPreview = AudioFormat.samples(in: 14)

    private let modelURL: URL
    private var context: OpaquePointer?
    private var isUnloaded = false

    init(modelURL: URL = AppPaths.model) {
        self.modelURL = modelURL
    }

    isolated deinit {
        if let context { whisper_free(context) }
    }

    func load() throws {
        _ = try loadedContext()
    }

    /// For good, before the app quits: whisper.cpp aborts the process when it exits with a model loaded.
    func unload() {
        if let context { whisper_free(context) }
        context = nil
        isUnloaded = true
    }

    func transcribe(
        _ samples: [Float], terms: [String], after previous: String, language: String?, isPreview: Bool
    ) async throws -> Transcription {
        let context = try loadedContext()
        guard !samples.isEmpty else { return Transcription() }
        guard let vadPath = SileroModel.path else { throw VoiceError.modelMissing }
        let prompt = prompt(terms: terms, after: previous, context: context)
        let positions = isPreview && samples.count <= Self.longestPreview ? Self.previewPositions : 0
        let stop = StopFlag()
        try await withTaskCancellationHandler {
            try run(
                context, samples: samples, prompt: prompt, vadPath: vadPath, language: language ?? "auto",
                positions: positions, stop: stop)
        } onCancel: {
            stop.raise()
        }
        let segments = (0..<whisper_full_n_segments(context)).compactMap { index in
            whisper_full_get_segment_text(context, index).map {
                // Whisper counts in hundredths of a second.
                SpokenSegment(text: String(cString: $0), end: TimeInterval(whisper_full_get_segment_t1(context, index)) / 100)
            }
        }
        let spoken = language ?? whisper_lang_str(whisper_full_lang_id(context)).map { String(cString: $0) }
        return Transcription(segments: segments, language: spoken)
    }

    func fittingTerms(_ terms: [String]) -> Int {
        // Without a model there is no limit to report.
        guard let context = try? loadedContext() else { return terms.count }
        return fittingCount(terms, context: context)
    }

    private func loadedContext() throws -> OpaquePointer {
        if let context { return context }
        guard !isUnloaded else { throw VoiceError.modelLoadFailed }
        guard FileManager.default.fileExists(atPath: modelURL.path) else { throw VoiceError.modelMissing }
        SileroModel.silenceLogs
        var params = whisper_context_default_params()
        params.use_gpu = true
        params.flash_attn = true
        guard let loaded = whisper_init_from_file_with_params(modelURL.path, params) else {
            throw VoiceError.modelLoadFailed
        }
        do {
            // Warm-up: the first run compiles the Metal pipelines. No VAD, or silence would skip the model.
            try run(loaded, samples: [Float](repeating: 0, count: AudioFormat.sampleRate), prompt: "", vadPath: nil, stop: StopFlag())
        } catch {
            whisper_free(loaded)
            throw VoiceError.modelLoadFailed
        }
        context = loaded
        return loaded
    }

    /// Zero `positions` means all of them.
    private func run(
        _ context: OpaquePointer, samples: [Float], prompt: String, vadPath: String?, language: String = "en",
        positions: Int32 = 0, stop: StopFlag
    ) throws {
        guard !stop.isRaised else { throw CancellationError() }
        var params = whisper_full_default_params(WHISPER_SAMPLING_BEAM_SEARCH)
        params.beam_search.beam_size = 5
        params.greedy.best_of = 5
        params.translate = false
        params.no_context = true
        // Timestamps let Whisper cut long audio between words. Without them it cuts every 30 s sharp,
        // and lost 94 of 223 words of an 88 s dictation.
        params.no_timestamps = false
        // Otherwise the terms only help in the first 30 s.
        params.carry_initial_prompt = true
        params.audio_ctx = positions
        params.print_special = false
        params.print_progress = false
        params.print_realtime = false
        params.print_timestamps = false
        // Looked at before the encoder and between the decoder's steps: what the GPU has started, about 0.5 s, it finishes.
        params.encoder_begin_callback = { _, _, stop in !Unmanaged<StopFlag>.fromOpaque(stop!).takeUnretainedValue().isRaised }
        params.encoder_begin_callback_user_data = Unmanaged.passUnretained(stop).toOpaque()
        params.abort_callback = { stop in Unmanaged<StopFlag>.fromOpaque(stop!).takeUnretainedValue().isRaised }
        params.abort_callback_user_data = Unmanaged.passUnretained(stop).toOpaque()

        let status = language.withCString { language in
            prompt.withCString { prompt in
                (vadPath ?? "").withCString { path in
                    params.language = language
                    params.initial_prompt = prompt
                    params.vad = vadPath != nil
                    params.vad_model_path = path
                    return whisper_full(context, params, samples, Int32(samples.count))
                }
            }
        }
        guard !stop.isRaised else { throw CancellationError() }
        guard status == 0 else { throw VoiceError.transcriptionFailed }
    }

    /// What was said before, when there is room for it, then the terms.
    private func prompt(terms: [String], after previous: String, context: OpaquePointer) -> String {
        let hint = Self.prompt(terms.prefix(fittingCount(terms, context: context)))
        let whole = previous + " " + hint
        return !previous.isEmpty && fits(whole, context: context) ? whole : hint
    }

    /// The most important terms go last, next to the speech, where Whisper gives them more weight.
    private static func prompt(_ terms: ArraySlice<String>) -> String {
        terms.isEmpty ? "" : terms.reversed().joined(separator: ", ") + "."
    }

    private func fittingCount(_ terms: [String], context: OpaquePointer) -> Int {
        var count = 0
        while count < terms.count, fits(Self.prompt(terms.prefix(count + 1)), context: context) { count += 1 }
        return count
    }

    /// Whisper keeps the end of a longer prompt, which would drop the most important terms.
    private func fits(_ prompt: String, context: OpaquePointer) -> Bool {
        // With no room for the tokens, whisper_tokenize returns their number, negated.
        // One of the n_text_ctx/2 slots goes to the token that opens the prompt.
        abs(whisper_tokenize(context, prompt, nil, 0)) <= whisper_n_text_ctx(context) / 2 - 1
    }
}
