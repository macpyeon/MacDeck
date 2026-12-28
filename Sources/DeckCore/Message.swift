import Foundation

/// 아이폰에 보내는 표시용 사본. 실행 설정(앱 번호, 주소)은 들어 있지 않다.
public struct DeckLayout: Codable, Equatable, Sendable {
    public struct Button: Codable, Equatable, Identifiable, Sendable {
        public var id: UUID
        public var title: String
        public var symbol: String
        public var iconPNG: Data?

        public init(id: UUID, title: String, symbol: String, iconPNG: Data?) {
            self.id = id
            self.title = title
            self.symbol = symbol
            self.iconPNG = iconPNG
        }
    }

    public struct Page: Codable, Equatable, Identifiable, Sendable {
        public var id: UUID
        public var name: String
        public var buttons: [Button]

        public init(id: UUID, name: String, buttons: [Button]) {
            self.id = id
            self.name = name
            self.buttons = buttons
        }
    }

    public var revision: Int
    public var pages: [Page]

    public init(revision: Int, pages: [Page]) {
        self.revision = revision
        self.pages = pages
    }

    public init(deck: Deck, icon: (DeckButton) -> Data?) {
        revision = deck.revision
        pages = deck.pages.map { page in
            Page(id: page.id, name: page.name, buttons: page.buttons.map {
                Button(id: $0.id, title: $0.title, symbol: $0.symbol, iconPNG: icon($0))
            })
        }
    }
}

public enum PressFailure: String, Codable, Error, Sendable {
    case macLocked, outdatedLayout, unknownButton, appNotFound, failed

    public var text: String {
        switch self {
        case .macLocked: return "맥이 잠겨 있어요"
        case .outdatedLayout: return "버튼판이 바뀌었어요. 다시 눌러 주세요"
        case .unknownButton: return "없어진 버튼이에요"
        case .appNotFound: return "맥에 이 앱이 없어요"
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
    /// 실행 중인 앱의 버튼들.
    case state(active: Set<UUID>)
    case result(request: UUID, failure: PressFailure?)
    // 아이폰 → 맥
    case pair(proof: Data, deviceName: String)
    case hello(deviceID: UUID, proof: Data)
    case press(request: UUID, button: UUID, revision: Int)
}

/// 길이(4바이트, 빅 엔디언) + JSON.
public enum Wire {
    public static let version = 1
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
