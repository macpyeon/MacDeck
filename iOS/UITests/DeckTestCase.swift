import XCTest

class DeckTestCase: XCTestCase {
    let app = XCUIApplication()

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func key(_ title: String) -> XCUIElement { app.buttons[title].firstMatch }

    func expect(_ what: String, _ done: @escaping () -> Bool) {
        let e = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in done() }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [e], timeout: 6), .completed, what)
    }
}
