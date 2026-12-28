import Foundation

/// 버튼이 맥에서 실행하는 동작. 아이폰에는 보내지 않는다.
public enum DeckAction: Codable, Equatable, Sendable {
    case openApp(bundleID: String)
    case openURL(URL)
}

public struct DeckButton: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    /// 앱 아이콘이 없을 때 쓰는 SF Symbol 이름.
    public var symbol: String
    public var action: DeckAction

    public init(id: UUID = UUID(), title: String, symbol: String, action: DeckAction) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.action = action
    }
}

public struct DeckPage: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var buttons: [DeckButton]

    public init(id: UUID = UUID(), name: String, buttons: [DeckButton]) {
        self.id = id
        self.name = name
        self.buttons = buttons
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

    public func button(_ id: UUID) -> DeckButton? {
        for page in pages {
            if let button = page.buttons.first(where: { $0.id == id }) { return button }
        }
        return nil
    }
}
