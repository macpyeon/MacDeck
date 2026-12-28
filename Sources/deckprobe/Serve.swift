import DeckCore
import DeckLink
import Foundation

/// full이면 무료 칸이 모두 찬 버튼판으로 시작한다.
/// 실제 맥 앱 대신 쓰는 시험용 서버. 누름과 편집을 출력하고 아무것도 실행하거나 저장하지 않는다.
func serve(full: Bool) -> Never {
    func button(_ title: String, _ symbol: String, _ action: DeckAction) -> DeckButton {
        DeckButton(title: title, symbol: symbol, action: action)
    }
    var deck = Deck(pages: [DeckPage(name: "업무", buttons: [
        button("하나", "1.circle.fill", .openApp(bundleID: "a")), button("둘", "2.circle.fill", .openApp(bundleID: "b")),
        button("셋", "3.circle.fill", .openApp(bundleID: "c")), button("마이크", "mic.fill", .macPyeon(.micMute)),
    ])])
    if full { for name in ["넷", "다섯"] { deck.pages[0].buttons.append(button(name, "app", .openApp(bundleID: name))) } }
    var history: [Deck] = []
    let catalog = ["계산기", "메모", "지도"].map { CatalogItem(id: $0, group: .app, title: $0, symbol: "app.fill") }
        + [CatalogItem(id: "창 왼쪽 절반", group: .macPyeon, title: "창 왼쪽 절반", symbol: "rectangle.lefthalf.filled"), CatalogItem(id: "소리", group: .system, title: "소리 조절 막대", symbol: "speaker.wave.2.fill")]
    var muted = false
    var level = 0.5

    func log(_ text: String) { FileHandle.standardOutput.write(Data((text + "\n").utf8)) }
    let server = DeckServer(macID: UUID().uuidString, devices: [])
    func slots() -> Int? { server.isSubscribed ? nil : Deck.freeSlots }
    server.layout = { DeckLayout(deck: deck, slots: slots(), icon: { _ in nil }) }
    server.onSubscription = { [unowned server] in log("구독 \(server.isSubscribed)"); server.broadcastLayout() }
    server.buttonStates = {
        let all = deck.pages.flatMap(\.buttons)
        return (Set(all.filter { $0.title == "하나" || ($0.title == "마이크" && muted) }.map(\.id)), [],
                Dictionary(uniqueKeysWithValues: all.filter { $0.action == .level(.volume) }.map { ($0.id, level) }))
    }
    server.perform = { id, done in
        let title = deck.button(id)?.title ?? "?"
        log("누름 \(title)")
        if title == "마이크" { muted.toggle() }
        done(nil)
        server.broadcastState()
    }
    server.slide = { id, value, done in
        level = value
        log("막대 \(deck.button(id)?.title ?? "?") \(Int((value * 100).rounded()))")
        done(nil)
    }
    server.edit = { change in
        if change == .undo {
            guard let last = history.popLast() else { return .invalidEdit }
            let revision = deck.revision
            deck = last
            deck.revision = revision + 1
        } else {
            var next = deck
            if let failure = next.apply(change, slots: slots() ?? .max, resolve: { id in
                if id == "소리" { return DeckLevel.volume.button }
                return catalog.first { $0.id == id }.map { button($0.title, $0.symbol, .openApp(bundleID: $0.id)) }
            }) { return failure }
            next.revision += 1
            history.append(deck)
            deck = next
        }
        log("편집 " + deck.pages.map { "\($0.name)[" + $0.buttons.map(\.title).joined(separator: ",") + "]" }.joined(separator: " "))
        DispatchQueue.main.async { server.broadcastLayout() }
        return nil
    }
    server.catalog = { $0(catalog) }
    log(server.beginPairing(macName: "시험용 맥", lifetime: 600).text)
    dispatchMain()
}
