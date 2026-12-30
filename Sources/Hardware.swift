import AppKit
import CoreAudio
import AudioToolbox

/// Brightness and volume, without needing Accessibility permission.
enum Hardware {
    private static let ds = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private typealias Get = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (UInt32, Float) -> Int32

    private static var panel: CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8), n: UInt32 = 0
        CGGetOnlineDisplayList(8, &ids, &n)
        return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }

    static var brightness: Float? {
        get {
            guard let f = dlsym(ds, "DisplayServicesGetBrightness") else { return nil }
            var v: Float = 0
            return unsafeBitCast(f, to: Get.self)(panel, &v) == 0 ? v : nil
        }
        set {
            guard let v = newValue, let f = dlsym(ds, "DisplayServicesSetBrightness") else { return }
            _ = unsafeBitCast(f, to: Set.self)(panel, max(0.02, min(1, v)))
        }
    }

    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static var output: AudioDeviceID {
        var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
        return id
    }

    /// nil when the current output (some HDMI displays) has no software volume.
    static var volume: Float? {
        get {
            var v: Float = 0, size = UInt32(4)
            var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
            return AudioObjectGetPropertyData(output, &a, 0, nil, &size, &v) == noErr ? v : nil
        }
        set {
            guard var v = newValue.map({ max(0, min(1, $0)) }) else { return }
            var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
            AudioObjectSetPropertyData(output, &a, 0, nil, 4, &v)
        }
    }
    static var muted: Bool {
        get {
            var v: UInt32 = 0, size = UInt32(4)
            var a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
            return AudioObjectGetPropertyData(output, &a, 0, nil, &size, &v) == noErr && v != 0
        }
        set {
            var v: UInt32 = newValue ? 1 : 0
            var a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
            AudioObjectSetPropertyData(output, &a, 0, nil, 4, &v)
        }
    }
}
