import CoreAudio
import Foundation

/// Output devices and their volume, for "Volume of a specific device".
enum Audio {
    struct Device: Identifiable, Hashable { let id: AudioDeviceID; let uid: String; let name: String }

    static func outputDevices() -> [Device] { devices(input: false) }
    static func inputDevices() -> [Device] { devices(input: true) }

    private static func devices(input: Bool) -> [Device] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            guard hasStreams(id, input: input), let uid = string(id, kAudioDevicePropertyDeviceUID),
                  let name = string(id, kAudioObjectPropertyName) else { return nil }
            return Device(id: id, uid: uid, name: name)
        }
    }

    /// The device with this UID, if it's connected (one HAL lookup, no enumeration).
    static func device(uid: String) -> AudioDeviceID? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var cfUID = uid as CFString, id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafeMutablePointer(to: &cfUID) { q in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr,
                                       UInt32(MemoryLayout<CFString>.size), q, &size, &id)
        }
        return status == noErr && id != kAudioObjectUnknown ? id : nil
    }

    /// The output selected in Sound settings.
    static func defaultOutput() -> Device? { defaultDevice(input: false) }
    /// The input selected in Sound settings.
    static func defaultInput() -> Device? { defaultDevice(input: true) }

    private static func defaultDevice(input: Bool) -> Device? {
        var addr = AudioObjectPropertyAddress(mSelector: input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr else { return nil }
        guard let uid = string(id, kAudioDevicePropertyDeviceUID), let name = string(id, kAudioObjectPropertyName) else { return nil }
        return Device(id: id, uid: uid, name: name)                 // just this device, no enumeration
    }

    /// 0...1, or nil if the device has no software volume.
    static func volume(_ dev: AudioDeviceID) -> Float? {
        for el in elements(dev) {
            var addr = volumeAddress(el), v: Float32 = 0, size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &v) == noErr { return v }
        }
        return nil
    }

    static func setVolume(_ dev: AudioDeviceID, _ value: Float) {
        var v = Float32(min(max(value, 0), 1))
        for el in elements(dev) {
            var addr = volumeAddress(el)
            AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        }
        // Raising the volume unmutes, like the volume keys do.
        setMuted(dev, v == 0)
    }

    /// nil if the device has no mute control we can change.
    static func isMuted(_ dev: AudioDeviceID, input: Bool = false) -> Bool? {
        var addr = muteAddress(input), v: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(dev, &addr),
              AudioObjectIsPropertySettable(dev, &addr, &settable) == noErr, settable.boolValue,
              AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &v) == noErr else { return nil }
        return v != 0
    }

    static func setMuted(_ dev: AudioDeviceID, _ muted: Bool, input: Bool = false) {
        var addr = muteAddress(input), v: UInt32 = muted ? 1 : 0
        if AudioObjectHasProperty(dev, &addr) {
            AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v)
        }
    }

    private static func muteAddress(_ input: Bool) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                   mScope: input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    // The main element if it has a settable volume, otherwise channels 1 and 2.
    private static func elements(_ dev: AudioDeviceID) -> [UInt32] {
        var main = volumeAddress(kAudioObjectPropertyElementMain)
        var settable: DarwinBoolean = false
        if AudioObjectHasProperty(dev, &main),
           AudioObjectIsPropertySettable(dev, &main, &settable) == noErr, settable.boolValue { return [kAudioObjectPropertyElementMain] }
        return [1, 2].filter { var a = volumeAddress($0); return AudioObjectHasProperty(dev, &a) }
    }

    private static func volumeAddress(_ el: UInt32) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                   mScope: kAudioDevicePropertyScopeOutput, mElement: el)
    }

    private static func hasStreams(_ id: AudioDeviceID, input: Bool) -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                              mScope: input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr && size > 0
    }

    private static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var cf: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &cf) == noErr, let s = cf?.takeRetainedValue() else { return nil }
        return s as String
    }
}
