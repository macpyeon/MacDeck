import DeckCore
import DeckLink
import SwiftUI

@main
struct MacPyeonDeckApp: App {
    @StateObject private var session = Session()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView(session: session, client: session.client)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    switch phase {
                    case .active:
                        #if DEBUG
                        // 카메라 없이 화면을 시험하기 위한 옵션. 배포 빌드에는 들어가지 않는다.
                        if session.client.mac == nil,
                           let code = UserDefaults.standard.string(forKey: "pair").flatMap(PairingCode.init(text:)) {
                            session.client.pair(code, deviceName: "시험용 아이폰")
                        }
                        #endif
                        session.store.start()
                        session.client.start() // 이미 잇는 중이면 아무 일도 하지 않는다.
                    case .background: session.client.stop()
                    default: break
                    }
                }
        }
    }
}

/// 등록 정보와 마지막 버튼판을 저장하고 연결을 이어 준다.
@MainActor
final class Session: ObservableObject {
    let client: DeckClient
    let store = Store()
    @Published var notice: String?
    @Published var failedButton: UUID?
    private var noticeID = 0

    private let keychain = KeychainItem<PairedMac>(service: "kr.macpyeon.MacPyeonDeck.ios", account: "mac")
    private let layoutFile = URL.applicationSupportDirectory.appending(path: "layout.json")

    init() {
        // 키체인은 앱을 지워도 남으므로, 새로 설치한 경우에는 옛 등록을 지운다.
        if !UserDefaults.standard.bool(forKey: "installed") {
            keychain.delete()
            UserDefaults.standard.set(true, forKey: "installed")
        }
        let mac = try? keychain.load()
        let layout = mac == nil ? nil : (try? Data(contentsOf: layoutFile))
            .flatMap { try? JSONDecoder().decode(DeckLayout.self, from: $0) }
        client = DeckClient(mac: mac, layout: layout)
        store.onUpdate = { [client] in client.setSubscription(until: $0) }
        client.onPaired = { [weak self, keychain] in
            if !keychain.save($0) { self?.show("등록을 저장하지 못했어요. 앱을 다시 켜면 QR을 다시 찍어야 해요", button: nil) }
        }
        client.onLayout = { [layoutFile] layout in
            try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try? JSONEncoder().encode(layout).write(to: layoutFile, options: .atomic)
        }
        client.onResult = { [weak self] button, failure in
            guard let failure else { return }
            self?.show(failure.text, button: button)
        }
        client.onEditResult = { [weak self] failure in
            if let failure { self?.show(failure == .failed ? "바꾸지 못했어요" : failure.text, button: nil) }
        }
    }

    func press(_ button: UUID) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if !client.press(button) { show("맥과 연결되지 않았어요", button: button) }
    }

    func edit(_ change: DeckEdit) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        client.edit(change)
    }

    func forgetMac() {
        client.forget()
        keychain.delete()
        try? FileManager.default.removeItem(at: layoutFile)
    }

    private func show(_ text: String, button: UUID?) {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        notice = text
        failedButton = button
        noticeID += 1
        let id = noticeID
        UIAccessibility.post(notification: .announcement, argument: text)
        Task {
            try? await Task.sleep(for: .seconds(2))
            if noticeID == id { notice = nil; failedButton = nil }
        }
    }
}
