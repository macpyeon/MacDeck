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

struct LevelTests {
    @Test func stepButtonsBecomeOneSlider() {
        let down = DeckButton(title: "볼륨 내리기", symbol: "a", action: .media(.volumeDown))
        let up = DeckButton(title: "볼륨 올리기", symbol: "a", action: .media(.volumeUp))
        let bright = DeckButton(title: "화면 밝게", symbol: "a", action: .macPyeon(.brightnessUp))
        let mute = DeckButton(title: "소리 끄기", symbol: "a", action: .media(.mute))
        var deck = Deck(pages: [DeckPage(name: "1", buttons: [down, mute, up]), DeckPage(name: "2", buttons: [bright, up])])
        deck.replaceStepButtons()
        #expect(deck.pages.map { $0.buttons.map(\.action) } == [[.level(.volume), .media(.mute)], [.level(.brightness)]])
        #expect(deck.pages[0].buttons[0].id == down.id)
        let once = deck
        deck.replaceStepButtons()
        #expect(deck == once)
        #expect(DeckLayout(deck: deck) { _ in nil }.pages[0].buttons.map(\.slider) == [true, nil])
    }
}

struct PhoneEditTests {
    let a = DeckButton(title: "a", symbol: "star", action: .lockScreen)
    let b = DeckButton(title: "b", symbol: "star", action: .lockScreen)
    var home: DeckPage { DeckPage(id: UUID(uuidString: "9989EA53-EFDD-41C9-B3A0-35BB6A9F6EE2")!, name: "홈", buttons: [a, b]) }

    @Test func appliesValidEdits() {
        var deck = Deck(pages: [home])
        let add = DeckButton(title: "앱", symbol: "app", action: .openApp(bundleID: "x"))
        let edits: [DeckEdit] = [
            .move(button: b.id, page: home.id, target: a.id), .rename(button: a.id, title: "  새 이름 "),
            .recolor(button: a.id, color: "2459B3"), .add(item: "app:x", page: home.id),
            .addWeb(address: "naver.com", page: home.id), .addFolder(name: "폴더", page: home.id), .addPage(name: "둘째"),
        ]
        let failures = edits.map { deck.apply($0, slots: 100) { $0 == "app:x" ? add : nil } }
        #expect(failures.allSatisfy { $0 == nil })
        #expect(deck.page(home.id)?.buttons.map(\.title) == ["b", "새 이름", "앱", "naver.com", "폴더"])
        #expect(deck.pages.map(\.name) == ["홈", "폴더", "둘째"])
    }

    @Test func refusesUnsafeOrBrokenEdits() {
        let original = Deck(pages: [home])
        var deck = original
        let edits: [DeckEdit] = [
            .add(item: "app:not.installed", page: home.id), .add(item: "/bin/sh", page: home.id),
            .addWeb(address: "file:///etc/passwd", page: home.id), .addWeb(address: "javascript:alert(1)", page: home.id),
            .addWeb(address: "ssh://host", page: home.id), .rename(button: a.id, title: "  "),
            .recolor(button: a.id, color: "zzzzzz"), .remove(button: UUID()), .removePage(page: home.id),
        ]
        let failures = edits.map { deck.apply($0, slots: 100) { _ in nil } }
        #expect(failures.allSatisfy { $0 != nil })
        #expect(deck == original)
    }

    @Test func 구독이_끝나면_앞의_칸만_쓴다() {
        var deck = Deck(pages: [DeckPage(name: "p", buttons: (0..<3).map { DeckButton(title: "\($0)", symbol: "a", action: .lockScreen) })])
        let ids = deck.pages[0].buttons.map(\.id)
        #expect(deck.locked(slots: nil).isEmpty)
        #expect(deck.locked(slots: 2) == [ids[2]])
        deck.move(ids[2], to: deck.pages[0].id, onto: ids[0])
        #expect(deck.locked(slots: 2) == [ids[1]])
        #expect(DeckLayout(deck: deck, slots: 2) { _ in nil }.pages[0].buttons.map(\.locked) == [nil, nil, true])
    }

    @Test func 칸이_차면_추가만_막는다() {
        let page = DeckPage(name: "p", buttons: (0..<5).map { DeckButton(title: "\($0)", symbol: "a", action: .lockScreen) })
        var deck = Deck(pages: [page])
        let new = DeckButton(title: "새", symbol: "a", action: .lockScreen)
        for edit in [DeckEdit.add(item: "x", page: page.id), .addWeb(address: "naver.com", page: page.id), .addFolder(name: "f", page: page.id)] {
            #expect(deck.apply(edit, slots: 5) { _ in new } == .slotsFull)
        }
        #expect(deck.buttonCount == 5 && deck.pages.count == 1)
        // 옮기기와 삭제는 되고, 지우면 다시 추가된다. 폴더 안의 버튼도 센다.
        #expect(deck.apply(.move(button: page.buttons[4].id, page: page.id, target: page.buttons[0].id), slots: 3) { _ in nil } == nil)
        #expect(deck.apply(.remove(button: page.buttons[0].id), slots: 5) { _ in nil } == nil)
        #expect(deck.apply(.addFolder(name: "f", page: page.id), slots: 5) { _ in nil } == nil)
        #expect(deck.apply(.add(item: "x", page: deck.pages[1].id), slots: 5) { _ in new } == .slotsFull)
    }
}
