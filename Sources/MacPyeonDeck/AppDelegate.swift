import AppKit
import DeckCore
import DeckLink
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let keychain = KeychainItem<[PairedDevice]>(service: "kr.macpyeon.MacPyeonDeck", account: "devices")
    private var deck = Deck(pages: [])
    private var cachedLayout = DeckLayout(revision: 0, pages: [])
    private var server: DeckServer!
    private var statusItem: NSStatusItem!
    private var pairingWindow: NSWindow?
    private let pairing = PairingModel()
    private var devicesBeforePairing: Set<UUID> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        deck = DeckStore.load()
        cachedLayout = DeckLayout(deck: deck, icon: { ActionRunner.iconPNG(for: $0.action) })

        server = DeckServer(macID: Self.macID(), devices: keychain.load() ?? [])
        server.saveDevices = { [keychain] in keychain.save($0) }
        server.layout = { [unowned self] in cachedLayout }
        server.activeButtons = { [unowned self] in runningButtons() }
        server.perform = { [unowned self] id, done in
            guard let button = deck.button(id) else { return done(.unknownButton) }
            ActionRunner.run(button.action, done: done)
        }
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

        server.start()
        #if DEBUG
        // 카메라 없이 시험하기 위한 개발용 옵션. 배포 빌드에는 들어가지 않는다.
        if CommandLine.arguments.contains("--print-pairing") {
            FileHandle.standardOutput.write(Data((server.beginPairing(macName: Self.macName).text + "\n").utf8))
            return
        }
        #endif
        if server.devices.isEmpty { showPairing() }
    }

    // MARK: 상태

    private static var macName: String { Host.current().localizedName ?? "내 맥" }

    /// 네트워크에 알리는 이름. 컴퓨터 이름 대신 뜻 없는 번호를 쓴다.
    private static func macID() -> String {
        if let id = UserDefaults.standard.string(forKey: "macID") { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: "macID")
        return id
    }

    private func runningButtons() -> Set<UUID> {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        return Set(deck.pages.flatMap(\.buttons).filter {
            if case .openApp(let id) = $0.action { return running.contains(id) }
            return false
        }.map(\.id))
    }

    private func serverChanged() {
        updateIcon()
        guard pairingWindow?.isVisible == true, case .code = pairing.step, server.pairingCode == nil else { return }
        let added = server.devices.first { !devicesBeforePairing.contains($0.id) }
        pairing.step = added.map { .connected($0.name) } ?? .expired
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
        let add = NSMenuItem(title: "아이폰 연결하기…", action: #selector(showPairing), keyEquivalent: "")
        add.target = self
        menu.addItem(add)
        menu.addItem(.separator())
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
        if alert.runModal() == .alertFirstButtonReturn { server.revoke(id) }
    }

    // MARK: 연결 창

    @objc private func showPairing() {
        if pairingWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: PairingView(model: pairing)))
            window.title = "아이폰 연결하기"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            pairingWindow = window
            pairing.renew = { [unowned self] in newCode() }
        }
        newCode()
        NSApp.activate(ignoringOtherApps: true)
        pairingWindow?.makeKeyAndOrderFront(nil)
    }

    private func newCode() {
        devicesBeforePairing = Set(server.devices.map(\.id))
        pairing.step = .code(server.beginPairing(macName: Self.macName).text)
    }

    func windowWillClose(_ notification: Notification) { server.endPairing() }
}
