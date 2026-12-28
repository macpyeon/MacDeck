import Foundation

public struct Hotkey: Codable, Hashable, Sendable {
    public var keyCode: UInt16
    /// CGEventFlags 값(⌘⌥⌃⇧fn만).
    public var flags: UInt64
    /// 화면에 보이는 글자. 예: ⇧⌘4
    public var label: String

    public init(keyCode: UInt16, flags: UInt64, label: String) {
        self.keyCode = keyCode
        self.flags = flags
        self.label = label
    }
}

/// 맥편해가 받는 동작. 이름은 맥편해의 DeckCommand와 같아야 한다.
public enum MacPyeonCommand: String, Codable, CaseIterable, Sendable {
    case windowLeft = "window.left"
    case windowRight = "window.right"
    case windowTop = "window.top"
    case windowBottom = "window.bottom"
    case windowMaximize = "window.maximize"
    case windowCenter = "window.center"
    case windowRestore = "window.restore"
    case windowNextDisplay = "window.nextDisplay"
    case windowPreviousDisplay = "window.previousDisplay"
    case micMute = "mic.mute"
    case inputToggle = "input.toggle"
    case clipboardHistory = "clipboard.history"
    case pastePlain = "clipboard.pastePlain"
    case copyScreenText = "screen.copyText"
    case pickColor = "screen.pickColor"
    case brightnessUp = "display.brightnessUp"
    case brightnessDown = "display.brightnessDown"
    case displaySleep = "display.sleep"
    case darkMode = "display.darkMode"
    case desktopIcons = "desktop.hideIcons"
    case nextOutput = "sound.nextOutput"
    case nextInput = "sound.nextInput"
    case taskManager = "task.manager"
    case activityMonitor = "task.activityMonitor"
    case ports = "task.ports"
    case dashboard = "app.dashboard"
    case keepAwake = "power.keepAwake"
    case cleaning = "system.cleaning"
    case quitOthers = "apps.quitOthers"
    case quitAll = "apps.quitAll"
    case newTextFile = "file.newText"
    case terminalHere = "file.terminalHere"
    case normalizeNames = "file.normalizeNames"
    case zipForWindows = "file.zipForWindows"
    case unzip = "file.unzip"
    case ejectAll = "disk.ejectAll"
    case emptyTrash = "trash.empty"
}

public enum MediaKey: String, Codable, CaseIterable, Sendable {
    case volumeUp, volumeDown, mute, playPause, next, previous
    /// 새로 추가할 수 있는 것. 소리 크기는 조절 막대(DeckLevel)로 바꿨다.
    public static let buttons: [MediaKey] = [.mute, .playPause, .next, .previous]
}

/// 버튼이 맥에서 실행하는 동작. 아이폰에는 보내지 않는다.
public enum DeckAction: Codable, Hashable, Sendable {
    case openApp(bundleID: String)
    case hideApp(bundleID: String)
    case quitApp(bundleID: String)
    case openURL(URL)
    case openFile(path: String)
    case hotkey(Hotkey)
    case text(String)
    case media(MediaKey)
    /// 막대를 밀어 조절한다.
    case level(DeckLevel)
    case lockScreen
    case shortcut(name: String)
    /// 맥편해에 부탁하는 동작.
    case macPyeon(MacPyeonCommand)
    /// 다른 페이지(폴더)를 연다. 아이폰 안에서만 움직인다.
    case folder(page: UUID)

    /// 단축키나 문구를 아직 정하지 않은 버튼.
    public var isConfigured: Bool {
        switch self {
        case .hotkey(let key): return !key.label.isEmpty
        case .text(let text): return !text.isEmpty
        default: return true
        }
    }

    /// 키 입력을 보내야 해서 손쉬운 사용 권한이 필요한 동작.
    public var needsAccessibility: Bool {
        switch self {
        case .hotkey, .text: return true
        default: return false
        }
    }
}

public struct DeckButton: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    /// 앱·파일 아이콘이나 직접 고른 그림이 없을 때 쓰는 SF Symbol 이름.
    public var symbol: String
    public var action: DeckAction
    /// 앱 아이콘 대신 symbol을 쓴다.
    public var prefersSymbol: Bool?
    /// 직접 고른 그림(PNG).
    public var imagePNG: Data?
    /// 배경색 "RRGGBB".
    public var color: String?
    /// 길게 눌러야 실행한다.
    public var hold: Bool?

    public init(id: UUID = UUID(), title: String, symbol: String, action: DeckAction, hold: Bool? = nil) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.action = action
        self.hold = hold
    }
}

public struct DeckPage: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var buttons: [DeckButton]
    /// 폴더 버튼으로만 들어가는 페이지.
    public var isFolder: Bool?

    public init(id: UUID = UUID(), name: String, buttons: [DeckButton] = [], isFolder: Bool? = nil) {
        self.id = id
        self.name = name
        self.buttons = buttons
        self.isFolder = isFolder
    }
}

/// 맥에 저장하는 버튼판 원본.
public struct Deck: Codable, Equatable, Sendable {
    public static let currentFormat = 1
    public var format: Int
    /// 내용이 바뀔 때마다 1씩 늘린다. 옛 버튼판을 보고 누른 요청을 걸러 낸다.
    public var revision: Int
    public var pages: [DeckPage]

    public init(revision: Int = 1, pages: [DeckPage]) {
        self.format = Self.currentFormat
        self.revision = revision
        self.pages = pages
    }

    /// 구독하지 않고 쓸 수 있는 칸 수. 폴더와 폴더 안의 버튼도 한 칸씩 센다.
    public static let freeSlots = 6

    /// 구독이 끝나 잠긴 버튼. 앞에서부터 slots개만 쓸 수 있어, 자리를 옮기면 무엇을 쓸지 고를 수 있다.
    public func locked(slots: Int?) -> Set<UUID> {
        guard let slots else { return [] }
        return Set((topPages + pages.filter { $0.isFolder == true }).flatMap(\.buttons).dropFirst(slots).map(\.id))
    }

    public var buttonCount: Int { pages.reduce(0) { $0 + $1.buttons.count } }

    public var topPages: [DeckPage] { pages.filter { $0.isFolder != true } }

    public func page(_ id: UUID) -> DeckPage? { pages.first { $0.id == id } }

    public func button(_ id: UUID) -> DeckButton? { location(of: id).map { pages[$0.page].buttons[$0.index] } }

    public func location(of id: UUID) -> (page: Int, index: Int)? {
        for (p, page) in pages.enumerated() {
            if let i = page.buttons.firstIndex(where: { $0.id == id }) { return (p, i) }
        }
        return nil
    }

    // MARK: 편집

    /// index가 없으면 맨 뒤에 넣는다.
    public mutating func insert(_ button: DeckButton, in page: UUID, at index: Int? = nil) {
        guard let p = pages.firstIndex(where: { $0.id == page }) else { return }
        pages[p].buttons.insert(button, at: min(index ?? .max, pages[p].buttons.count))
    }

    /// 폴더와 그 폴더로 가는 버튼을 함께 만든다.
    public mutating func insertFolder(name: String, in page: UUID, at index: Int? = nil) -> DeckButton {
        let folder = DeckPage(name: name, isFolder: true)
        pages.append(folder)
        let button = DeckButton(title: name, symbol: "folder.fill", action: .folder(page: folder.id))
        insert(button, in: page, at: index)
        return button
    }

    public mutating func update(_ button: DeckButton) {
        guard let at = location(of: button.id) else { return }
        pages[at.page].buttons[at.index] = button
        if case .folder(let id) = button.action, let p = pages.firstIndex(where: { $0.id == id }) {
            pages[p].name = button.title
        }
    }

    /// target 버튼 자리로 옮긴다. target이 없으면 그 페이지 맨 뒤로.
    /// 폴더를 자기 안으로 옮기면 들어갈 길이 없어지므로 무시한다.
    public mutating func move(_ id: UUID, to page: UUID, onto target: UUID? = nil) {
        guard id != target, let from = location(of: id),
              let to = pages.firstIndex(where: { $0.id == page }) else { return }
        let button = pages[from.page].buttons[from.index]
        if case .folder(let folder) = button.action, folderTree(folder).contains(page) { return }
        let targetIndex = target.flatMap { t in pages[to].buttons.firstIndex { $0.id == t } }
        pages[from.page].buttons.remove(at: from.index)
        pages[to].buttons.insert(button, at: min(targetIndex ?? .max, pages[to].buttons.count))
    }

    /// 폴더 버튼이면 폴더 안의 내용도 함께 지운다.
    public mutating func remove(_ id: UUID) {
        guard let at = location(of: id) else { return }
        let button = pages[at.page].buttons.remove(at: at.index)
        if case .folder(let folder) = button.action {
            let gone = folderTree(folder)
            pages.removeAll { gone.contains($0.id) }
        }
    }

    /// 마지막 남은 페이지는 지우지 않는다.
    public mutating func removePage(_ id: UUID) {
        guard let page = page(id), page.isFolder != true, topPages.count > 1 else { return }
        page.buttons.forEach { remove($0.id) }
        pages.removeAll { $0.id == id }
    }

    /// 폴더와 그 안에 든 폴더들.
    private func folderTree(_ id: UUID) -> Set<UUID> {
        var found: Set<UUID> = []
        var queue = [id]
        while let next = queue.popLast() {
            guard found.insert(next).inserted, let page = page(next) else { continue }
            for button in page.buttons { if case .folder(let child) = button.action { queue.append(child) } }
        }
        return found
    }
}

public enum WebAddress {
    /// "naver.com"처럼 적어도 열리게 https://를 붙인다. 주소로 볼 수 없으면 nil.
    public static func url(from text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        let hasScheme = text.range(of: "^[A-Za-z][A-Za-z0-9+.-]*:(//|[^0-9])", options: .regularExpression) != nil
        // 개발용 주소(localhost, IP)는 대개 https가 아니다.
        let isLocal = text.range(of: "^(localhost|[0-9]+(\\.[0-9]+){3})([:/]|$)", options: .regularExpression) != nil
        guard let url = URL(string: hasScheme ? text : (isLocal ? "http://" : "https://") + text), url.scheme != "file" else { return nil }
        if ["http", "https"].contains(url.scheme ?? ""), (url.host ?? "").isEmpty { return nil }
        return url
    }
}
