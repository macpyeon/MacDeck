import Combine
import DeckCore
import Foundation
import Network

/// 막대의 값(0...1). 밀 때마다 버튼판 전체를 다시 그리지 않게 따로 둔다.
public final class DeckLevels: ObservableObject {
    @Published public internal(set) var values: [UUID: Double] = [:]
}

/// 아이폰 쪽 연결. 끊기면 알아서 다시 잇는다. 메인 큐에서만 쓴다.
public final class DeckClient: ObservableObject {
    public enum Phase: Equatable {
        case idle, connecting, connected
        /// 다시 시도해도 소용없는 상태.
        case stopped(String)
    }

    @Published public private(set) var phase: Phase = .idle
    @Published public private(set) var mac: PairedMac?
    @Published public private(set) var layout: DeckLayout?
    @Published public private(set) var active: Set<UUID> = []
    @Published public private(set) var unavailable: Set<UUID> = []
    /// 밀고 있는 막대는 손가락을 따른다.
    public let sliders = DeckLevels()
    private(set) var levels: [UUID: Double] {
        get { sliders.values }
        set { if sliders.values != newValue { sliders.values = newValue } }
    }

    /// 맥이 이 아이폰의 키를 거듭 거절한다. 꺼져 있던 사이 해제됐을 수 있다.
    @Published public private(set) var refused = false
    private var refusals = 0
    private var failures = 0

    /// 추가할 수 있는 항목. 요청하기 전에는 nil.
    @Published public private(set) var catalog: [CatalogItem]?

    /// 편집 결과(nil이면 성공).
    public var onEditResult: ((PressFailure?) -> Void)?
    public var onPaired: ((PairedMac) -> Void)?
    public var onLayout: ((DeckLayout) -> Void)?
    /// 버튼 번호와 결과(nil이면 성공).
    public var onResult: ((UUID, PressFailure?) -> Void)?

    private enum Mode {
        case pairing(PairingCode, deviceName: String)
        case known(PairedMac)
    }

    private var mode: Mode?
    private var channel: Channel?
    private var attempt = 0
    private var pairingStarted = Date.distantPast
    private var pending: [UUID: UUID] = [:]
    private var pendingEdits: Set<UUID> = []
    /// 답을 기다리는 막대 요청과, 그사이 새로 정해진 마지막 값.
    private var sliding: [UUID: UUID] = [:]
    private var nextLevel: [UUID: Double] = [:]
    private var sendTimer: Timer?
    /// 답을 기다리지 않고 보내되, 연결이 멈췄을 때 옛 값이 쌓이지 않게 이만큼까지만 앞서 보낸다.
    private static let maxAhead = 20
    private var tries = 0
    private var touched: [UUID: Date] = [:]
    private var macLevels: [UUID: Double] = [:]
    /// 확인한 뒤에만 맥에 알린다. 모르는 채로 보내면 구독이 끊긴 것으로 보인다.
    private var subscription: Message?
    /// 시험할 때만 쓰는 고정 주소. 없으면 Bonjour로 찾는다.
    private let fixedEndpoint: (() -> NWEndpoint?)?

    public init(mac: PairedMac? = nil, layout: DeckLayout? = nil) {
        self.mac = mac
        self.layout = layout
        fixedEndpoint = nil
    }

    init(mac: PairedMac? = nil, endpoint: @escaping () -> NWEndpoint?) {
        self.mac = mac
        fixedEndpoint = endpoint
    }

    public func pair(_ code: PairingCode, deviceName: String) {
        stop()
        pairingStarted = Date()
        mode = .pairing(code, deviceName: deviceName)
        connect()
    }

    /// 등록된 맥에 잇는다. 이미 이어져 있으면 그대로 둔다.
    public func start() {
        if case .pairing = mode { return } // 새 맥을 등록하는 중이면 옛 맥으로 돌아가지 않는다.
        guard let mac, channel == nil else { return }
        failures = 0
        mode = .known(mac)
        connect()
    }

    /// 앱이 뒤로 갈 때 등. 다시 이으려면 start().
    public func stop() {
        attempt += 1
        mode = nil
        dropChannel()
        phase = .idle
    }

    public func forget() {
        stop()
        refusals = 0
        refused = false
        mac = nil
        layout = nil
    }

    /// 이어져 있을 때만 보낸다. 끊긴 동안의 누름은 모아 두지 않는다.
    @discardableResult
    public func press(_ button: UUID) -> Bool {
        guard phase == .connected, let channel, let layout else { return false }
        let request = UUID()
        pending[request] = button
        channel.send(.press(request: request, button: button, revision: layout.revision))
        return true
    }

    /// 막대를 민다. 무선 왕복이 느려도 부드럽게 따라오도록, 맥의 답을 기다리지 않고 1초에 30번까지 보낸다.
    public func slide(_ button: UUID, to value: Double) {
        guard phase == .connected, levels[button] != nil else { return }
        let value = min(1, max(0, value))
        levels[button] = value
        touched[button] = Date()
        nextLevel[button] = value
        if sendTimer == nil {
            sendLevels()
            let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.sendLevels() }
            RunLoop.main.add(timer, forMode: .common) // 손가락으로 미는 동안에도 돌아간다.
            sendTimer = timer
        }
    }

    private func sendLevels() {
        guard !nextLevel.isEmpty else {
            sendTimer?.invalidate()
            sendTimer = nil
            return
        }
        for (button, value) in nextLevel where sliding.count < Self.maxAhead {
            nextLevel[button] = nil
            sendLevel(button, value)
        }
    }

    private func sendLevel(_ button: UUID, _ value: Double) {
        guard let channel, let layout else { return }
        let request = UUID()
        sliding[request] = button
        channel.send(.slide(request: request, button: button, value: value, revision: layout.revision))
    }

    /// 방금 민 막대는 맥에서 늦게 온 옛 값으로 튀지 않게 잠시 그대로 둔다.
    private func mergeLevels() {
        let settled = Date().addingTimeInterval(-0.6)
        touched = touched.filter { id, at in at > settled || nextLevel[id] != nil || sliding.values.contains(id) }
        levels = macLevels.merging(touched.keys.compactMap { id in levels[id].map { (id, $0) } }) { $1 }
        guard !touched.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            if let self, !self.touched.isEmpty { self.mergeLevels() }
        }
    }

    /// 편집은 맥에서 이루어지고, 바뀐 버튼판이 돌아온다.
    public func edit(_ change: DeckEdit) {
        guard phase == .connected, let channel else { onEditResult?(.failed); return }
        let request = UUID()
        pendingEdits.insert(request)
        channel.send(.edit(request: request, change: change))
    }

    public func loadCatalog() {
        guard phase == .connected else { return }
        channel?.send(.requestCatalog)
    }

    public func setSubscription(until: Date?) {
        subscription = .subscription(until: until)
        if phase == .connected { channel?.send(.subscription(until: until)) }
    }

    // MARK: 내부

    private func dropChannel() {
        channel?.onClose = nil
        channel?.close()
        channel = nil
        active = []
        unavailable = []
        levels = [:]
        macLevels = [:]
        sliding = [:]
        nextLevel = [:]
        sendTimer?.invalidate()
        sendTimer = nil
        touched = [:]
        let lost = pending.values
        pending = [:]
        lost.forEach { onResult?($0, .failed) }
        if !pendingEdits.isEmpty {
            pendingEdits = []
            onEditResult?(.failed)
        }
    }

    private func connect() {
        guard let mode else { return }
        attempt += 1
        let current = attempt
        dropChannel()
        phase = .connecting

        let macID: String
        let key: (identity: String, key: Data)
        switch mode {
        case .pairing(let code, _):
            guard Date().timeIntervalSince(pairingStarted) < 25 else {
                self.mode = nil
                phase = .stopped("맥을 찾지 못했어요. 같은 Wi-Fi인지, 로컬 네트워크를 허용했는지 확인하고 새 QR을 찍어 주세요")
                return
            }
            macID = code.macID
            key = (Transport.pairingIdentity, code.secret)
        case .known(let mac):
            macID = mac.macID
            key = (mac.deviceID.uuidString, mac.key)
        }

        let endpoint = fixedEndpoint.map { $0() }
            ?? .service(name: macID, type: Transport.serviceType, domain: "local.", interface: nil)
        guard let endpoint else { return retry(after: current) }
        // 기기끼리 직접 잇는 방식은 무선을 느리게 만들 수 있어, 공유기로 못 찾았을 때만 쓴다.
        tries += 1
        let direct = tries % 2 == 0
        let channel = Channel(NWConnection(to: endpoint, using: Transport.parameters(keys: [key], peerToPeer: direct)))
        self.channel = channel
        channel.onMessage = { [weak self] in self?.handle($0) }
        channel.onClose = { [weak self] error in
            guard let self, self.attempt == current else { return }
            self.failures += 1
            if case .tls? = error as? NWError { self.refusals += 1 }
            self.refused = self.refusals >= 3
            self.dropChannel()
            self.phase = .connecting
            self.retry(after: current)
        }
        channel.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.attempt == current, self.phase == .connecting else { return }
            self.connect()
        }
    }

    private func retry(after current: Int) {
        // 등록은 시간이 정해져 있어 빨리, 나머지는 배터리를 아끼려 점점 천천히 다시 한다.
        var delay = 0.7
        if case .known = mode { delay = min(10, 0.7 * pow(2, Double(min(max(failures - 1, 0), 5)))) }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.attempt == current else { return }
            self.connect()
        }
    }

    private func handle(_ message: Message) {
        switch message {
        case .challenge(let version, let nonce):
            guard version == Wire.version else { return halt(RejectReason.version.text) }
            switch mode {
            case .pairing(let code, let name):
                channel?.send(.pair(proof: Secret.proof(key: code.secret, nonce: nonce), deviceName: name))
            case .known(let mac):
                channel?.send(.hello(deviceID: mac.deviceID, proof: Secret.proof(key: mac.key, nonce: nonce)))
            case nil: break
            }
        case .paired(let id, let key):
            guard case .pairing(let code, _) = mode else { return }
            let mac = PairedMac(macID: code.macID, name: code.macName, deviceID: id, key: key)
            self.mac = mac
            mode = .known(mac)
            onPaired?(mac)
        case .reject(let reason):
            halt(reason.text)
        case .layout(let layout):
            self.layout = layout
            let isNew = phase != .connected
            phase = .connected
            failures = 0
            tries = 0
            refusals = 0
            refused = false
            if isNew, let subscription { channel?.send(subscription) }
            onLayout?(layout)
        case .state(let active, let unavailable, let levels):
            // 바뀌지 않았으면 화면을 다시 그리지 않는다.
            if self.active != active { self.active = active }
            if self.unavailable != unavailable ?? [] { self.unavailable = unavailable ?? [] }
            macLevels = levels ?? [:]
            mergeLevels()
        case .result(let request, let failure):
            if let button = pending.removeValue(forKey: request) { onResult?(button, failure) }
            if let button = sliding.removeValue(forKey: request) {
                if touched[button] != nil { touched[button] = Date() }
                if failure != nil {
                    // 앞서 보낸 나머지의 실패까지 되풀이해 알리지 않는다.
                    sliding = sliding.filter { $0.value != button }
                    nextLevel[button] = nil
                    touched[button] = nil
                    mergeLevels()
                    onResult?(button, failure)
                }
            }
            if pendingEdits.remove(request) != nil { onEditResult?(failure) }
        case .catalog(let items):
            catalog = items
        case .pair, .hello, .press, .slide, .edit, .requestCatalog, .subscription:
            break
        }
    }

    private func halt(_ text: String) {
        attempt += 1
        mode = nil
        dropChannel()
        phase = .stopped(text)
    }
}
