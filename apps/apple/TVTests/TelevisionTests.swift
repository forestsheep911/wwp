import XCTest

final class TelevisionTests: XCTestCase {
  @MainActor
  func testLoginDevices() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    let port = try XCTUnwrap(ProcessInfo.processInfo.environment["WWP_FIXTURE_PORT"])
    app.launchEnvironment = ["WWP_FIXTURE_PORT": port, "WWP_TEST_EMAIL": "viewer@example.test", "WWP_TEST_SECRET": "fixture-only"]
    app.launch()
    let remote = XCUIRemote.shared
    XCTAssertTrue(app.buttons["立即播放"].waitForExistence(timeout: 10))
    for _ in 0..<3 where !app.tabBars.buttons["tv"].hasFocus { remote.press(.up) }
    remote.press(.right)
    XCTAssertTrue(app.tabBars.buttons["film.stack"].hasFocus)
    func select(_ element: XCUIElement, _ directions: [XCUIRemote.Button]) {
      for direction in directions {
        if element.hasFocus { break }
        remote.press(direction)
        usleep(400_000)
      }
      XCTAssertTrue(element.hasFocus, app.debugDescription)
      remote.press(.select)
    }
    let choice = app.buttons["choice-old001"]
    let replace = app.buttons["replaceLogin"]
    XCTAssertTrue(choice.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(replace.isEnabled)
    select(choice, [.down, .down, .up])
    XCTAssertTrue(replace.isEnabled)
    select(replace, [.down, .down, .right])
    XCTAssertTrue(replace.waitForNonExistence(timeout: 6))
    let open = app.buttons["loginDevices"]
    if !open.waitForExistence(timeout: 3) && app.tabBars.buttons["tv"].hasFocus { remote.press(.right) }
    XCTAssertTrue(open.waitForExistence(timeout: 10), app.debugDescription)
    select(open, [.select, .up, .left, .down, .up, .left])
    let other = app.buttons["revokeDevice-" + String(repeating: "b", count: 64)]
    XCTAssertTrue(other.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertFalse(app.buttons["revokeDevice-" + String(repeating: "a", count: 64)].exists)
    select(other, [.down, .down, .down, .down])
    let confirm = app.alerts.buttons["确认退出"].firstMatch
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    select(confirm, [.right])
    XCTAssertTrue(app.staticTexts["已退出或失效"].waitForExistence(timeout: 6))
    remote.press(.menu)
    let logout = app.buttons["logout"]
    XCTAssertTrue(logout.waitForExistence(timeout: 5))
    select(logout, [.right, .up, .right])
    // Logging out may reset the selected tab to Home. The fixture also
    // verifies the server session was actually removed.
    XCTAssertTrue(logout.waitForNonExistence(timeout: 6))
    XCTAssertFalse(open.exists)
  }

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
