import Foundation
import Testing
@testable import DeckCore

struct EditTests {
    func button(_ t: String) -> DeckButton { DeckButton(title: t, symbol: "star", action: .lockScreen) }

    @Test func movesWithinAndAcrossPages() {
        let a = button("a"), b = button("b"), c = button("c")
        let p1 = DeckPage(name: "1", buttons: [a, b, c]), p2 = DeckPage(name: "2")
        var deck = Deck(pages: [p1, p2])
        deck.move(a.id, to: p1.id, onto: c.id)
        #expect(deck.pages[0].buttons.map(\.title) == ["b", "c", "a"])
        deck.move(a.id, to: p1.id, onto: b.id)
        #expect(deck.pages[0].buttons.map(\.title) == ["a", "b", "c"])
        deck.move(b.id, to: p2.id)
        #expect(deck.pages.map { $0.buttons.map(\.title) } == [["a", "c"], ["b"]])
    }

    @Test func foldersNestRenameAndDelete() {
        let home = DeckPage(name: "홈")
        var deck = Deck(pages: [home])
        let outer = deck.insertFolder(name: "바깥", in: home.id)
        guard case .folder(let outerPage) = outer.action else { return }
        let inner = deck.insertFolder(name: "안", in: outerPage)
        guard case .folder(let innerPage) = inner.action else { return }

        // 자기 안으로는 옮길 수 없다.
        let before = deck
        deck.move(outer.id, to: innerPage)
        #expect(deck == before)

        var renamed = outer
        renamed.title = "새 이름"
        deck.update(renamed)
        #expect(deck.page(outerPage)?.name == "새 이름")

        deck.remove(outer.id)
        #expect(deck.pages.map(\.name) == ["홈"])
    }

    @Test func keepsLastPage() {
        let a = DeckPage(name: "a"), b = DeckPage(name: "b")
        var deck = Deck(pages: [a, b])
        _ = deck.insertFolder(name: "f", in: b.id)
        deck.removePage(b.id)
        deck.removePage(a.id)
        #expect(deck.pages.map(\.name) == ["a"])
    }

    /// 1단계에서 저장한 파일도 그대로 열려야 한다.
    @Test func readsFirstReleaseFile() throws {
        let json = """
        {"format":1,"revision":1,"pages":[{"id":"9989EA53-EFDD-41C9-B3A0-35BB6A9F6EE2","name":"기본","buttons":[
          {"id":"1989EA53-EFDD-41C9-B3A0-35BB6A9F6EE2","title":"Safari","symbol":"safari",
           "action":{"openApp":{"bundleID":"com.apple.Safari"}}}]}]}
        """
        let deck = try JSONDecoder().decode(Deck.self, from: Data(json.utf8))
        #expect(deck.pages[0].buttons[0].action == .openApp(bundleID: "com.apple.Safari"))
    }

    @Test func webAddresses() {
        #expect(WebAddress.url(from: "naver.com")?.absoluteString == "https://naver.com")
        #expect(WebAddress.url(from: "localhost:3000/a")?.absoluteString == "http://localhost:3000/a")
        #expect(WebAddress.url(from: "http://localhost:3000")?.scheme == "http")
        #expect(WebAddress.url(from: "mailto:a@b.c")?.scheme == "mailto")
        #expect(WebAddress.url(from: "그냥 글자") == nil)
        #expect(WebAddress.url(from: "https://") == nil)
        #expect(WebAddress.url(from: "file:///etc") == nil)
    }
}
