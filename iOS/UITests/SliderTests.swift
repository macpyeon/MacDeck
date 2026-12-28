import XCTest

/// 막대로 조절하기. 옆으로 밀면 값이 바뀌고, 꾹 눌러 끌면 자리가 바뀐다.
final class SliderTests: DeckTestCase {
    func testSlide() throws {
        continueAfterFailure = false
        let code = try XCTUnwrap(ProcessInfo.processInfo.environment["PAIR_CODE"])
        app.launchArguments = ["-pair", code]
        app.launch()
        XCTAssertTrue(key("하나").waitForExistence(timeout: 15))
        expect("맥과 연결") { self.app.buttons["버튼판 편집"].isEnabled }
        app.buttons["버튼 추가"].tap()
        XCTAssertTrue(app.staticTexts["소리 조절 막대"].waitForExistence(timeout: 5))
        app.staticTexts["소리 조절 막대"].tap()

        let bar = app.descendants(matching: .any)["소리"].firstMatch
        expect("막대 추가") { bar.exists && bar.value as? String == "50%" }
        XCTAssertGreaterThan(bar.frame.width, key("하나").frame.width * 2.5) // 한 줄을 다 쓴다
        shot("9-막대")

        func percent() -> Int { Int((bar.value as? String ?? "").dropLast()) ?? -1 }
        func at(_ x: Double) -> XCUICoordinate { bar.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)) }

        // 누르기만 하면 그대로
        at(0.9).tap()
        sleep(1)
        XCTAssertEqual(percent(), 50)

        // 민 만큼 움직이고, 손을 뗀 뒤에도 그 값으로 남는다
        at(0.3).press(forDuration: 0.01, thenDragTo: at(0.6))
        expect("올리기") { (68...84).contains(percent()) }
        let high = percent()
        sleep(2)
        XCTAssertEqual(percent(), high)
        at(0.9).press(forDuration: 0.01, thenDragTo: at(0.0))
        expect("내리기") { percent() < 10 }
        shot("10-내린 막대")

        // 세로로 밀면 값이 바뀌지 않는다
        let low = percent()
        at(0.5).press(forDuration: 0.01, thenDragTo: key("하나").coordinate(withNormalizedOffset: CGVector(dx: 1.7, dy: 0.5)))
        sleep(1)
        XCTAssertEqual(percent(), low)

        // 꾹 눌러 끌면 자리가 바뀐다
        bar.press(forDuration: 1.0, thenDragTo: key("하나"), withVelocity: .slow, thenHoldForDuration: 0.6)
        expect("맨 앞으로") { bar.frame.minY < self.key("하나").frame.minY }
        XCTAssertEqual(percent(), low)

        // 편집 중에는 눌러서 이름을 바꾼다
        app.buttons["버튼판 편집"].tap()
        XCTAssertTrue(app.buttons["소리 삭제"].waitForExistence(timeout: 3))
        shot("11-막대 편집")
        bar.tap()
        XCTAssertTrue(app.textFields["이름"].waitForExistence(timeout: 3))
    }
}
