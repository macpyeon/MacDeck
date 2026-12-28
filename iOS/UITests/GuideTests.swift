import XCTest

/// 맥을 등록하기 전의 첫 화면과 도움말.
final class GuideTests: DeckTestCase {
    func testGuide() {
        continueAfterFailure = false
        app.launch()
        XCTAssertTrue(app.staticTexts["맥에 맥편해덱 설치"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["QR 코드 찍기"].isHittable)
        shot("12-첫 화면")
        app.buttons["맥으로 주소 보내기"].tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 8))
        shot("13-주소 보내기")
        app.terminate()
        app.launch()
        let help = app.buttons["연결이 안 되나요?"]
        XCTAssertTrue(help.waitForExistence(timeout: 10))
        if !help.isHittable { app.swipeUp() }
        help.tap()
        XCTAssertTrue(app.navigationBars["도움말"].waitForExistence(timeout: 5))
        shot("14-도움말")
    }
}
