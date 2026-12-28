import Foundation

/// 아이폰에 보내는 표시용 사본. 실행 설정(앱 번호, 주소)은 들어 있지 않다.
public struct DeckLayout: Codable, Equatable, Sendable {
    public struct Button: Codable, Equatable, Identifiable, Sendable {
        public var id: UUID
        public var title: String
        public var symbol: String
        public var iconPNG: Data?
        public var color: String?
        public var hold: Bool?
        /// 누르면 아이폰 안에서 이 페이지(폴더)를 연다.
        public var opens: UUID?
        /// 상태를 글자로 보여 주는 버튼: [꺼졌을 때, 켜졌을 때].
        public var stateLabels: [String]?
        /// 켜진 상태를 빨간색으로 강조한다(음소거).
        public var alertWhenOn: Bool?
        /// 구독해야 쓸 수 있는 칸.
        public var locked: Bool?
        /// 누르지 않고 밀어서 조절하는 막대.
        public var slider: Bool?

        public init(_ button: DeckButton, iconPNG: Data?, locked: Bool = false) {
            self.locked = locked ? true : nil
            id = button.id
            title = button.title
            symbol = button.symbol
            self.iconPNG = iconPNG
            color = button.color
            hold = button.hold
            switch button.action {
            case .folder(let page): opens = page
            case .level: slider = true
            case .macPyeon(.micMute):
                stateLabels = ["마이크 켜짐", "마이크 꺼짐"]
                alertWhenOn = true
            case .macPyeon(.inputToggle): stateLabels = ["영문", "한글"]
            case .macPyeon(.darkMode): stateLabels = ["라이트", "다크"]
            case .macPyeon(.keepAwake): stateLabels = ["꺼짐", "켜짐"]
            case .macPyeon(.desktopIcons): stateLabels = ["보임", "숨김"]
            case .media(.mute):
                stateLabels = ["소리 켜짐", "소리 꺼짐"]
                alertWhenOn = true
            default: break
            }
        }
    }

    public struct Page: Codable, Equatable, Identifiable, Sendable {
        public var id: UUID
        public var name: String
        public var buttons: [Button]
        public var isFolder: Bool?
    }

    public var revision: Int
    public var pages: [Page]
    /// 쓸 수 있는 칸 수. nil이면 제한 없음.
    public var slots: Int?

    public var buttonCount: Int { pages.reduce(0) { $0 + $1.buttons.count } }
    public var isFull: Bool { slots.map { buttonCount >= $0 } ?? false }

    public init(revision: Int, pages: [Page]) {
        self.revision = revision
        self.pages = pages
    }

    /// 아이콘에 쓸 수 있는 크기. 넘으면 연결이 끊기므로(Wire.maxLength), 뒤쪽 버튼은 기호로 보여 준다.
    static let iconBudget = Wire.maxLength / 2

    public init(deck: Deck, slots: Int? = nil, icon: (DeckButton) -> Data?) {
        self.slots = slots
        var budget = Self.iconBudget
        func fitted(_ button: DeckButton) -> Data? {
            guard let data = icon(button), data.count <= budget else { return nil }
            budget -= data.count
            return data
        }
        let locked = deck.locked(slots: slots)
        revision = deck.revision
        pages = deck.pages.map { page in
            Page(id: page.id, name: page.name, buttons: page.buttons.map { Button($0, iconPNG: fitted($0), locked: locked.contains($0.id)) },
                 isFolder: page.isFolder)
        }
    }
}

public enum PressFailure: String, Codable, Error, Sendable {
    case macLocked, outdatedLayout, unknownButton, appNotFound, fileNotFound, needsPermission, notConfigured, macPyeonOff, macPyeonPermission, macPyeonDisabled, invalidEdit, slotsFull, slotLocked, editingOff, volumeFixed, micFixed, nothingToUndo, notSaved, failed

    public var text: String {
        switch self {
        case .macLocked: return "맥이 잠겨 있어요"
        case .outdatedLayout: return "버튼판이 바뀌었어요. 다시 눌러 주세요"
        case .unknownButton: return "없어진 버튼이에요"
        case .appNotFound: return "맥에 이 앱이 없어요"
        case .fileNotFound: return "맥에서 파일을 찾을 수 없어요"
        case .needsPermission: return "맥에 뜬 창에서 손쉬운 사용을 허용해 주세요"
        case .notConfigured: return "맥에서 이 버튼의 내용을 먼저 정해 주세요"
        case .macPyeonOff: return "맥편해를 실행하고 연결을 허용해 주세요"
        case .macPyeonPermission: return "맥편해의 손쉬운 사용을 허용해 주세요"
        case .macPyeonDisabled: return "맥편해 설정에서 이 기능을 켜 주세요"
        case .invalidEdit: return "이렇게는 바꿀 수 없어요"
        case .slotsFull: return "빈 칸이 없어요"
        case .slotLocked: return "구독하면 쓸 수 있는 칸이에요"
        case .editingOff: return "맥에서 ‘아이폰에서 편집 허용’을 켜 주세요"
        case .volumeFixed: return "이 스피커는 맥에서 소리를 조절할 수 없어요"
        case .micFixed: return "이 마이크는 맥에서 크기를 조절할 수 없어요"
        case .nothingToUndo: return "되돌릴 아이폰 편집이 없어요"
        case .notSaved: return "맥에 저장하지 못했어요. 맥의 저장 공간을 확인해 주세요"
        case .failed: return "맥에서 실행하지 못했어요"
        }
    }
}

public enum RejectReason: String, Codable, Sendable {
    case version, pairingExpired, notAllowed, revoked

    public var text: String {
        switch self {
        case .version: return "아이폰과 맥의 맥편해덱 버전이 달라요. 둘 다 업데이트해 주세요"
        case .pairingExpired: return "QR 코드가 만료됐어요. 새 코드를 찍어 주세요"
        case .notAllowed: return "맥에 등록되지 않은 아이폰이에요. 다시 연결해 주세요"
        case .revoked: return "맥에서 이 아이폰의 연결을 해제했어요"
        }
    }
}

public enum Message: Codable, Equatable, Sendable {
    // 맥 → 아이폰
    case challenge(version: Int, nonce: Data)
    case paired(deviceID: UUID, key: Data)
    case reject(RejectReason)
    case layout(DeckLayout)
    /// active: 실행 중인 앱이나 켜진 상태의 버튼. unavailable: 지금은 쓸 수 없는 버튼(맥편해가 꺼짐). levels: 막대의 값(0...1).
    case state(active: Set<UUID>, unavailable: Set<UUID>?, levels: [UUID: Double]?)
    case result(request: UUID, failure: PressFailure?)
    case catalog([CatalogItem])
    // 아이폰 → 맥
    case pair(proof: Data, deviceName: String)
    case hello(deviceID: UUID, proof: Data)
    case press(request: UUID, button: UUID, revision: Int)
    /// 막대를 이 값(0...1)으로.
    case slide(request: UUID, button: UUID, value: Double, revision: Int)
    case edit(request: UUID, change: DeckEdit)
    case requestCatalog
    /// 구독이 끝나는 때. 구독하지 않으면 nil.
    case subscription(until: Date?)
}

/// 길이(4바이트, 빅 엔디언) + JSON.
public enum Wire {
    public static let version = 5
    public static let maxLength = 8 * 1024 * 1024

    public static func encode(_ message: Message) throws -> Data {
        let body = try JSONEncoder().encode(message)
        var length = UInt32(body.count).bigEndian
        return Data(bytes: &length, count: 4) + body
    }

    /// 너무 길거나 빈 메시지면 nil.
    public static func bodyLength(_ header: Data) -> Int? {
        guard header.count == 4 else { return nil }
        let n = header.reduce(0) { $0 << 8 | Int($1) }
        return n > 0 && n <= maxLength ? n : nil
    }

    public static func decode(_ body: Data) throws -> Message {
        try JSONDecoder().decode(Message.self, from: body)
    }
}

/// 같은 요청이 두 번 와도 한 번만 실행하게 최근 요청 번호를 기억한다.
public struct RecentRequests: Sendable {
    private var order: [UUID] = []
    private let limit: Int

    public init(limit: Int = 256) { self.limit = limit }

    /// 처음 보는 번호면 true.
    public mutating func insert(_ id: UUID) -> Bool {
        if order.contains(id) { return false }
        order.append(id)
        if order.count > limit { order.removeFirst() }
        return true
    }
}
