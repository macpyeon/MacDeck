import DeckCore
import Foundation
import Network

/// 맥 쪽 연결. 등록된 아이폰의 누름만 받아 넘긴다. 메인 큐에서만 쓴다.
public final class DeckServer {
    public let macID: String
    public private(set) var devices: [PairedDevice]
    public private(set) var pairingCode: PairingCode?
    public private(set) var port: UInt16?

    /// 등록된 기기나 연결 상태가 바뀌었을 때.
    public var onChange: (() -> Void)?
    /// 기기 목록을 저장한다. 저장에 실패하면 false.
    public var saveDevices: (([PairedDevice]) -> Bool)?
    public var layout: () -> DeckLayout = { DeckLayout(revision: 0, pages: []) }
    public var buttonStates: () -> (active: Set<UUID>, unavailable: Set<UUID>, levels: [UUID: Double]) = { ([], [], [:]) }
    public var perform: (UUID, @escaping (PressFailure?) -> Void) -> Void = { _, done in done(.failed) }

    /// 막대 조절. 값은 0...1로 확인해서 넘긴다.
    public var slide: (UUID, Double, @escaping (PressFailure?) -> Void) -> Void = { _, _, done in done(.failed) }
    public var edit: (DeckEdit) -> PressFailure? = { _ in .editingOff }
    /// 구독 상태를 새로 받았을 때.
    public var onSubscription: (() -> Void)?
    /// 등록된 아이폰 가운데 하나라도 구독 중인지.
    public var isSubscribed: Bool { devices.contains { $0.isSubscribed() } }
    public var catalog: (@escaping ([CatalogItem]) -> Void) -> Void = { $0([]) }

    private final class Client {
        let channel: Channel
        let nonce = Secret.random()
        var deviceID: UUID?
        init(_ channel: Channel) { self.channel = channel }
    }

    private var clients: [ObjectIdentifier: Client] = [:]
    private var recent: [UUID: RecentRequests] = [:]
    private var listener: NWListener?
    private var restarting = false
    private var pairingTimer: Timer?
    private var pairingEnds = Date.distantPast
    /// 신원을 밝히지 않은 연결을 이만큼만 받는다.
    static let maxStrangers = 16

    public init(macID: String, devices: [PairedDevice]) {
        self.macID = macID
        self.devices = devices
    }

    public var connectedDevices: Set<UUID> { Set(clients.values.compactMap(\.deviceID)) }

    var strangerCount: Int { clients.values.filter { $0.deviceID == nil }.count }

    public func start() { restartListener() }

    // MARK: 등록

    /// 새 QR 내용을 만든다. 이전 코드는 바로 못 쓰게 된다.
    @discardableResult
    public func beginPairing(macName: String, lifetime: TimeInterval = PairingCode.lifetime) -> PairingCode {
        let code = PairingCode(macID: macID, macName: macName)
        pairingCode = code
        pairingTimer?.invalidate()
        pairingEnds = Date().addingTimeInterval(lifetime)
        // 메뉴나 파일 고르기 창이 떠 있어도 제때 끝나게 한다.
        let timer = Timer(timeInterval: lifetime, repeats: false) { [weak self] _ in self?.endPairing() }
        RunLoop.main.add(timer, forMode: .common)
        pairingTimer = timer
        restartListener()
        return code
    }

    public func endPairing() {
        pairingTimer?.invalidate()
        pairingTimer = nil
        guard pairingCode != nil else { return }
        pairingCode = nil
        restartListener()
        onChange?()
    }

    /// 저장에 실패하면 false. 지금은 끊기지만 앱을 다시 켜면 되살아날 수 있다.
    @discardableResult
    public func revoke(_ id: UUID) -> Bool {
        let remaining = devices.filter { $0.id != id }
        devices = remaining
        let saved = saveDevices?(remaining) ?? true
        recent[id] = nil
        for client in clients.values where client.deviceID == id {
            client.deviceID = nil
            client.channel.send(.reject(.revoked), thenClose: true)
        }
        restartListener()
        onChange?()
        return saved
    }

    // MARK: 알림

    public func broadcastLayout() {
        let message = Message.layout(layout())
        for client in clients.values where client.deviceID != nil { client.channel.send(message) }
        broadcastState()
    }

    public func broadcastState() {
        let message = stateMessage()
        for client in clients.values where client.deviceID != nil { client.channel.send(message) }
    }

    private func stateMessage() -> Message {
        let states = buttonStates()
        return .state(active: states.active, unavailable: states.unavailable, levels: states.levels)
    }

    // MARK: 받기

    /// 허용할 키 목록은 리스너를 만들 때 정해지므로 바뀔 때마다 다시 만든다. 이미 이어진 연결은 유지된다.
    private func restartListener() {
        guard !restarting else { return }
        guard let old = listener else { return startListener() }
        restarting = true
        listener = nil
        port = nil
        old.stateUpdateHandler = { [weak self] state in
            guard case .cancelled = state, let self else { return }
            self.restarting = false
            self.startListener()
        }
        old.newConnectionHandler = { $0.cancel() }
        if case .failed = old.state { restarting = false; startListener() } else { old.cancel() }
    }

    private func startListener() {
        var keys = devices.map { (identity: $0.id.uuidString, key: $0.key) }
        if let code = pairingCode { keys.append((Transport.pairingIdentity, code.secret)) }
        // 이어질 기기가 없으면 네트워크에 아예 열지 않는다.
        guard !keys.isEmpty, let listener = try? NWListener(using: Transport.parameters(keys: keys)) else { return }
        listener.service = NWListener.Service(name: macID, type: Transport.serviceType)
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self, let listener, self.listener === listener else { return }
            switch state {
            case .ready:
                self.port = listener.port?.rawValue
                self.onChange?()
            case .failed:
                self.listener = nil
                self.port = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                    guard let self, self.listener == nil else { return }
                    self.restartListener()
                }
            default: break
            }
        }
        self.listener = listener
        listener.start(queue: .main)
    }

    private func accept(_ connection: NWConnection) {
        guard strangerCount < Self.maxStrangers else { return connection.cancel() }
        let channel = Channel(connection)
        let client = Client(channel)
        let key = ObjectIdentifier(channel)
        clients[key] = client
        channel.onReady = { [weak client] in
            guard let client else { return }
            client.channel.send(.challenge(version: Wire.version, nonce: client.nonce))
        }
        channel.onMessage = { [weak self, weak client] message in
            guard let self, let client else { return }
            self.handle(message, from: client)
        }
        channel.onClose = { [weak self] _ in
            self?.clients[key] = nil
            self?.onChange?()
        }
        channel.start()
        // 신원을 밝히지 않는 연결은 끊는다.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak client] in
            if let client, client.deviceID == nil { client.channel.close() }
        }
    }

    private func handle(_ message: Message, from client: Client) {
        switch message {
        case .pair(let proof, let name) where client.deviceID == nil:
            guard let code = pairingCode, Date() < pairingEnds, Secret.verify(proof, key: code.secret, nonce: client.nonce) else {
                return client.channel.send(.reject(.pairingExpired), thenClose: true)
            }
            let device = PairedDevice(name: String(name.prefix(60)))
            guard saveDevices?(devices + [device]) ?? true else {
                return client.channel.send(.reject(.notAllowed), thenClose: true)
            }
            devices.append(device)
            client.channel.send(.paired(deviceID: device.id, key: device.key))
            admit(client, as: device.id)
            endPairing()

        case .hello(let id, let proof) where client.deviceID == nil:
            guard let device = devices.first(where: { $0.id == id }),
                  Secret.verify(proof, key: device.key, nonce: client.nonce) else {
                return client.channel.send(.reject(.notAllowed), thenClose: true)
            }
            admit(client, as: id)

        case .press(let request, let button, let revision):
            guard let id = client.deviceID else { return client.channel.close() }
            guard recent[id, default: RecentRequests()].insert(request) else { return }
            guard revision == layout().revision else {
                client.channel.send(.result(request: request, failure: .outdatedLayout))
                client.channel.send(.layout(layout()))
                return
            }
            perform(button) { [weak client] failure in
                client?.channel.send(.result(request: request, failure: failure))
            }

        case .slide(let request, let button, let value, let revision):
            guard let id = client.deviceID, (0...1).contains(value) else { return client.channel.close() }
            guard recent[id, default: RecentRequests()].insert(request) else { return }
            guard revision == layout().revision else {
                client.channel.send(.result(request: request, failure: .outdatedLayout))
                client.channel.send(.layout(layout()))
                return
            }
            slide(button, value) { [weak client] failure in
                client?.channel.send(.result(request: request, failure: failure))
            }

        case .edit(let request, let change):
            guard let id = client.deviceID else { return client.channel.close() }
            guard recent[id, default: RecentRequests()].insert(request) else { return }
            client.channel.send(.result(request: request, failure: edit(change)))

        case .subscription(let until):
            guard let id = client.deviceID else { return client.channel.close() }
            guard let i = devices.firstIndex(where: { $0.id == id }) else { return }
            if devices[i].subscribedUntil != until {
                devices[i].subscribedUntil = until
                _ = saveDevices?(devices)
            }
            onSubscription?()

        case .requestCatalog:
            guard client.deviceID != nil else { return client.channel.close() }
            catalog { [weak client] items in
                // 만드는 동안 해제됐을 수 있다.
                guard let client, client.deviceID != nil else { return }
                client.channel.send(.catalog(items))
            }

        default:
            client.channel.close()
        }
    }

    private func admit(_ client: Client, as id: UUID) {
        // 같은 아이폰이 다시 이어지면 남아 있던 옛 연결을 정리한다.
        for other in clients.values where other !== client && other.deviceID == id { other.channel.close() }
        client.deviceID = id
        client.channel.send(.layout(layout()))
        client.channel.send(stateMessage())
        onChange?()
    }
}
