import AVFoundation
import CoreAudio

/// `control` guards the engine; `CaptureSink` guards the samples.
final class AudioRecorder: AudioRecording, @unchecked Sendable {
    private let control = DispatchQueue(label: "tech.tyna.ditado.recorder")
    private var sink: CaptureSink?
    private var input: EngineInput?
    private var microphoneID: String?

    func start(microphoneID: String?, recoveryFile: URL, onSamples: @escaping @Sendable ([Float]) -> Void) throws {
        try control.sync {
            _ = finish()
            guard AudioDevices.defaultInput != nil else { throw VoiceError.noInputDevice }
            let file: RecoveryFile
            do {
                file = try RecoveryFile(url: recoveryFile)
            } catch {
                throw VoiceError.captureFailed
            }
            let sink = CaptureSink(file: file, onSamples: onSamples)
            self.microphoneID = microphoneID
            do {
                input = try openInput(sink: sink)
            } catch {
                _ = sink.finish()
                try? FileManager.default.removeItem(at: recoveryFile)
                throw error
            }
            self.sink = sink
        }
    }

    func stop() -> [Float] {
        control.sync { finish() }
    }

    static func samples(inRecoveryFile url: URL) throws -> [Float] {
        try RecoveryFile.read(url)
    }

    private func finish() -> [Float] {
        input?.close()
        input = nil
        defer { sink = nil }
        return sink?.finish() ?? []
    }

    /// The chosen microphone while it is there, the system default otherwise.
    private func openInput(sink: CaptureSink) throws -> EngineInput {
        if let device = microphoneID.flatMap({ AudioDevices.device(uid: $0) }),
           let input = try? makeInput(device: device, sink: sink) {
            return input
        }
        return try makeInput(device: nil, sink: sink)
    }

    private func makeInput(device: AudioDeviceID?, sink: CaptureSink) throws -> EngineInput {
        try EngineInput(device: device, sink: sink, queue: control) { [weak self] lost in
            self?.rebuild(replacing: lost, attempt: 1)
        }
    }

    /// Runs on `control`. Opens a microphone again, keeping what the sink already has.
    private func rebuild(replacing lost: UUID, attempt: Int) {
        guard let sink, input == nil || input?.id == lost else { return }
        input?.close()
        input = try? openInput(sink: sink)
        // Right after a device disappears there may be none for a moment.
        guard input == nil, attempt < 20 else { return }
        control.asyncAfter(deadline: .now() + .milliseconds(250)) { [weak self] in
            guard self?.sink === sink else { return }
            self?.rebuild(replacing: lost, attempt: attempt + 1)
        }
    }
}

/// One AVAudioEngine capturing from one device, until `close`. Used only on the recorder's queue.
private final class EngineInput: @unchecked Sendable {
    let id = UUID()
    private let engine = AVAudioEngine()
    private let resampler: Resampler
    private var observer: NSObjectProtocol?
    private var watched: (device: AudioDeviceID, block: AudioObjectPropertyListenerBlock)?

    init(
        device: AudioDeviceID?, sink: CaptureSink, queue: DispatchQueue,
        onLost: @escaping @Sendable (UUID) -> Void
    ) throws {
        resampler = Resampler(sink: sink)
        let node = engine.inputNode
        if var device {
            guard let unit = node.audioUnit else { throw VoiceError.captureFailed }
            let status = AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                &device, UInt32(MemoryLayout<AudioDeviceID>.size))
            guard status == noErr else { throw VoiceError.captureFailed }
        }
        for format in [node.inputFormat(forBus: 0), node.outputFormat(forBus: 0)] {
            guard format.sampleRate > 0, format.channelCount > 0 else { throw VoiceError.noInputDevice }
        }
        do {
            // What the microphone gives, not nil: after a change of device the node may still offer the old one's rate,
            // and a tap at another rate than the microphone's ends the app.
            let format = node.inputFormat(forBus: 0)
            node.installTap(
                onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate / 10), format: format, block: Self.tap(resampler))
            engine.prepare()
            try engine.start()
        } catch {
            node.removeTap(onBus: 0)
            throw VoiceError.captureFailed
        }
        watch(device ?? AudioDevices.defaultInput, queue: queue, onLost: onLost)
    }

    func close() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        if let watched {
            var address = AudioDevices.address(kAudioDevicePropertyDeviceIsAlive)
            AudioObjectRemovePropertyListenerBlock(watched.device, &address, nil, watched.block)
        }
        observer = nil
        watched = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        resampler.flush()
    }

    /// Built outside any actor, since it runs on an audio thread.
    private static func tap(_ resampler: Resampler) -> @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void {
        { buffer, _ in resampler.convert(buffer) }
    }

    private func watch(_ device: AudioDeviceID?, queue: DispatchQueue, onLost: @escaping @Sendable (UUID) -> Void) {
        let id = id
        // The engine stops itself on a real change; a notification while it runs is the echo of choosing the device.
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            queue.async { [weak self] in
                guard let self, !engine.isRunning else { return }
                onLost(id)
            }
        }
        // A chosen device that is unplugged does not always change the engine's configuration.
        guard let device else { return }
        let block: AudioObjectPropertyListenerBlock = { _, _ in
            queue.async {
                var address = AudioDevices.address(kAudioDevicePropertyDeviceIsAlive)
                var alive: UInt32 = 0
                var size = UInt32(MemoryLayout<UInt32>.size)
                let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &alive)
                if status != noErr || alive == 0 { onLost(id) }
            }
        }
        var address = AudioDevices.address(kAudioDevicePropertyDeviceIsAlive)
        if AudioObjectAddPropertyListenerBlock(device, &address, nil, block) == noErr {
            watched = (device, block)
        }
    }
}

/// Turns the device's buffers into 16 kHz mono Float32. The lock keeps the tail that `flush`
/// drains behind a buffer still being converted on the audio thread.
private final class Resampler: @unchecked Sendable {
    private let lock = NSLock()
    private let sink: CaptureSink
    private let output = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: Double(AudioFormat.sampleRate), channels: 1, interleaved: false)!
    private var converter: AVAudioConverter?
    private var isClosed = false

    init(sink: CaptureSink) {
        self.sink = sink
    }

    func convert(_ buffer: AVAudioPCMBuffer) {
        let samples = lock.withLock { () -> [Float] in
            guard !isClosed else { return [] }
            if converter?.inputFormat != buffer.format {
                converter = AVAudioConverter(from: buffer.format, to: output)
                // Multichannel interfaces have no layout to downmix from: take the first input.
                if buffer.format.channelCount > 2 {
                    converter?.channelMap = [0]
                } else {
                    converter?.downmix = true
                }
            }
            let samples = run(buffer)
            sink.append(samples)
            return samples
        }
        sink.deliver(samples)
    }

    func flush() {
        lock.withLock {
            guard !isClosed else { return }
            sink.append(run(nil))
            isClosed = true
        }
    }

    /// A nil input drains what the converter still holds.
    private func run(_ input: AVAudioPCMBuffer?) -> [Float] {
        guard let converter else { return [] }
        let seconds = input.map { Double($0.frameLength) / $0.format.sampleRate } ?? 0
        let capacity = AVAudioFrameCount(seconds * output.sampleRate) + 1024
        guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return [] }
        let isEnd = input == nil
        nonisolated(unsafe) var pending = input
        var error: NSError?
        converter.convert(to: converted, error: &error) { _, status in
            guard let buffer = pending else {
                status.pointee = isEnd ? .endOfStream : .noDataNow
                return nil
            }
            pending = nil
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, let channel = converted.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: channel, count: Int(converted.frameLength)))
    }
}

/// Keeps one recording: memory, recovery file and the caller's chunks. It outlives engine rebuilds.
private final class CaptureSink: @unchecked Sendable {
    /// 50 ms, for 20 level updates a second.
    private static let chunkSize = AudioFormat.sampleRate / 20
    private let lock = NSLock()
    private let delivery = DispatchQueue(label: "tech.tyna.ditado.samples", qos: .userInteractive)
    private let onSamples: @Sendable ([Float]) -> Void
    private var file: RecoveryFile?
    private var samples: [Float] = []

    init(file: RecoveryFile, onSamples: @escaping @Sendable ([Float]) -> Void) {
        self.file = file
        self.onSamples = onSamples
    }

    func append(_ new: [Float]) {
        lock.withLock {
            guard let file else { return }
            samples += new
            file.append(new)
        }
    }

    /// The engine hands over no less than 100 ms at a time, so the chunks are spaced out here.
    func deliver(_ new: [Float]) {
        guard !new.isEmpty else { return }
        delivery.async { [self] in
            let count = max(1, Int((Double(new.count) / Double(Self.chunkSize)).rounded()))
            for index in 0..<count {
                if index > 0 { Thread.sleep(forTimeInterval: 0.045) }
                guard lock.withLock({ file != nil }) else { return }
                onSamples(Array(new[new.count * index / count ..< new.count * (index + 1) / count]))
            }
        }
    }

    func finish() -> [Float] {
        lock.withLock {
            file?.close()
            file = nil
            return samples
        }
    }
}
