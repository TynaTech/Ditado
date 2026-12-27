import Foundation

/// The sound output of the Mac, as `OutputMute` needs it. Devices go by their persistent UID.
@MainActor
protocol SoundOutput {
    var currentDevice: String? { get }
    /// True during a call: another app is recording too.
    var isMicrophoneUsedByOthers: Bool { get }
    /// nil when the device is gone or can't be muted.
    func isMuted(_ device: String) -> Bool?
    func setMuted(_ muted: Bool, _ device: String)
}

/// Silences the Mac while it records, and gives the sound back.
@MainActor
final class OutputMute {
    private static let key = "mutedOutput"

    private let output: any SoundOutput
    private let defaults: UserDefaults
    private var pending: Task<Void, Never>?

    init(output: any SoundOutput = CoreAudioOutput(), defaults: UserDefaults = .standard) {
        self.output = output
        self.defaults = defaults
        // The app may have died while the Mac was silenced.
        restore()
    }

    /// Does nothing when the Mac is already silent, or during a call, where it would cut the other person's voice.
    func mute(after delay: Duration) {
        pending = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, !output.isMicrophoneUsedByOthers,
                  let device = output.currentDevice, output.isMuted(device) == false else { return }
            // Written first: a crash right after must not leave the Mac silent for good.
            defaults.set(device, forKey: Self.key)
            output.setMuted(true, device)
        }
    }

    func restore() {
        pending?.cancel()
        guard let device = defaults.string(forKey: Self.key) else { return }
        defaults.removeObject(forKey: Self.key)
        output.setMuted(false, device)
    }
}
