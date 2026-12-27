import CoreAudio
import Foundation

/// The few Core Audio queries the app needs.
enum AudioDevices {
    static var defaultInput: AudioDeviceID? { defaultDevice(kAudioHardwarePropertyDefaultInputDevice) }
    static var defaultOutput: AudioDeviceID? { defaultDevice(kAudioHardwarePropertyDefaultOutputDevice) }

    private static func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioDeviceID? {
        var address = address(selector)
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    static func device(uid: String) -> AudioDeviceID? {
        var address = address(kAudioHardwarePropertyTranslateUIDToDevice)
        var uid = uid as CFString
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafeMutablePointer(to: &uid) {
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject), &address,
                UInt32(MemoryLayout<CFString>.size), $0, &size, &device)
        }
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    static func address(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    /// Whether an app other than this one is recording from any microphone.
    static var isMicrophoneUsedByOthers: Bool {
        objects(kAudioHardwarePropertyProcessObjectList).contains { process in
            number(kAudioProcessPropertyIsRunningInput, of: process) == 1
                && number(kAudioProcessPropertyPID, of: process) != UInt32(getpid())
        }
    }

    /// nil when the device has no mute the app can set.
    static func isMuted(_ device: AudioDeviceID) -> Bool? {
        var address = address(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput)
        var isSettable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(device, &address, &isSettable) == noErr, isSettable.boolValue else { return nil }
        return number(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput, of: device).map { $0 != 0 }
    }

    static func setMuted(_ muted: Bool, _ device: AudioDeviceID) {
        var address = address(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput)
        var value: UInt32 = muted ? 1 : 0
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    fileprivate static var all: [AudioDeviceID] { objects(kAudioHardwarePropertyDevices) }

    private static func objects(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = address(selector)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return [] }
        return Array(objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func number(
        _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        of object: AudioObjectID
    ) -> UInt32? {
        var address = address(selector, scope: scope)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    fileprivate static func hasInput(_ device: AudioDeviceID) -> Bool {
        var address = address(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr && size > 0
    }

    fileprivate static func isHidden(_ device: AudioDeviceID) -> Bool {
        number(kAudioDevicePropertyIsHidden, of: device).map { $0 != 0 } ?? false
    }

    fileprivate static func string(_ selector: AudioObjectPropertySelector, of device: AudioDeviceID) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}

struct CoreAudioOutput: SoundOutput {
    var currentDevice: String? {
        AudioDevices.defaultOutput.flatMap { AudioDevices.string(kAudioDevicePropertyDeviceUID, of: $0) }
    }

    var isMicrophoneUsedByOthers: Bool { AudioDevices.isMicrophoneUsedByOthers }

    func isMuted(_ device: String) -> Bool? { AudioDevices.device(uid: device).flatMap(AudioDevices.isMuted) }

    func setMuted(_ muted: Bool, _ device: String) {
        if let device = AudioDevices.device(uid: device) { AudioDevices.setMuted(muted, device) }
    }
}

extension Microphone {
    static func available() -> [Microphone] {
        AudioDevices.all.compactMap { device in
            guard AudioDevices.hasInput(device), !AudioDevices.isHidden(device),
                  let uid = AudioDevices.string(kAudioDevicePropertyDeviceUID, of: device),
                  // AVAudioEngine's own private aggregate shows up inside the process that uses it.
                  !uid.hasPrefix("CADefaultDeviceAggregate"),
                  let name = AudioDevices.string(kAudioObjectPropertyName, of: device)
            else { return nil }
            return Microphone(id: uid, name: name)
        }
    }
}
