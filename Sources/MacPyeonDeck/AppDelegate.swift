import AppKit
import DeckCore
import DeckLink
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let keychain = KeychainItem<[PairedDevice]>(service: "kr.macpyeon.MacPyeonDeck", account: "paired-devices")
    private var model: DeckModel!
    private var deck: Deck { model.deck }
    private var editorWindow: NSWindow?
    private var cachedLayout = DeckLayout(revision: 0, pages: [])
    private var server: DeckServer!
    private var statusItem: NSStatusItem!
    private var pairingWindow: NSWindow?
    private let pairing = PairingModel()
    private var devicesBeforePairing: Set<UUID> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        // 아이폰 없이 맥편해 동작 하나를 시험하는 개발용 옵션. 배포 빌드에는 들어가지 않는다.
        if let i = CommandLine.arguments.firstIndex(of: "--macpyeon") { return Self.tryMacPyeon(Array(CommandLine.arguments[(i + 1)...])) }
        #endif
        #if DEBUG
        if let i = CommandLine.arguments.firstIndex(of: "--media"), let key = MediaKey(rawValue: CommandLine.arguments[i + 1]) {
            Sound.shared.start()
            print(DirectControl.run(key)?.rawValue ?? "성공")
            exit(0)
        }
        #endif
        model = DeckModel(deck: DeckStore.load())
        model.onSave = { [unowned self] deck in
            cachedLayout = DeckLayout(deck: deck, slots: model.slots, icon: Icons.png)
            server.broadcastLayout()
        }
        NSApp.mainMenu = Self.mainMenu()

        var saved: [PairedDevice]?
        var readable = true
        do { saved = try keychain.load() } catch { readable = false }
        server = DeckServer(macID: Self.macID(), devices: saved ?? [])
        model.isSubscribed = { [unowned self] in server.isSubscribed }
        cachedLayout = DeckLayout(deck: deck, slots: model.slots, icon: Icons.png)
        server.onSubscription = { [unowned self] in subscriptionChanged() }
        // 읽지 못한 목록을 새 목록으로 덮어쓰지 않는다.
        server.saveDevices = { [keychain] in readable && keychain.save($0) }
        server.layout = { [unowned self] in cachedLayout }
        server.buttonStates = { [unowned self] in buttonStates() }
        server.perform = { [unowned self] id, done in
            guard let button = deck.button(id) else { return done(.unknownButton) }
            guard !deck.locked(slots: model.slots).contains(id) else { return done(.slotLocked) }
            ActionRunner.run(button.action, done: done)
        }
        server.slide = { [unowned self] id, value, done in
            guard let button = deck.button(id), case .level(let level) = button.action else { return done(.unknownButton) }
            guard !deck.locked(slots: model.slots).contains(id) else { return done(.slotLocked) }
            ActionRunner.slide(level, to: value, done: done)
        }
        server.edit = { [unowned self] change in
            Self.phoneEditing ? model.applyFromPhone(change) : .editingOff
        }
        server.catalog = Catalog.load
        server.onChange = { [unowned self] in serverChanged() }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateIcon()

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [unowned self] _ in server.broadcastState() }
        }

        MacPyeonLink.shared.onChange = { [unowned self] in stateChangedSoon() }
        MacPyeonLink.shared.start()
        Sound.shared.onChange = { [unowned self] in stateChangedSoon() }
        Sound.shared.start()

        server.start()
        #if DEBUG
        // 카메라 없이 시험하기 위한 개발용 옵션. 배포 빌드에는 들어가지 않는다.
        if CommandLine.arguments.contains("--print-pairing") {
            FileHandle.standardOutput.write(Data((server.beginPairing(macName: Self.macName).text + "\n").utf8))
            return
        }
        #endif
        ActionRunner.onNeedsPermission = { [unowned self] in showSetup() }
        model.onSaveFailed = { [unowned self] in saveFailed() }
        if DeckStore.unreadable { saveFailed() }
        if !readable {
            Self.alert("연결된 아이폰 목록을 읽지 못했어요", "맥편해덱을 다시 열고, 키체인 접근을 묻는 창이 뜨면 허용해 주세요.")
        } else if server.devices.isEmpty { showPairing() }
        else if !UserDefaults.standard.bool(forKey: "setupShown") { showSetup() }
    }

    #if DEBUG
    private static func tryMacPyeon(_ names: [String]) {
        func log(_ text: String) { FileHandle.standardOutput.write(Data((text + "\n").utf8)) }
        let link = MacPyeonLink.shared
        link.onChange = { log("상태 \(link.on.sorted())") }
        link.start()
        Sound.shared.onChange = { log("소리 알림") }
        Sound.shared.start()
        for (i, name) in names.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5 * Double(i + 1)) {
                // volume=0.3 처럼 쓰면 막대를 그 값으로 민다.
                let parts = name.split(separator: "=").map(String.init)
                if parts.count == 2, let level = DeckLevel(rawValue: parts[0]), let value = Double(parts[1]) {
                    log("\(level) 지금 \(ActionRunner.value(of: level).map { "\($0)" } ?? "없음")")
                    ActionRunner.slide(level, to: value) { log("\(name): \($0?.rawValue ?? "성공")") }
                    return DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        log("\(level) 뒤 \(ActionRunner.value(of: level).map { "\($0)" } ?? "없음")")
                    }
                }
                guard let command = MacPyeonCommand(rawValue: name) else { return log("\(name): 모르는 동작") }
                link.run(command) { log("\(name): \($0?.rawValue ?? "성공")") }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5 * Double(names.count + 2)) { exit(0) }
    }
    #endif

    // MARK: 상태

    private static var macName: String { Host.current().localizedName ?? "내 맥" }

    /// 네트워크에 알리는 이름. 컴퓨터 이름 대신 뜻 없는 번호를 쓴다.
    private static func macID() -> String {
        if let id = UserDefaults.standard.string(forKey: "macID") { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: "macID")
        return id
    }

    private static var phoneEditing: Bool {
        get { UserDefaults.standard.object(forKey: "phoneEditing") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "phoneEditing") }
    }

    @objc private func togglePhoneEditing() { Self.phoneEditing.toggle() }

    private var stateWork = false
    /// 막대를 미는 동안에는 상태가 쉴 새 없이 바뀌므로 묶어서 알린다.
    private func stateChangedSoon() {
        guard !stateWork else { return }
        stateWork = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.stateWork = false
            self?.server.broadcastState()
        }
    }

    private func buttonStates() -> (active: Set<UUID>, unavailable: Set<UUID>, levels: [UUID: Double]) {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let link = MacPyeonLink.shared
        var active: Set<UUID> = [], unavailable: Set<UUID> = []
        var levels: [UUID: Double] = [:]
        for button in deck.pages.flatMap(\.buttons) {
            switch button.action {
            case .openApp(let id): if running.contains(id) { active.insert(button.id) }
            case .media(.mute): if Sound.shared.isMuted { active.insert(button.id) }
            case .level(let level):
                if let value = ActionRunner.value(of: level) { levels[button.id] = value } else { unavailable.insert(button.id) }
            case .macPyeon(let command):
                if link.on.contains(command.rawValue) { active.insert(button.id) }
                if !link.supports(command) { unavailable.insert(button.id) }
            default: break
            }
        }
        return (active, unavailable, levels)
    }

    private func serverChanged() {
        updateIcon()
        guard pairingWindow?.isVisible == true, case .code = pairing.step, server.pairingCode == nil else { return }
        let added = server.devices.first { !devicesBeforePairing.contains($0.id) }
        UserDefaults.standard.set(true, forKey: "setupShown")
        pairing.step = added.map { .setup($0.name) } ?? .expired
    }

    private func updateIcon() {
        let on = !server.connectedDevices.isEmpty
        let label = on ? "맥편해덱, 아이폰 연결됨" : "맥편해덱, 연결 안 됨"
        statusItem.button?.image = NSImage(
            systemSymbolName: on ? "square.grid.3x2.fill" : "square.grid.3x2", accessibilityDescription: label)
        statusItem.button?.toolTip = label
    }

    // MARK: 메뉴

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let connected = server.connectedDevices
        if server.devices.isEmpty {
            menu.addItem(withTitle: "연결된 아이폰이 없어요", action: nil, keyEquivalent: "")
        }
        for device in server.devices {
            let item = NSMenuItem(
                title: "\(device.name) · \(connected.contains(device.id) ? "연결됨" : "연결 안 됨")",
                action: nil, keyEquivalent: "")
            let submenu = NSMenu()
            let revoke = NSMenuItem(title: "연결 해제…", action: #selector(revokeDevice(_:)), keyEquivalent: "")
            revoke.target = self
            revoke.representedObject = device.id
            submenu.addItem(revoke)
            item.submenu = submenu
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let edit = NSMenuItem(title: "버튼판 편집…", action: #selector(showEditor), keyEquivalent: "")
        edit.target = self
        menu.addItem(edit)
        let add = NSMenuItem(title: "아이폰 연결하기…", action: #selector(showPairing), keyEquivalent: "")
        add.target = self
        menu.addItem(add)
        let setup = NSMenuItem(title: "설정 확인…", action: #selector(showSetup), keyEquivalent: "")
        setup.target = self
        menu.addItem(setup)
        menu.addItem(.separator())
        let phone = NSMenuItem(title: "아이폰에서 편집 허용", action: #selector(togglePhoneEditing), keyEquivalent: "")
        phone.target = self
        phone.state = Self.phoneEditing ? .on : .off
        menu.addItem(phone)
        let login = NSMenuItem(title: "로그인할 때 실행", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(withTitle: "맥편해덱 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc private func revokeDevice(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let device = server.devices.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = "\(device.name)의 연결을 해제할까요?"
        alert.informativeText = "다시 쓰려면 QR 코드를 새로 찍어야 해요."
        alert.addButton(withTitle: "연결 해제")
        alert.addButton(withTitle: "취소")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            let saved = server.revoke(id)
            subscriptionChanged()
            if !saved {
                Self.alert("연결은 끊었지만 저장하지 못했어요",
                           "맥편해덱을 다시 열면 이 아이폰이 다시 연결될 수 있어요. 다시 연 뒤 목록에 남아 있으면 한 번 더 해제해 주세요.")
            }
        }
    }

    private var warnedSave = false
    /// 한 번만 알린다. 저장 중에 창이 떠서 아이폰 응답이 늦어지지 않게 다음 차례에 띄운다.
    private func saveFailed() {
        guard !warnedSave else { return }
        warnedSave = true
        RunLoop.main.perform {
            Self.alert("버튼판을 저장하지 못했어요", DeckStore.unreadable
                ? "저장된 버튼판을 읽을 수 없어 기본 버튼판을 보여 줘요. 원래 파일은 그대로 있어요. 지금 바꾸는 내용은 저장되지 않아요."
                : "저장 공간을 확인해 주세요. 저장되지 않은 편집은 맥편해덱을 끄면 사라져요.")
        }
    }

    private static func alert(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    /// 구독이 시작되거나 끝나 칸 수가 달라졌으면 새로 보낸다.
    private func subscriptionChanged() {
        guard cachedLayout.slots != model.slots else { return }
        model.objectWillChange.send()
        cachedLayout = DeckLayout(deck: deck, slots: model.slots, icon: Icons.png)
        server.broadcastLayout()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            NSAlert(error: error).runModal()
        }
    }

    /// 메뉴 막대 앱이라 보이지는 않지만, 편집 창에서 복사·붙여넣기·실행 취소 단축키가 되려면 필요하다.
    private static func mainMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String)]) {
            let menu = NSMenu(title: title)
            items.forEach { menu.addItem(withTitle: $0.0, action: $0.1, keyEquivalent: $0.2) }
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        add("맥편해덱", [("맥편해덱 종료", #selector(NSApplication.terminate(_:)), "q")])
        add("편집", [
            ("실행 취소", #selector(undoEdit), "z"), ("실행 복귀", #selector(redoEdit), "Z"),
            ("오려두기", #selector(NSText.cut(_:)), "x"), ("복사하기", #selector(NSText.copy(_:)), "c"),
            ("붙여넣기", #selector(NSText.paste(_:)), "v"), ("전체 선택", #selector(NSText.selectAll(_:)), "a"),
        ])
        add("윈도우", [("닫기", #selector(NSWindow.performClose(_:)), "w")])
        return main
    }

    // MARK: 편집 창

    @objc private func showEditor() {
        if editorWindow == nil {
            let view = EditorView(model: model, test: { button, done in ActionRunner.run(button.action, done: done) })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "맥편해덱 버튼판"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(NSSize(width: 960, height: 720))
            window.center()
            window.setFrameAutosaveName("editor")
            editorWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        editorWindow?.makeKeyAndOrderFront(nil)
    }

    /// 글자를 입력하는 중이면 그 칸의 입력을, 아니면 버튼판 편집을 되돌린다.
    private var currentUndo: UndoManager? {
        if let text = NSApp.keyWindow?.firstResponder as? NSText, let undo = text.undoManager, undo.canUndo || undo.canRedo {
            return undo
        }
        return NSApp.keyWindow === editorWindow ? model.undo : nil
    }

    @objc private func undoEdit() { if let undo = currentUndo, undo.canUndo { undo.undo() } }
    @objc private func redoEdit() { if let undo = currentUndo, undo.canRedo { undo.redo() } }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showEditor()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { model?.flush() }

    // MARK: 연결 창

    @objc private func showPairing() {
        newCode()
        openPairingWindow()
    }

    @objc private func showSetup() {
        UserDefaults.standard.set(true, forKey: "setupShown")
        if pairingWindow?.isVisible == true, case .code = pairing.step { return } // QR을 찍는 중이면 그대로 둔다.
        pairing.step = .setup(nil)
        openPairingWindow()
    }

    private func openPairingWindow() {
        if pairingWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: PairingView(model: pairing)))
            window.title = "맥편해덱 연결"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            pairingWindow = window
            pairing.renew = { [unowned self] in newCode() }
            pairing.close = { [unowned self] in pairingWindow?.close() }
        }
        NSApp.activate(ignoringOtherApps: true)
        pairingWindow?.makeKeyAndOrderFront(nil)
    }

    private func newCode() {
        devicesBeforePairing = Set(server.devices.map(\.id))
        pairing.step = .code(server.beginPairing(macName: Self.macName).text)
    }

    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === pairingWindow { server.endPairing() }
    }
}
