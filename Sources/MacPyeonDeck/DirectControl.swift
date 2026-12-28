import DeckCore
import Foundation

/// 손쉬운 사용 권한이 없을 때 쓰는 길. 키를 누르는 대신 시스템에 직접 부탁한다.
enum DirectControl {
    static func run(_ key: MediaKey) -> PressFailure? {
        switch key {
        case .volumeUp: return changeVolume(by: 1.0 / 16)
        case .volumeDown: return changeVolume(by: -1.0 / 16)
        case .mute: return Sound.shared.toggleMute()
        case .playPause: return send(2)
        case .next: return send(4)
        case .previous: return send(5)
        }
    }

    /// 소리를 바꾸면 음소거도 풀린다.
    private static func changeVolume(by step: Double) -> PressFailure? {
        guard let now = Sound.shared.volume(input: false) else { return .volumeFixed }
        return Sound.shared.setVolume(now + step, input: false)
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
