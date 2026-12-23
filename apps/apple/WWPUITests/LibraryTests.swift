import XCTest
import AVKit

@MainActor
func verifyDoubleTapRate(_ app: XCUIApplication) throws {
    let slider = app.sliders["Current position"].firstMatch
    XCTAssertTrue(slider.waitForExistence(timeout: 12))
    func seconds() throws -> Int {
        let text = try XCTUnwrap(slider.value as? String)
        let time = try XCTUnwrap(text.split(separator: " ").last)
        return try time.split(separator: ":").reduce(0) { total, component in
            total * 60 + (try XCTUnwrap(Int(component), text))
        }
    }
    let speed = app.buttons["playbackSpeed"]
    speed.tap()
    app.buttons["2×"].tap()
    let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
    center.doubleTap()
    XCTAssertEqual(app.staticTexts["tapNotice"].label, "已暂停")
    Thread.sleep(forTimeInterval: 0.5)
    let paused = try seconds()
    sleep(1)
    XCTAssertEqual(try seconds(), paused)
    center.doubleTap()
    XCTAssertEqual(app.staticTexts["tapNotice"].label, "继续播放")
    XCTAssertEqual(speed.value as? String, "2×")
    let start = try seconds()
    let before = ProcessInfo.processInfo.systemUptime
    sleep(3)
    let delta = try seconds() - start
    let duration = ProcessInfo.processInfo.systemUptime - before
    print("Playback after resume", delta, duration)
    XCTAssertEqual(Double(delta), duration * 2, accuracy: 1.4)
}

@MainActor
func verifyPlaybackKeyLock(_ app: XCUIApplication) {
    let lock = app.buttons["lockPlayback"]
    let slider = app.sliders["Current position"].firstMatch
    let notice = app.staticTexts["tapNotice"]
    XCTAssertTrue(slider.waitForExistence(timeout: 5))
    let original = slider.value as? String
    XCTAssertNotNil(original)
    lock.tap()
    let unlock = app.buttons["unlockPlayback"]
    XCTAssertTrue(unlock.waitForExistence(timeout: 3))
    app.typeKey(.leftArrow, modifierFlags: .command)
    app.typeKey(.space, modifierFlags: [])
    sleep(1)
    unlock.tap()
    XCTAssertTrue(slider.waitForExistence(timeout: 3))
    XCTAssertEqual(slider.value as? String, original)
    let surface = app.coordinate(withNormalizedOffset: CGVector(dx: 0.37, dy: 0.4))
    surface.tap()
    XCTAssertTrue(lock.waitForNonExistence(timeout: 3))
    app.typeKey(.leftArrow, modifierFlags: .command)
    XCTAssertTrue(notice.label.hasPrefix("已到片头"), notice.label)
    XCTAssertFalse(lock.exists)
    app.typeKey(.rightArrow, modifierFlags: .command)
    XCTAssertTrue(notice.label.hasSuffix("00:15"), notice.label)
    XCTAssertFalse(lock.exists)
    surface.tap()
    XCTAssertTrue(slider.waitForExistence(timeout: 3))
    XCTAssertEqual(slider.value as? String, original)
}

final class LibraryTests: XCTestCase {
    @MainActor
    func testLocalPlaybackKeys() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-autoHidePlayback", "NO", "-doubleTapSeconds", "15"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        XCTAssertTrue(app.sliders["Current position"].firstMatch.waitForExistence(timeout: 10))
        sleep(2)
        app.typeKey(.space, modifierFlags: [])
        XCTAssertEqual(app.staticTexts["tapNotice"].label, "已暂停")
        app.typeKey(.leftArrow, modifierFlags: .command)
        app.typeKey(.rightArrow, modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["tapNotice"].label.hasSuffix("00:15"))
        verifyPlaybackKeyLock(app)
    }

    @MainActor
    func testLocalDoubleTapRate() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-autoHidePlayback", "NO"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        try verifyDoubleTapRate(app)
    }

    @MainActor
    func testAutoHide() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-autoHidePlayback", "YES"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let jump = app.buttons["timeJump"]
        XCTAssertTrue(jump.waitForExistence(timeout: 8))
        app.buttons["Play/Pause"].tap()
        XCTAssertFalse(jump.waitForNonExistence(timeout: 6))
        app.buttons["Play/Pause"].tap()
        jump.tap()
        XCTAssertTrue(app.buttons["cancelTime"].waitForExistence(timeout: 3))
        XCTAssertFalse(jump.waitForNonExistence(timeout: 6))
        app.buttons["cancelTime"].tap()
        XCTAssertTrue(jump.waitForNonExistence(timeout: 8))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        XCTAssertTrue(jump.waitForExistence(timeout: 3))
    }

    @MainActor
    func testAutoHideStepMenu() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-autoHidePlayback", "YES"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let jump = app.buttons["timeJump"]
        XCTAssertTrue(jump.waitForExistence(timeout: 8))
        jump.press(forDuration: 0.7)
        let rewind = app.buttons["rewind"]
        XCTAssertTrue(rewind.waitForExistence(timeout: 3))
        XCTAssertFalse(rewind.waitForNonExistence(timeout: 6))
        rewind.tap()
        XCTAssertTrue(jump.waitForExistence(timeout: 2))
        XCTAssertTrue(jump.waitForNonExistence(timeout: 8))
    }

    @MainActor
    func testAutoHideMenu() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-autoHidePlayback", "YES"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let speed = app.buttons["playbackSpeed"]
        XCTAssertTrue(speed.waitForExistence(timeout: 8))
        speed.tap()
        let option = app.buttons["1.5×"]
        XCTAssertTrue(option.waitForExistence(timeout: 3))
        XCTAssertFalse(option.waitForNonExistence(timeout: 6))
        option.tap()
        XCTAssertTrue(speed.waitForExistence(timeout: 2))
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1.5×"), object: speed)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 3), .completed)
        XCTAssertTrue(speed.waitForNonExistence(timeout: 8))
    }

    @MainActor
    func testHoldRatePreference() throws {
        try verifyPlaybackPreference("holdRatePicker", first: "4×", second: "1.5×")
    }

    @MainActor
    func testDoubleTapPreference() throws {
        try verifyPlaybackPreference("keyboardJumpInterval", first: "10 秒", second: "5 秒")
    }

    @MainActor
    private func verifyPlaybackPreference(_ identifier: String, first: String, second: String) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        func openSettings() -> XCUIElement {
            app.launch()
            app.buttons["playbackHelp"].tap()
            let picker = app.buttons[identifier]
            XCTAssertTrue(picker.waitForExistence(timeout: 4))
            return picker
        }
        let initial = openSettings()
        let original = try XCTUnwrap(initial.value as? String)
        let target = original == first ? second : first
        initial.tap()
        app.buttons[target].tap()
        XCTAssertEqual(initial.value as? String, target)
        app.buttons["closePlaybackHelp"].tap()
        app.terminate()
        let restored = openSettings()
        XCTAssertEqual(restored.value as? String, target)
        restored.tap()
        app.buttons[original].tap()
        XCTAssertEqual(restored.value as? String, original)
    }

    @MainActor
    func testPlaybackHelp() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        let help = app.buttons["playbackHelp"]
        XCTAssertTrue(help.waitForExistence(timeout: 5))
        help.tap()
        let version = app.staticTexts["appVersion"]
        func reveal(_ element: XCUIElement) {
            for _ in 0..<4 {
                if element.waitForExistence(timeout: 1) { return }
                let top = app.buttons["closePlaybackHelp"].frame.midY
                let start = app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: app.frame.midX, dy: top + 380))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -300)))
            }
        }
        XCTAssertTrue(app.switches["autoHidePlayback"].firstMatch.waitForExistence(timeout: 3))
        reveal(version)
        XCTAssertTrue(version.waitForExistence(timeout: 3))
        let label = version.label
        XCTAssertNotNil(label.range(of: #"^WWP [0-9]+(\.[0-9]+)+ \([0-9]+\)$"#, options: .regularExpression))
        print("Installed version", label)
        app.buttons["closePlaybackHelp"].tap()
        XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 3))
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["playbackHelp"].tap()
        for title in ["左侧上下滑", "右侧上下滑", "左右滑", "单片循环", "在线选音轨", "防止误触"] {
            reveal(app.staticTexts[title])
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 3), title)
        }
        reveal(version)
        XCTAssertTrue(app.staticTexts["在线播放卡住了"].waitForExistence(timeout: 3))
        XCTAssertEqual(version.label, label)
        app.buttons["closePlaybackHelp"].tap()
        app.buttons["play"].firstMatch.tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 6))
        app.buttons["timeJump"].tap()
        let input = app.textFields["timeInput"]
        XCTAssertTrue(input.waitForExistence(timeout: 3))
        input.tap()
        input.typeText("9")
        app.buttons["timePlaybackHelp"].tap()
        reveal(app.staticTexts["左右滑"])
        XCTAssertTrue(app.staticTexts["左右滑"].waitForExistence(timeout: 3))
        app.buttons["closePlaybackHelp"].tap()
        XCTAssertTrue(input.waitForExistence(timeout: 3))
        XCTAssertEqual(input.value as? String, "9")
        app.buttons["cancelTime"].tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testAudioDisconnect() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-simulateAudioDisconnect"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let jump = app.buttons["timeJump"]
        XCTAssertTrue(jump.waitForExistence(timeout: 8))
        jump.tap()
        app.buttons["cancelTime"].tap()
        let resume = app.buttons["resumeAudio"]
        XCTAssertTrue(resume.waitForExistence(timeout: 4))
        sleep(2)
        XCTAssertTrue(resume.isHittable)
        resume.tap()
        XCTAssertTrue(resume.waitForNonExistence(timeout: 3))
        XCTAssertTrue(jump.isHittable)
    }

    @MainActor
    func testAudioInterruption() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-simulateAudioInterruption", "-simulateBusyAudio"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let lock = app.buttons["lockPlayback"]
        XCTAssertTrue(lock.waitForExistence(timeout: 8))
        lock.tap()
        let resume = app.buttons["resumeAudio"]
        XCTAssertTrue(resume.waitForExistence(timeout: 4))
        XCTAssertTrue(resume.label.contains("播放已中断"))
        XCTAssertTrue(lock.isHittable)
        sleep(2)
        XCTAssertTrue(resume.isHittable)
        resume.tap()
        XCTAssertTrue(resume.label.contains("重试"))
        XCTAssertTrue(resume.isHittable)
        resume.tap()
        XCTAssertTrue(resume.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["timeJump"].isHittable)
    }

    @MainActor
    func testPictureInPicture() {

        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let button = app.buttons["pictureInPicture"]
        if !AVPictureInPictureController.isPictureInPictureSupported() {
            XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
            XCTAssertFalse(button.exists)
            print("No system PiP support, entry correctly hidden")
            return
        }
        XCTAssertTrue(button.waitForExistence(timeout: 8))
        XCTAssertEqual(button.label, "进入画中画")
        button.tap()
        let active = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "退出画中画"), object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [active], timeout: 5), .completed)
        sleep(2)
        button.tap()
        let stopped = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "进入画中画"), object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [stopped], timeout: 5), .completed)
        XCTAssertTrue(app.buttons["close"].isHittable)
    }

    @MainActor
    func testPhoneRotation() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        verifyRotation(tablet: false)
    }

    @MainActor
    func testTabletRotation() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        verifyRotation(tablet: true)
    }

    @MainActor
    private func verifyRotation(tablet: Bool) {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let rotate = app.buttons["rotateVideo"]
        XCTAssertTrue(rotate.waitForExistence(timeout: 8))
        if tablet {
            let screen = app.buttons["videoFullscreen"]
            screen.tap()
            XCTAssertTrue(rotate.waitForNonExistence(timeout: 3))
            screen.tap()
            XCTAssertTrue(rotate.waitForExistence(timeout: 3))
        }
        func check(_ landscape: Bool) {
            if tablet && rotate.exists {
                XCTAssertTrue(rotate.wait(for: \.label, toEqual: landscape ? "切到竖屏" : "切到横屏", timeout: 4))
                let slider = app.sliders["Current position"].firstMatch.frame
                XCTAssertEqual(slider.height > slider.width, landscape)
                return
            }
            let predicate = NSPredicate { _, _ in
                let frame = app.frame
                return (frame.width > frame.height) == landscape
            }
            let changed = XCTNSPredicateExpectation(predicate: predicate, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
        }
        rotate.tap()
        check(true)
        sleep(1)
        XCTAssertEqual(rotate.label, "切到竖屏")
        XCTAssertTrue(rotate.isHittable)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(app.buttons["Play/Pause"].isHittable)
        rotate.tap()
        check(false)
        sleep(1)
        app.buttons["lockPlayback"].tap()
        XCTAssertTrue(app.buttons["unlockPlayback"].waitForExistence(timeout: 2))
        XCTAssertTrue(rotate.waitForNonExistence(timeout: 2))
        app.buttons["unlockPlayback"].tap()
        XCTAssertTrue(rotate.waitForExistence(timeout: 2))
        rotate.tap()
        check(true)
        app.buttons["close"].tap()
        XCTAssertTrue(app.buttons["play"].firstMatch.waitForExistence(timeout: 5))
        check(false)
    }

    @MainActor
    func testPhoneFit() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
        let fit = app.buttons["videoFit"]
        let surface = app.descendants(matching: .any)["phoneVideo"].firstMatch
        let original = surface.frame
        XCTAssertEqual(fit.label, "铺满屏幕")
        surface.pinch(withScale: 1.6, velocity: 2)
        XCTAssertEqual(fit.label, "原始比例")
        XCTAssertEqual(surface.frame.width, app.frame.width, accuracy: 2)
        for name in ["Fill", "Original"] {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
            if name == "Fill" { surface.pinch(withScale: 0.6, velocity: -2) }
        }
        XCTAssertEqual(fit.label, "铺满屏幕")
        XCTAssertEqual(surface.frame.width, original.width, accuracy: 2)
        XCTAssertFalse(app.staticTexts["swipeFeedback"].exists)
        fit.tap()
        XCTAssertEqual(fit.label, "原始比例")
    }

    @MainActor
    func testTabletPinch() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-autoHidePlayback", "NO"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let fit = app.buttons["videoFit"]
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
        func pinch(_ scale: CGFloat) {
            let surface = app.descendants(matching: .any)["tabletVideo"].firstMatch
            surface.pinch(withScale: scale, velocity: scale > 1 ? 2 : -2)
            XCTAssertFalse(app.staticTexts["swipeFeedback"].exists)
            XCTAssertFalse(app.buttons["undoPlaybackSwipe"].exists)
            XCTAssertFalse(app.buttons["undoPlaybackVolume"].exists)
        }
        XCTAssertEqual(fit.label, "铺满屏幕")
        pinch(1.6)
        XCTAssertEqual(fit.label, "原始比例")
        app.buttons["lockPlayback"].tap()
        pinch(0.6)
        app.buttons["unlockPlayback"].tap()
        XCTAssertEqual(fit.label, "原始比例")
        app.buttons["videoFullscreen"].tap()
        pinch(0.6)
        XCTAssertEqual(fit.label, "铺满屏幕")
        app.buttons["videoFullscreen"].tap()
        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.42))
        center.tap()
        XCTAssertTrue(fit.waitForNonExistence(timeout: 3))
        pinch(1.6)
        XCTAssertTrue(app.staticTexts["cropHint"].exists)
        XCTAssertFalse(fit.exists)
        pinch(0.6)
        let restore = app.staticTexts["restoreFitHint"]
        XCTAssertTrue(restore.exists)
        XCTAssertFalse(app.staticTexts["cropHint"].exists)
        XCTAssertTrue(restore.waitForNonExistence(timeout: 4))
        XCTAssertFalse(fit.exists)
        center.tap()
        XCTAssertTrue(fit.waitForExistence(timeout: 3))
        XCTAssertEqual(fit.label, "铺满屏幕")
    }

    @MainActor
    func testExternalVolumeBeforeRestore() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-externalVolumeBeforeRestore"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
        func down(_ start: Double, _ end: Double) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: start))
                .press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: end)))
        }
        down(0.18, 0.88)
        let restore = app.buttons["restorePlaybackVolume"]
        XCTAssertTrue(restore.waitForExistence(timeout: 3))
        restore.tap()
        let level = app.staticTexts["swipeFeedback"]
        XCTAssertEqual(level.label, "系统音量 50%")
        XCTAssertTrue(restore.waitForNonExistence(timeout: 3))
        XCTAssertTrue(level.waitForNonExistence(timeout: 3))
        down(0.30, 0.40)
        let undo = app.buttons["undoPlaybackVolume"]
        XCTAssertTrue(undo.waitForExistence(timeout: 2))
        XCTAssertTrue(undo.label.contains("50%"), undo.label)
    }

    @MainActor
    func testVolumeThenHold() throws { try verifyHoldTransition(volume: true) }

    @MainActor
    func testTapThenHold() throws { try verifyHoldTransition(volume: false) }

    @MainActor
    private func verifyHoldTransition(volume: Bool) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-autoHidePlayback", "NO",
                               "-doubleTapSeconds", "1", "-holdPlaybackRate", "2"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let slider = app.sliders["Current position"].firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 8))
        func seconds() throws -> Int {
            let value = try XCTUnwrap(slider.value as? String)
            return try XCTUnwrap(Int(value.suffix(2)))
        }
        let side = app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.42))
        if volume {
            side.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.58)))
            XCTAssertTrue(app.staticTexts["swipeFeedback"].label.contains("音量"))
        } else {
            side.doubleTap()
            XCTAssertEqual(app.staticTexts["tapNotice"].label, "已暂停")
            side.doubleTap()
            XCTAssertEqual(app.staticTexts["tapNotice"].label, "继续播放")
        }
        let before = try seconds()
        print("Capture hold", volume ? "volume" : "tap")
        side.press(forDuration: 3)
        let released = try seconds()
        XCTAssertFalse(app.staticTexts["holdSpeed"].exists)
        sleep(3)
        let after = try seconds()
        print("Hold clock", before, released, after)
        XCTAssertTrue((5...8).contains(released - before))
        XCTAssertTrue((2...4).contains(after - released))
    }

    @MainActor
    func testVolumeThenDoubleTap() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-externalVolumeBeforeRestore", "-doubleTapSeconds", "1"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
        let level = app.staticTexts["swipeFeedback"]
        let side = app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.4))
        for external in [true, false] {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.18))
                .press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.88)))
            if external {
                app.buttons["restorePlaybackVolume"].tap()
                XCTAssertEqual(level.label, "系统音量 50%")
            } else {
                XCTAssertEqual(level.label, "系统音量 0%")
            }
            side.doubleTap()
            XCTAssertEqual(app.staticTexts["tapNotice"].label, external ? "已暂停" : "继续播放")
            XCTAssertFalse(level.exists, "Previous volume notice overlaps seek feedback")
            if !external { XCTAssertTrue(app.buttons["restorePlaybackVolume"].exists) }
        }
    }

    @MainActor
    func testVolumeRouteChange() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-switchOutputDuringSwipe"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
        func down(_ end: Double) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.3))
            start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: end)))
        }
        down(0.75)
        XCTAssertFalse(app.buttons["undoPlaybackVolume"].exists)
        XCTAssertFalse(app.buttons["restorePlaybackVolume"].exists)
        down(0.4)
        let hud = app.staticTexts["swipeFeedback"]
        XCTAssertTrue(hud.waitForExistence(timeout: 1))
        XCTAssertTrue((28...40).contains(Int(hud.label.filter { $0.isNumber }) ?? -1), hud.label)
        XCTAssertTrue(app.buttons["undoPlaybackVolume"].label.contains("50%"))
    }

    @MainActor
    func testVolumeUnavailable() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-volumeUnavailable"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.30))
        start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.7)))
        let hud = app.staticTexts["swipeFeedback"]
        XCTAssertTrue(hud.waitForExistence(timeout: 1))
        XCTAssertEqual(hud.label, "请使用设备音量键")
        XCTAssertFalse(app.buttons["undoPlaybackVolume"].exists)
        XCTAssertTrue(hud.waitForNonExistence(timeout: 4))
    }

    @MainActor
    func testRestorePlaybackVolume() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        let restore = app.buttons["restorePlaybackVolume"]
        let hud = app.staticTexts["swipeFeedback"]
        func down(_ end: Double) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.30))
            start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: end)))
        }
        app.buttons["play"].firstMatch.tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
        down(0.53)
        XCTAssertTrue(hud.waitForExistence(timeout: 1))
        let prior = Int(hud.label.filter { $0.isNumber }) ?? -1
        XCTAssertTrue((50...70).contains(prior), hud.label)
        XCTAssertFalse(restore.exists)
        down(0.78)
        XCTAssertTrue(restore.waitForExistence(timeout: 2))
        app.buttons["lockPlayback"].tap()
        XCTAssertTrue(restore.waitForNonExistence(timeout: 2))
        app.buttons["unlockPlayback"].tap()
        restore.tap()
        XCTAssertTrue(restore.waitForNonExistence(timeout: 2))
        XCTAssertFalse(restore.exists)
        down(0.53)
        XCTAssertTrue(hud.waitForExistence(timeout: 1))
        let after = Int(hud.label.filter { $0.isNumber }) ?? -1
        print("Volume before mute and after equal drag", prior, after)
        XCTAssertEqual(after, prior - (100 - prior), accuracy: 3)
        // A fresh simulated system level must win over the previous in-app adjustment.
        func relaunch() {
            app.terminate()
            app.launchArguments = ["-uiTests"]
            app.launch()
            app.buttons["本地片库"].firstMatch.tap()
            app.buttons["play"].firstMatch.tap()
            XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
        }
        relaunch()
        down(0.53)
        XCTAssertTrue(hud.waitForExistence(timeout: 1))
        XCTAssertEqual(Int(hud.label.filter { $0.isNumber }) ?? -1, prior, accuracy: 3)
    }

    @MainActor
    func testNativeScrubber() { checkNativeScrubber(offset: 0) }

    @MainActor
    func testNativeScrubberEdge() { checkNativeScrubber(offset: -12) }

    @MainActor
    func testLandscapeScrubber() {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        checkNativeScrubber(offset: 0, landscape: true)
    }

    @MainActor
    private func checkNativeScrubber(offset: CGFloat, landscape: Bool = false) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        let play = app.buttons["play"].firstMatch
        play.tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
        let slider = app.sliders["Current position"]
        if !slider.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.36, dy: 0.35)).tap()
        }
        XCTAssertTrue(slider.waitForExistence(timeout: 3))
        XCTAssertEqual(app.frame.width > app.frame.height, landscape)
        print("Scrubber frames", app.frame, slider.frame)
        let start = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
        let end = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        let delta = CGVector(dx: 0, dy: offset)
        start.withOffset(delta).press(forDuration: 0.12, thenDragTo: end.withOffset(delta))
        XCTAssertFalse(app.staticTexts["swipeFeedback"].exists)
        XCTAssertFalse(app.staticTexts["swipeTimeline"].exists)
        app.buttons["close"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        print("Scrubber resume", play.label)
        XCTAssertTrue(play.label.contains("00:1"), play.label)
    }

    @MainActor
    func testRestoreThenUndo() { checkMutedSwipe(restoreFirst: true) }

    @MainActor
    func testUndoThenRestore() { checkMutedSwipe(restoreFirst: false) }

    @MainActor
    private func checkMutedSwipe(restoreFirst: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        let play = app.buttons["play"].firstMatch
        play.tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
        func point(_ x: Double, _ y: Double) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        let undo = app.buttons["undoPlaybackSwipe"]
        let restore = app.buttons["restorePlaybackVolume"]
        point(0.72, 0.15).press(forDuration: 0.08, thenDragTo: point(0.72, 0.86))
        XCTAssertTrue(restore.waitForExistence(timeout: 2))
        point(0.22, 0.44).press(forDuration: 0.08, thenDragTo: point(0.56, 0.44))
        XCTAssertTrue(undo.waitForExistence(timeout: 2))
        XCTAssertTrue(restore.isHittable && undo.isHittable)
        XCTAssertTrue(restore.label.contains("恢复声音"), restore.label)
        print("Playback actions", undo.frame, restore.frame)
        XCTAssertFalse(undo.frame.intersects(restore.frame))
        XCTAssertGreaterThanOrEqual(restore.frame.width, 44 - 1e-6)
        let first = restoreFirst ? restore : undo
        let second = restoreFirst ? undo : restore
        first.tap()
        XCTAssertFalse(first.exists)
        XCTAssertTrue(second.isHittable)
        second.tap()
        XCTAssertFalse(second.exists)
        app.buttons["close"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertTrue(play.label == "立即播放" || play.label.contains("00:0"), play.label)
    }

    @MainActor
    func testUndoSwipe() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        let play = app.buttons["play"].firstMatch
        play.tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.20, dy: 0.44))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.80, dy: 0.44))
        let undo = app.buttons["undoPlaybackSwipe"]
        start.press(forDuration: 0.08, thenDragTo: end)
        XCTAssertTrue(undo.waitForExistence(timeout: 2))
        XCTAssertTrue(undo.label.contains("00:0"), undo.label)
        XCTAssertTrue(app.staticTexts["swipeTimeline"].label.hasPrefix("00:1"))
        undo.tap()
        XCTAssertFalse(undo.exists)
        XCTAssertFalse(app.staticTexts["swipeTimeline"].exists)
        app.buttons["close"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        print("Undo resume", play.label)
        XCTAssertTrue(play.label == "立即播放" || play.label.contains("00:0"), play.label)
        play.tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
        start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.44, dy: 0.44)))
        XCTAssertTrue(undo.waitForExistence(timeout: 2))
        XCTAssertTrue(undo.waitForNonExistence(timeout: 7))
    }

    @MainActor
    func testSwipeToEnd() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        let play = app.buttons["play"].firstMatch
        play.tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.20, dy: 0.44))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.80, dy: 0.44))
        start.press(forDuration: 0.08, thenDragTo: end)
        XCTAssertTrue(app.staticTexts["swipeFeedback"].label.contains("快进"))
        start.press(forDuration: 0.08, thenDragTo: end)
        XCTAssertTrue(app.staticTexts["swipeFeedback"].label.contains("片尾"))
        XCTAssertEqual(app.staticTexts["swipeTimeline"].label, "00:23 / 00:24")
        XCTAssertTrue(app.staticTexts["swipeTimeline"].waitForNonExistence(timeout: 4))
        app.buttons["close"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 6))
        XCTAssertEqual(play.label, "立即播放")
    }

    @MainActor
    func testLocalSwipeResume() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        let play = app.buttons["play"].firstMatch
        let local = app.buttons["本地片库"].firstMatch
        local.tap()
        func seconds(_ label: String) throws -> Int {
            let match = try XCTUnwrap(label.range(of: "00:[0-9]{2}", options: .regularExpression))
            return try XCTUnwrap(Int(label[match].suffix(2)))
        }
        func jumpAndExit(_ from: Double, _ to: Double) throws -> Int {
            play.tap()
            XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.44))
            start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.44)))
            let timeline = app.staticTexts["swipeTimeline"].label
            app.buttons["close"].tap()
            XCTAssertTrue(play.waitForExistence(timeout: 6))
            return try seconds(timeline)
        }
        let forward = try jumpAndExit(0.26, 0.68)
        XCTAssertGreaterThanOrEqual(forward, 9)
        let saved = try seconds(play.label)
        XCTAssertTrue((forward...forward + 4).contains(saved))
        app.terminate()
        app.launchArguments = ["-uiTests"]
        app.launch()
        local.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertEqual(try seconds(play.label), saved)
        // A quarter-width drag on this 24-second sample should rewind about six seconds.
        let partial = try jumpAndExit(0.65, 0.40)
        XCTAssertTrue((saved - 7...saved - 2).contains(partial))
        let after = try seconds(play.label)
        XCTAssertTrue((partial...partial + 3).contains(after))
        XCTAssertLessThan(after, saved)
        let rewind = try jumpAndExit(0.87, 0.12)
        XCTAssertEqual(rewind, 0)
        print("Local swipe", forward, saved, partial, after, play.label)
        if play.label != "立即播放" { XCTAssertLessThanOrEqual(try seconds(play.label), 4) }
    }

    @MainActor
    func testJumpMenu() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-autoHidePlayback", "NO"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let queue = app.buttons["localQueue"]
        let jump = app.buttons["timeJump"]
        let slider = app.sliders["Current position"].firstMatch
        func seconds() throws -> Int {
            let value = try XCTUnwrap(slider.value as? String)
            return try XCTUnwrap(Int(value.suffix(2)), value)
        }
        XCTAssertTrue(queue.waitForExistence(timeout: 8))
        queue.tap()
        app.switches["autoNext"].firstMatch.tap()
        app.buttons["关闭列表"].tap()
        let start = try seconds()
        jump.press(forDuration: 0.7)
        XCTAssertFalse(app.buttons["cancelTime"].exists)
        app.buttons["skip"].tap()
        let advanced = try seconds()
        XCTAssertGreaterThanOrEqual(advanced - start, 9)
        jump.press(forDuration: 0.7)
        app.buttons["rewind"].tap()
        XCTAssertLessThan(try seconds(), advanced - 4)
        jump.tap()
        XCTAssertTrue(app.buttons["cancelTime"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testTimeJump() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        let play = app.buttons["play"].firstMatch
        play.tap()
        let jump = app.buttons["timeJump"]
        let input = app.textFields["timeInput"]
        let submit = app.buttons["submitTime"]
        XCTAssertTrue(jump.waitForExistence(timeout: 8))
        jump.tap()
        XCTAssertTrue(input.waitForExistence(timeout: 4))
        input.tap()
        input.typeText("00:24")
        XCTAssertFalse(submit.isEnabled)
        app.buttons["cancelTime"].tap()
        XCTAssertTrue(input.waitForNonExistence(timeout: 4))
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        jump.tap()
        XCTAssertTrue(input.waitForExistence(timeout: 4))
        input.tap()
        input.typeText("0:12")
        XCTAssertTrue(submit.isEnabled)
        submit.tap()
        XCTAssertTrue(input.waitForNonExistence(timeout: 4))
        sleep(2)
        app.buttons["close"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 6))
        XCTAssertTrue(["00:13", "00:14", "00:15", "00:16"].contains(where: play.label.contains), play.label)
    }

    @MainActor
    func testLocalRestart() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        let play = app.buttons["play"].firstMatch
        let restart = app.buttons["restartLocal"].firstMatch
        let close = app.buttons["close"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertFalse(restart.exists)
        play.tap()
        app.buttons["timeJump"].press(forDuration: 0.7)
        app.buttons["skip"].tap()
        sleep(1)
        close.tap()
        XCTAssertTrue(restart.waitForExistence(timeout: 5))
        XCTAssertTrue(play.label.contains("00:1"), play.label)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "LocalRestart"
        shot.lifetime = .keepAlways
        add(shot)
        restart.tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 6))
        sleep(2)
        close.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertTrue(play.label.contains("继续观看 · 00:0"), play.label)
        play.tap()
        app.buttons["timeJump"].press(forDuration: 0.7)
        app.buttons["skip"].tap()
        sleep(1)
        close.tap()
        app.buttons["影片详情"].firstMatch.tap()
        XCTAssertTrue(app.buttons["closeLocalDetails"].waitForExistence(timeout: 4))
        restart.tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 6))
        sleep(2)
        close.tap()
        app.buttons["closeLocalDetails"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertTrue(play.label.contains("继续观看 · 00:0"), play.label)
    }

    @MainActor
    func testLibraryBookmarks() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        let section = app.buttons["local-时间书签"]
        let play = app.buttons["play"].firstMatch
        let chip = app.buttons["playBookmark"].firstMatch
        let queue = app.buttons["localQueue"]
        let close = app.buttons["close"]
        section.tap()
        XCTAssertTrue(app.staticTexts["还没有时间书签"].waitForExistence(timeout: 4))
        app.buttons["local-全部"].tap()
        play.tap()
        app.buttons["timeJump"].press(forDuration: 0.7)
        app.buttons["skip"].tap()
        app.buttons["localBookmarks"].tap()
        app.buttons["addBookmark"].tap()
        XCTAssertTrue(app.buttons["jumpBookmark"].firstMatch.label.contains("00:1"))
        app.buttons["关闭书签"].tap()
        close.tap()
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        app.buttons["影片详情"].firstMatch.tap()
        app.buttons["清除观看进度"].tap()
        app.buttons["确认清除"].tap()
        XCTAssertTrue(app.buttons["closeLocalDetails"].waitForNonExistence(timeout: 5))
        app.terminate()
        app.launchArguments = ["-uiTests"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        section.tap()
        XCTAssertTrue(chip.waitForExistence(timeout: 4))
        XCTAssertEqual(play.label, "立即播放")
        XCTAssertTrue(app.staticTexts["本地片库 · 1 部"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "LibraryBookmarks"
        shot.lifetime = .keepAlways
        add(shot)
        chip.tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 6))
        XCTAssertFalse(queue.exists)
        sleep(1)
        close.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertTrue(play.label.contains("继续观看 · 00:1"), play.label)
        app.buttons["local-全部"].tap()
        chip.tap()
        queue.tap()
        app.buttons["queue-scene1"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'localQueue' AND value == '极夜之湖'")).firstMatch.waitForExistence(timeout: 6))
        sleep(2)
        close.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertTrue(play.label.contains("继续观看 · 00:0"), play.label)
        XCTAssertTrue(app.staticTexts["POLAR NIGHT"].exists)
        section.tap()
        app.buttons["search"].tap()
        app.textFields["query"].tap()
        app.textFields["query"].typeText("dusk")
        app.buttons["card-scene0"].tap()
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        chip.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        close.tap()
    }

    @MainActor
    func testBookmarks() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        let play = app.buttons["play"].firstMatch
        let panel = app.buttons["localBookmarks"]
        let addMark = app.buttons["addBookmark"]
        let marks = app.buttons.matching(identifier: "jumpBookmark")
        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        play.tap()
        XCTAssertTrue(panel.waitForExistence(timeout: 8))
        sleep(1)
        panel.tap()
        addMark.tap()
        let first = marks.firstMatch.label
        XCTAssertTrue(first.contains("00:0"), first)
        addMark.tap()
        XCTAssertEqual(marks.count, 1)
        XCTAssertTrue(app.staticTexts["bookmarkStatus"].label.contains("已有书签"))
        app.buttons["关闭书签"].tap()
        app.buttons["timeJump"].press(forDuration: 0.7)
        app.buttons["skip"].tap()
        panel.tap()
        addMark.tap()
        XCTAssertEqual(marks.count, 2)
        let last = marks.element(boundBy: 1).label
        XCTAssertTrue(last.contains("00:1"), last)
        capture("BookmarksPortrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        sleep(1)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        capture("BookmarksLandscape")
        marks.firstMatch.tap()
        app.buttons["close"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertTrue(play.label.contains("继续观看 · 00:0"), play.label)
        XCUIDevice.shared.orientation = .portrait
        app.terminate()
        app.launchArguments = ["-uiTests"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        play.tap()
        panel.tap()
        XCTAssertEqual(marks.count, 2)
        XCTAssertEqual(marks.firstMatch.label, first)
        app.buttons.matching(identifier: "deleteBookmark").firstMatch.tap()
        XCTAssertEqual(marks.count, 1)
        XCTAssertEqual(marks.firstMatch.label, last)
        app.buttons["关闭书签"].tap()
        app.buttons["localQueue"].tap()
        app.buttons["queue-scene1"].tap()
        panel.tap()
        XCTAssertTrue(app.staticTexts["这部影片还没有书签"].waitForExistence(timeout: 3))
        app.buttons["关闭书签"].tap()
        app.buttons["close"].tap()
    }

    @MainActor
    func testFramePreview() { verifyFramePreview(landscape: false) }

    @MainActor
    func testLandscapeFrame() { verifyFramePreview(landscape: true) }

    @MainActor
    private func verifyFramePreview(landscape: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-autoHidePlayback", "NO"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let play = app.buttons["Play/Pause"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 8))
        sleep(2)
        play.tap()
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        sleep(2)
        XCTAssertEqual(app.frame.width > app.frame.height, landscape)
        let elapsed = app.staticTexts["localElapsed"].label
        let camera = app.buttons["captureFrame"]
        let rotate = app.buttons["rotateVideo"]
        print("Frame layout", app.frame, rotate.frame, play.frame)
        XCTAssertTrue(camera.waitForExistence(timeout: 4))
        print("Camera bounds", camera.frame)
        XCTAssertTrue(camera.isHittable)
        XCTAssertGreaterThanOrEqual(camera.frame.width, 43.9)
        XCTAssertGreaterThanOrEqual(camera.frame.height, 43.9)
        XCTAssertFalse(camera.frame.intersects(rotate.frame))
        XCTAssertLessThanOrEqual(camera.frame.maxY, play.frame.minY)
        func preview(_ position: String) -> String {
            camera.tap()
            XCTAssertTrue(app.buttons["shareFrame"].waitForExistence(timeout: 5))
            let time = app.staticTexts["frameTime"].label
            print("Frame time", time, "paused at", position)
            XCTAssertEqual(Double(time.suffix(2)) ?? -10, Double(position.suffix(2)) ?? -20, accuracy: 1)
            app.buttons["closeFrame"].tap()
            XCTAssertEqual(app.staticTexts["localElapsed"].label, position)
            return time
        }
        let first = preview(elapsed)
        XCTAssertEqual(preview(elapsed), first)
        let slider = app.sliders["Current position"].firstMatch
        let start = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)))
        let moved = app.staticTexts["localElapsed"].label
        XCTAssertGreaterThan(moved, "00:12")
        XCTAssertNotEqual(preview(moved), first)
        app.buttons["lockPlayback"].tap()
        XCTAssertFalse(camera.exists)
    }

    @MainActor
    func testLocalEpisodeStop() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-autoHidePlayback", "NO"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let loop = app.buttons["repeatCurrentFile"]
        XCTAssertTrue(loop.waitForExistence(timeout: 8))
        loop.tap()
        let jump = app.buttons["timeJump"]
        jump.tap()
        app.buttons["sleepTimer"].tap()
        app.buttons["本集结束时暂停"].tap()
        XCTAssertEqual(jump.value as? String, "本集结束时暂停")
        XCTAssertFalse(loop.exists)
        let queue = app.buttons["localQueue"]
        queue.tap()
        app.switches["autoNext"].firstMatch.tap()
        app.buttons["关闭列表"].tap()
        app.buttons["playbackSpeed"].tap()
        app.buttons["2×"].tap()
        let finished = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "未开启定时"), object: jump)
        wait(for: [finished], timeout: 16)
        sleep(1)
        XCTAssertEqual(queue.value as? String, "日落之前")
        XCTAssertEqual(app.staticTexts["localElapsed"].label, "00:24")
        XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "播放")
        if UIDevice.current.userInterfaceIdiom == .pad {
            app.buttons["Play/Pause"].firstMatch.tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).doubleTap()
        }
        sleep(2)
        let elapsed = app.staticTexts["localElapsed"].label
        XCTAssertTrue(elapsed > "00:00" && elapsed < "00:12", elapsed)
        XCTAssertEqual(queue.value as? String, "日落之前")
        XCTAssertEqual(app.buttons["playbackSpeed"].value as? String, "2×")
        jump.tap()
        app.buttons["sleepTimer"].tap()
        app.buttons["本集结束时暂停"].tap()
        XCTAssertEqual(jump.value as? String, "本集结束时暂停")
        queue.tap()
        app.buttons["queue-scene1"].tap()
        XCTAssertTrue(jump.waitForExistence(timeout: 6))
        XCTAssertEqual(queue.value as? String, "极夜之湖")
        XCTAssertEqual(jump.value as? String, "未开启定时")
    }

    @MainActor
    func testLocalPausedTailRepeat() { checkPausedTail(automatic: false) }

    @MainActor
    func testLocalPausedTailQueue() { checkPausedTail(automatic: true) }

    @MainActor
    private func checkPausedTail(automatic: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-autoHidePlayback", "NO", "-localPausedTail"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let queue = app.buttons["localQueue"]
        let toggle = app.buttons["Play/Pause"].firstMatch
        let slider = app.sliders["Current position"].firstMatch
        XCTAssertTrue(queue.waitForExistence(timeout: 8))
        if automatic {
            queue.tap()
            app.switches["autoNext"].firstMatch.tap()
            app.buttons["关闭列表"].tap()
        } else {
            app.buttons["repeatCurrentFile"].tap()
        }
        toggle.tap()
        XCTAssertEqual(toggle.label, "播放")
        for _ in 0..<3 {
            app.buttons["timeJump"].press(forDuration: 0.7)
            app.buttons["skip"].tap()
        }
        XCTAssertEqual(slider.value as? String, "00:23")
        queue.tap() // Inject a delayed end for the paused item.
        sleep(1)
        XCTAssertEqual(queue.value as? String, "日落之前")
        XCTAssertEqual(toggle.label, "播放")
        XCTAssertEqual(slider.value as? String, "00:23")
        toggle.tap()
        sleep(2)
        XCTAssertEqual(queue.value as? String, automatic ? "极夜之湖" : "日落之前")
        XCTAssertEqual(toggle.label, "暂停")
        XCTAssertNotEqual(slider.value as? String, "00:23")
    }

    @MainActor
    func testLocalLateEnd() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-autoHidePlayback", "NO", "-localLateEnd"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let queue = app.buttons["localQueue"]
        let slider = app.sliders["Current position"].firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 10))
        app.buttons["repeatCurrentFile"].tap()
        sleep(11)
        XCTAssertTrue(Int((slider.value as? String ?? "").suffix(2)) ?? 0 > 10)
        queue.tap()
        sleep(2)
        XCTAssertEqual(queue.value as? String, "日落之前")
        XCTAssertEqual(String((slider.value as? String ?? "").suffix(2)), "06")
    }

    @MainActor
    func testLocalRepeat() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-autoHidePlayback", "NO"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let loop = app.buttons["repeatCurrentFile"]
        let queue = app.buttons["localQueue"]
        XCTAssertTrue(loop.waitForExistence(timeout: 8))
        loop.tap()
        XCTAssertEqual(loop.value as? String, "已开启")
        app.buttons["playbackSpeed"].tap()
        app.buttons["2×"].tap()
        let slider = app.sliders["Current position"].firstMatch
        func seconds() throws -> Int {
            let value = try XCTUnwrap(slider.value as? String)
            return try XCTUnwrap(Int(value.suffix(2)), value)
        }
        var previous = try seconds()
        let deadline = Date().addingTimeInterval(16)
        while Date() < deadline {
            sleep(1)
            let current = try seconds()
            if previous > 17 && current < 8 { break }
            previous = current
        }
        XCTAssertGreaterThan(previous, 17)
        let restart = try seconds()
        XCTAssertLessThan(restart, 8)
        sleep(1)
        XCTAssertGreaterThan(try seconds(), restart)
        XCTAssertEqual(queue.value as? String, "日落之前")
        func toggleAuto() {
            queue.tap()
            app.switches["autoNext"].firstMatch.tap()
            app.buttons["关闭列表"].tap()
        }
        toggleAuto()
        XCTAssertFalse(loop.exists)
        toggleAuto()
        XCTAssertEqual(loop.value as? String, "已关闭")
    }

    @MainActor
    func testLockedQueue() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-autoHidePlayback", "NO"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let queue = app.buttons["localQueue"]
        XCTAssertTrue(queue.waitForExistence(timeout: 6))
        queue.tap()
        app.switches["autoNext"].firstMatch.tap()
        app.buttons["关闭列表"].tap()
        // Let the fixture finish naturally, independent of context menu timing.
        app.buttons["lockPlayback"].tap()
        let unlock = app.buttons["unlockPlayback"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 3))
        sleep(24)
        XCTAssertTrue(unlock.waitForExistence(timeout: 4))
        unlock.tap()
        XCTAssertTrue(queue.waitForExistence(timeout: 3))
        XCTAssertEqual(queue.value as? String, "极夜之湖")
        app.buttons["close"].tap()
    }

    @MainActor
    func testAccessibleLocalControls() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory", "-autoHidePlayback", "NO",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let panel = app.buttons["localBookmarks"]
        let queue = app.buttons["localQueue"]
        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        XCTAssertTrue(panel.waitForExistence(timeout: 8))
        app.buttons["Play/Pause"].firstMatch.tap()
        capture("Local controls")
        for key in ["close", "rewind", "skip", "localBookmarks", "localQueue", "videoFit"] {
            XCTAssertTrue(app.buttons[key].isHittable, key)
        }
        XCTAssertTrue(app.staticTexts["transportTimes"].label.contains(" / "))
        panel.tap()
        app.buttons["addBookmark"].tap()
        XCTAssertTrue(app.buttons["jumpBookmark"].firstMatch.waitForExistence(timeout: 3))
        capture("Local bookmarks")
        app.buttons["关闭书签"].tap()
        queue.tap()
        let next = app.buttons["queue-scene1"]
        XCTAssertTrue(next.waitForExistence(timeout: 4))
        capture("Local queue")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        capture("Landscape queue")
        next.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == %@ AND value == %@", "localQueue", "极夜之湖")).firstMatch.waitForExistence(timeout: 6))
        capture("Landscape playback")
        app.buttons["close"].tap()
        XCTAssertTrue(app.buttons["play"].firstMatch.waitForExistence(timeout: 6))
    }

    @MainActor
    func testLocalQueue() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        let play = app.buttons["play"].firstMatch
        let queue = app.buttons["localQueue"]
        let auto = app.switches["autoNext"].firstMatch
        let speed = app.buttons["playbackSpeed"]
        func current(_ title: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "identifier == %@ AND value == %@", "localQueue", title)).firstMatch
        }
        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        play.tap()
        XCTAssertTrue(current("日落之前").waitForExistence(timeout: 8))
        speed.tap()
        app.buttons["1.5×"].tap()
        app.buttons["timeJump"].press(forDuration: 0.7)
        app.buttons["skip"].tap()
        queue.tap()
        XCTAssertTrue(auto.waitForExistence(timeout: 4))
        XCTAssertEqual(auto.value as? String, "0")
        XCTAssertTrue(app.buttons["queue-scene0"].isSelected)
        capture("QueuePortrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        sleep(1)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertTrue(app.buttons["queue-scene1"].isHittable)
        capture("QueueLandscape")
        app.buttons["queue-scene1"].tap()
        XCTAssertTrue(current("极夜之湖").waitForExistence(timeout: 6))
        XCTAssertEqual(speed.value as? String, "1.5×")
        queue.tap()
        XCTAssertTrue(app.buttons["queue-scene0"].label.contains("已看 00:1"), app.buttons["queue-scene0"].label)
        auto.tap()
        XCTAssertEqual(auto.value as? String, "1")
        app.buttons["关闭列表"].tap()
        app.buttons["timeJump"].press(forDuration: 0.7)
        app.buttons["skip"].tap()
        XCTAssertTrue(current("双环星").waitForExistence(timeout: 14))
        app.buttons["timeJump"].press(forDuration: 0.7)
        app.buttons["skip"].tap()
        XCTAssertTrue(queue.waitForNonExistence(timeout: 14))
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCUIDevice.shared.orientation = .portrait
        sleep(1)
        XCTAssertTrue(play.label.contains("继续观看 · 00:1"), play.label)
        play.tap()
        XCTAssertTrue(current("日落之前").waitForExistence(timeout: 6))
        queue.tap()
        XCTAssertTrue(auto.waitForExistence(timeout: 4))
        XCTAssertEqual(auto.value as? String, "0")
        app.buttons["关闭列表"].tap()
        app.buttons["close"].tap()
    }

    @MainActor
    func testLocalFilters() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        let recent = app.buttons["local-继续观看"]
        let stars = app.buttons["local-收藏"]
        let favorite = app.buttons["localFavorite"].firstMatch
        recent.tap()
        XCTAssertTrue(app.staticTexts["没有未看完的影片"].waitForExistence(timeout: 4))
        app.buttons["local-全部"].tap()
        favorite.tap()
        app.buttons["play"].firstMatch.tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 6))
        app.buttons["timeJump"].press(forDuration: 0.7)
        app.buttons["skip"].tap()
        sleep(1)
        app.buttons["close"].tap()
        XCTAssertTrue(stars.waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = ["-uiTests"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        stars.tap()
        XCTAssertTrue(app.buttons["card-scene0"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["card-scene1"].exists)
        XCTAssertEqual(favorite.label, "取消收藏")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "LocalFavorites"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["search"].tap()
        app.textFields["query"].tap()
        app.textFields["query"].typeText("polar")
        XCTAssertFalse(app.buttons["card-scene1"].exists)
        app.buttons["local-全部"].tap()
        XCTAssertTrue(app.buttons["card-scene1"].waitForExistence(timeout: 4))
        app.buttons["search"].tap()
        recent.tap()
        XCTAssertTrue(app.buttons["card-scene0"].exists)
        XCTAssertFalse(app.buttons["card-scene1"].exists)
        app.buttons["影片详情"].firstMatch.tap()
        app.buttons["清除观看进度"].tap()
        app.buttons["确认清除"].tap()
        XCTAssertTrue(app.buttons["closeLocalDetails"].waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["没有未看完的影片"].waitForExistence(timeout: 4))
        stars.tap()
        XCTAssertTrue(favorite.waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertEqual(favorite.label, "取消收藏")
        XCTAssertEqual(app.buttons["play"].firstMatch.label, "立即播放")
        favorite.tap()
        XCTAssertTrue(app.staticTexts["还没有收藏"].waitForExistence(timeout: 4), app.debugDescription)
    }

    @MainActor
    @discardableResult private func pickMovie(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        let items = app.descendants(matching: .any)
        let picker = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        let local = items.matching(NSPredicate(format: "label IN %@",
            ["On My iPhone", "On My iPad", "我的 iPhone", "我的 iPad", "我的iPad", "我的iPhone"])).firstMatch
        app.buttons["addMovie"].tap()
        if !picker.waitForExistence(timeout: 2) && !local.exists {
            let browse = items.matching(NSPredicate(format: "label IN %@", ["Browse", "浏览"])).firstMatch
            if browse.exists { browse.tap() }
        }
        if !picker.exists && local.exists { local.tap() }
        XCTAssertTrue(picker.waitForExistence(timeout: 6), app.debugDescription)
        picker.tap()
        return picker
    }

    @MainActor
    func testLocalSubtitleMemory() throws {
        guard ProcessInfo.processInfo.environment["WWP_MOVIE_PICKER"] == "1" else {
            throw XCTSkip("Requires WWP-Subtitle-Demo.mp4 in local Files storage")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        let name = "WWP-Subtitle-Demo"
        let heading = app.staticTexts[name]
        let play = app.buttons["play"].firstMatch
        let menu = app.buttons["subtitles"]
        let line = app.staticTexts.matching(NSPredicate(format: "identifier == 'caption' AND label == 'English subtitle track'")).firstMatch
        let english = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '字幕轨 2 ·'")).firstMatch
        func open() {
            XCTAssertTrue(heading.waitForExistence(timeout: 8))
            play.tap()
            XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
        }
        func close() {
            app.buttons["close"].tap()
            XCTAssertTrue(play.waitForExistence(timeout: 5))
        }
        func choose(_ action: XCUIElement) {
            menu.tap()
            XCTAssertTrue(action.waitForExistence(timeout: 4))
            action.tap()
            if !action.waitForNonExistence(timeout: 2), action.isHittable { action.tap() }
            XCTAssertTrue(action.waitForNonExistence(timeout: 3))
        }
        func selectEnglish() {
            choose(english)
            XCTAssertTrue(line.waitForExistence(timeout: 5))
        }
        func snapshot(_ name: String) {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
        pickMovie(app, name)
        open()
        selectEnglish()
        close()
        app.terminate()
        app.launchArguments = ["-uiTests"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        open()
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        snapshot("LocalRestoredEnglish")
        // Keep enough of the 24-second clip for two more menu transitions.
        app.buttons["timeJump"].press(forDuration: 0.7)
        app.buttons["rewind"].tap()
        choose(app.buttons["关闭片内字幕"])
        XCTAssertTrue(line.waitForNonExistence(timeout: 3))
        close()
        open()
        let off = app.buttons.matching(NSPredicate(format: "identifier == 'subtitles' AND value == '关闭'")).firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["caption"].exists)
        snapshot("LocalRestoredOff")
        app.buttons["timeJump"].press(forDuration: 0.7)
        app.buttons["rewind"].tap()
        selectEnglish()
        close()
        app.buttons["影片详情"].firstMatch.tap()
        app.buttons["removeMovie"].tap()
        app.buttons["确认移除"].tap()
        XCTAssertTrue(heading.waitForNonExistence(timeout: 6))
        pickMovie(app, name)
        open()
        XCTAssertFalse(line.waitForExistence(timeout: 2))
        selectEnglish()
        close()
    }

    @MainActor
    func testMovieImport() throws {
        guard ProcessInfo.processInfo.environment["WWP_MOVIE_PICKER"] == "1" else {
            throw XCTSkip("Requires WWPMovieProbe23.mp4 in local Files storage")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        let name = "WWPMovieProbe23"
        let picker = pickMovie(app, name)
        let heading = app.staticTexts[name]
        XCTAssertTrue(heading.waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["localFavorite"].firstMatch.tap()
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = "ImportedMovie"
        image.lifetime = .keepAlways
        add(image)
        let play = app.buttons["play"].firstMatch
        play.tap()
        let skip = app.buttons["timeJump"]
        XCTAssertTrue(skip.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["localQueue"].exists)
        skip.press(forDuration: 0.7)
        app.buttons["skip"].tap()
        sleep(2)
        app.buttons["close"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertTrue(play.label.contains("继续观看"), play.label)
        let saved = play.label
        app.buttons["addMovie"].tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 6))
        picker.tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["本地片库 · 4 部"].waitForExistence(timeout: 5))
        XCTAssertEqual(play.label, saved)
        app.terminate()
        app.launchArguments = ["-uiTests"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        XCTAssertTrue(heading.waitForExistence(timeout: 6))
        XCTAssertEqual(play.label, saved)
        app.buttons["local-收藏"].tap()
        XCTAssertTrue(heading.exists)
        XCTAssertEqual(app.buttons["localFavorite"].firstMatch.label, "取消收藏")
        play.tap()
        XCTAssertTrue(skip.waitForExistence(timeout: 8))
        sleep(2)
        app.buttons["close"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(play.label, saved)
        app.buttons["影片详情"].firstMatch.tap()
        app.buttons["removeMovie"].tap()
        app.buttons["确认移除"].tap()
        XCTAssertTrue(heading.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["还没有收藏"].waitForExistence(timeout: 4), app.debugDescription)
        app.terminate()
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["日落之前"].waitForExistence(timeout: 5))
        XCTAssertFalse(heading.exists)
    }

    @MainActor
    func testTouchLock() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let lock = app.buttons["lockPlayback"]
        let unlock = app.buttons["unlockPlayback"]
        let close = app.buttons["close"]
        XCTAssertTrue(lock.waitForExistence(timeout: 6))
        let exitPoint = close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).screenPoint
        let hud = app.staticTexts["swipeFeedback"]
        func vertical(_ x: Double, from y: Double, to end: Double) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
            start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: end)))
        }
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 5))
        for _ in 0..<2 {
            vertical(0.25, from: 0.69, to: 0.31)
            XCTAssertTrue(hud.waitForExistence(timeout: 1))
        }
        XCTAssertTrue(hud.label.contains("100%"), hud.label)
        lock.tap()
        XCTAssertTrue(unlock.waitForExistence(timeout: 3))
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.44))
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.44))
        left.press(forDuration: 0.08, thenDragTo: right)
        XCTAssertFalse(app.staticTexts["swipeFeedback"].exists)
        for x in [0.25, 0.75] {
            vertical(x, from: 0.34, to: 0.70)
            XCTAssertFalse(hud.exists)
        }
        XCTAssertTrue(close.waitForNonExistence(timeout: 2), app.debugDescription)
        XCTAssertFalse(app.buttons["localQueue"].exists)
        XCTAssertFalse(app.buttons["localBookmarks"].exists)
        XCTAssertFalse(app.buttons["skip"].exists)
        XCTAssertFalse(app.buttons["subtitles"].exists)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: exitPoint.x, dy: exitPoint.y)).tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(unlock.waitForExistence(timeout: 3))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let screen = XCUIScreen.main.screenshot()
        XCTAssertGreaterThan(screen.image.size.width, screen.image.size.height)
        let shot = XCTAttachment(screenshot: screen)
        shot.name = "LockedPlayback"
        shot.lifetime = .keepAlways
        add(shot)
        unlock.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["playbackSpeed"].exists)
        for (x, name) in [(0.25, "亮度"), (0.75, "音量")] {
            vertical(x, from: 0.40, to: 0.56)
            XCTAssertTrue(hud.label.contains(name), hud.label)
            let digits = hud.label.filter { $0.isNumber }
            XCTAssertTrue((70...80).contains(Int(digits) ?? -1), hud.label)
        }
        close.tap()
        XCTAssertTrue(app.buttons["play"].firstMatch.waitForExistence(timeout: 4))
    }

    @MainActor
    func testPlaybackSpeed() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let speed = app.buttons["playbackSpeed"]
        XCTAssertTrue(speed.waitForExistence(timeout: 5))
        XCTAssertEqual(speed.value as? String, "1×")
        speed.tap()
        XCTAssertTrue(app.buttons["1.5×"].waitForExistence(timeout: 3))
        app.buttons["1.5×"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == %@ AND value == %@", "playbackSpeed", "1.5×")).firstMatch.waitForExistence(timeout: 3))
        app.buttons["timeJump"].press(forDuration: 0.7)
        app.buttons["rewind"].tap()
        XCTAssertEqual(speed.value as? String, "1.5×")
        speed.tap()
        let reset = app.buttons["正常速度"]
        XCTAssertTrue(reset.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["1.5×"].isSelected)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "PlaybackSpeed"
        shot.lifetime = .keepAlways
        add(shot)
        reset.tap()
        XCTAssertTrue(reset.waitForNonExistence(timeout: 3))
        XCTAssertEqual(speed.value as? String, "1×")
        app.buttons["close"].tap()
    }

    @MainActor
    func testSubtitles() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["play"].firstMatch.tap()
        let menu = app.buttons["subtitles"]
        func choose(_ title: String) {
            menu.tap()
            let action = app.buttons[title]
            XCTAssertTrue(action.waitForExistence(timeout: 3))
            action.tap()
            // A simulator can consume the first tap while the menu is expanding.
            // Only retry if the same unselected command is still on screen.
            if !action.waitForNonExistence(timeout: 2), action.isHittable {
                action.tap()
            }
            XCTAssertTrue(action.waitForNonExistence(timeout: 3))
        }
        func capture(_ name: String) {
            let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
        // Keep the short sample playing throughout menu animations and rotation.
        app.buttons["playbackSpeed"].tap()
        app.buttons["0.5×"].tap()
        choose("样片双语字幕")
        let line = app.staticTexts["caption"]
        XCTAssertTrue(line.waitForExistence(timeout: 4))
        app.buttons["timeJump"].press(forDuration: 0.7)
        app.buttons["rewind"].tap()
        let first = NSPredicate(format: "label CONTAINS %@", "Light lingers")
        XCTAssertTrue(app.staticTexts.matching(first).firstMatch.waitForExistence(timeout: 3))
        capture("CaptionPortrait")
        app.buttons["timeJump"].press(forDuration: 0.7)
        app.buttons["skip"].tap()
        let second = NSPredicate(format: "label CONTAINS %@", "lake")
        XCTAssertTrue(app.staticTexts.matching(second).firstMatch.waitForExistence(timeout: 3))
        app.buttons["timeJump"].press(forDuration: 0.7)
        app.buttons["rewind"].tap()
        choose("延后 0.5 秒")
        XCTAssertEqual(menu.value as? String, "+0.5 秒")
        choose("恢复原时间")
        XCTAssertEqual(menu.value as? String, "+0.0 秒")
        app.buttons["timeJump"].press(forDuration: 0.7)
        app.buttons["rewind"].tap()
        choose("关闭字幕")
        XCTAssertTrue(line.waitForNonExistence(timeout: 3))
        choose("显示字幕")
        XCTAssertTrue(line.waitForExistence(timeout: 4))
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let landscape = NSPredicate { _, _ in app.frame.width > app.frame.height }
        let rotated = XCTNSPredicateExpectation(predicate: landscape, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 4), .completed)
        XCTAssertTrue(menu.isHittable)
        XCTAssertTrue(app.frame.contains(line.frame), "Subtitle outside the player")
        capture("CaptionLandscape")
        XCTAssertTrue(line.label.contains("Light") || line.label.contains("lake") || line.label.contains("Dusk"), line.label)
        app.buttons["close"].tap()
        XCTAssertTrue(app.buttons["play"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testSearchAndResume() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests", "-resetTestHistory"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        app.buttons["search"].tap()
        let field = app.textFields["query"]
        field.tap()
        field.typeText("polar")
        XCTAssertFalse(app.buttons["card-scene0"].exists)
        app.buttons["card-scene1"].tap()
        app.buttons["play"].tap()
        let close = app.buttons["close"]
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["localQueue"].exists)
        sleep(4)
        close.tap()
        let resume = app.buttons["play"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        XCTAssertTrue(resume.label.contains("继续观看"), resume.label)
        let first = resume.label
        app.terminate()
        app.launchArguments = ["-uiTests"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        XCTAssertTrue(app.buttons["play"].label.contains("继续观看"))
        XCTAssertTrue(app.staticTexts["POLAR NIGHT"].exists)
        resume.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        sleep(2)
        close.tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(resume.label, first)
    }
}

// Uses an isolated TestMovies index with an unresolved file bookmark.
final class UnavailableMovieTests: XCTestCase {
    @MainActor
    func testFailedRestart() throws {
        guard ProcessInfo.processInfo.environment["WWP_MISSING_MOVIE"] == "1" else {
            throw XCTSkip("Requires the missing movie fixture in the simulator's test library")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTests"]
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        let play = app.buttons["play"].firstMatch
        XCTAssertTrue(app.staticTexts["WWPMissing28"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(play.label, "继续观看 · 00:13")
        app.buttons["restartLocal"].tap()
        XCTAssertTrue(app.staticTexts["无法播放影片"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["close"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertEqual(play.label, "继续观看 · 00:13")
        app.terminate()
        app.launch()
        app.buttons["本地片库"].firstMatch.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertEqual(play.label, "继续观看 · 00:13")
    }
}
