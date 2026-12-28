import AppKit
import DeckCore

enum ActionRunner {
    typealias Done = (PressFailure?) -> Void
    /// 권한이 없어 실행하지 못했을 때 맥에 설정 창을 띄운다.
    static var onNeedsPermission: () -> Void = {}

    static func run(_ action: DeckAction, done: @escaping Done) {
        guard isInUse else { return done(.macLocked) }
        guard action.isConfigured else { return done(.notConfigured) }
        if action.needsAccessibility && !AXIsProcessTrusted() {
            onNeedsPermission()
            return done(.needsPermission)
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true

        switch action {
        case .openApp(let bundleID):
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                return done(.appNotFound)
            }
            NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
                DispatchQueue.main.async { done(error == nil ? nil : .failed) }
            }
        case .hideApp(let bundleID):
            running(bundleID).forEach { $0.hide() }
            done(nil)
        case .quitApp(let bundleID):
            // 저장하지 않은 문서가 있으면 앱이 직접 물어본다(강제 종료하지 않음).
            running(bundleID).forEach { $0.terminate() }
            done(nil)
        case .openURL(let url):
            NSWorkspace.shared.open(url, configuration: config) { _, error in
                DispatchQueue.main.async { done(error == nil ? nil : .failed) }
            }
        case .openFile(let path):
            guard FileManager.default.fileExists(atPath: path) else { return done(.fileNotFound) }
            NSWorkspace.shared.open(URL(fileURLWithPath: path), configuration: config) { _, error in
                DispatchQueue.main.async { done(error == nil ? nil : .failed) }
            }
        case .hotkey(let key):
            KeySender.post(key.keyCode, flags: CGEventFlags(rawValue: key.flags))
            done(nil)
        case .text(let text):
            KeySender.paste(text)
            done(nil)
        case .media(let key):
            // 권한이 있으면 키보드의 키처럼 보내 화면에 음량 표시도 뜨게 한다.
            guard AXIsProcessTrusted() else { return done(DirectControl.run(key)) }
            KeySender.post(key)
            done(nil)
        case .lockScreen:
            guard AXIsProcessTrusted() else { return done(DirectControl.lockScreen()) }
            KeySender.post(12, flags: [.maskControl, .maskCommand]) // ⌃⌘Q
            done(nil)
        case .shortcut(let name):
            Shortcuts.run(name) { done($0 ? nil : .failed) }
        case .macPyeon(let command):
            MacPyeonLink.shared.run(command, done: done)
        case .folder, .level:
            done(nil)
        }
    }

    static func slide(_ level: DeckLevel, to value: Double, done: @escaping Done) {
        guard isInUse else { return done(.macLocked) }
        switch level {
        case .volume: done(Sound.shared.setVolume(value, input: false))
        case .micVolume: done(Sound.shared.setVolume(value, input: true))
        case .brightness: MacPyeonLink.shared.setBrightness(value, done: done)
        }
    }

    /// 지금 값(0...1). 조절할 수 없으면 nil.
    static func value(of level: DeckLevel) -> Double? {
        switch level {
        case .volume: return Sound.shared.volume(input: false)
        case .micVolume: return Sound.shared.volume(input: true)
        case .brightness: return MacPyeonLink.shared.brightness
        }
    }

    private static func running(_ bundleID: String) -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    }

    /// 이 사용자의 화면이 열려 있는지. 잠겼거나 다른 사용자로 전환했거나 알 수 없으면 false.
    static var isInUse: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any],
              session[kCGSessionOnConsoleKey as String] as? Bool == true else { return false }
        return session["CGSSessionScreenIsLocked"] as? Bool != true
    }
}

enum KeySender {
    static func post(_ key: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { continue }
            event.flags = flags
            event.post(tap: .cghidEventTap)
        }
    }

    /// 키보드의 볼륨·재생 키를 누른 것처럼 보낸다.
    static func post(_ key: MediaKey) {
        let code: Int
        switch key {
        case .volumeUp: code = 0
        case .volumeDown: code = 1
        case .mute: code = 7
        case .playPause: code = 16
        case .next: code = 17
        case .previous: code = 18
        }
        for state in [0xA, 0xB] {
            NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                data1: code << 16 | state << 8, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    /// 되돌리기를 기다리는 원래 클립보드. 잇따라 눌러도 처음 내용을 지킨다.
    private static var original: (items: [NSPasteboardItem], change: Int)?

    /// 한글 입력 상태에서도 깨지지 않게 클립보드로 붙여넣고, 원래 클립보드를 되돌린다.
    static func paste(_ text: String) {
        let board = NSPasteboard.general
        let saved: [NSPasteboardItem]
        if let original, original.change == board.changeCount {
            saved = original.items
        } else {
            saved = (board.pasteboardItems ?? []).map { item in
                let copy = NSPasteboardItem()
                for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
                return copy
            }
        }
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // 클립보드 기록 앱들이 저장하지 않도록 하는 관례 표시.
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        board.clearContents()
        board.writeObjects([item])
        let change = board.changeCount
        original = (saved, change)
        post(9, flags: .maskCommand) // ⌘V
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            // 다시 눌렀으면 그쪽이 되돌린다. 그사이 사용자가 새로 복사했으면 건드리지 않는다.
            guard original?.change == change else { return }
            original = nil
            guard board.changeCount == change else { return }
            board.clearContents()
            if !saved.isEmpty { board.writeObjects(saved) }
        }
    }
}

/// macOS 단축어 앱.
enum Shortcuts {
    static func list(_ done: @escaping ([String]) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["list"]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            var names: [String] = []
            if (try? process.run()) != nil {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                names = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
            }
            DispatchQueue.main.async { done(names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }) }
        }
    }

    static func run(_ name: String, done: @escaping (Bool) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["run", name]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { p in DispatchQueue.main.async { done(p.terminationStatus == 0) } }
        do { try process.run() } catch { done(false) }
    }
}
