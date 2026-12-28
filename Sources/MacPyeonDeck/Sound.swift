import AudioToolbox
import CoreAudio
import DeckCore
import Foundation

/// 기본 출력 장치와 마이크의 크기. 키보드나 제어 센터에서 바꾼 것도 알아챈다.
final class Sound {
    static let shared = Sound()
    var onChange: () -> Void = {}

    private final class Side {
        let input: Bool
        var device: AudioDeviceID = 0
        init(input: Bool) { self.input = input }

        var scope: AudioObjectPropertyScope { input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput }
        var volume: AudioObjectPropertyAddress { at(kAudioHardwareServiceDeviceProperty_VirtualMainVolume) }
        var mute: AudioObjectPropertyAddress { at(kAudioDevicePropertyMute) }
        private func at(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        }
        var choice: AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(
                mSelector: input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        }
    }

    private let output = Side(input: false), input = Side(input: true)
    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private lazy var listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        self?.follow()
        self?.onChange()
    }

    func start() {
        for side in [output, input] {
            var choice = side.choice
            AudioObjectAddPropertyListenerBlock(Self.system, &choice, .main, listener)
        }
        follow()
    }

    /// 쓰는 장치가 바뀌면 새 장치를 지켜본다.
    private func follow() {
        for side in [output, input] {
            let now: AudioDeviceID = Self.read(Self.system, side.choice, 0) ?? 0
            guard now != side.device else { continue }
            for var at in [side.volume, side.mute] {
                if side.device != 0 { AudioObjectRemovePropertyListenerBlock(side.device, &at, .main, listener) }
                if now != 0 { AudioObjectAddPropertyListenerBlock(now, &at, .main, listener) }
            }
            side.device = now
        }
    }

    private static func read<T>(_ id: AudioObjectID, _ at: AudioObjectPropertyAddress, _ start: T) -> T? {
        var at = at, value = start, size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(id, &at), AudioObjectGetPropertyData(id, &at, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private static func write<T>(_ id: AudioObjectID, _ at: AudioObjectPropertyAddress, _ value: T) -> Bool {
        var at = at, value = value, settable: DarwinBoolean = false
        guard AudioObjectHasProperty(id, &at), AudioObjectIsPropertySettable(id, &at, &settable) == noErr, settable.boolValue else { return false }
        return AudioObjectSetPropertyData(id, &at, 0, nil, UInt32(MemoryLayout<T>.size), &value) == noErr
    }

    private static func canWrite(_ id: AudioObjectID, _ at: AudioObjectPropertyAddress) -> Bool {
        var at = at, settable: DarwinBoolean = false
        return AudioObjectHasProperty(id, &at) && AudioObjectIsPropertySettable(id, &at, &settable) == noErr && settable.boolValue
    }

    var isMuted: Bool { Self.read(output.device, output.mute, UInt32(0)) ?? 0 != 0 }

    func toggleMute() -> PressFailure? {
        Self.write(output.device, output.mute, UInt32(isMuted ? 0 : 1)) ? nil : .volumeFixed
    }

    /// 0...1. 맥에서 조절할 수 없는 장치(일부 모니터 스피커 등)면 nil. 소리가 꺼져 있으면 0.
    func volume(input isInput: Bool) -> Double? {
        let side = isInput ? input : output
        guard Self.canWrite(side.device, side.volume), let value = Self.read(side.device, side.volume, Float32(0)) else { return nil }
        return !isInput && isMuted ? 0 : Double(value)
    }

    func setVolume(_ value: Double, input isInput: Bool) -> PressFailure? {
        let side = isInput ? input : output
        guard Self.write(side.device, side.volume, Float32(min(1, max(0, value)))) else { return isInput ? .micFixed : .volumeFixed }
        // 키보드의 볼륨 키처럼, 소리를 키우면 음소거가 풀린다. 마이크는 몰래 켜지지 않게 그대로 둔다.
        if !isInput, value > 0, isMuted { _ = Self.write(side.device, side.mute, UInt32(0)) }
        return nil
    }
}
