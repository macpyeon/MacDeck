import Foundation

/// 아이폰에서 추가할 수 있는 항목. 맥이 만들어 보내고, 아이폰은 번호로만 고른다.
public struct CatalogItem: Codable, Equatable, Identifiable, Sendable {
    public enum Group: String, Codable, CaseIterable, Sendable { case app, macPyeon, system }
    public var id: String
    public var group: Group
    public var title: String
    public var symbol: String
    public var iconPNG: Data?

    public init(id: String, group: Group, title: String, symbol: String, iconPNG: Data? = nil) {
        self.id = id
        self.group = group
        self.title = title
        self.symbol = symbol
        self.iconPNG = iconPNG
    }
}

/// 아이폰이 부탁하는 편집. 단축키·문구·파일 경로는 일부러 넣지 않았다(맥에서만 만든다).
public enum DeckEdit: Codable, Equatable, Sendable {
    /// target 자리로. target이 없으면 그 페이지 맨 뒤로.
    case move(button: UUID, page: UUID, target: UUID?)
    case remove(button: UUID)
    case rename(button: UUID, title: String)
    case recolor(button: UUID, color: String?)
    case add(item: String, page: UUID)
    case addWeb(address: String, page: UUID)
    case addFolder(name: String, page: UUID)
    case addPage(name: String)
    case renamePage(page: UUID, name: String)
    case removePage(page: UUID)
    /// 마지막 변경을 되돌린다.
    case undo
}

extension Deck {
    static let maxButtons = 500
    static let maxPages = 60

    /// 아이폰에서 온 편집을 적용한다. 잘못된 요청이면 아무것도 바꾸지 않고 이유를 돌려준다.
    /// - Parameters:
    ///   - slots: 쓸 수 있는 칸 수. 이미 넘었어도 있는 버튼은 그대로 두고 추가만 막는다.
    ///   - resolve: 목록 번호를 실제 버튼으로 바꾼다. 목록에 없으면 nil.
    public mutating func apply(_ edit: DeckEdit, slots: Int, resolve: (String) -> DeckButton?) -> PressFailure? {
        func clean(_ text: String) -> String? {
            let text = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
            return text.isEmpty ? nil : text
        }
        switch edit {
        case .add, .addWeb, .addFolder:
            if buttonCount >= min(slots, Self.maxButtons) { return .slotsFull }
        default: break
        }

        switch edit {
        case .move(let id, let page, let target):
            guard button(id) != nil, self.page(page) != nil else { return .unknownButton }
            move(id, to: page, onto: target)
        case .remove(let id):
            guard button(id) != nil else { return .unknownButton }
            remove(id)
        case .rename(let id, let title):
            guard var button = button(id) else { return .unknownButton }
            guard let title = clean(title) else { return .invalidEdit }
            button.title = title
            update(button)
        case .recolor(let id, let color):
            guard var button = button(id) else { return .unknownButton }
            if let color, color.utf8.count != 6 || UInt32(color, radix: 16) == nil { return .invalidEdit }
            button.color = color
            update(button)
        case .add(let item, let page):
            guard self.page(page) != nil, let button = resolve(item) else { return .invalidEdit }
            insert(button, in: page)
        case .addWeb(let address, let page):
            guard self.page(page) != nil, address.utf8.count <= 2048, let url = WebAddress.url(from: address),
                  ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return .invalidEdit }
            insert(DeckButton(web: url), in: page)
        case .addFolder(let name, let page):
            guard pages.count < Self.maxPages, self.page(page) != nil, let name = clean(name) else { return .invalidEdit }
            _ = insertFolder(name: name, in: page)
        case .addPage(let name):
            guard pages.count < Self.maxPages, let name = clean(name) else { return .invalidEdit }
            pages.append(DeckPage(name: name))
        case .renamePage(let id, let name):
            // 폴더 이름은 폴더 버튼의 이름을 따른다.
            guard let i = pages.firstIndex(where: { $0.id == id && $0.isFolder != true }), let name = clean(name) else {
                return .invalidEdit
            }
            pages[i].name = name
        case .removePage(let id):
            guard page(id)?.isFolder != true, topPages.count > 1 else { return .invalidEdit }
            removePage(id)
        case .undo:
            return .invalidEdit // 되돌리기 기록은 맥 앱이 갖고 있다.
        }
        return nil
    }
}

extension DeckButton {
    public init(web url: URL) {
        let host = url.host ?? url.absoluteString
        self.init(title: host.hasPrefix("www.") ? String(host.dropFirst(4)) : host, symbol: "globe", action: .openURL(url))
    }
}
