import XCTest

/// scripts/test-ios.sh 가 시험용 맥(deckprobe serve)을 띄우고 QR 내용을 넘겨준다.
final class EditingTests: XCTestCase {
    private let app = XCUIApplication()

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func key(_ title: String) -> XCUIElement { app.buttons[title].firstMatch }

    func testPressAndEdit() throws {
        continueAfterFailure = false
        let code = try XCTUnwrap(ProcessInfo.processInfo.environment["PAIR_CODE"])
        app.launchArguments = ["-pair", code]
        app.launch()

        // 누르기와 상태 표시
        XCTAssertTrue(key("하나").waitForExistence(timeout: 15))
        expect("맥과 연결") { self.app.buttons["버튼판 편집"].isEnabled }
        key("마이크").tap()
        expect("음소거 표시") { self.key("마이크").value as? String == "마이크 꺼짐" }
        shot("1-버튼판")

        // 꾹 눌렀다 떼기만 하면 실행되지 않는다
        key("마이크").press(forDuration: 1.0)
        sleep(1)
        XCTAssertEqual(key("마이크").value as? String, "마이크 꺼짐")

        // 편집을 누르지 않아도 옮기고 추가할 수 있다. 삭제는 보이지 않는다.
        XCTAssertFalse(app.buttons["하나 삭제"].exists)
        key("셋").press(forDuration: 1.0, thenDragTo: key("하나"), withVelocity: .slow, thenHoldForDuration: 0.6)
        expect("셋이 맨 앞으로") { self.key("셋").frame.minX < self.key("하나").frame.minX }

        app.buttons["버튼 추가"].tap()
        XCTAssertTrue(app.staticTexts["계산기"].waitForExistence(timeout: 5))
        shot("3-추가")
        app.staticTexts["계산기"].tap()
        expect("계산기 추가") { self.key("계산기").exists }

        // 5칸을 다 쓰면 추가 대신 안내
        XCTAssertTrue(app.buttons["칸 늘리기"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["버튼 추가"].exists)
        app.buttons["칸 늘리기"].tap()
        XCTAssertTrue(app.staticTexts["무료 5칸을 모두 썼어요"].waitForExistence(timeout: 3))
        shot("3-칸 안내")
        app.buttons["확인"].tap()

        // 편집: 삭제와 되돌리기
        app.buttons["버튼판 편집"].tap()
        XCTAssertTrue(app.buttons["하나 삭제"].waitForExistence(timeout: 3))
        shot("2-편집")
        app.buttons["둘 삭제"].tap()
        expect("둘 삭제") { !self.key("둘").exists }
        app.buttons["마지막 변경 되돌리기"].tap()
        expect("둘 복구") { self.key("둘").exists }

        // 이름과 색
        key("계산기").tap()
        let field = app.textFields["이름"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        app.buttons["배경색 6"].tap()
        field.tap()
        field.typeText("2\n")
        shot("4-바꾸기")
        app.navigationBars.buttons["완료"].tap()
        expect("이름 바꾸기") { self.app.buttons["계산기2 삭제"].exists }

        // 폴더와 그 안의 버튼을 넣을 두 칸 비우기
        app.buttons["하나 삭제"].tap()
        expect("하나 삭제") { !self.key("하나").exists }
        app.buttons["둘 삭제"].tap()
        expect("둘 삭제") { !self.key("둘").exists }

        // 새 페이지
        app.buttons["업무"].firstMatch.tap()
        app.buttons["새 페이지"].tap()
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.typeText("game")
        app.alerts.buttons["확인"].tap()
        expect("새 페이지로 이동") { self.app.buttons["game"].exists }
        shot("5-새 페이지")

        // 폴더 만들기, 들어가기, 안에 추가, 삭제
        app.buttons["버튼 추가"].tap()
        let folder = app.textFields["새 폴더 이름"]
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        folder.tap()
        folder.typeText("tools\n")
        expect("폴더 추가") { self.app.buttons["tools 삭제"].exists }
        key("tools").tap()
        app.buttons["폴더 열기"].tap()
        XCTAssertTrue(app.buttons["tools 폴더 닫기"].waitForExistence(timeout: 5))
        app.buttons["버튼 추가"].tap()
        XCTAssertTrue(app.staticTexts["메모"].waitForExistence(timeout: 5))
        app.staticTexts["메모"].tap()
        expect("폴더 안에 추가") { self.app.buttons["메모 삭제"].exists }
        shot("6-폴더 안")
        app.buttons["tools 폴더 닫기"].tap()
        XCTAssertTrue(app.buttons["tools 삭제"].waitForExistence(timeout: 3))
        app.buttons["tools 삭제"].tap()
        app.alerts.buttons["삭제"].tap()
        expect("폴더 삭제") { !self.app.buttons["tools 삭제"].exists }

        // 페이지 이름 바꾸기와 삭제
        app.buttons["game"].firstMatch.tap()
        app.buttons["페이지 이름 바꾸기"].tap()
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.typeText("2")
        app.alerts.buttons["확인"].tap()
        expect("페이지 이름") { self.app.buttons["game2"].exists }
        app.buttons["game2"].firstMatch.tap()
        app.buttons["이 페이지 삭제"].tap()
        app.alerts.buttons["삭제"].tap()
        expect("페이지 삭제") { !self.app.buttons["game2"].exists && self.key("셋").exists }

        app.buttons["완료"].tap()
        expect("편집 끝") { self.app.buttons["버튼판 편집"].exists }
    }

    private func expect(_ what: String, _ done: @escaping () -> Bool) {
        let e = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in done() }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [e], timeout: 6), .completed, what)
    }
}
