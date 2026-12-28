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
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active: session.client.start()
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
    @Published var notice: String?
    @Published var failedButton: UUID?

    private let keychain = KeychainItem<PairedMac>(service: "kr.macpyeon.MacPyeonDeck.ios", account: "mac")
    private let layoutFile = URL.applicationSupportDirectory.appending(path: "layout.json")

    init() {
        // 키체인은 앱을 지워도 남으므로, 새로 설치한 경우에는 옛 등록을 지운다.
        if !UserDefaults.standard.bool(forKey: "installed") {
            keychain.delete()
            UserDefaults.standard.set(true, forKey: "installed")
        }
        let mac = keychain.load()
        let layout = mac == nil ? nil : (try? Data(contentsOf: layoutFile))
            .flatMap { try? JSONDecoder().decode(DeckLayout.self, from: $0) }
        client = DeckClient(mac: mac, layout: layout)
        client.onPaired = { [keychain] in keychain.save($0) }
        client.onLayout = { [layoutFile] layout in
            try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try? JSONEncoder().encode(layout).write(to: layoutFile, options: .atomic)
        }
        client.onResult = { [weak self] button, failure in
            guard let failure else { return }
            self?.show(failure.text, button: button)
        }
    }

    func press(_ button: UUID) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if !client.press(button) { show("맥과 연결되지 않았어요", button: button) }
    }

    func forgetMac() {
        client.forget()
        keychain.delete()
        try? FileManager.default.removeItem(at: layoutFile)
    }

    private func show(_ text: String, button: UUID) {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        notice = text
        failedButton = button
        UIAccessibility.post(notification: .announcement, argument: text)
        Task {
            try? await Task.sleep(for: .seconds(2))
            if failedButton == button { notice = nil; failedButton = nil }
        }
    }
}
