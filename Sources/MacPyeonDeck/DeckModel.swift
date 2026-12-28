import AppKit
import DeckCore
import UniformTypeIdentifiers

/// 편집 중인 버튼판. 바꾸면 바로 저장하고 아이폰에 보낸다.
final class DeckModel: ObservableObject {
    @Published private(set) var deck: Deck
    @Published var pageID: UUID
    @Published var selection: UUID?
    /// 칸이 모자라 추가하지 못했다.
    @Published var slotsFull = false
    let undo = UndoManager()
    /// 쓸 수 있는 칸 수(nil이면 제한 없음). 연결된 아이폰도 이 값을 따른다.
    var slots: Int? {
        #if UNLIMITED
        return nil
        #else
        return isSubscribed() ? nil : Deck.freeSlots
        #endif
    }
    var isSubscribed: () -> Bool = { false }
    /// 저장한 뒤 불린다(잇따른 변경은 묶어서 한 번).
    var onSave: (Deck) -> Void = { _ in }
    var onSaveFailed: () -> Void = {}
    private var saveWork: DispatchWorkItem?
    private static let phoneEdit = "아이폰에서 편집"

    init(deck: Deck) {
        self.deck = deck
        pageID = deck.topPages.first?.id ?? UUID()
    }

    var page: DeckPage? { deck.page(pageID) }
    var selected: DeckButton? { selection.flatMap { deck.button($0) } }

    func edit(_ name: String, _ change: (inout Deck) -> Void) {
        var next = deck
        change(&next)
        // 이미 넘은 버튼판도 옮기기와 삭제는 된다. 늘어나는 것만 막는다.
        if let slots, next.buttonCount > max(slots, deck.buttonCount) {
            slotsFull = true
            return
        }
        apply(next, name: name)
    }

    private func apply(_ next: Deck, name: String) {
        let old = deck
        var next = next
        next.revision = old.revision
        guard next != old else { return }
        next.revision += 1
        undo.registerUndo(withTarget: self) { $0.apply(old, name: name) }
        undo.setActionName(name)
        deck = next
        if deck.page(pageID) == nil { pageID = deck.topPages.first?.id ?? pageID }
        if let selection, deck.button(selection) == nil { self.selection = nil }
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flush() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    /// 미뤄 둔 저장을 지금 한다. 저장하지 못하면 false.
    @discardableResult
    func flush() -> Bool {
        guard saveWork != nil else { return true }
        saveWork?.cancel()
        saveWork = nil
        let saved = DeckStore.save(deck)
        onSave(deck)
        if !saved { onSaveFailed() }
        return saved
    }

    /// 아이폰에서 온 편집. 바로 저장해 결과를 곧장 돌려보낸다.
    func applyFromPhone(_ edit: DeckEdit) -> PressFailure? {
        if edit == .undo {
            // 맥에서 한 편집(지운 단축키·문구 등)은 맥에서만 되돌린다.
            guard undo.canUndo, undo.undoActionName == Self.phoneEdit else { return .nothingToUndo }
            undo.undo()
        } else {
            var next = deck
            if let failure = next.apply(edit, slots: slots ?? .max, resolve: Catalog.button) { return failure }
            apply(next, name: Self.phoneEdit)
        }
        return flush() ? nil : .notSaved
    }

    // MARK: 추가

    func add(_ button: DeckButton, before target: UUID? = nil) {
        let index = target.flatMap { t in page?.buttons.firstIndex { $0.id == t } }
        edit("버튼 추가") { $0.insert(button, in: pageID, at: index) }
        if deck.button(button.id) != nil { selection = button.id }
    }

    func addFolder(before target: UUID? = nil) {
        let index = target.flatMap { t in page?.buttons.firstIndex { $0.id == t } }
        var made: DeckButton?
        edit("폴더 추가") { made = $0.insertFolder(name: "새 폴더", in: pageID, at: index) }
        if let made, deck.button(made.id) != nil { selection = made.id }
    }

    func addPage() {
        let page = DeckPage(name: "페이지 \(deck.topPages.count + 1)")
        edit("페이지 추가") { $0.pages.append(page) }
        pageID = page.id
        selection = nil
    }

    func update(_ id: UUID, _ name: String = "버튼 바꾸기", _ change: (inout DeckButton) -> Void) {
        guard var button = deck.button(id) else { return }
        change(&button)
        edit(name) { $0.update(button) }
    }

    static func button(forFile url: URL) -> DeckButton {
        if url.pathExtension == "app", let app = InstalledApp(path: url.path) { return button(for: app) }
        return DeckButton(title: FileManager.default.displayName(atPath: url.path), symbol: "doc",
                          action: .openFile(path: url.path))
    }

    static func button(for app: InstalledApp) -> DeckButton {
        DeckButton(title: app.name, symbol: "app", action: .openApp(bundleID: app.id))
    }

    static func button(for url: URL) -> DeckButton {
        DeckButton(web: url)
    }

    // MARK: 끌어다 놓기

    static let dropTypes: [UTType] = [.fileURL, .url, .plainText]
    static let dragPrefix = "macpyeondeck-button:"

    /// Finder의 앱·파일, 브라우저의 주소, 다른 자리의 버튼을 받는다.
    func drop(_ providers: [NSItemProvider], before target: UUID?, page destination: UUID? = nil) -> Bool {
        let destination = destination ?? pageID
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                load(provider, .fileURL) { [weak self] in self?.dropped(url: $0, before: target, page: destination) }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                load(provider, .url) { [weak self] in self?.dropped(url: $0, before: target, page: destination) }
            } else {
                _ = provider.loadObject(ofClass: String.self) { [weak self] text, _ in
                    DispatchQueue.main.async {
                        guard let self, let text else { return }
                        if text.hasPrefix(Self.dragPrefix) {
                            guard let id = UUID(uuidString: String(text.dropFirst(Self.dragPrefix.count))) else { return }
                            self.edit("버튼 옮기기") { $0.move(id, to: destination, onto: target) }
                        } else if let url = WebAddress.url(from: text) {
                            self.dropped(url: url, before: target, page: destination)
                        }
                    }
                }
            }
        }
        return !providers.isEmpty
    }

    private func load(_ provider: NSItemProvider, _ type: UTType, _ done: @escaping (URL) -> Void) {
        provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
            guard let data, let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            DispatchQueue.main.async { done(url.isFileURL ? url.standardizedFileURL : url) }
        }
    }

    private func dropped(url: URL, before target: UUID?, page: UUID) {
        let button = url.isFileURL ? Self.button(forFile: url) : Self.button(for: url)
        let index = target.flatMap { t in deck.page(page)?.buttons.firstIndex { $0.id == t } }
        edit("버튼 추가") { $0.insert(button, in: page, at: index) }
        if page == pageID, deck.button(button.id) != nil { selection = button.id }
    }
}
