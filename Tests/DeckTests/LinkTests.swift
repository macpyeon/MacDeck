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

    /// QR이 나중에 새도 녹화해 둔 등록 통신을 풀 수 없어야 한다(순방향 비밀성).
    @Test func connectionUsesForwardSecrecy() async {
        let a = PairedDevice(name: "a")
        let server = makeServer(devices: [a])
        server.start()
        #expect(await wait { server.port != nil })
        guard let port = server.port else { return }
        let connection = NWConnection(
            to: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!),
            using: Transport.parameters(keys: [(a.id.uuidString, a.key)]))
        let channel = Channel(connection)
        channel.start()
        #expect(await wait { connection.state == .ready })
        let tls = connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata
        #expect(tls.map { sec_protocol_metadata_get_negotiated_tls_ciphersuite($0.securityProtocolMetadata).rawValue } == Transport.cipherSuite)
        channel.close()
    }

    @Test func expiredCodeIsRefusedEvenIfTimerIsLate() async {
        let server = makeServer()
        let code = server.beginPairing(macName: "맥", lifetime: 0.6)
        #expect(await wait { server.port != nil })
        guard let port = server.port else { return }
        let channel = Channel(NWConnection(
            to: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!),
            using: Transport.parameters(keys: [(Transport.pairingIdentity, code.secret)])))
        var nonce: Data?
        var answer: Message?
        channel.onMessage = { if case .challenge(_, let n) = $0 { nonce = n } else { answer = $0 } }
        channel.start()
        #expect(await wait { nonce != nil })
        try? await Task.sleep(for: .milliseconds(800))
        if let nonce { channel.send(.pair(proof: Secret.proof(key: code.secret, nonce: nonce), deviceName: "늦음")) }
        #expect(await wait { answer == .reject(.pairingExpired) })
        #expect(server.devices.isEmpty)
    }

    /// 아이폰이 꺼져 있던 사이 해제되면, 이어지지 않는 이유를 알려 준다.
    @Test func revokedWhileAwayIsExplained() async {
        let a = PairedDevice(name: "a"), b = PairedDevice(name: "b")
        let server = makeServer(devices: [a, b])
        server.start()
        server.revoke(a.id)
        let client = makeClient(server, mac: mac(server, a))
        client.start()
        #expect(await wait(15) { client.refused })
        #expect(client.phase != .connected)
        client.stop()
    }

    @Test func activatingAppDoesNotCancelPairing() async {
        let old = PairedDevice(name: "옛 맥")
        let server = makeServer()
        let client = makeClient(server, mac: PairedMac(macID: "old", name: "옛 맥", deviceID: old.id, key: old.key))
        client.pair(server.beginPairing(macName: "새 맥"), deviceName: "아이폰")
        for _ in 0..<5 { client.start(); try? await Task.sleep(for: .milliseconds(20)) }
        #expect(await wait { client.phase == .connected })
        #expect(client.mac?.name == "새 맥")
    }

    @Test func strangersAreLimited() async {
        let a = PairedDevice(name: "a")
        let server = makeServer(devices: [a])
        server.start()
        #expect(await wait { server.port != nil })
        guard let port = server.port else { return }
        // TLS도 맺지 않고 자리만 차지하는 연결.
        let connections = (0..<40).map { _ in
            NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        }
        connections.forEach { $0.start(queue: .main) }
        #expect(await wait { server.strangerCount == DeckServer.maxStrangers })
        #expect(await !wait(1) { server.strangerCount > DeckServer.maxStrangers })
        connections.forEach { $0.cancel() }
        // 자리가 비면 등록된 아이폰은 다시 이어진다.
        let client = makeClient(server, mac: mac(server, a))
        client.start()
        #expect(await wait(12) { client.phase == .connected })
    }

    @Test func manyIconsStillFitInOneMessage() throws {
        let buttons = (0..<500).map { DeckButton(title: "\($0)", symbol: "app", action: .openApp(bundleID: "a")) }
        let layout = DeckLayout(deck: Deck(pages: [DeckPage(name: "p", buttons: buttons)]), icon: { _ in Data(count: 40_000) })
        #expect(try Wire.encode(.layout(layout)).count < Wire.maxLength)
        #expect(layout.pages[0].buttons.count == 500 && layout.pages[0].buttons[0].iconPNG != nil)
    }

    /// 막대를 빠르게 밀어도 요청이 쌓이지 않고 마지막 값이 맥에 닿는다.
    @Test func slidingSendsLastValue() async {
        let device = PairedDevice(name: "a")
        let server = makeServer(devices: [device])
        var level = 0.5
        var received: [Double] = []
        let id = button.id
        server.buttonStates = { ([], [], [id: level]) }
        server.slide = { _, value, done in
            received.append(value)
            // 느린 맥
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { level = value; done(nil); server.broadcastState() }
        }
        server.start()
        let client = makeClient(server, mac: mac(server, device))
        client.start()
        #expect(await wait { client.levels[id] == 0.5 })
        for step in 1...50 {
            client.slide(id, to: 0.5 + Double(step) / 100)
            #expect(client.levels[id] == 0.5 + Double(step) / 100) // 늦게 온 옛 값으로 튀지 않는다.
            try? await Task.sleep(for: .milliseconds(3))
        }
        #expect(await wait { received.last == 1 && level == 1 })
        #expect(received.count < 25)
        // 다 민 뒤에는 맥에서 바뀐 값을 다시 따른다.
        level = 0.2
        server.broadcastState()
        #expect(await wait { client.levels[id] == 0.2 })
        // 범위를 벗어난 값은 보내지 않는다.
        client.slide(id, to: 7)
        #expect(await wait { received.last == 1 })
        client.stop()
        #expect(client.levels.isEmpty)
    }

    /// 무선 왕복이 300ms여도 맥에는 끊기지 않고 계속 닿는다.
    @Test func slidingStaysSmoothOnSlowNetwork() async {
        let device = PairedDevice(name: "a")
        let server = makeServer(devices: [device])
        let id = button.id
        var times: [Date] = []
        server.buttonStates = { ([], [], [id: 0]) }
        server.slide = { _, _, done in
            times.append(Date())
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { done(nil) }
        }
        server.start()
        let client = makeClient(server, mac: mac(server, device))
        client.start()
        #expect(await wait { client.levels[id] == 0 })
        let end = Date().addingTimeInterval(1)
        while Date() < end {
            client.slide(id, to: 1 - end.timeIntervalSinceNow)
            try? await Task.sleep(for: .milliseconds(8))
        }
        #expect(times.count >= 18)
        client.stop()
    }
}
