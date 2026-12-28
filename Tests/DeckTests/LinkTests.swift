import Foundation
import Network
import Testing
@testable import DeckCore
@testable import DeckLink

/// 실제 TLS 연결을 이 맥 안에서 맺어 확인한다.
@MainActor struct LinkTests {
    let button = DeckButton(title: "Safari", symbol: "safari", action: .openApp(bundleID: "com.apple.Safari"))

    func makeServer(devices: [PairedDevice] = []) -> DeckServer {
        let server = DeckServer(macID: "test-\(UUID().uuidString.prefix(8))", devices: devices)
        let deck = Deck(revision: 3, pages: [DeckPage(name: "업무", buttons: [button])])
        server.layout = { DeckLayout(deck: deck, icon: { _ in nil }) }
        return server
    }

    func makeClient(_ server: DeckServer, mac: PairedMac? = nil) -> DeckClient {
        DeckClient(mac: mac) { [weak server] in
            server?.port.map { .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: $0)!) }
        }
    }

    func mac(_ server: DeckServer, _ device: PairedDevice, key: Data? = nil) -> PairedMac {
        PairedMac(macID: server.macID, name: "맥", deviceID: device.id, key: key ?? device.key)
    }

    func wait(_ seconds: Double = 8, until done: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if done() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return done()
    }

    @Test func pairPressReconnectRevoke() async {
        let server = makeServer()
        var pressed: [UUID] = []
        server.perform = { id, done in pressed.append(id); done(nil) }
        let code = server.beginPairing(macName: "맥")
        let client = makeClient(server)
        var saved: PairedMac?
        var results: [PressFailure?] = []
        client.onPaired = { saved = $0 }
        client.onResult = { results.append($1) }
        client.pair(code, deviceName: "아이폰")
        #expect(await wait { client.phase == .connected })
        #expect(server.devices.map(\.name) == ["아이폰"])
        #expect(server.pairingCode == nil)

        #expect(client.press(button.id))
        #expect(await wait { results.count == 1 })
        #expect(pressed == [button.id] && results[0] == nil)

        // 앱을 껐다 켠 것처럼 저장된 정보로 다시 잇는다.
        client.stop()
        #expect(!client.press(button.id))
        let again = makeClient(server, mac: saved)
        again.start()
        #expect(await wait { again.phase == .connected })

        server.revoke(saved!.deviceID)
        #expect(await wait { again.phase == .stopped(RejectReason.revoked.text) })
        #expect(server.devices.isEmpty)
    }

    @Test func severalDevicesEachUseTheirOwnKey() async {
        let devices = (1...3).map { PairedDevice(name: "\($0)") }
        let server = makeServer(devices: devices)
        server.start()
        let clients = devices.map { makeClient(server, mac: mac(server, $0)) }
        clients.forEach { $0.start() }
        #expect(await wait { clients.allSatisfy { $0.phase == .connected } })
        #expect(server.connectedDevices == Set(devices.map(\.id)))
    }

    /// 등록된 다른 기기(b)의 키로 연결한 뒤 a라고 속이는 경우.
    @Test func impersonationIsRefused() async {
        let a = PairedDevice(name: "a"), b = PairedDevice(name: "b")
        let server = makeServer(devices: [a, b])
        server.start()
        #expect(await wait { server.port != nil })
        guard let port = server.port else { return }
        let channel = Channel(NWConnection(
            to: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!),
            using: Transport.parameters(keys: [(b.id.uuidString, b.key)])))
        var rejected = false
        channel.onMessage = { [weak channel] message in
            if case .challenge(_, let nonce) = message {
                channel?.send(.hello(deviceID: a.id, proof: Secret.proof(key: b.key, nonce: nonce)))
            }
            if message == .reject(.notAllowed) { rejected = true }
        }
        channel.start()
        #expect(await wait { rejected })
        #expect(server.connectedDevices.isEmpty)
    }

    @Test func wrongKeyIsRefused() async {
        let a = PairedDevice(name: "a")
        let server = makeServer(devices: [a])
        server.start()
        let wrong = makeClient(server, mac: mac(server, a, key: Secret.random()))
        wrong.start()
        #expect(await !wait(2) { wrong.phase == .connected })
        wrong.stop()
        #expect(server.connectedDevices.isEmpty)
    }

    @Test func usedPairingCodeIsRefused() async {
        let server = makeServer()
        let code = server.beginPairing(macName: "맥")
        let first = makeClient(server)
        first.pair(code, deviceName: "1")
        #expect(await wait { first.phase == .connected })
        let second = makeClient(server)
        second.pair(code, deviceName: "2")
        #expect(await !wait(2) { second.phase == .connected })
        second.stop()
        #expect(server.devices.count == 1)
    }

    @Test func oldRevisionIsNotExecuted() async {
        let device = PairedDevice(name: "a")
        let server = makeServer(devices: [device])
        var count = 0
        server.perform = { _, done in count += 1; done(nil) }
        server.start()
        let client = makeClient(server, mac: mac(server, device))
        var result: PressFailure?
        client.onResult = { result = $1 }
        client.start()
        #expect(await wait { client.phase == .connected })
        server.layout = { DeckLayout(revision: 4, pages: []) }
        client.press(button.id)
        #expect(await wait { result == .outdatedLayout })
        #expect(await wait { client.layout?.revision == 4 })
        #expect(count == 0)
    }

    @Test func editAndCatalogFromPhone() async {
        let device = PairedDevice(name: "a")
        let server = makeServer(devices: [device])
        var edits: [DeckEdit] = []
        server.edit = { edits.append($0); return $0 == .undo ? .invalidEdit : nil }
        server.catalog = { $0([CatalogItem(id: "lock", group: .system, title: "잠금", symbol: "lock")]) }
        server.start()
        let client = makeClient(server, mac: mac(server, device))
        var results: [PressFailure?] = []
        client.onEditResult = { results.append($0) }
        client.start()
        #expect(await wait { client.phase == .connected })
        client.loadCatalog()
        client.edit(.remove(button: button.id))
        client.edit(.undo)
        #expect(await wait { results.count == 2 && client.catalog?.count == 1 })
        #expect(edits == [.remove(button: button.id), .undo])
        #expect(results == [nil, .invalidEdit])
    }

    @Test func subscriptionReachesMac() async {
        let device = PairedDevice(name: "a")
        let server = makeServer(devices: [device])
        var saves = 0
        var notices = 0
        server.saveDevices = { _ in saves += 1; return true }
        server.onSubscription = { notices += 1 }
        server.start()
        let client = makeClient(server, mac: mac(server, device))
        client.start()
        #expect(await wait { client.phase == .connected })
        #expect(!server.isSubscribed && notices == 0) // 확인 전에는 아무것도 알리지 않는다.
        client.setSubscription(until: Date().addingTimeInterval(60))
        #expect(await wait { server.isSubscribed && notices == 1 })
        // 끊겨 있는 동안 끝난 구독은 다시 이어질 때 전한다.
        client.stop()
        client.setSubscription(until: nil)
        client.start()
        #expect(await wait { !server.isSubscribed && notices == 2 })
        #expect(saves == 2)
        #expect(!PairedDevice(name: "b").isSubscribed())
    }
}
