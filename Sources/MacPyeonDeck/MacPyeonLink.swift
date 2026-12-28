import AppKit
import DeckCore

/// 맥편해와의 연결. 네트워크가 아니라 이 맥 안의 Unix 소켓을 쓴다. 맥편해가 없어도 나머지 기능은 그대로 동작한다.
final class MacPyeonLink: ObservableObject {
    static let shared = MacPyeonLink()

    enum Status: Equatable {
        case notInstalled, notRunning, waiting, connected
        var text: String {
            switch self {
            case .notInstalled: return "설치되어 있지 않아요"
            case .notRunning: return "실행 중이 아니에요"
            case .waiting: return "맥편해에서 연결을 허용해 주세요(최신 버전 필요)"
            case .connected: return "연결됨"
            }
        }
    }

    private struct Request: Encodable { let id: Int; let run: String; var value: Double? }
    private struct Reply: Decodable {
        var version: Int?
        var actions: [String]?
        var on: [String]?
        var levels: [String: Double]?
        var id: Int?
        var error: String?
    }

    @Published private(set) var status: Status = .notInstalled
    /// 켜져 있는 상태의 동작 이름(마이크 음소거, 한글 입력).
    private(set) var on: Set<String> = []
    private var levels: [String: Double] = [:]
    private static let brightnessName = "display.brightness"
    /// 화면 밝기(0...1). 맥편해가 없거나 옛 버전이면 nil.
    var brightness: Double? { status == .connected && actions.contains(Self.brightnessName) ? levels[Self.brightnessName] : nil }
    var onChange: () -> Void = {}

    private static let bundleID = "kr.macpyeon.MacPyeon"
    private var actions: Set<String> = []
    private var fd: Int32 = -1
    private var source: DispatchSourceRead?
    private var buffer = Data()
    private var nextID = 0
    private var waiting: [Int: ActionRunner.Done] = [:]
    private var timer: Timer?
    private var refusals = 0

    func supports(_ command: MacPyeonCommand) -> Bool { status == .connected && actions.contains(command.rawValue) }

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let self, app?.bundleIdentifier == Self.bundleID else { return }
                self.refusals = 0
                self.refresh()
            }
        }
        refresh()
    }

    func run(_ command: MacPyeonCommand, done: @escaping ActionRunner.Done) {
        send(command.rawValue, done: done)
    }

    func setBrightness(_ value: Double, done: @escaping ActionRunner.Done) {
        send(Self.brightnessName, value: value, done: done)
    }

    private func send(_ name: String, value: Double? = nil, done: @escaping ActionRunner.Done) {
        guard status == .connected, actions.contains(name) else {
            refusals = 0
            refresh()
            return done(.macPyeonOff)
        }
        nextID += 1
        let id = nextID
        waiting[id] = done
        guard var data = try? JSONEncoder().encode(Request(id: id, run: name, value: value)) else { return finish(id, .failed) }
        data.append(10)
        let sent = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, data.count) }
        if sent != data.count { return disconnect() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.finish(id, .failed) }
    }

    private func finish(_ id: Int, _ failure: PressFailure?) { waiting.removeValue(forKey: id)?(failure) }

    private var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty }

    /// 맥편해가 켜져 있으면 잇는다. 막 켜진 직후나 거절된 뒤에는 간격을 두고 다시 해 본다.
    private func refresh() {
        timer?.invalidate()
        timer = nil
        if fd >= 0 { return }
        guard isRunning else {
            let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) != nil
            return set(installed ? .notRunning : .notInstalled)
        }
        set(.waiting)
        if !connect() || fd < 0 {
            refusals += 1
            let delay = min(60, pow(2, Double(min(refusals, 6))))
            timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in self?.refresh() }
        }
    }

    private func set(_ new: Status) {
        guard status != new else { return }
        status = new
        onChange()
    }

    private func connect() -> Bool {
        let path = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MacPyeon/deck.sock").path
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8) + [0]
        guard bytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else { return false }
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes) }
        let new = socket(AF_UNIX, SOCK_STREAM, 0)
        guard new >= 0 else { return false }
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(new, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0 else { close(new); return false }
        var one: Int32 = 1
        setsockopt(new, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(new, F_SETFL, O_NONBLOCK)
        fd = new
        buffer = Data()
        let source = DispatchSource.makeReadSource(fileDescriptor: new, queue: .main)
        source.setEventHandler { [weak self] in self?.read() }
        source.setCancelHandler { close(new) }
        source.resume()
        self.source = source
        return true
    }

    private func disconnect() {
        source?.cancel()
        source = nil
        fd = -1
        on = []
        levels = [:]
        actions = []
        let lost = waiting.values
        waiting = [:]
        lost.forEach { $0(.macPyeonOff) }
        if status == .connected { refusals = 0 } else { refusals += 1 }
        set(isRunning ? .waiting : .notRunning)
        // 바로 다시 이으면 거절될 때 쉬지 않고 반복하므로 간격을 둔다.
        timer?.invalidate()
        let delay = min(60, pow(2, Double(min(refusals, 6))))
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in self?.refresh() }
    }

    private func read() {
        var chunk = [UInt8](repeating: 0, count: 4096)
        let n = Darwin.read(fd, &chunk, chunk.count)
        if n < 0 && (errno == EAGAIN || errno == EINTR) { return }
        guard n > 0, buffer.count < 65536 else { return disconnect() }
        buffer.append(contentsOf: chunk[0..<n])
        while let end = buffer.firstIndex(of: 10) {
            let line = Data(buffer[buffer.startIndex..<end])
            buffer = Data(buffer[buffer.index(after: end)...])
            guard let reply = try? JSONDecoder().decode(Reply.self, from: line) else { continue }
            handle(reply)
        }
    }

    private func handle(_ reply: Reply) {
        if let names = reply.actions {
            actions = Set(names)
            on = Set(reply.on ?? [])
            levels = reply.levels ?? [:]
            refusals = 0
            status = .connected
            onChange()
        } else if reply.on != nil || reply.levels != nil {
            if let now = reply.on { on = Set(now) }
            if let now = reply.levels { levels = now }
            onChange()
        }
        if let id = reply.id {
            switch reply.error {
            case nil: finish(id, nil)
            case "permission"?: finish(id, .macPyeonPermission)
            case "disabled"?: finish(id, .macPyeonDisabled)
            default: finish(id, .failed)
            }
        }
    }
}
