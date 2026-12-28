import StoreKitTest
import XCTest

/// 시험용 결제(Subscription.storekit)로 구독, 만료, 잠금을 확인한다. 6칸이 찬 버튼판에서 시작한다.
final class SubscriptionTests: DeckTestCase {
    func testSubscribeAndExpire() throws {
        continueAfterFailure = false
        let code = try XCTUnwrap(ProcessInfo.processInfo.environment["PAIR_CODE"])
        let store = try SKTestSession(configurationFileNamed: "Subscription")
        store.resetToDefaultState()
        store.clearTransactions()
        store.disableDialogs = true
        app.launchArguments = ["-pair", code]
        app.launch()
        XCTAssertTrue(key("하나").waitForExistence(timeout: 15))
        expect("맥과 연결") { self.app.buttons["버튼판 편집"].isEnabled }

        // 6칸을 다 쓰면 추가 대신 구독 화면
        XCTAssertTrue(app.buttons["칸 늘리기"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["버튼 추가"].exists)
        app.buttons["칸 늘리기"].tap()
        XCTAssertTrue(app.staticTexts["버튼을 제한 없이"].firstMatch.waitForExistence(timeout: 25))
        sleep(2)
        shot("7-구독")
        let buy = app.buttons["Subscription Store View Button"].firstMatch
        XCTAssertTrue(buy.waitForExistence(timeout: 5))
        buy.tap()

        // 구독하면 바로 열리고, 끝나면 앞의 6개만 남고 나머지는 잠긴다
        XCTAssertTrue(app.buttons["버튼 추가"].waitForExistence(timeout: 10))
        addItem("창 왼쪽 절반")
        expect("일곱 번째 버튼") { self.key("창 왼쪽 절반").exists }
        for id in ["yearly", "monthly"] { try? store.expireSubscription(productIdentifier: "kr.macpyeon.deck.unlimited." + id) }
        XCUIDevice.shared.press(.home)
        sleep(1)
        app.activate()
        expect("구독이 끝나면 잠금") { self.key("창 왼쪽 절반").value as? String == "구독하면 쓸 수 있는 칸" }
        shot("8-잠긴 칸")
        key("창 왼쪽 절반").tap()
        XCTAssertTrue(app.staticTexts["버튼을 제한 없이"].firstMatch.waitForExistence(timeout: 25))
    }

    private func addItem(_ title: String) {
        app.buttons["버튼 추가"].tap()
        XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout: 5))
        app.staticTexts[title].firstMatch.tap()
        XCTAssertTrue(app.buttons["버튼 추가"].waitForExistence(timeout: 1) || app.buttons["칸 늘리기"].waitForExistence(timeout: 3))
    }
}
