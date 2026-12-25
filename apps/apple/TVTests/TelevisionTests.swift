import XCTest

final class TelevisionTests: XCTestCase {
  @MainActor
  func testRemote() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-uiTests", "-resetTestHistory"]
    app.launch()
    let remote = XCUIRemote.shared
    XCTAssertTrue(app.buttons["立即播放"].waitForExistence(timeout: 8))
    remote.press(.down)
    remote.press(.down)
    remote.press(.right)
    XCTAssertTrue(app.staticTexts["极夜之湖"].waitForExistence(timeout: 4))
    remote.press(.select)
    sleep(4)
    remote.press(.menu)
    let resume = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "继续观看")).firstMatch
    XCTAssertTrue(resume.waitForExistence(timeout: 5))
    remote.press(.up)
    remote.press(.up)
    remote.press(.right)
    XCTAssertTrue(app.secureTextFields["secret"].waitForExistence(timeout: 6))
  }
}
