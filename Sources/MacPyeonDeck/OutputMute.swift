import CoreAudio
import Foundation

/// 기본 출력 장치의 소리가 꺼졌는지 지켜본다.
final class OutputMute {
    static let shared = OutputMute()
    var onChange: () -> Void = {}
    private(set) var isMuted = false
    private var device: AudioDeviceID = 0
    private lazy var listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.refresh() }

    private var output = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
    private var mute = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    func start() {
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &output, .main, listener)
        refresh()
    }

    private func refresh() {
        var current: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &output, 0, nil, &size, &current)
        if current != device {
            if device != 0 { AudioObjectRemovePropertyListenerBlock(device, &mute, .main, listener) }
            device = current
            if device != 0 { AudioObjectAddPropertyListenerBlock(device, &mute, .main, listener) }
        }
        var value: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        let ok = device != 0 && AudioObjectGetPropertyData(device, &mute, 0, nil, &size, &value) == noErr
        let now = ok && value != 0
        if now != isMuted { isMuted = now; onChange() }
    }
}
