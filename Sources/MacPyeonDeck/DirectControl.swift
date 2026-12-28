import AudioToolbox
import CoreAudio
import DeckCore
import Foundation

/// 손쉬운 사용 권한이 없을 때 쓰는 길. 키를 누르는 대신 시스템에 직접 부탁한다.
enum DirectControl {
    static func run(_ key: MediaKey) -> PressFailure? {
        switch key {
        case .volumeUp: return changeVolume(by: 1.0 / 16)
        case .volumeDown: return changeVolume(by: -1.0 / 16)
        case .mute: return toggleMute()
        case .playPause: return send(2)
        case .next: return send(4)
        case .previous: return send(5)
        }
    }

    // MARK: 소리

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private static var output: AudioDeviceID {
        var at = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &at, 0, nil, &size, &id)
        return id
    }

    private static func canSet(_ id: AudioDeviceID, _ at: inout AudioObjectPropertyAddress) -> Bool {
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(id, &at) && AudioObjectIsPropertySettable(id, &at, &settable) == noErr && settable.boolValue
    }

    private static func changeVolume(by step: Float32) -> PressFailure? {
        let id = output
        var at = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard canSet(id, &at), AudioObjectGetPropertyData(id, &at, 0, nil, &size, &value) == noErr else { return .volumeFixed }
        value = min(1, max(0, value + step))
        guard AudioObjectSetPropertyData(id, &at, 0, nil, size, &value) == noErr else { return .volumeFixed }
        // 키보드의 볼륨 키처럼, 소리를 바꾸면 음소거가 풀린다.
        var mute = address(kAudioDevicePropertyMute)
        var off: UInt32 = 0
        if OutputMute.shared.isMuted, canSet(id, &mute) {
            AudioObjectSetPropertyData(id, &mute, 0, nil, UInt32(MemoryLayout<UInt32>.size), &off)
        }
        return nil
    }

    private static func toggleMute() -> PressFailure? {
        let id = output
        var at = address(kAudioDevicePropertyMute)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard canSet(id, &at), AudioObjectGetPropertyData(id, &at, 0, nil, &size, &value) == noErr else { return .volumeFixed }
        value = value == 0 ? 1 : 0
        return AudioObjectSetPropertyData(id, &at, 0, nil, size, &value) == noErr ? nil : .volumeFixed
    }

    // MARK: 재생, 잠금 (공개되지 않은 시스템 기능이라, 없어지면 권한을 안내한다)

    private static func symbol<T>(_ path: String, _ name: String, as type: T.Type) -> T? {
        dlopen(path, RTLD_LAZY).flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) }
    }

    private static func send(_ command: UInt32) -> PressFailure? {
        typealias Send = @convention(c) (UInt32, CFDictionary?) -> Bool
        let path = "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote"
        guard let send = symbol(path, "MRMediaRemoteSendCommand", as: Send.self), send(command, nil) else { return .needsPermission }
        return nil
    }

    static func lockScreen() -> PressFailure? {
        typealias Lock = @convention(c) () -> Int32
        let path = "/System/Library/PrivateFrameworks/login.framework/Versions/Current/login"
        guard let lock = symbol(path, "SACLockScreenImmediate", as: Lock.self), lock() == 0 else { return .needsPermission }
        return nil
    }
}
