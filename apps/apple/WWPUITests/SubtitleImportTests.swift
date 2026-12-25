import XCTest

final class SubtitleImportTests: XCTestCase {
    @MainActor
    func testPicker() throws {
        guard ProcessInfo.processInfo.environment["WWP_CAPTION_PICKER"] == "1" else {
            throw XCTSkip("Requires the WWPCaptionProbe67.vtt fixture in the simulator's local Files folder")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["play"].firstMatch.tap()
        Self.importFixture(app)
        app.buttons["close"].tap()
    }

    @MainActor
    static func importFixture(_ app: XCUIApplication) {
        app.buttons["subtitles"].tap()
        app.buttons["从文件载入字幕…"].tap()
        let items = app.descendants(matching: .any)
        let file = items.matching(NSPredicate(format: "label BEGINSWITH %@", "WWPCaptionProbe67")).firstMatch
        let local = items.matching(NSPredicate(format: "label IN %@",
            ["On My iPhone", "On My iPad", "我的 iPhone", "我的 iPad", "我的iPad", "我的iPhone"])).firstMatch
        if !file.waitForExistence(timeout: 3) && !local.exists {
            let browse = items.matching(NSPredicate(format: "label IN %@", ["Browse", "浏览"])).firstMatch
            if browse.exists { browse.tap() }
        }
        if !file.exists && local.exists { local.tap() }
        XCTAssertTrue(file.waitForExistence(timeout: 5))
        file.tap()
        let caption = app.staticTexts["caption"]
        XCTAssertTrue(caption.waitForExistence(timeout: 6))
        XCTAssertEqual(caption.label, "WWP subtitle import verified")
    }
}
