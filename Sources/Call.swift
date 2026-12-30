import CoreAudio
import Foundation

/// Whether this Mac is on a call: one app that listens and plays sound at the same time. Dictation
/// and Siri only listen, music only plays. macOS shares this freely; nothing is recorded or heard.
enum Call {
    static var canTell: Bool { if #available(macOS 14, *) { return true }; return false }

    static func isOn() -> Bool {
        guard #available(macOS 14, *) else { return false }
        return apps().contains { flag($0, kAudioProcessPropertyIsRunningInput) && flag($0, kAudioProcessPropertyIsRunningOutput) }
    }

    /// Should this meeting's reminder step aside? Only for a call that began around its start: an
    /// earlier call that runs on must not hide the next meeting.
    static func covers(start: Date, since: Date?, tapped: Date?, now: Date = Date(), canTell: Bool = Call.canTell) -> Bool {
        if let tapped, !canTell || now.timeIntervalSince(tapped) < 90 { return true }     // Join was tapped; the call takes a moment
        guard let since else { return false }
        return since >= start.addingTimeInterval(-600) && now >= start.addingTimeInterval(-600)
    }

    private static func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        .init(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
    @available(macOS 14, *) private static func apps() -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject); var a = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }
    private static func flag(_ id: AudioObjectID, _ s: AudioObjectPropertySelector) -> Bool {
        var a = address(s), v: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr && v != 0
    }
}
