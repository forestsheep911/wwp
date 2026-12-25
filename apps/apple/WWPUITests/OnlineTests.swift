import XCTest

final class OnlineTests: XCTestCase {
  @MainActor
  private func checkEmailOnly(_ app: XCUIApplication) {
    XCTAssertTrue(app.textFields["email"].exists)
    XCTAssertTrue(app.secureTextFields["secret"].exists)
    for id in ["通行码", "邮箱", "家庭站", "云端站", "connectionSettings"] {
      XCTAssertFalse(app.buttons[id].exists, id)
    }
    XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "通行码")).firstMatch.exists)
    XCTAssertFalse(app.buttons["login"].isEnabled)
  }

  @MainActor
  private func launchFixture(arguments: [String] = [], external: Bool = false, defaultVisibility: Bool = false) throws -> XCUIApplication {
    continueAfterFailure = false
    guard let port = ProcessInfo.processInfo.environment["WWP_FIXTURE_PORT"], UInt16(port) != nil
    else {
      throw XCTSkip("Run node test-online.mjs with a simulator destination")
    }
    let app = external ? XCUIApplication(bundleIdentifier: "com.boccaro.wwp") : XCUIApplication()
    // Keep unrelated tests that wait for media or network timeouts deterministic.
    if !external && !defaultVisibility && !arguments.contains("-autoHidePlayback") {
      app.launchArguments += ["-autoHidePlayback", "NO"]
    }
    app.launchArguments += arguments
    app.launchEnvironment["WWP_FIXTURE_PORT"] = port
    if external {
      print("WWP install previous simulator build \(port)")
      XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
    } else {
      app.launch()
    }
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
    if arguments.contains("-emailOnlyFixture") {
      checkEmailOnly(app)
      return app
    }
    let scrollSettings = !app.buttons["connectionSettings"].exists
    if scrollSettings { app.collectionViews.firstMatch.swipeUp() }
    app.buttons["connectionSettings"].tap()
    if arguments.contains("UICTContentSizeCategoryAccessibilityXXXL") { app.collectionViews.firstMatch.swipeUp() }
    XCTAssertTrue(
      app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "127.0.0.1:" + port))
        .firstMatch.waitForExistence(timeout: 5))
    app.buttons["connectionSettings"].tap()
    if scrollSettings { app.buttons["connectionSettings"].swipeDown() }
    app.buttons["通行码"].tap()
    return app
  }

  @MainActor
  private func declineFixturePasswordSave(_ app: XCUIApplication, alertWait: TimeInterval = 0) {
    let sheet = app.sheets["保存密码？"]
    let alert = app.alerts["保存密码？"]
    // A delayed sheet can arrive after the first check, especially on a cold simulator.
    let deadline = Date().addingTimeInterval(1 + alertWait)
    while !sheet.exists && !alert.exists && Date() < deadline { usleep(150_000) }
    let prompt = sheet.exists ? sheet : alert
    if prompt.exists {
      for _ in 0..<2 {
        let later = prompt.buttons["以后"]
        if later.waitForExistence(timeout: 2), later.isHittable { later.tap() }
        if prompt.waitForNonExistence(timeout: 3) { return }
      }
      XCTFail("模拟器未关闭保存密码提示")
    }
  }

  @MainActor
  private func openZone(_ app: XCUIApplication) {
    XCTAssertTrue(app.buttons["openZone"].waitForExistence(timeout: 8))
    app.buttons["openZone"].tap()
    XCTAssertFalse(app.buttons["zone-bl"].exists)
    XCTAssertFalse(app.buttons["zone-adult"].exists)
  }

  @MainActor
  private func chooseZone(_ app: XCUIApplication, _ area: String = "bl") {
    let button = app.buttons["zone-" + area]
    XCTAssertTrue(button.waitForExistence(timeout: 6))
    button.tap()
  }

  @MainActor
  private func unlockFixture(_ app: XCUIApplication) {
    let field = app.secureTextFields["parentPIN"]
    XCTAssertTrue(field.waitForExistence(timeout: 10))
    let setup = app.buttons["confirmPIN"].label == "下一步"
    for _ in 0..<(setup ? 2 : 1) {
      field.tap()
      field.typeText("593817")
      app.buttons["confirmPIN"].tap()
    }
  }

  @MainActor
  private func login(_ app: XCUIApplication, protected: Bool = false, passwordPromptWait: TimeInterval = 0, expectedWork: String = "work-test/item") {
    let secret = app.secureTextFields["secret"]
    secret.tap()
    secret.typeText("123456")
    app.buttons["login"].tap()
    if protected {
      declineFixturePasswordSave(app)
      openZone(app)
      unlockFixture(app)
      chooseZone(app)
    }
    XCTAssertTrue(app.buttons[expectedWork].waitForExistence(timeout: 6))
    if !protected { declineFixturePasswordSave(app, alertWait: passwordPromptWait) }
  }

  @MainActor
  private func launchEmailViewer(arguments: [String] = [], expectedWork: String = "work-test/item") throws -> XCUIApplication {
    let app = try launchFixture(arguments: ["-emailOnlyFixture"] + arguments)
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app, expectedWork: expectedWork)
    return app
  }

  @MainActor
  func testLoginDevices() throws {
    let app = try launchFixture(arguments: ["-emailOnlyFixture"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    app.secureTextFields["secret"].tap()
    app.secureTextFields["secret"].typeText("123456")
    app.buttons["login"].tap()
    let replacement = app.buttons["replaceLogin"]
    XCTAssertTrue(replacement.waitForExistence(timeout: 8))
    XCTAssertFalse(replacement.isEnabled)
    app.buttons["choice-old000"].tap()
    XCTAssertTrue(replacement.isEnabled)
    app.buttons["取消登录"].tap()
    XCTAssertTrue(replacement.waitForNonExistence(timeout: 5))
    XCTAssertFalse(app.buttons["login"].isEnabled)
    app.secureTextFields["secret"].tap()
    app.secureTextFields["secret"].typeText("123456")
    app.buttons["login"].tap()
    XCTAssertTrue(replacement.waitForExistence(timeout: 8))
    XCTAssertFalse(replacement.isEnabled)
    app.buttons["choice-old001"].tap()
    replacement.tap()
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 8))
    declineFixturePasswordSave(app, alertWait: 5)
    app.buttons["tab-profile"].tap()
    app.buttons["loginDevices"].tap()
    let other = app.buttons["revokeDevice-" + String(repeating: "b", count: 64)]
    XCTAssertTrue(other.waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["revokeDevice-" + String(repeating: "a", count: 64)].exists)
    other.tap()
    app.alerts.buttons["取消"].tap()
    other.tap()
    app.alerts.buttons["确认退出"].tap()
    XCTAssertTrue(other.waitForNonExistence(timeout: 8))
    XCTAssertTrue(app.staticTexts["已退出或失效"].waitForExistence(timeout: 6))
    app.buttons["closeDevices"].tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testPasscodeConfirmation() throws {
    let app = try launchFixture()
    let secret = app.secureTextFields["secret"]
    secret.tap()
    secret.typeText("123456")
    let login = app.buttons["login"]
    let attempts = [("通行码无效，请重新输入。", 0), ("暂时无法连接影视库，请稍后重试。", 0),
                    ("登录请求过于频繁，请稍后再试。", 7), ("暂时无法连接影视库，请稍后重试。", 30)]
    for (message, hold) in attempts {
      login.tap()
      XCTAssertTrue(app.staticTexts[message].waitForExistence(timeout: 6))
      if hold > 0 {
        let cooldown = app.staticTexts["loginCooldown"]
        XCTAssertTrue(cooldown.waitForExistence(timeout: 2))
        XCTAssertFalse(login.exists)
        print("Confirmation hold", cooldown.label)
        XCTAssertTrue(cooldown.waitForNonExistence(timeout: TimeInterval(hold + 4)))
        XCTAssertTrue(login.waitForExistence(timeout: 2))
      }
      XCTAssertTrue(login.isEnabled)
    }
    login.tap()
    let waiting = app.staticTexts["loginWaiting"]
    let confirming = NSPredicate(format: "label CONTAINS %@", "正在确认登录状态")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: confirming, object: waiting)], timeout: 6), .completed)
    XCTAssertFalse(login.isEnabled)
    XCTAssertTrue(app.buttons["cancelLogin"].isEnabled)
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 32))
    declineFixturePasswordSave(app)
    logoutFromCatalog(app)
    XCTAssertTrue(login.waitForExistence(timeout: 6))
    XCTAssertFalse(login.isEnabled)
  }

  @MainActor
  func testConfirmationTransport() throws {
    let app = try launchFixture(arguments: ["-emailOnlyFixture"])
    XCTAssertFalse(app.buttons["通行码"].exists)
    let email = app.textFields["email"]
    email.tap()
    email.typeText("viewer@example.test")
    let password = app.secureTextFields["secret"]
    password.tap()
    password.typeText("fixture-only")
    let submit = app.buttons["login"]
    for status in [400, 401, 404, 408, 409, 504, 410] {
      print("Retry email login after HTTP", status)
      submit.tap()
      let expected = switch status {
      case 400: "请检查邮箱格式，密码应为 12 至 128 个字符。"
      case 401: "邮箱或密码不正确，请重新输入。"
      case 408, 504: "连接影库超时，请稍后重试。"
      default: "暂时无法连接影视库，请稍后重试。"
      }
      XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "通行码")).firstMatch.exists)
      XCTAssertTrue(app.staticTexts[expected].waitForExistence(timeout: 6))
      XCTAssertFalse(app.staticTexts["影片地址暂不可用，请稍后重试。"].exists)
      XCTAssertFalse(app.staticTexts["该片目已下架或不可访问。"].exists)
      XCTAssertEqual(email.value as? String, "viewer@example.test")
      XCTAssertTrue(submit.isEnabled)
    }
    for invalid in ["missingMember", "blankID", "unknownRole", "blankToken"] {
      print("Reject invalid confirmation", invalid)
      submit.tap()
      XCTAssertTrue(app.staticTexts["站点未能确认登录状态，请重新登录。"].waitForExistence(timeout: 6))
      XCTAssertEqual(email.value as? String, "viewer@example.test")
      XCTAssertTrue(submit.isEnabled)
    }
    if ProcessInfo.processInfo.environment["WWP_CONFIRM_TIMEOUT"] == "1" {
      submit.tap()
      let confirming = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "正在确认登录状态")).firstMatch
      XCTAssertTrue(confirming.waitForExistence(timeout: 6))
      let timeout = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "超时，请稍后重试")).firstMatch
      XCTAssertTrue(timeout.waitForExistence(timeout: 105))
      XCTAssertEqual(email.value as? String, "viewer@example.test")
      XCTAssertTrue(submit.isEnabled)
    }
    submit.tap()
    XCTAssertTrue(app.staticTexts["登录时连接中断，请在网络恢复后重试。"].waitForExistence(timeout: 8))
    XCTAssertEqual(email.value as? String, "viewer@example.test")
    XCTAssertTrue(submit.isEnabled)
    submit.tap()
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 10))
    declineFixturePasswordSave(app)
    logoutFromCatalog(app)
    checkEmailOnly(app)
    // A blank email alone disables login even if a previous password survived.
    XCTAssertFalse((email.value as? String ?? "").contains("viewer@"))
    email.tap()
    email.typeText("next@example.test")
    XCTAssertEqual(email.value as? String, "next@example.test")
    XCTAssertFalse(submit.isEnabled)
    password.tap()
    password.typeText("next-fixture")
    XCTAssertTrue(submit.isEnabled)
  }

  @MainActor
  func testLoginRecovery() throws {
    let app = try launchFixture(arguments: ["-emailOnlyFixture"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    app.secureTextFields["secret"].tap()
    app.secureTextFields["secret"].typeText("fixture-only")
    if ProcessInfo.processInfo.environment["WWP_LOGIN_TIMEOUT"] == "1" {
      app.buttons["login"].tap()
      let waiting = app.staticTexts["loginWaiting"]
      XCTAssertTrue(waiting.waitForExistence(timeout: 4))
      let timeout = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "超时，请稍后重试")).firstMatch
      XCTAssertTrue(timeout.waitForExistence(timeout: 105))
      XCTAssertFalse(waiting.exists)
      XCTAssertFalse(app.buttons["cancelLogin"].exists)
      XCTAssertEqual(app.textFields["email"].value as? String, "viewer@example.test")
      XCTAssertTrue(app.buttons["login"].isEnabled)
      print("Cold login timeout, retry enabled without retyping")
    }
    for expected in ["登录时连接中断，请在网络恢复后重试。", "请检查邮箱格式，密码应为 12 至 128 个字符。", "邮箱或密码不正确，请重新输入。",
                     "登录请求过于频繁，请稍后再试。", "站点未能确认登录状态，请重新登录。"] {
      app.buttons["login"].tap()
      XCTAssertTrue(app.staticTexts[expected].waitForExistence(timeout: 5))
      if expected.contains("检查邮箱格式") {
        app.buttons["clearLoginEmail"].tap()
        XCTAssertFalse(app.buttons["login"].isEnabled)
        XCTAssertFalse(app.staticTexts[expected].exists)
        XCTAssertTrue(app.buttons["clearLoginPassword"].exists)
        app.textFields["email"].typeText("viewer@example.test")
      }
      if expected.contains("登录请求过于频繁") {
        let cooldown = app.staticTexts["loginCooldown"]
        XCTAssertTrue(cooldown.waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["login"].exists)
        print("Login hold", cooldown.label)
        XCTAssertTrue(cooldown.waitForNonExistence(timeout: 9))
        XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 2))
      }
      if expected.contains("邮箱或密码不正确") {
        XCTAssertFalse(app.buttons["本地片库"].exists)
        declineFixturePasswordSave(app)
        XCTAssertTrue(app.textFields["email"].waitForExistence(timeout: 5))
        app.buttons["clearLoginPassword"].tap()
        XCTAssertFalse(app.buttons["login"].isEnabled)
        XCTAssertFalse(app.staticTexts[expected].exists)
        XCTAssertEqual(app.textFields["email"].value as? String, "viewer@example.test")
        app.secureTextFields["secret"].typeText("fixture-only")
      }
      XCTAssertEqual(app.textFields["email"].value as? String, "viewer@example.test")
      XCTAssertTrue(app.buttons["login"].isEnabled)
      XCTAssertFalse(app.buttons["work-test/item"].exists)
    }
    app.buttons["login"].tap()
    // Cancel first during credential submission, then during account confirmation.
    for stage in ["正在登录", "正在确认登录状态"] {
      let waiting = app.staticTexts["loginWaiting"]
      XCTAssertTrue(waiting.waitForExistence(timeout: 5))
      let slow = NSPredicate(format: "label CONTAINS %@", "首次启动可能较慢")
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: slow, object: waiting)], timeout: 9), .completed)
      XCTAssertTrue(waiting.label.contains(stage), waiting.label)
      XCTAssertFalse(app.buttons["login"].isEnabled)
      app.buttons["cancelLogin"].tap()
      XCTAssertTrue(waiting.waitForNonExistence(timeout: 3))
      XCTAssertEqual(app.textFields["email"].value as? String, "viewer@example.test")
      XCTAssertTrue(app.buttons["login"].isEnabled)
      app.buttons["login"].tap()
    }
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 30))
    // On iPad the system alert can arrive after the catalog is already interactive.
    declineFixturePasswordSave(app, alertWait: UIDevice.current.userInterfaceIdiom == .pad ? 4 : 0)
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["login"].isEnabled)
    XCTAssertFalse((app.textFields["email"].value as? String ?? "").contains("viewer@"))
  }

  @MainActor
  func testSiteResume() throws {
    let app = try launchFixture()
    func signIn(_ code: String) {
      let field = app.secureTextFields["secret"]
      XCTAssertTrue(field.waitForExistence(timeout: 5))
      field.tap()
      field.typeText(code)
      app.buttons["login"].tap()
      XCTAssertTrue(app.buttons["siteHistory"].waitForExistence(timeout: 6))
      XCTAssertTrue(app.buttons["enableProgress"].exists)
      app.buttons["siteHistory"].tap()
    }
    let take = app.buttons["采用并查看详情"]
    let reload = app.buttons["refreshSiteHistory"]
    let first = app.buttons["siteResume-demo/episode"]
    let second = app.buttons["siteResume-demo/next"]
    signIn("resume")
    XCTAssertTrue(first.waitForExistence(timeout: 6))
    XCTAssertTrue(first.label.contains("00:04"), first.label)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "SiteResume"
    shot.lifetime = .keepAlways
    add(shot)
    let query = app.textFields["resumeQuery"]
    query.tap()
    query.typeText("#30")
    XCTAssertTrue(app.staticTexts["没有匹配的续播记录"].waitForExistence(timeout: 4))
    XCTAssertFalse(first.exists)
    app.buttons["clearResumeQuery"].tap()
    XCTAssertTrue(second.waitForExistence(timeout: 4))
    query.tap()
    query.typeText("#3 04")
    XCTAssertTrue(first.waitForExistence(timeout: 4))
    XCTAssertFalse(second.exists)
    first.tap()
    take.tap()
    XCTAssertTrue(app.staticTexts["进度已变化，请刷新记录后重新选择。"].waitForExistence(timeout: 6))
    reload.tap()
    XCTAssertTrue(first.waitForExistence(timeout: 5))
    XCTAssertTrue(first.label.contains("00:08"), first.label)
    app.buttons["siteResume-demo/missing"].tap()
    take.tap()
    XCTAssertTrue(app.staticTexts["该片目已下架或不可访问。"].waitForExistence(timeout: 6))
    reload.tap()
    second.tap()
    app.buttons["取消"].tap()
    app.buttons["closeSiteHistory"].tap()
    XCTAssertTrue(app.buttons["siteHistory"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["resume-demo/next"].exists)
    app.buttons["siteHistory"].tap()
    second.tap()
    take.tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertTrue(app.buttons["versions"].label.contains("第二集"))
    let play = app.buttons["stream"]
    XCTAssertTrue(play.label.contains("00:13"))
    if !play.isHittable { app.swipeUp() }
    play.tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 8))
    XCTAssertTrue(["00:13", "00:14", "00:15", "00:16"].contains(elapsed.label), elapsed.label)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(app.buttons["resume-demo/next"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["enableProgress"].exists)
    logoutFromCatalog(app)
    signIn("empty")
    XCTAssertTrue(app.staticTexts["当前片库暂无可续播的影片"].waitForExistence(timeout: 5))
    app.buttons["closeSiteHistory"].tap()
    XCTAssertFalse(app.buttons["resume-demo/next"].exists)
    logoutFromCatalog(app)
    XCTAssertTrue(app.secureTextFields["secret"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testSpecs() throws {
    let app = try launchFixture()
    app.secureTextFields["secret"].tap()
    app.secureTextFields["secret"].typeText("specs")
    app.buttons["login"].tap()
    let film = app.buttons["work-test/item"]
    XCTAssertTrue(film.waitForExistence(timeout: 6))
    film.tap()
    let info = app.staticTexts["selectedSpecs"]
    XCTAssertTrue(info.waitForExistence(timeout: 6))
    XCTAssertTrue(info.label.contains("普通话") && info.label.contains("简中、英语") && info.label.contains("2.46 GB"), info.label)
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    app.buttons["versions"].tap()
    let query = app.textFields["episodeQuery"]
    XCTAssertTrue(query.waitForExistence(timeout: 5))
    func capture(_ name: String) {
      let shot = XCTAttachment(screenshot: app.screenshot())
      shot.name = name
      shot.lifetime = .keepAlways
      add(shot)
    }
    capture("Versions")
    query.tap()
    query.typeText("#9")
    XCTAssertTrue(app.buttons["episode-demo/next"].waitForNonExistence(timeout: 4))
    query.typeText(XCUIKeyboardKey.delete.rawValue + "002 hdr 2160")
    XCTAssertTrue(app.buttons["episode-demo/next"].waitForExistence(timeout: 4))
    let hide = app.buttons["hideEpisodeKeyboard"]
    XCTAssertTrue(hide.isHittable)
    query.typeText("\n")
    XCTAssertTrue(hide.waitForNonExistence(timeout: 4))
    XCTAssertEqual(query.value as? String, "#002 hdr 2160")
    XCTAssertTrue(app.buttons["episode-demo/next"].isHittable)
    capture("FilteredVersions")
    XCTAssertTrue(app.buttons["episode-demo/episode"].waitForNonExistence(timeout: 4))
    app.buttons["episode-demo/next"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    XCTAssertTrue(info.label.contains("字幕 无") && !info.label.contains("简中") && info.label.contains("4.74 GB"), info.label)
    capture("SelectedVersion")
    app.buttons["nextVersion"].tap()
    XCTAssertTrue(info.waitForNonExistence(timeout: 4))
    XCTAssertTrue(app.buttons["versions"].label.contains("幕后花絮"))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.secureTextFields["secret"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testShowcase() throws {
    let app = try launchFixture()
    app.secureTextFields["secret"].tap()
    app.secureTextFields["secret"].typeText("showcase")
    app.buttons["login"].tap()
    let featured = app.buttons["work-sample-0"]
    XCTAssertTrue(featured.waitForExistence(timeout: 6))
    XCTAssertTrue(featured.label.contains("综合 83"), featured.label)
    XCTAssertTrue(app.buttons["work-sample-1"].label.contains("综合 87"))
    XCTAssertTrue(app.buttons["work-sample-2"].label.contains("综合 79"))
    func capture(_ name: String) {
      let shot = XCTAttachment(screenshot: app.screenshot())
      shot.name = name
      shot.lifetime = .keepAlways
      add(shot)
    }
    capture("Showcase")
    featured.tap()
    XCTAssertTrue(app.staticTexts["综合 83 / 100"].waitForExistence(timeout: 5))
    capture("Sources")
    app.navigationBars.buttons.firstMatch.tap()
    app.swipeUp()
    let missing = app.buttons["work-sample-3"]
    XCTAssertTrue(missing.waitForExistence(timeout: 5))
    XCTAssertFalse(missing.label.contains("综合"))
    capture("MoreFilms")
    missing.tap()
    XCTAssertTrue(app.staticTexts["当前账号仅可浏览"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.secureTextFields["secret"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testProgressControlsCycle() throws {
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    XCUIDevice.shared.orientation = tablet ? .landscapeLeft : .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let size = tablet ? [] : ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    let app = try launchFixture(arguments: ["-emailOnlyFixture"] + size)
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app, passwordPromptWait: 4)
    app.buttons["tab-profile"].tap()
    let enable = app.buttons["enableProgress"]
    let refresh = app.buttons["refreshProgress"]
    let disable = app.buttons["关闭进度同步"]
    let card = app.buttons["resume-demo/episode"]
    func reveal(_ action: XCUIElement) {
      XCTAssertTrue(action.waitForExistence(timeout: 8))
      for _ in 0..<5 {
        if action.isHittable && action.frame.maxY < app.buttons["tab-profile"].frame.minY { return }
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.72))
        start.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.48)), withVelocity: .slow, thenHoldForDuration: 0.3)
      }
    }
    func expectTime(_ stamp: String) {
      app.buttons["tab-home"].tap()
      let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", stamp), object: card)
      XCTAssertEqual(XCTWaiter.wait(for: [match], timeout: 8), .completed)
      print("Progress card", card.label)
    }
    reveal(enable)
    enable.tap()
    app.alerts.firstMatch.buttons["开启并同步"].tap()
    XCTAssertTrue(refresh.waitForExistence(timeout: 8))
    expectTime("00:06")
    app.buttons["tab-profile"].tap()
    reveal(disable)
    XCTAssertTrue(refresh.isHittable && disable.isHittable)
    XCTAssertFalse(refresh.frame.intersects(disable.frame))
    let home = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    home.name = "Profile sync controls"
    home.lifetime = .keepAlways
    add(home)
    reveal(refresh)
    refresh.tap()
    expectTime("00:15")
    app.buttons["tab-profile"].tap()
    reveal(disable)
    disable.tap()
    XCTAssertTrue(enable.waitForExistence(timeout: 4))
    app.terminate()
    app.launch()
    app.buttons["tab-profile"].tap()
    XCTAssertTrue(enable.waitForExistence(timeout: 12))
    XCTAssertFalse(refresh.exists || disable.exists)
    expectTime("00:15")
    func removeProgress(_ scope: String) {
      let remove = app.buttons["remove-demo/episode"]
      XCTAssertTrue(remove.waitForExistence(timeout: 5))
      let home = app.buttons["tab-home"]
      for _ in 0..<3 {
        if remove.frame.maxY < home.frame.minY { break }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.68))
          .press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40)),
                 withVelocity: .slow, thenHoldForDuration: 0.3)
      }
      let quick = app.buttons["quickResume-demo/episode"]
      XCTAssertLessThan(remove.frame.maxY, home.frame.minY)
      XCTAssertTrue(remove.isHittable && quick.isHittable)
      XCTAssertLessThanOrEqual(quick.frame.maxX, remove.frame.minX)
      if !tablet { XCTAssertLessThanOrEqual(card.frame.maxY, remove.frame.minY) }
      let channel = app.buttons["channel-recommended"]
      let order = app.buttons["catalogSort"]
      if tablet {
        XCTAssertLessThan(channel.frame.maxX, order.frame.minX)
      } else {
        XCTAssertLessThanOrEqual(channel.frame.maxY, order.frame.minY)
        XCTAssertLessThanOrEqual(channel.frame.maxX, app.frame.maxX)
      }
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = "Continue watching"
      shot.lifetime = .keepAlways
      add(shot)
      remove.tap()
      let message = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", scope)).firstMatch
      XCTAssertTrue(message.waitForExistence(timeout: 4))
      app.alerts.buttons["清除"].tap()
      XCTAssertTrue(card.waitForNonExistence(timeout: 5))
    }
    removeProgress("再次同步时可能恢复")
    app.terminate()
    app.launch()
    app.buttons["tab-profile"].tap()
    XCTAssertTrue(enable.waitForExistence(timeout: 12))
    XCTAssertFalse(card.exists)
    reveal(enable)
    enable.tap()
    app.alerts.firstMatch.buttons["开启并同步"].tap()
    XCTAssertTrue(refresh.waitForExistence(timeout: 8))
    expectTime("00:15")
    removeProgress("其他设备同步后也会移除")
    app.buttons["tab-profile"].tap()
    XCTAssertTrue(refresh.waitForExistence(timeout: 6))
    reveal(refresh)
    refresh.tap()
    XCTAssertTrue(refresh.waitForExistence(timeout: 6))
    XCTAssertFalse(card.exists)
    logoutFromCatalog(app)
  }

  @MainActor
  func testRecentSearchLayout() throws {
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    XCUIDevice.shared.orientation = tablet ? .landscapeLeft : .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let size = tablet ? [] : ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    let app = try launchFixture(arguments: ["-emailOnlyFixture"] + size)
    app.textFields["email"].tap()
    app.textFields["email"].typeText("mixed@example.test")
    login(app, passwordPromptWait: 4)
    app.buttons["tab-profile"].tap()
    let status = app.staticTexts["进度仅保存在本机"]
    let site = app.buttons["siteHistory"]
    let enable = app.buttons["enableProgress"]
    XCTAssertTrue(status.waitForExistence(timeout: 4))
    print("Sync controls", status.frame, site.frame, enable.frame)
    if !tablet {
      XCTAssertLessThanOrEqual(status.frame.maxY, site.frame.minY)
      XCTAssertLessThanOrEqual(site.frame.maxY, enable.frame.minY)
    }
    XCTAssertTrue(site.isHittable && enable.isHittable)
    let home = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    home.name = "Home sync controls"
    home.lifetime = .keepAlways
    add(home)
    enable.tap()
    XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 4))
    app.alerts.firstMatch.buttons["取消"].tap()
    XCTAssertTrue(enable.waitForExistence(timeout: 4))
    let searchTab = app.buttons["tab-search"]
    XCTAssertTrue(searchTab.isHittable)
    searchTab.tap()
    let query = app.textFields["onlineQuery"]
    let term = "the long road home"
    if tablet {
      for word in ["river", "lake"] {
        query.tap()
        query.typeText(word + "\n")
        let result = app.buttons.matching(NSPredicate(format: "label CONTAINS '综合搜索结果'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 6))
        app.buttons["clearQuery"].tap()
        XCTAssertTrue(result.waitForNonExistence(timeout: 4))
      }
    }
    let immediate = ProcessInfo.processInfo.environment["WWP_SEARCH_TAP"] == "1"
    if tablet || immediate {
      query.tap()
    } else {
      // Opening Search with no history should already focus the field.
      XCTAssertTrue(query.waitForExistence(timeout: 4))
      XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
    }
    XCTAssertTrue(searchTab.isSelected)
    print("Search field tapped", tablet || immediate)
    query.typeText(term + "\n")
    let shorts = app.buttons["searchShorts"]
    XCTAssertTrue(shorts.waitForExistence(timeout: 5))
    let movie = app.buttons.matching(NSPredicate(format: "label CONTAINS '综合搜索结果'")).firstMatch
    XCTAssertTrue(movie.waitForExistence(timeout: 6))
    shorts.tap()
    let hit = app.buttons.matching(NSPredicate(format: "label CONTAINS '短剧搜索结果'")).firstMatch
    XCTAssertTrue(hit.waitForExistence(timeout: 6))
    app.buttons["clearQuery"].tap()
    let row = app.buttons.matching(identifier: "repeatSearch").firstMatch
    let remove = app.buttons.matching(identifier: "forgetSearch").firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 4))
    XCTAssertEqual(row.label, "搜索 " + term + " · 仅短剧")
    print("Search layout", app.frame, row.frame, remove.frame)
    XCTAssertEqual(app.frame.width > app.frame.height, tablet)
    if !tablet { XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3)) }
    XCTAssertTrue(row.isHittable && remove.isHittable)
    XCTAssertTrue(app.frame.contains(remove.frame))
    XCTAssertLessThanOrEqual(row.frame.maxX, remove.frame.minX)
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "Long scoped search"
    shot.lifetime = .keepAlways
    add(shot)
    if tablet {
      let lake = app.buttons["搜索 lake · 全部"]
      let river = app.buttons["搜索 river · 全部"]
      XCTAssertTrue(lake.isHittable && river.isHittable)
      print("Landscape history", row.frame, lake.frame, river.frame)
      XCTAssertEqual(row.frame.midY, lake.frame.midY, accuracy: 1)
      XCTAssertLessThanOrEqual(remove.frame.maxX, lake.frame.minX)
      XCTAssertGreaterThan(river.frame.minY, row.frame.maxY)
      XCUIDevice.shared.orientation = .portrait
      XCTAssertLessThan(app.frame.width, app.frame.height)
      print("Portrait history", row.frame, lake.frame, river.frame)
      XCTAssertGreaterThan(lake.frame.minY, row.frame.maxY)
      app.buttons["删除 lake · 全部"].tap()
      XCTAssertTrue(lake.waitForNonExistence(timeout: 3))
      XCTAssertTrue(river.exists)
      XCUIDevice.shared.orientation = .landscapeRight
      XCTAssertEqual(row.frame.midY, river.frame.midY, accuracy: 1)
      XCTAssertEqual(row.label, "搜索 " + term + " · 仅短剧")
    }
    row.tap()
    XCTAssertTrue(hit.waitForExistence(timeout: 6))
    XCTAssertTrue(shorts.isSelected)
    XCTAssertEqual(query.value as? String, term)
    app.buttons["tab-profile"].tap()
    let logout = app.buttons["profileLogout"]
    XCTAssertTrue(app.buttons["profileHistory"].waitForExistence(timeout: 4))
    for _ in 0..<4 {
      if logout.exists && logout.isHittable { break }
      app.swipeUp()
    }
    logout.tap()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testSearchTabs() throws {
    let app = try launchFixture(arguments: ["-emailOnlyFixture"])
    let publicWork = "work-public-search-tabs"
    func signIn(_ email: String) {
      app.textFields["email"].tap()
      app.textFields["email"].typeText(email)
      login(app, expectedWork: publicWork)
    }
    signIn("viewer@example.test")
    let history = app.buttons["recentSearches"]
    let query = app.textFields["onlineQuery"]
    let clear = app.buttons["clearQuery"]
    let hit = app.buttons.matching(NSPredicate(format: "label CONTAINS '搜索命中'")).firstMatch
    func enterQuery() {
      query.tap()
      query.typeText("a+b\n")
      XCTAssertTrue(hit.waitForExistence(timeout: 6))
    }
    func logout() {
      app.buttons["tab-profile"].tap()
      app.buttons["profileLogout"].tap()
      XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
    }
    enterQuery()
    app.buttons["tab-search"].tap()
    XCTAssertTrue(history.waitForExistence(timeout: 5))
    let rows = app.buttons.matching(identifier: "repeatSearch")
    let remove = app.buttons.matching(identifier: "forgetSearch")
    XCTAssertEqual(rows.firstMatch.label, "搜索 a+b")
    XCTAssertGreaterThanOrEqual(remove.firstMatch.frame.width, 44)
    XCTAssertLessThanOrEqual(rows.firstMatch.frame.maxX, remove.firstMatch.frame.minX)
    rows.firstMatch.tap()
    XCTAssertTrue(hit.waitForExistence(timeout: 6))
    clear.tap()
    app.buttons["tab-discover"].tap()
    history.tap()
    app.buttons["清空最近搜索"].tap()
    XCTAssertTrue(history.waitForNonExistence(timeout: 4))
    app.buttons["tab-home"].tap()
    XCTAssertTrue(hit.waitForExistence(timeout: 4))
    clear.tap()
    XCTAssertTrue(app.buttons[publicWork].waitForExistence(timeout: 5))
    XCTAssertFalse(history.exists)
    app.buttons["tab-search"].tap()
    XCTAssertFalse(history.exists)
    // Keep the deleted term open in Search and a different live result in Home.
    enterQuery()
    app.buttons["tab-home"].tap()
    query.tap()
    query.typeText("lake\n")
    let lake = app.buttons.matching(NSPredicate(format: "label CONTAINS '结果 lake'")).firstMatch
    XCTAssertTrue(lake.waitForExistence(timeout: 6))
    clear.tap()
    query.tap()
    query.typeText("river")
    let river = app.buttons.matching(NSPredicate(format: "label CONTAINS '结果 river'")).firstMatch
    XCTAssertTrue(river.waitForExistence(timeout: 6))
    app.buttons["tab-discover"].tap()
    history.tap()
    app.buttons["删除单条记录"].tap()
    app.buttons["a+b"].tap()
    XCTAssertTrue(app.buttons["a+b"].waitForNonExistence(timeout: 3))
    app.buttons["tab-search"].tap()
    XCTAssertTrue(hit.waitForExistence(timeout: 5))
    clear.tap()
    app.buttons["tab-home"].tap()
    XCTAssertTrue(river.waitForExistence(timeout: 5))
    clear.tap()
    history.tap()
    XCTAssertFalse(app.buttons["a+b"].exists)
    XCTAssertTrue(app.buttons["lake"].exists)
    XCTAssertTrue(app.buttons["river"].waitForExistence(timeout: 3))
    app.buttons["river"].tap()
    XCTAssertTrue(river.waitForExistence(timeout: 5))
    clear.tap()
    app.buttons["tab-search"].tap()
    XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 4))
    XCTAssertEqual(rows.count, 2)
    XCTAssertEqual(rows.firstMatch.label, "搜索 river")
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "Recent search rows"
    shot.lifetime = .keepAlways
    add(shot)
    remove.firstMatch.tap()
    XCTAssertEqual(rows.count, 1)
    XCTAssertEqual(rows.firstMatch.label, "搜索 lake")
    XCTAssertFalse(clear.exists)
    remove.firstMatch.tap()
    XCTAssertTrue(app.staticTexts["搜索影片"].waitForExistence(timeout: 4))
    XCTAssertFalse(history.exists)
    enterQuery()
    clear.tap()
    XCTAssertTrue(history.waitForExistence(timeout: 4))
    logout()
    checkEmailOnly(app)
    signIn("second@example.test")
    for tab in ["home", "search", "discover"] {
      app.buttons["tab-" + tab].tap()
      XCTAssertTrue(query.waitForExistence(timeout: 5))
      XCTAssertFalse(history.exists || clear.exists || hit.exists || rows.firstMatch.exists)
    }
    logout()
  }

  @MainActor
  func testDiscoverRefresh() throws {
    let app = try launchFixture()
    login(app)
    let discover = app.buttons["tab-discover"]
    discover.tap()
    let shuffle = app.buttons["shuffleAgain"]
    func verify(_ n: Int) {
      XCTAssertTrue(app.buttons["work-lucky-" + String(n)].waitForExistence(timeout: 6))
      for id in ["work-restricted-bl", "work-restricted-adult", "加载更多"] {
        XCTAssertFalse(app.buttons[id].exists, id)
      }
    }
    verify(1)
    shuffle.tap()
    let retry = app.buttons["retryRefresh"]
    XCTAssertTrue(retry.waitForExistence(timeout: 5))
    XCTAssertFalse(retry.isEnabled)
    XCTAssertFalse(shuffle.exists && shuffle.isEnabled)
    verify(1)
    XCTAssertTrue(retry.wait(for: \.isEnabled, toEqual: true, timeout: 10))
    retry.tap()
    verify(3)
    XCTAssertFalse(app.buttons["work-lucky-1"].exists)
    app.buttons["tab-home"].tap()
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 5))
    discover.tap()
    verify(3)
    shuffle.tap()
    XCTAssertFalse(shuffle.isEnabled)
    XCTAssertTrue(app.buttons["work-lucky-3"].isHittable)
    verify(4)
    XCTAssertFalse(app.buttons["work-lucky-3"].exists)
    app.buttons["tab-profile"].tap()
    app.buttons["profileLogout"].tap()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testPullCatalog() throws { try checkPullCatalog(delayed: false) }

  @MainActor
  func testRefreshDelay() throws { try checkPullCatalog(delayed: true) }

  @MainActor
  private func checkPullCatalog(delayed: Bool) throws {
    let app = try launchFixture()
    login(app)
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 6))
    func pull() {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.48, dy: 0.51))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.48, dy: 0.91)))
    }
    pull()
    let error = app.staticTexts["catalogRefreshFailed"]
    XCTAssertTrue(error.waitForExistence(timeout: 6))
    XCTAssertTrue(app.buttons["work-test/item"].exists)
    for n in 2...3 {
      if delayed && n == 2 {
        let retry = app.buttons["retryRefresh"]
        XCTAssertFalse(retry.isEnabled)
        XCTAssertTrue(retry.label.contains("秒后重试"))
        pull()
        XCTAssertTrue(app.buttons["work-test/item"].exists)
        XCTAssertTrue(retry.wait(for: \.isEnabled, toEqual: true, timeout: 14))
        retry.tap()
      } else {
        pull()
      }
      XCTAssertTrue(app.buttons["work-pull-\(n)"].waitForExistence(timeout: 6))
      XCTAssertFalse(error.exists || app.buttons["work-test/item"].exists)
    }
    XCTAssertFalse(app.buttons["work-pull-2"].exists)
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testDetailDelay() throws {
    let app = try launchFixture()
    login(app)
    let first = app.buttons["work-test/item"]
    let second = app.buttons["work-second"]
    let retry = app.buttons["retryDetail"]
    app.buttons["加载更多"].tap()
    XCTAssertTrue(second.waitForExistence(timeout: 6))
    first.tap()
    XCTAssertTrue(retry.waitForExistence(timeout: 5))
    XCTAssertFalse(retry.isEnabled)
    XCTAssertTrue(retry.label.contains("秒后重试"))
    XCTAssertTrue(app.staticTexts["极夜之湖"].firstMatch.exists)
    app.navigationBars.buttons.firstMatch.tap()
    second.tap()
    XCTAssertTrue(app.staticTexts["第二部影片可用"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    first.tap()
    XCTAssertTrue(retry.waitForExistence(timeout: 5))
    XCTAssertFalse(retry.isEnabled)
    XCTAssertTrue(retry.wait(for: \.isEnabled, toEqual: true, timeout: 23))
    retry.tap()
    XCTAssertTrue(app.staticTexts["影片详情与所选片目不符，请重试。"].waitForExistence(timeout: 6))
    XCTAssertFalse(app.staticTexts["错误的详情内容"].exists)
    XCTAssertTrue(retry.isEnabled)
    retry.tap()
    XCTAssertTrue(app.staticTexts["导演  陈三"].waitForExistence(timeout: 6))
    XCTAssertFalse(retry.exists)
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testPageRetryAfterSearch() throws {
    let app = try launchFixture()
    login(app)
    let first = app.buttons["work-test/item"]
    let retry = app.buttons["retryCatalog"]
    app.buttons["加载更多"].tap()
    XCTAssertTrue(retry.waitForExistence(timeout: 5))
    XCTAssertFalse(retry.isEnabled)
    XCTAssertTrue(first.exists)
    let query = app.textFields["onlineQuery"]
    query.tap()
    query.typeText("a+b\n")
    let hit = app.buttons.matching(NSPredicate(format: "label CONTAINS '搜索命中'")).firstMatch
    XCTAssertTrue(hit.waitForExistence(timeout: 6))
    app.buttons["clearQuery"].tap()
    XCTAssertTrue(retry.waitForExistence(timeout: 3))
    XCTAssertFalse(retry.isEnabled)
    XCTAssertTrue(first.exists)
    XCTAssertFalse(hit.exists)
    XCTAssertTrue(retry.wait(for: \.isEnabled, toEqual: true, timeout: 18))
    retry.tap()
    XCTAssertTrue(app.buttons["work-second"].waitForExistence(timeout: 6))
    XCTAssertEqual(app.buttons.matching(identifier: "work-test/item").count, 1)
    XCTAssertFalse(app.buttons["加载更多"].exists || retry.exists)
    logoutFromCatalog(app)
  }

  @MainActor
  func testSearchDelay() throws {
    let app = try launchFixture()
    login(app)
    let query = app.textFields["onlineQuery"]
    let retry = app.buttons["retryCatalog"]
    query.tap()
    query.typeText("lake")
    XCTAssertTrue(retry.waitForExistence(timeout: 6))
    XCTAssertFalse(retry.isEnabled)
    XCTAssertTrue(retry.label.contains("秒后重试"))
    query.typeText("s")
    sleep(1)
    XCTAssertFalse(retry.isEnabled)
    XCTAssertEqual(query.value as? String, "lakes")
    XCTAssertTrue(retry.wait(for: \.isEnabled, toEqual: true, timeout: 15))
    retry.tap()
    XCTAssertTrue(app.buttons["work-hit"].waitForExistence(timeout: 6))
    app.buttons["clearQuery"].tap()
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 4))
    app.buttons["加载更多"].tap()
    XCTAssertTrue(app.buttons["work-second"].waitForExistence(timeout: 6))
    XCTAssertFalse(app.buttons["加载更多"].exists)
    logoutFromCatalog(app)
  }

  @MainActor
  func testBrowse() throws {
    let app = try launchFixture()
    login(app)
    func capture(_ name: String) {
      let shot = XCTAttachment(screenshot: app.screenshot())
      shot.name = name
      shot.lifetime = .keepAlways
      add(shot)
    }
    app.buttons["channel-movie"].tap()
    XCTAssertTrue(app.buttons["work-movie-newGood"].waitForExistence(timeout: 6))
    let order = app.buttons["catalogSort"]
    for (name, id) in [("豆瓣评分", "doubanRank"), ("IMDb 评分", "imdbRank"), ("烂番茄评分", "rottenRank")] {
      order.tap()
      XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 3))
      app.buttons[name].tap()
      XCTAssertTrue(app.buttons["work-movie-" + id].waitForExistence(timeout: 6))
    }
    order.tap()
    XCTAssertTrue(app.buttons["随便看看"].waitForExistence(timeout: 3))
    capture("Rankings")
    app.buttons["随便看看"].tap()
    XCTAssertTrue(app.buttons["work-shuffle-1"].waitForExistence(timeout: 6))
    XCTAssertFalse(app.buttons["加载更多"].exists)
    app.buttons["shuffleAgain"].tap()
    XCTAssertTrue(app.buttons["work-shuffle-2"].waitForExistence(timeout: 6))
    XCTAssertFalse(app.buttons["work-shuffle-1"].exists)
    capture("RandomFilms")
    let query = app.textFields["onlineQuery"]
    query.tap()
    query.typeText(" ")
    XCTAssertTrue(app.buttons["work-shuffle-2"].exists)
    query.typeText("a+b")
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 6))
    app.buttons["clearQuery"].tap()
    XCTAssertTrue(app.buttons["work-shuffle-2"].waitForExistence(timeout: 4))
    order.tap()
    app.buttons["评价最高"].tap()
    let first = app.buttons["work-movie-topRated"]
    XCTAssertTrue(first.waitForExistence(timeout: 6))
    query.tap()
    query.typeText("a+b")
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 6))
    app.buttons["clearQuery"].tap()
    XCTAssertTrue(first.waitForExistence(timeout: 6))
    let history = app.buttons["recentSearches"]
    XCTAssertTrue(history.waitForExistence(timeout: 4))
    history.tap()
    XCTAssertTrue(app.buttons["a+b"].waitForExistence(timeout: 4))
    capture("RecentSearches")
    app.buttons["a+b"].tap()
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 6))
    XCTAssertEqual(query.value as? String, "a+b")
    app.buttons["clearQuery"].tap()
    XCTAssertTrue(first.waitForExistence(timeout: 6))
    history.tap()
    let clear = app.buttons["清空最近搜索"]
    XCTAssertTrue(clear.waitForExistence(timeout: 3))
    XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", "a+b")).count, 1)
    clear.tap()
    XCTAssertTrue(history.waitForNonExistence(timeout: 4))
    first.tap()
    XCTAssertTrue(app.staticTexts["导演  陈三"].waitForExistence(timeout: 6))
    XCTAssertTrue(app.staticTexts["主演  林一、林二"].exists)
    capture("FilmCredits")
    app.navigationBars.buttons.firstMatch.tap()
    app.buttons["加载更多"].tap()
    XCTAssertTrue(app.buttons["work-updated"].waitForExistence(timeout: 6))
    XCTAssertFalse(first.exists)
    app.buttons["加载更多"].tap()
    XCTAssertTrue(app.buttons["work-extra"].waitForExistence(timeout: 6))
    capture("BrowseMovies")
    query.tap()
    query.typeText("missing")
    XCTAssertTrue(app.staticTexts["没有找到影片"].waitForExistence(timeout: 5))
    app.buttons["clearQuery"].tap()
    XCTAssertTrue(app.buttons["work-extra"].waitForExistence(timeout: 4))
    XCTAssertTrue(app.buttons["work-updated"].exists)
    XCTAssertFalse(app.buttons["加载更多"].exists)
    XCTAssertFalse(history.exists)
    func pull() {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.36))
      start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88)))
    }
    pull()
    let failed = app.staticTexts["catalogRefreshFailed"]
    XCTAssertTrue(failed.waitForExistence(timeout: 6))
    XCTAssertTrue(app.buttons["work-extra"].exists && app.buttons["work-updated"].exists)
    app.buttons["retryRefresh"].tap()
    let refreshed = app.buttons["work-refreshed"]
    XCTAssertTrue(refreshed.waitForExistence(timeout: 6))
    XCTAssertFalse(failed.exists || app.buttons["work-extra"].exists)
    query.tap()
    query.typeText("missing")
    XCTAssertTrue(app.staticTexts["没有找到影片"].waitForExistence(timeout: 5))
    app.buttons["clearQuery"].tap()
    XCTAssertTrue(refreshed.waitForExistence(timeout: 5))
    app.buttons["加载更多"].tap()
    XCTAssertTrue(app.buttons["work-last"].waitForExistence(timeout: 6))
    XCTAssertEqual(app.buttons.matching(identifier: "work-refreshed").count, 1)
    XCTAssertFalse(app.buttons["加载更多"].exists)
    query.tap()
    query.typeText("a+b")
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 6))
    app.buttons["clearQuery"].tap()
    XCTAssertTrue(history.waitForExistence(timeout: 4))
    logoutFromCatalog(app)
    XCTAssertTrue(app.secureTextFields["secret"].waitForExistence(timeout: 5))
    login(app)
    XCTAssertFalse(history.exists)
    logoutFromCatalog(app)
    XCTAssertTrue(app.secureTextFields["secret"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testZoneShelf() throws { try zoneShelf(detail: false) }

  @MainActor
  func testZoneShelfDetail() throws { try zoneShelf(detail: true) }

  @MainActor
  private func zoneShelf(detail: Bool) throws {
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    XCUIDevice.shared.orientation = tablet ? .landscapeLeft : .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = try launchFixture(arguments: ["-emailOnlyFixture"])
    continueAfterFailure = false
    checkEmailOnly(app)
    app.textFields["email"].tap()
    app.textFields["email"].typeText("mixed@example.test")
    app.secureTextFields["secret"].tap()
    app.secureTextFields["secret"].typeText("123456")
    app.buttons["login"].tap()
    let home = app.buttons["work-home"]
    let old = app.buttons["shelf-home"]
    let ordinary = app.buttons["shelf-public"]
    let restricted = app.buttons["shelf-private"]
    let open = app.buttons["profileShelf"]
    let close = app.buttons["closeShelf"]
    func checkOthers() {
      XCTAssertFalse(app.buttons["shelf-adult"].exists || app.buttons["shelf-unknown"].exists)
    }
    XCTAssertTrue(home.waitForExistence(timeout: 8))
    declineFixturePasswordSave(app)
    app.buttons["tab-profile"].tap()
    open.tap()
    XCTAssertTrue(old.waitForExistence(timeout: 6))
    if tablet { XCTAssertGreaterThan(app.frame.width, app.frame.height) }
    XCTAssertTrue(ordinary.exists)
    XCTAssertEqual(app.staticTexts["shelfResultCount"].label, "共 2 部")
    XCTAssertFalse(restricted.exists)
    checkOthers()
    close.tap()
    open.tap()
    XCTAssertFalse(old.waitForExistence(timeout: 1))
    XCTAssertTrue(app.staticTexts["shelfError"].waitForExistence(timeout: 6))
    XCTAssertFalse(old.exists || ordinary.exists || restricted.exists)
    app.buttons["refreshShelf"].tap()
    XCTAssertTrue(ordinary.waitForExistence(timeout: 6))
    XCTAssertFalse(old.exists || restricted.exists)
    checkOthers()
    app.segmentedControls.buttons["看过"].tap()
    XCTAssertTrue(ordinary.exists)
    XCTAssertEqual(app.staticTexts["shelfResultCount"].label, "共 1 部")
    checkOthers()
    if detail {
      app.segmentedControls.buttons["全部"].tap()
      let search = app.searchFields.firstMatch
      search.tap()
      for (term, credit) in [("mira", "导演 · Mira"), ("renee", "演员 · Renée")] {
        search.typeText(term)
        XCTAssertTrue(ordinary.label.contains(credit), ordinary.label)
        if term == "renee" {
          let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
          shot.name = "Shelf credits"
          shot.lifetime = .keepAlways
          add(shot)
        }
        XCTAssertEqual(app.staticTexts["shelfResultCount"].label, "共 1 部")
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: term.count))
      }
      search.typeText("orion")
      XCTAssertTrue(app.buttons["resetShelfFilters"].waitForExistence(timeout: 4))
      XCTAssertFalse(restricted.exists || ordinary.exists || app.staticTexts["shelfResultCount"].exists)
      app.buttons["resetShelfFilters"].tap()
      XCTAssertTrue(ordinary.waitForExistence(timeout: 4))
    }
    close.tap()
    app.buttons["tab-home"].tap()
    XCTAssertTrue(home.waitForNonExistence(timeout: 3))
    let more = app.buttons["加载更多"]
    XCTAssertTrue(more.waitForExistence(timeout: 3))
    more.tap()
    XCTAssertTrue(app.buttons["work-safe-next"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["work-private"].exists)
    more.tap()
    XCTAssertTrue(app.buttons["work-safe-last"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.buttons["work-safe-next"].exists)
    XCTAssertFalse(app.buttons["work-adult"].exists)
    XCTAssertFalse(app.buttons["toggleWatched"].exists)
    for key in ["safe-next", "safe-last"] {
      XCTAssertNotEqual(app.buttons["work-" + key].value as? String, "看过")
    }
    if !detail {
      app.buttons["work-safe-next"].press(forDuration: 0.8)
      app.buttons["quickMark-wantToWatch"].tap()
      XCTAssertTrue(app.alerts.staticTexts["片单信息不一致，请刷新后再试。"].waitForExistence(timeout: 4))
      app.alerts.buttons["知道了"].tap()
    }
    more.tap()
    let final = app.buttons["work-safe-final"]
    XCTAssertFalse(final.waitForExistence(timeout: 2))
    XCTAssertTrue(more.waitForExistence(timeout: 4))
    if more.frame.maxY >= app.buttons["tab-home"].frame.minY { app.swipeUp() }
    more.tap()
    XCTAssertTrue(final.waitForExistence(timeout: 6))
    XCTAssertFalse(more.exists || app.buttons["work-unknown"].exists)
    openZone(app)
    unlockFixture(app)
    chooseZone(app)
    XCTAssertTrue(app.buttons["work-private"].waitForExistence(timeout: 6))
    app.buttons["openShelf"].tap()
    XCTAssertTrue(restricted.waitForExistence(timeout: 6))
    XCTAssertTrue(old.exists)
    XCTAssertFalse(ordinary.exists)
    XCTAssertEqual(app.staticTexts["shelfResultCount"].label, "共 2 部")
    checkOthers()
    app.segmentedControls.buttons["在看"].tap()
    XCTAssertTrue(restricted.exists)
    XCTAssertFalse(old.exists)
    if detail {
      restricted.tap()
      XCTAssertTrue(app.staticTexts["detailWaiting"].waitForExistence(timeout: 6))
    }
    let lock = app.buttons[detail ? "lockDetail" : "lockShelf"]
    XCTAssertTrue(lock.waitForExistence(timeout: 3))
    XCTAssertTrue(lock.isHittable)
    lock.tap()
    XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    XCTAssertFalse(app.staticTexts["detailWaiting"].exists)
    XCTAssertFalse(restricted.exists)
    XCTAssertTrue(app.buttons["work-safe"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["lockLibrary"].exists)
    for key in ["home", "private", "adult", "unknown"] {
      XCTAssertFalse(app.buttons["work-" + key].exists, "Stale public listing exposed " + key)
    }
    logoutFromCatalog(app)
  }

  @MainActor
  func testShelf() throws {
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    XCUIDevice.shared.orientation = tablet ? .landscapeLeft : .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = try launchEmailViewer(expectedWork: "work-public-shelf")
    let secret = app.secureTextFields["secret"]
    if tablet { XCTAssertGreaterThan(app.frame.width, app.frame.height) }
    for id in ["memberMenu", "playbackHelp", "openShelf", "logout", "siteHistory", "enableProgress"] {
      XCTAssertFalse(app.buttons[id].exists)
    }
    let home = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    home.name = "Clean home"
    home.lifetime = .keepAlways
    add(home)
    let poster = app.buttons["work-public-shelf"]
    check(poster, "看过")
    let filter = app.buttons["toggleWatched"]
    filter.tap()
    XCTAssertTrue(poster.waitForNonExistence(timeout: 4))
    app.buttons["tab-discover"].tap()
    XCTAssertTrue(app.buttons["shuffleAgain"].waitForExistence(timeout: 6))
    check(poster, "看过")
    filter.tap()
    XCTAssertTrue(app.staticTexts["这批影片都看过了"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["shuffleAgain"].isHittable)
    let hidden = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    hidden.name = "Filtered discovery"
    hidden.lifetime = .keepAlways
    add(hidden)
    app.buttons["tab-home"].tap()
    XCTAssertTrue(filter.waitForExistence(timeout: 5))
    filter.tap()
    check(poster, "看过")
    poster.press(forDuration: 0.8)
    let quick = app.buttons["quickMark-wantToWatch"]
    XCTAssertTrue(quick.waitForExistence(timeout: 4))
    XCTAssertFalse(app.buttons["quickMark-watching"].exists)
    quick.tap()
    check(poster, "想看")
    XCTAssertFalse(filter.exists)
    let badge = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    badge.name = "Shelf badge"
    badge.lifetime = .keepAlways
    add(badge)
    poster.tap()
    let want = app.buttons["mark-wantToWatch"]
    let watched = app.buttons["mark-watched"]
    func check(_ button: XCUIElement, _ value: String) {
      let ready = NSPredicate(format: "enabled == true AND value == %@", value)
      let expectation = XCTNSPredicateExpectation(predicate: ready, object: button)
      XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 8), .completed)
    }
    check(want, "已标记")
    watched.tap()
    XCTAssertTrue(app.staticTexts["片单已在其他设备更新，请核对后重新选择。"].waitForExistence(timeout: 6))
    check(want, "已标记")
    app.navigationBars.buttons.firstMatch.tap()
    app.buttons["tab-profile"].tap()
    app.buttons["profileShelf"].tap()
    let entry = app.buttons["shelf-public-shelf"]
    XCTAssertTrue(entry.waitForExistence(timeout: 6))
    app.segmentedControls.buttons["看过"].tap()
    XCTAssertTrue(app.staticTexts["没有匹配的影片"].waitForExistence(timeout: 5))
    app.buttons["resetShelfFilters"].tap()
    XCTAssertTrue(entry.waitForExistence(timeout: 6))
    XCTAssertTrue(app.segmentedControls.buttons["全部"].isSelected)
    app.segmentedControls.buttons["想看"].tap()
    XCTAssertTrue(entry.waitForExistence(timeout: 6))
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "OnlineShelf"
    shot.lifetime = .keepAlways
    add(shot)
    app.segmentedControls.buttons["全部"].tap()
    entry.tap()
    check(watched, "未标记")
    watched.tap()
    check(watched, "已标记")
    watched.tap()
    check(watched, "未标记")
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(app.staticTexts["片单还是空的"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["resetShelfFilters"].exists)
    app.buttons["closeShelf"].tap()
    logoutFromCatalog(app)
    XCTAssertTrue(secret.waitForExistence(timeout: 6))
    XCTAssertFalse(app.buttons["openShelf"].exists)
  }

  @MainActor
  private func checkEmbedded(_ app: XCUIApplication, capture: (String) -> Void) {
    let menu = app.buttons["subtitles"]
    for number in [1, 2] {
      let name = "字幕轨 \(number) ·"
      menu.tap()
      let option = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
      XCTAssertTrue(option.waitForExistence(timeout: 3))
      if number == 1 { capture("EmbeddedMenu") }
      option.tap()
      XCTAssertTrue(app.buttons.matching(NSPredicate(format: "value BEGINSWITH %@", name)).firstMatch.waitForExistence(timeout: 3))
      let expectedLine = number == 1 ? "测试片内中文字幕" : "English subtitle track"
      let line = NSPredicate(format: "identifier == 'caption' AND label == %@", expectedLine)
      XCTAssertTrue(app.staticTexts.matching(line).firstMatch.waitForExistence(timeout: 3))
      capture("EmbeddedTrack\(number)")
    }
    let verifyMemory = ProcessInfo.processInfo.environment["WWP_EMBEDDED_ONLY"] == "1"
    if verifyMemory {
      app.buttons["closeStream"].tap()
      XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
      app.buttons["stream"].tap()
      XCTAssertTrue(menu.waitForExistence(timeout: 10))
      let english = NSPredicate(format: "identifier == 'caption' AND label == 'English subtitle track'")
      XCTAssertTrue(app.staticTexts.matching(english).firstMatch.waitForExistence(timeout: 6))
      capture("RestoredEnglish")
    }
    menu.tap()
    app.buttons["关闭片内字幕"].tap()
    XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'subtitles' AND value == '关闭'")).firstMatch.waitForExistence(timeout: 3))
    XCTAssertTrue(app.staticTexts["caption"].waitForNonExistence(timeout: 3))
    capture("EmbeddedOff")
    guard verifyMemory else { return }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    app.buttons["stream"].tap()
    XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'subtitles' AND value == '关闭'")).firstMatch.waitForExistence(timeout: 3))
    XCTAssertFalse(app.staticTexts["caption"].exists)
    capture("RestoredOff")
  }

  @MainActor
  func testCancelCaptionPicker() throws { try cancelPicker(disconnect: false) }

  @MainActor
  func testDisconnectCaptionPicker() throws { try cancelPicker(disconnect: true) }

  @MainActor
  private func cancelPicker(disconnect: Bool) throws {
    let original = XCUIDevice.shared.orientation
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = original }
    let app = try launchFixture(arguments: ["-emailOnlyFixture"] + (disconnect ? ["-disconnectDuringCaptionPicker"] : []))
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    app.buttons["work-test/item"].tap()
    let stream = app.buttons["stream"]
    XCTAssertTrue(stream.waitForExistence(timeout: 6))
    let frame = stream.frame
    XCTAssertTrue(app.frame.contains(frame))
    app.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: frame.midX - app.frame.minX, dy: frame.midY - app.frame.minY)).tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    if tablet {
      app.buttons["rotateVideo"].tap()
      XCTAssertTrue(app.buttons["rotateVideo"].wait(for: \.label, toEqual: "切到竖屏", timeout: 3))
    }
    let toggle = app.buttons["Play/Pause"].firstMatch
    let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["取消", "Cancel"])).firstMatch
    for paused in (disconnect ? [true] : [true, false]) {
      if !disconnect { toggle.tap() }
      else { XCTAssertEqual(toggle.label, "暂停") }
      let expected = paused ? "播放" : "暂停"
      if !disconnect { XCTAssertTrue(toggle.wait(for: \.label, toEqual: expected, timeout: 3)) }
      app.buttons["subtitles"].tap()
      if tablet { XCTAssertTrue(app.buttons["closeSubtitlePanel"].waitForExistence(timeout: 3)) }
      app.buttons["从文件载入字幕…"].tap()
      XCTAssertTrue(cancel.waitForExistence(timeout: 6))
      sleep(1)
      cancel.tap()
      XCTAssertTrue(cancel.waitForNonExistence(timeout: 4))
      XCTAssertTrue(toggle.wait(for: \.label, toEqual: expected, timeout: 4))
      XCTAssertFalse(app.buttons["closeSubtitlePanel"].exists)
      let before = clock.label
      sleep(2)
      print("After picker cancellation", expected, before, clock.label)
      if paused { XCTAssertEqual(clock.label, before) }
      else { XCTAssertGreaterThan(clock.label, before) }
      if disconnect {
        let resume = app.buttons["resumeAudio"]
        XCTAssertTrue(resume.label.contains("音频设备已断开"))
        resume.tap()
        XCTAssertTrue(resume.waitForNonExistence(timeout: 3))
        sleep(2)
        XCTAssertGreaterThan(clock.label, before)
      }
    }
    if tablet && !disconnect {
      toggle.tap()
      XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 3))
      let bar = app.sliders["Current position"].firstMatch
      let menu = app.buttons["subtitles"]
      let panel = app.buttons["closeSubtitlePanel"]
      if app.buttons["videoFit"].label == "原始比例" { app.buttons["videoFit"].tap() }
      func changePosition(_ title: String, rotated: Bool) {
        menu.tap()
        let item = app.buttons[title]
        XCTAssertTrue(item.waitForExistence(timeout: 4))
        XCTAssertEqual(panel.exists, rotated)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = rotated ? "Manual subtitle panel" : "Landscape subtitle panel"
        shot.lifetime = .keepAlways
        add(shot)
        item.tap()
        XCTAssertTrue(item.waitForNonExistence(timeout: 4))
        XCTAssertEqual(toggle.label, "播放")
      }
      let before = clock.label
      let originalX = bar.frame.midX
      changePosition("上移横屏进度条", rotated: true)
      let rise = bar.frame.midX - originalX
      print("Manual bar rise", rise)
      XCTAssertGreaterThan(rise, 25)
      XCUIDevice.shared.orientation = .landscapeLeft
      sleep(1)
      XCTAssertGreaterThan(app.frame.width, app.frame.height)
      XCTAssertGreaterThan(bar.frame.width, bar.frame.height)
      let raisedY = bar.frame.midY
      changePosition("恢复横屏进度条位置", rotated: false)
      print("Landscape bar drop", bar.frame.midY - raisedY)
      XCTAssertGreaterThan(bar.frame.midY - raisedY, 25)
      menu.tap()
      let loadFile = app.buttons["从文件载入字幕…"]
      XCTAssertTrue(loadFile.waitForExistence(timeout: 4))
      XCUIDevice.shared.orientation = .portrait
      sleep(1)
      XCTAssertLessThan(app.frame.width, app.frame.height)
      if loadFile.exists {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        XCTAssertTrue(loadFile.waitForNonExistence(timeout: 4))
      }
      app.buttons["rotateVideo"].tap()
      XCTAssertTrue(app.buttons["rotateVideo"].wait(for: \.label, toEqual: "切到竖屏", timeout: 3))
      menu.tap()
      XCTAssertTrue(panel.waitForExistence(timeout: 4))
      XCUIDevice.shared.orientation = .landscapeLeft
      XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
      sleep(1)
      XCTAssertGreaterThan(app.frame.width, app.frame.height)
      XCTAssertFalse(loadFile.exists)
      menu.tap()
      XCTAssertTrue(loadFile.waitForExistence(timeout: 4))
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
      XCTAssertTrue(loadFile.waitForNonExistence(timeout: 4))
      XCTAssertEqual(toggle.label, "播放")
      XCTAssertEqual(clock.label, before)
    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testEmbeddedPlayback() throws {
    guard ProcessInfo.processInfo.environment["WWP_EMBEDDED_ONLY"] == "1" else {
      throw XCTSkip("Run test-online.mjs with only testEmbeddedPlayback")
    }
    let app = try launchFixture()
    let secret = app.secureTextFields["secret"]
    secret.tap()
    secret.typeText("embedded")
    app.buttons["login"].tap()
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 6))
    app.buttons["work-test/item"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    app.buttons["stream"].tap()
    XCTAssertTrue(app.buttons["playbackSpeed"].waitForExistence(timeout: 10))
    app.buttons["playbackSpeed"].tap()
    app.buttons["0.5×"].tap()
    if UIDevice.current.userInterfaceIdiom == .pad {
      app.buttons["rotateVideo"].tap()
      app.buttons["subtitles"].tap()
      let close = app.buttons["closeSubtitlePanel"]
      XCTAssertTrue(close.waitForExistence(timeout: 3))
      XCTAssertGreaterThan(close.frame.height, close.frame.width)
      close.tap()
      XCTAssertTrue(close.waitForNonExistence(timeout: 3))
    }
    checkEmbedded(app) { name in
      let shot = XCTAttachment(screenshot: app.screenshot())
      shot.name = name
      shot.lifetime = .keepAlways
      add(shot)
    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(secret.waitForExistence(timeout: 5))
  }

  @MainActor
  func testMemberAPI() async throws {
    let env = ProcessInfo.processInfo.environment
    guard let secret = env["WWP_TEST_PASSWORD"], let path = env["WWP_ACTIVATION"],
      path.hasPrefix("/test/"), let port = env["WWP_FIXTURE_PORT"], UInt16(port) != nil
    else { throw XCTSkip("Run member-api.mjs --ios") }
    let autoBL = env["WWP_AUTO_BL"] == "1"
    let handoff = env["WWP_IOS_HANDOFF"] == "1"
    let repeatedSeek = env["WWP_MEMBER_SWIPE"] == "1"
    let passcode = env["WWP_PASSCODE"] == "1"
    let app = try launchFixture(arguments: (passcode ? [] : ["-emailOnlyFixture"]) + (repeatedSeek ? ["-autoHidePlayback", "NO", "-swipeLimitMinutes", "10"] :
      (autoBL ? ["-autoHidePlayback", "NO"] : [])))
    if passcode {
      app.buttons["通行码"].tap()
    } else {
      let field = app.textFields["email"]
      if app.frame.width > 700 {
        XCTAssertLessThanOrEqual(field.frame.width, 520)
        XCTAssertEqual(field.frame.midX, app.frame.midX, accuracy: 12)
      }
      print("Email form width", field.frame.width, "window", app.frame.width)
      let preview = XCTAttachment(screenshot: app.screenshot())
      preview.name = "Email login"
      preview.lifetime = .keepAlways
      add(preview)
      app.textFields["email"].tap()
      app.textFields["email"].typeText("viewer@example.test")
    }
    app.secureTextFields["secret"].tap()
    app.secureTextFields["secret"].typeText(secret)
    app.buttons["login"].tap()
    let query = app.textFields["onlineQuery"]
    XCTAssertTrue(query.waitForExistence(timeout: 8))
    let bl = env["WWP_BL_MEMBER"] == "1"
    let film = app.buttons[bl ? "work-restricted-film" : "work-fixture-film"]
    if !passcode { declineFixturePasswordSave(app) }
    if env["WWP_MEMBER_RELAUNCH"] == "1" {
      app.terminate()
      app.launch()
      XCTAssertTrue(query.waitForExistence(timeout: 10))
      XCTAssertFalse(app.buttons["login"].exists)
    }
    let isolation = env["WWP_BL_ISOLATION"] == "1"
    func checkAutoplay(_ title: XCUIElement, enable: Bool) {
      XCTAssertTrue(title.waitForExistence(timeout: 8))
      title.tap()
      let toggle = app.buttons["automaticNext"]
      XCTAssertTrue(toggle.waitForExistence(timeout: 6))
      XCTAssertEqual(toggle.value as? String, "已关闭")
      if enable {
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "已开启")
      } else {
        let button = app.buttons["stream"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertFalse(button.label.contains("继续观看"), button.label)
        button.tap()
        XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 10))
        expectSpeed(app, "1×")
        app.buttons["closeStream"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 5))
      }
      app.navigationBars.buttons.firstMatch.tap()
    }
    if isolation {
      checkAutoplay(film, enable: true)
    }
    if env["WWP_ACTIVATE_BL"] == "1" {
      XCTAssertTrue(app.buttons["channel-recommended"].isSelected)
      XCTAssertFalse(film.exists)
      // A prior cinema search must not filter out newly unlocked short dramas.
      query.tap()
      query.typeText("Membership fixture film")
      XCTAssertTrue(app.buttons["work-fixture-film"].waitForExistence(timeout: 8))
      XCTAssertTrue(app.buttons["clearQuery"].exists)
      var request = URLRequest(url: URL(string: "http://127.0.0.1:" + port + path)!)
      request.httpMethod = "POST"
      let (_, response) = try await URLSession.shared.data(for: request)
      XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 204)
      app.buttons["tab-profile"].tap()
      app.buttons["refreshMemberAccess"].tap()
      app.buttons["tab-home"].tap()
      XCTAssertTrue(film.waitForExistence(timeout: 8))
      XCTAssertFalse(app.buttons["clearQuery"].exists)
      XCTAssertFalse(app.buttons["work-fixture-film"].exists)
    }
    if bl {
      let channel = app.buttons["channel-extras"]
      XCTAssertTrue(channel.waitForExistence(timeout: 6))
      XCTAssertFalse(channel.isSelected)
      XCTAssertFalse(film.exists)
      openZone(app)
      unlockFixture(app)
      chooseZone(app)
      XCTAssertTrue(film.waitForExistence(timeout: 8))
      XCTAssertFalse(app.buttons["work-fixture-film"].exists)
      query.tap()
      query.typeText("missingfixture")
      XCTAssertTrue(film.waitForNonExistence(timeout: 6))
      app.buttons["clearQuery"].tap()
      query.tap()
      query.typeText("Separate collection")
    } else {
      query.tap()
      query.typeText("Membership fixture film")
    }
    XCTAssertTrue(film.waitForExistence(timeout: 8))
    film.tap()
    let play = app.buttons["stream"]
    if !passcode && !bl {
      let refresh = app.buttons["refreshAccess"]
      XCTAssertTrue(refresh.waitForExistence(timeout: 5))
      XCTAssertFalse(play.exists)
      var request = URLRequest(url: URL(string: "http://127.0.0.1:" + port + path)!)
      request.httpMethod = "POST"
      let (_, response) = try await URLSession.shared.data(for: request)
      XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 204)
      refresh.tap()
    }
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    play.tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 10))
    try await Task.sleep(for: .seconds(2))
    XCTAssertTrue(elapsed.label.hasPrefix("00:") && elapsed.label > "00:01")
    if handoff { try await Task.sleep(for: .seconds(2)) }
    if repeatedSeek {
      let toggle = app.buttons["Play/Pause"].firstMatch
      for minute in [10, 20] {
        toggle.tap()
        XCTAssertEqual(toggle.label, "播放")
        let expected = String(minute) + ":" + elapsed.label.suffix(2)
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.4))
        left.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.4)))
        XCTAssertEqual(elapsed.label, expected)
        let reconnect = app.buttons["reconnectStream"]
        XCTAssertTrue(reconnect.waitForExistence(timeout: 14))
        XCTAssertTrue(reconnect.waitForNonExistence(timeout: 15))
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        try await Task.sleep(for: .seconds(2))
        XCTAssertEqual(toggle.label, "播放")
        XCTAssertEqual(elapsed.label, expected)
        try assertPausedFrame(app, at: expected)
        toggle.tap()
        try await Task.sleep(for: .seconds(2))
        XCTAssertGreaterThan(elapsed.label, expected)
      }
    }
    if bl {
      app.buttons["streamEpisodes"].tap()
      let second = app.buttons["shortEpisode-restricted-video#2"]
      XCTAssertTrue(second.waitForExistence(timeout: 5))
      XCTAssertTrue(app.buttons["shortEpisode-restricted-video#1"].isSelected)
      second.tap()
      try await Task.sleep(for: .seconds(2))
      XCTAssertTrue(elapsed.label >= "00:11" && elapsed.label < "00:20", elapsed.label)
      if isolation {
        app.buttons["Play/Pause"].firstMatch.tap()
        chooseSpeed(app, "1.25×")
      }
    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    XCTAssertTrue(play.label.contains("继续观看"))
    let initial = play.label
    if bl {
      let saved = try XCTUnwrap(Int(initial.suffix(2)))
      // The detail button uses episode time. The stream clock uses file time.
      XCTAssertTrue((1...9).contains(saved), initial)
      play.tap()
      XCTAssertTrue(elapsed.waitForExistence(timeout: 10))
      try await Task.sleep(for: .seconds(2))
      if isolation { expectSpeed(app, "1.25×") }
      let prior = elapsed.label
      XCTAssertGreaterThan(try XCTUnwrap(Int(prior.suffix(2))), 10 + saved)
      let episode = app.staticTexts["currentShortEpisode"]
      XCTAssertEqual(episode.label, "第 2 集")
      if autoBL {
        let pause = app.buttons["Play/Pause"].firstMatch
        pause.tap()
        let toggle = app.buttons["streamAutoplay"]
        if toggle.value as? String == "已关闭" { toggle.tap() }
        XCTAssertEqual(toggle.value as? String, "已开启")
        try await Task.sleep(for: .seconds(1))
        let frozen = elapsed.label
        // Wait beyond the remaining duration with autoplay enabled.
        try await Task.sleep(for: .seconds(12))
        XCTAssertEqual(episode.label, "第 2 集")
        XCTAssertEqual(elapsed.label, frozen)
        pause.tap()
      } else {
        app.buttons["streamNext"].tap()
      }
      XCTAssertTrue(episode.wait(for: \.label, toEqual: "第 3 集", timeout: autoBL ? 22 : 10))
      try await Task.sleep(for: .seconds(2))
      XCTAssertTrue(elapsed.label >= "00:01" && elapsed.label < "00:10", elapsed.label)
      func checkFileDuration(_ time: String) {
        app.buttons["timeJump"].tap()
        let position = app.staticTexts["jumpPosition"]
        XCTAssertTrue(position.waitForExistence(timeout: 4))
        XCTAssertTrue(position.label.hasSuffix(" / " + time), position.label)
        app.buttons["cancelTime"].tap()
        XCTAssertTrue(position.waitForNonExistence(timeout: 4))
      }
      if isolation { expectSpeed(app, "1.25×") }
      checkFileDuration("00:16")
      if !autoBL {
        app.buttons["streamEpisodes"].tap()
        let back = app.buttons["continueShort-restricted-video#2"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(episode.wait(for: \.label, toEqual: "第 2 集", timeout: 10))
        XCTAssertTrue(elapsed.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(elapsed.label, prior)
        if isolation { expectSpeed(app, "1.25×") }
        checkFileDuration("00:24")
      }
      app.buttons["closeStream"].tap()
      XCTAssertTrue(play.waitForExistence(timeout: 5))
    }
    app.navigationBars.buttons.firstMatch.tap()
    if bl {
      if autoBL {
        let toggle = app.buttons["automaticNext"]
        for expected in ["已开启", "已关闭"] {
          XCTAssertTrue(film.waitForExistence(timeout: 6))
          film.tap()
          XCTAssertTrue(toggle.waitForExistence(timeout: 6))
          XCTAssertEqual(toggle.value as? String, expected)
          if expected == "已开启" { toggle.tap() }
          app.navigationBars.buttons.firstMatch.tap()
        }
      }
      app.buttons["clearQuery"].tap()
      if isolation { checkAutoplay(app.buttons["work-another-short"], enable: false) }
      let movie = app.buttons["channel-movie"]
      XCTAssertTrue(movie.waitForExistence(timeout: 5))
      movie.tap()
      let ordinary = app.buttons["work-fixture-film"]
      XCTAssertTrue(ordinary.waitForExistence(timeout: 8))
      ordinary.tap()
      let refresh = app.buttons["refreshAccess"]
      XCTAssertTrue(refresh.waitForExistence(timeout: 6))
      XCTAssertFalse(play.exists)
      refresh.tap()
      XCTAssertTrue(app.staticTexts["当前会员权限不包含这部影片。"].waitForExistence(timeout: 6))
      XCTAssertFalse(play.exists)
      app.navigationBars.buttons["BackButton"].tap()
      XCTAssertTrue(query.waitForExistence(timeout: 5))
    }
    if let mode = env["WWP_RESUME_MODE"], !mode.isEmpty {
      app.buttons["clearQuery"].tap()
      let enable = app.buttons["enableProgress"]
      XCTAssertTrue(enable.waitForExistence(timeout: 6))
      enable.tap()
      app.buttons["开启并同步"].tap()
      let local = mode == "local"
      let ready = local ? enable : app.buttons["refreshProgress"]
      if local { XCTAssertTrue(app.staticTexts["该站点暂不支持进度同步。"].waitForExistence(timeout: 5)) }
      XCTAssertTrue(ready.waitForExistence(timeout: 5))
      let remove = app.buttons["remove-fixture-video"]
      let resume = app.buttons["resume-fixture-video"]
      if handoff {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:" + port + path + "/handoff")!)
        request.httpMethod = "POST"
        let (body, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let saved = try XCTUnwrap(Double(String(decoding: body, as: UTF8.self)))
        XCTAssertEqual(Int(saved), Int(initial.suffix(2)))
        app.buttons["tab-playing"].tap()
        let row = app.buttons["history-fixture-video"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains(String(initial.suffix(5))), row.label)
        let sync = app.buttons["syncRecent"]
        XCTAssertTrue(sync.exists)
        if app.frame.width > 700 {
          sync.tap()
        } else {
          let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
          start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.87)))
        }
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "00:12"), object: row)
        let result = await XCTWaiter.fulfillment(of: [updated], timeout: 6)
        XCTAssertEqual(result, .completed)
        app.buttons["tab-home"].tap()
      }
      remove.tap()
      let scope = local ? "只清除本机" : "其他设备同步后也会移除"
      let message = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", scope)).firstMatch
      XCTAssertTrue(message.waitForExistence(timeout: 4))
      if local { XCTAssertTrue(message.label.hasSuffix("只清除本机的这条进度。"), message.label) }
      print("Removal scope", message.label)
      app.alerts.buttons["取消"].tap()
      resume.tap()
      XCTAssertTrue(play.waitForExistence(timeout: 6))
      if handoff { XCTAssertTrue(play.label.hasSuffix("00:12"), play.label) }
      else { XCTAssertEqual(play.label, initial) }
      play.tap()
      XCTAssertTrue(elapsed.waitForExistence(timeout: 8))
      if handoff { try await Task.sleep(for: .seconds(2)) }
      XCTAssertTrue(elapsed.label > (handoff ? "00:12" : String(initial.suffix(5))), elapsed.label)
      app.buttons["closeStream"].tap()
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      app.navigationBars.buttons.firstMatch.tap()
      XCTAssertTrue(ready.waitForExistence(timeout: 5))
      if !local {
        app.buttons["关闭进度同步"].tap()
        XCTAssertTrue(enable.waitForExistence(timeout: 5))
        let before = resume.label
        if handoff {
          XCTAssertTrue(before.range(of: "00:1[3-9]", options: .regularExpression) != nil, before)
        }
        remove.tap()
        XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "若站点仍保留记录，再次同步时可能恢复")).firstMatch.exists)
        app.alerts.buttons["清除"].tap()
        XCTAssertTrue(resume.waitForNonExistence(timeout: 5))
        if handoff {
          app.buttons["tab-playing"].tap()
          XCTAssertTrue(app.buttons["findMovie"].waitForExistence(timeout: 5))
          XCTAssertFalse(app.buttons["syncRecent"].exists)
          app.buttons["tab-home"].tap()
        }
        enable.tap()
        app.buttons["开启并同步"].tap()
        XCTAssertTrue(ready.waitForExistence(timeout: 5))
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        XCTAssertEqual(resume.label, before)
      }
      remove.tap()
      app.alerts.buttons["清除"].tap()
      XCTAssertTrue(resume.waitForNonExistence(timeout: 5))
      XCTAssertTrue(ready.waitForExistence(timeout: 5))
      if handoff {
        app.buttons["tab-playing"].tap()
        let empty = app.buttons["findMovie"]
        XCTAssertTrue(empty.waitForExistence(timeout: 5))
        var request = URLRequest(url: URL(string: "http://127.0.0.1:" + port + path + "/replay")!)
        request.httpMethod = "POST"
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        app.buttons["syncRecent"].tap()
        let row = app.buttons["history-fixture-video"]
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        XCTAssertTrue(row.label.contains("00:08"), row.label)
        XCTAssertFalse(empty.exists)
        remove.tap()
        app.alerts.buttons["清除"].tap()
        XCTAssertTrue(empty.waitForExistence(timeout: 6))
        app.buttons["tab-home"].tap()
        XCTAssertFalse(resume.exists)
      }
    }
    logoutFromCatalog(app)
    if isolation {
      checkEmailOnly(app)
      app.textFields["email"].tap()
      app.textFields["email"].typeText("second@example.test")
      app.secureTextFields["secret"].tap()
      app.secureTextFields["secret"].typeText(secret)
      app.buttons["login"].tap()
      XCTAssertTrue(query.waitForExistence(timeout: 8))
      declineFixturePasswordSave(app)
      XCTAssertFalse(app.buttons["resume-restricted-video"].exists)
      checkAutoplay(film, enable: false)
      logoutFromCatalog(app)
    }
  }

  @MainActor
  private func logoutFromCatalog(_ app: XCUIApplication) {
    if !app.buttons["profileLogout"].exists { app.buttons["tab-profile"].tap() }
    let signOut = app.buttons["profileLogout"]
    for _ in 0..<4 {
      if signOut.isHittable && signOut.frame.maxY < app.buttons["tab-profile"].frame.minY { break }
      app.swipeUp()
    }
    signOut.tap()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testLandscapeRelogin() throws {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = try launchFixture(arguments: ["-emailOnlyFixture", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    let email = app.textFields["email"]
    email.tap()
    email.typeText("viewer@example.test")
    login(app)
    XCUIDevice.shared.orientation = .landscapeLeft
    sleep(1)
    app.buttons["tab-profile"].tap()
    let logout = app.buttons["profileLogout"]
    XCTAssertTrue(logout.waitForExistence(timeout: 4))
    logout.tap()
    let secret = app.secureTextFields["secret"]
    XCTAssertTrue(secret.waitForExistence(timeout: 6))
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "Login layout"
    shot.lifetime = .keepAlways
    add(shot)
    XCTAssertGreaterThan(app.frame.width, app.frame.height)
    let submit = app.buttons["login"]
    XCTAssertTrue(submit.waitForExistence(timeout: 3))
    XCTAssertFalse(submit.isEnabled)
    checkEmailOnly(app)
    email.tap()
    email.typeText("viewer@example.test\n")
    secret.typeText("123456")
    XCTAssertTrue(submit.isHittable)
    submit.tap()
    let cancel = app.buttons["cancelLogin"]
    XCTAssertTrue(cancel.wait(for: \.isHittable, toEqual: true, timeout: 4))
    let progress = app.staticTexts["loginWaiting"]
    XCTAssertTrue(progress.exists && app.frame.contains(progress.frame))
    cancel.tap()
    XCTAssertTrue(submit.wait(for: \.isHittable, toEqual: true, timeout: 4))
    XCTAssertEqual(email.value as? String, "viewer@example.test")
    XCTAssertTrue(submit.isEnabled)
    submit.tap()
    sleep(1)
    let hold = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    hold.name = "Hold layout"
    hold.lifetime = .keepAlways
    add(hold)
    let countdown = app.staticTexts["loginCooldown"]
    XCTAssertTrue(countdown.waitForExistence(timeout: 3))
    let error = app.staticTexts["登录请求过于频繁，请稍后再试。"]
    XCTAssertTrue(error.exists)
    XCTAssertTrue(app.frame.contains(error.frame) && app.frame.contains(countdown.frame))
    XCTAssertFalse(submit.exists)
    XCTAssertTrue(submit.wait(for: \.isHittable, toEqual: true, timeout: 10))
    XCTAssertEqual(email.value as? String, "viewer@example.test")
    XCTAssertTrue(submit.isEnabled)
    submit.tap()
    declineFixturePasswordSave(app)
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 8))
    logoutFromCatalog(app)
  }

  @MainActor
  func testDelayedLogout() throws {
    let app = try launchFixture()
    func signIn(_ address: String) {
      app.buttons["邮箱"].tap()
      let field = app.textFields["email"]
      field.tap()
      field.typeText(address + "\n")
      app.secureTextFields["secret"].typeText("123456\n")
      XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 6))
    }
    signIn("first@example.test")
    let query = app.textFields["onlineQuery"]
    query.tap()
    query.typeText("a+b")
    XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "搜索命中"))
      .firstMatch.waitForExistence(timeout: 5))
    app.buttons["clearQuery"].tap()
    XCTAssertTrue(app.buttons["recentSearches"].waitForExistence(timeout: 4))
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 5))
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 8))
    sleep(3)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    let resume = app.buttons["resume-demo/episode"]
    XCTAssertTrue(resume.waitForExistence(timeout: 5))
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 2))
    XCTAssertFalse(resume.exists)
    XCTAssertFalse((app.textFields["email"].value as? String ?? "").contains("first@"))
    signIn("second@example.test")
    XCTAssertFalse(resume.exists)
    XCTAssertFalse(app.buttons["recentSearches"].exists)
    sleep(10)
    XCTAssertTrue(app.buttons["tab-profile"].exists)
    XCTAssertFalse(resume.exists)
    logoutFromCatalog(app)
    XCTAssertTrue(app.staticTexts["已清除本机登录。服务器未确认退出，请在网页端检查会话。"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testRealEpisodeDiagnostics() throws {
    let environment = ProcessInfo.processInfo.environment
    guard let key = environment["WWP_EPISODE_QA_KEY"], let title = environment["WWP_EPISODE_QA_TITLE"]
    else { throw XCTSkip("Requires a loopback diagnostic API seeded with the selected episode") }
    let app = try launchFixture()
    app.secureTextFields["secret"].tap()
    app.secureTextFields["secret"].typeText("123456")
    app.buttons["login"].tap()
    let work = app.buttons["work-" + key]
    XCTAssertTrue(work.waitForExistence(timeout: 12), title)
    declineFixturePasswordSave(app)
    work.tap()
    let play = app.buttons["stream"]
    if !play.isHittable { app.swipeUp() }
    XCTAssertTrue(play.waitForExistence(timeout: 12), title)
    play.tap()
    let elapsed = app.staticTexts["elapsed"]
    func reaches(_ pattern: String, within seconds: TimeInterval) -> Bool {
      let predicate = NSPredicate(format: "label MATCHES %@", pattern)
      return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: elapsed)], timeout: seconds) == .completed
    }
    XCTAssertTrue(reaches("00:0[3-9]|00:[1-5][0-9]", within: 72), title + " initial playback")
    app.buttons["timeJump"].tap()
    let input = app.textFields["timeInput"]
    XCTAssertTrue(input.waitForExistence(timeout: 5), title)
    input.tap()
    input.typeText("3:00")
    app.buttons["submitTime"].tap()
    XCTAssertTrue(reaches("0[3-5]:[0-5][1-9]", within: 65), title + " progress after seek")
    app.buttons["closeStream"].tap()
  }

  @MainActor
  func testReopenMutedStream() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-emailOnlyFixture"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    play.tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    let undo = app.buttons["undoPlaybackVolume"]
    let sound = app.buttons["restorePlaybackVolume"]
    func slide(_ from: Double, _ to: Double) throws -> Int {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.74, dy: from))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.74, dy: to)))
      let label = app.staticTexts["swipeFeedback"].label
      XCTAssertTrue(label.contains("音量"), label)
      return try XCTUnwrap(Int(label.filter { $0.isNumber }))
    }
    XCTAssertEqual(try slide(0.15, 0.86), 0)
    func checkMiniMute(_ expected: Bool) {
      app.buttons["minimizeStream"].tap()
      let bar = app.buttons["expandStream"]
      XCTAssertTrue(bar.waitForExistence(timeout: 4))
      XCTAssertEqual(bar.label.contains("已静音"), expected, bar.label)
      let detail = app.staticTexts["savedPlaybackTime"]
      XCTAssertTrue(detail.waitForExistence(timeout: 3))
      let before = detail.label
      sleep(2)
      XCTAssertNotEqual(detail.label, before)
      app.buttons["miniToggle"].tap()
      XCTAssertTrue(app.buttons["miniToggle"].wait(for: \.label, toEqual: "播放", timeout: 3))
      sleep(1)
      let stopped = detail.label
      XCTAssertTrue(stopped.contains(String(bar.label.suffix(5))), stopped + " / " + bar.label)
      sleep(1)
      XCTAssertEqual(detail.label, stopped)
      print("Mini and detail paused", stopped, bar.label)
      app.buttons["miniToggle"].tap()
      XCTAssertTrue(app.buttons["miniToggle"].wait(for: \.label, toEqual: "暂停", timeout: 3))
      print("Mini mute status", bar.label)
      if expected {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Muted mini player"
        shot.lifetime = .keepAlways
        add(shot)
      }
      XCTAssertEqual(app.buttons["miniToggle"].label, "暂停")
      app.buttons["tab-playing"].tap()
      XCTAssertTrue(elapsed.waitForExistence(timeout: 4))
    }
    XCTAssertTrue(sound.waitForExistence(timeout: 2))
    checkMiniMute(true)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    play.tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    XCTAssertFalse(sound.exists)
    XCTAssertFalse(undo.exists)
    // A new viewing session must start at the current system level, still zero.
    let raised = try slide(0.6, 0.4)
    print("Raised from mute after reopening", raised)
    XCTAssertTrue((25...40).contains(raised))
    XCTAssertTrue(undo.waitForExistence(timeout: 2))
    XCTAssertTrue(undo.label.contains("恢复静音"))
    checkMiniMute(false)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testLargePlaybackLevels() throws {
    XCUIDevice.shared.orientation = .portrait
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-UIPreferredContentSizeCategoryName",
                                            "UICTContentSizeCategoryAccessibilityXXXL"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    XCTAssertTrue(app.staticTexts["transportTimes"].waitForExistence(timeout: 12))
    app.buttons["Play/Pause"].firstMatch.tap()
    let undo = app.buttons["undoPlaybackVolume"]
    let light = app.buttons["restorePlaybackBrightness"]
    let sound = app.buttons["restorePlaybackVolume"]
    func lower(_ x: Double, to y: Double = 0.5) throws -> Int {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.3))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)))
      let label = app.staticTexts["swipeFeedback"].label
      XCTAssertTrue(label.contains(x > 0.5 ? "音量" : "亮度"))
      return try XCTUnwrap(Int(label.filter { $0.isNumber }))
    }
    func capture(_ name: String) {
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = name + " layout"
      shot.lifetime = .keepAlways
      add(shot)
    }
    let volume = try lower(0.74)
    XCTAssertTrue(undo.isHittable)
    capture("Volume")
    undo.tap()
    XCTAssertEqual(try lower(0.74), volume, accuracy: 2)
    XCTAssertEqual(try lower(0.74, to: 0.84), 0)
    XCTAssertTrue(sound.waitForExistence(timeout: 2))
    let brightness = try lower(0.24)
    XCTAssertTrue(light.isHittable && sound.isHittable)
    XCTAssertFalse(light.frame.intersects(sound.frame))
    capture("Light")
    light.tap()
    XCTAssertEqual(try lower(0.24), brightness, accuracy: 2)
    sound.tap()
    XCTAssertFalse(sound.exists)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testUndoVolume() throws {
    let app = try launchFixture(arguments: ["-lateVolumeEcho", "-emailOnlyFixture", "-autoHidePlayback", "NO"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    play.tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    let undo = app.buttons["undoPlaybackVolume"]
    let sound = app.buttons["restorePlaybackVolume"]
    func slide(_ from: Double, _ to: Double) throws -> Int {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.74, dy: from))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.74, dy: to)))
      let label = app.staticTexts["swipeFeedback"].label
      XCTAssertTrue(label.contains("音量"), label)
      return try XCTUnwrap(Int(label.filter { $0.isNumber }))
    }
    let prior = try slide(0.3, 0.5)
    XCTAssertTrue((55...80).contains(prior))
    let lower = try slide(0.3, 0.5)
    XCTAssertLessThan(lower, prior)
    XCTAssertTrue(undo.waitForExistence(timeout: 2))
    sleep(1)
    XCTAssertTrue(undo.exists, "Late confirmation should preserve undo")
    XCTAssertTrue(undo.label.contains("\(prior)%"), undo.label)
    undo.tap()
    XCTAssertFalse(undo.exists)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    play.tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    let repeated = try slide(0.3, 0.5)
    print("Volume before, lower, after replay", prior, lower, repeated)
    XCTAssertEqual(repeated, lower, accuracy: 2)
    XCTAssertEqual(try slide(0.2, 0.85), 0)
    XCTAssertTrue(sound.waitForExistence(timeout: 2))
    sleep(1)
    XCTAssertTrue(sound.exists, "Late confirmation should preserve unmute")
    XCTAssertFalse(undo.exists)
    XCTAssertGreaterThan(try slide(0.6, 0.4), 0)
    XCTAssertTrue(undo.waitForExistence(timeout: 2))
    XCTAssertTrue(undo.label.contains("恢复静音"))
    undo.tap()
    XCTAssertTrue(sound.waitForExistence(timeout: 2))
    sound.tap()
    XCTAssertFalse(sound.exists)
    XCTAssertGreaterThan(try slide(0.6, 0.4), repeated)
    XCTAssertTrue(undo.label.contains("\(repeated)%"), undo.label)
    XCTAssertTrue(undo.waitForNonExistence(timeout: 7))
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testRouteBeforeRestore() throws {
    let app = try launchFixture(arguments: ["-switchOutputBeforeRestore", "-emailOnlyFixture", "-autoHidePlayback", "NO"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 12))
    func slide(_ from: Double, _ to: Double) {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.74, dy: from))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.74, dy: to)))
    }
    let restore = app.buttons["restorePlaybackVolume"]
    let undo = app.buttons["undoPlaybackVolume"]
    let hud = app.staticTexts["swipeFeedback"]
    slide(0.16, 0.88)
    XCTAssertTrue(restore.waitForExistence(timeout: 2))
    restore.tap()
    XCTAssertEqual(hud.label, "音频输出已切换，未恢复音量")
    XCTAssertFalse(restore.exists)
    XCTAssertFalse(undo.exists)
    XCTAssertTrue(hud.waitForNonExistence(timeout: 4))
    slide(0.6, 0.5)
    let percent = try XCTUnwrap(Int(hud.label.filter { $0.isNumber }))
    print("New output after upward swipe", percent)
    XCTAssertTrue((12...20).contains(percent))
    XCTAssertTrue(undo.label.contains("恢复静音"))
    undo.tap()
    XCTAssertFalse(undo.exists)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testRestoreBrightness() throws {
    let app = try launchFixture(arguments: ["-resetTestHistory", "-emailOnlyFixture", "-autoHidePlayback", "NO"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 12))
    let light = app.buttons["restorePlaybackBrightness"]
    let sound = app.buttons["restorePlaybackVolume"]
    let feedback = app.staticTexts["swipeFeedback"]
    func slide(_ x: Double, _ from: Double, _ to: Double) {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: from))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: to)))
    }
    slide(0.75, 0.30, 0.98)
    XCTAssertTrue(sound.waitForExistence(timeout: 2))
    slide(0.24, 0.32, 0.63)
    XCTAssertTrue(light.waitForExistence(timeout: 2))
    let first = feedback.label
    XCTAssertTrue(first.contains("亮度"))
    XCTAssertTrue(light.exists && sound.exists)
    XCTAssertFalse(light.frame.intersects(sound.frame))
    light.tap()
    XCTAssertFalse(light.exists)
    XCTAssertTrue(sound.exists)
    slide(0.24, 0.32, 0.63)
    XCTAssertTrue(light.waitForExistence(timeout: 2))
    XCTAssertEqual(feedback.label, first)
    sound.tap()
    XCTAssertTrue(sound.waitForNonExistence(timeout: 2))
    XCTAssertTrue(light.exists)
    slide(0.24, 0.63, 0.32)
    XCTAssertTrue(light.waitForExistence(timeout: 2))
    sleep(3)
    XCTAssertTrue(light.exists, "The latest brightness gesture gets its own five seconds")
    XCTAssertTrue(light.waitForNonExistence(timeout: 3))
    app.buttons["timeJump"].tap()
    app.buttons["timePlaybackHelp"].tap()
    let restore = app.buttons["restoreBrightnessFromHelp"]
    XCTAssertTrue(restore.waitForExistence(timeout: 3))
    restore.tap()
    XCTAssertTrue(restore.waitForNonExistence(timeout: 3))
    app.buttons["timePlaybackHelp"].tap()
    XCTAssertTrue(app.buttons["closePlaybackHelp"].waitForExistence(timeout: 3))
    XCTAssertFalse(restore.exists)
    app.buttons["closePlaybackHelp"].tap()
    app.buttons["cancelTime"].tap()
    slide(0.24, 0.32, 0.63)
    XCTAssertTrue(light.waitForExistence(timeout: 2))
    XCTAssertEqual(feedback.label, first)
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in app.frame.width > app.frame.height }, object: app)
    XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 5), .completed)
    slide(0.24, 0.65, 0.34)
    XCTAssertTrue(light.waitForExistence(timeout: 2))
    app.buttons["lockPlayback"].tap()
    app.buttons["unlockPlayback"].tap()
    XCTAssertFalse(light.exists)
    slide(0.24, 0.65, 0.34)
    XCTAssertTrue(light.waitForExistence(timeout: 2))
    light.tap()
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testCaptionGestures() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-alignVideoBottom", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let fit = app.buttons["videoFit"]
    XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 12))
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    XCTAssertTrue(fit.waitForExistence(timeout: 4))
    let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    let keep = app.buttons["keepCaptionBottom"]
    fit.tap()
    XCTAssertTrue(keep.waitForExistence(timeout: 2))
    center.doubleTap()
    XCTAssertEqual(app.staticTexts["tapNotice"].label, "已暂停")
    XCTAssertEqual(fit.label, "原始比例")
    XCTAssertFalse(keep.exists)
    center.tap()
    XCTAssertTrue(fit.waitForNonExistence(timeout: 2))
    XCTAssertFalse(keep.exists)
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    let surface = app.descendants(matching: .any)[tablet ? "tabletVideo" : "phoneVideo"].firstMatch
    surface.pinch(withScale: 0.6, velocity: -2)
    XCTAssertTrue(app.staticTexts["restoreFitHint"].exists)
    surface.pinch(withScale: 1.6, velocity: 2)
    XCTAssertTrue(app.staticTexts["cropHint"].exists)
    XCTAssertFalse(keep.exists)
    XCTAssertFalse(fit.exists)
    XCTAssertFalse(app.staticTexts["swipeFeedback"].exists)
    center.tap()
    XCTAssertTrue(fit.waitForExistence(timeout: 3))
    XCTAssertEqual(fit.label, "原始比例")
    XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "播放")
    app.buttons["closeStream"].tap()
    XCUIDevice.shared.orientation = .portrait
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testLiveCaptionFit() throws {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-emailOnlyFixture"])
    // Launch defaults override subsequent changes to the same AppStorage key.
    app.buttons["playbackHelp"].tap()
    let bottom = app.switches["alignVideoBottom"].firstMatch
    XCTAssertTrue(bottom.waitForExistence(timeout: 3))
    if bottom.value as? String == "1" {
      bottom.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -28, dy: 0)).tap()
    }
    XCTAssertEqual(bottom.value as? String, "0")
    app.buttons["closePlaybackHelp"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    let film = app.buttons["work-test/item"]
    XCTAssertTrue(film.wait(for: \.isHittable, toEqual: true, timeout: 5))
    film.tap()
    if !app.buttons["stream"].waitForExistence(timeout: 4) && film.isHittable { film.tap() }
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.buttons["stream"].tap()
    XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 12))
    XCUIDevice.shared.orientation = .landscapeLeft
    let fit = app.buttons["videoFit"]
    XCTAssertTrue(fit.waitForExistence(timeout: 5))
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).doubleTap()
    XCTAssertEqual(app.staticTexts["tapNotice"].label, "已暂停")
    fit.tap()
    let slider = app.sliders["Current position"].firstMatch
    let initialY = slider.frame.midY
    let keep = app.buttons["keepCaptionBottom"]
    XCTAssertTrue(keep.waitForExistence(timeout: 2))
    let warningShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    warningShot.name = "Caption quick action"
    warningShot.lifetime = .keepAlways
    add(warningShot)
    keep.tap()
    XCTAssertTrue(keep.waitForNonExistence(timeout: 2))
    XCTAssertEqual(app.staticTexts["cropHint"].label, "已保留画面底部")
    XCTAssertGreaterThan(initialY - slider.frame.midY, 25)
    func checkScrub() {
      let clock = app.staticTexts["elapsed"]
      let before = clock.label
      let rect = slider.frame
      let origin = app.coordinate(withNormalizedOffset: .zero)
      let start = origin.withOffset(CGVector(dx: rect.minX + rect.width * 0.2, dy: rect.midY))
      let end = origin.withOffset(CGVector(dx: rect.minX + rect.width * 0.7, dy: rect.midY))
      if before < "00:12" {
        start.press(forDuration: 0.08, thenDragTo: end)
        XCTAssertGreaterThan(clock.label, "00:12")
      } else {
        end.press(forDuration: 0.08, thenDragTo: start)
        XCTAssertLessThan(clock.label, "00:12")
      }
      print("Caption bar drag", before, clock.label, rect)
      XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "播放")
    }
    checkScrub()
    let alignedY = slider.frame.midY
    let menu = app.buttons["subtitles"]
    menu.tap()
    let first = app.buttons["保留画面底部"].exists ? "保留画面底部" : "恢复居中铺满"
    for action in [first, first == "保留画面底部" ? "恢复居中铺满" : "保留画面底部"] {
      let item = app.buttons[action]
      XCTAssertTrue(item.waitForExistence(timeout: 3))
      item.tap()
      let notice = app.staticTexts["cropHint"]
      XCTAssertEqual(notice.label, "已" + action)
      XCTAssertTrue(notice.waitForNonExistence(timeout: 4))
      XCTAssertEqual(fit.label, "原始比例")
      checkScrub()
      if action == first {
        let rise = alignedY - slider.frame.midY
        XCTAssertGreaterThan(action == "保留画面底部" ? rise : -rise, 25)
      } else {
        XCTAssertEqual(slider.frame.midY, alignedY, accuracy: 2)
      }
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = action
      shot.lifetime = .keepAlways
      add(shot)
      if action == first { menu.tap() }
    }
    app.buttons["closeStream"].tap()
    XCUIDevice.shared.orientation = .portrait
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testBurnedCaptionFit() throws { try checkCaptionFit(bottom: false) }

  @MainActor
  func testBottomCaptionFit() throws { try checkCaptionFit(bottom: true) }

  @MainActor
  private func checkCaptionFit(bottom: Bool) throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
    let app = try launchFixture(arguments: ["-alignVideoBottom", bottom ? "YES" : "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 12))
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let fit = app.buttons["videoFit"]
    XCTAssertTrue(fit.waitForExistence(timeout: 5))
    XCTAssertGreaterThan(app.frame.width, app.frame.height)
    let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
    for name in ["Cropped", "Restored"] {
      fit.tap()
      XCTAssertEqual(fit.label, name == "Cropped" ? "原始比例" : "铺满屏幕")
      XCTAssertEqual(app.staticTexts["cropHint"].exists, name == "Cropped")
      center.tap()
      XCTAssertTrue(fit.waitForNonExistence(timeout: 3))
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = name
      shot.lifetime = .keepAlways
      add(shot)
      center.tap()
      XCTAssertTrue(fit.waitForExistence(timeout: 3))
    }
    app.buttons["closeStream"].tap()
    XCUIDevice.shared.orientation = .portrait
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testFloatingPlayback() throws {
    let app = try launchFixture()
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    func seconds() throws -> Int {
      let parts = clock.label.split(separator: ":").compactMap { Int($0) }
      return try XCTUnwrap(parts.first) * 60 + XCTUnwrap(parts.last)
    }
    let pip = app.buttons["pictureInPicture"]
    XCTAssertTrue(pip.waitForExistence(timeout: 6))
    pip.tap()
    let active = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "退出画中画"), object: pip)
    XCTAssertEqual(XCTWaiter.wait(for: [active], timeout: 5), .completed)
    let start = try seconds()
    XCUIDevice.shared.press(.home)
    sleep(4)
    let floating = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    floating.name = "Floating playback"
    floating.lifetime = .keepAlways
    add(floating)
    app.activate()
    XCTAssertTrue(clock.waitForExistence(timeout: 5))
    sleep(1)
    let end = try seconds()
    print("PiP start and return", start, end)
    XCTAssertGreaterThanOrEqual(end - start, 4)
    if pip.label == "退出画中画" { pip.tap() }
    let stopped = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "进入画中画"), object: pip)
    XCTAssertEqual(XCTWaiter.wait(for: [stopped], timeout: 5), .completed)
    XCUIDevice.shared.press(.home)
    sleep(3)
    let home = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    home.name = "Ordinary background"
    home.lifetime = .keepAlways
    add(home)
    app.activate()
    XCTAssertTrue(clock.waitForExistence(timeout: 5))
    sleep(1)
    let paused = try seconds()
    sleep(2)
    XCTAssertEqual(try seconds(), paused)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testAudioLossEpisode() throws { try audioLossEpisode(between: false) }

  @MainActor
  func testAudioLossBetweenEpisodes() throws { try audioLossEpisode(between: true) }

  @MainActor
  private func audioLossEpisode(between: Bool) throws {
    let trigger = between ? "-disconnectBetweenEpisodes" : "-simulateAudioDisconnect"
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", trigger])
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    play.tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    if tablet { app.buttons["rotateVideo"].tap() }
    let resume = app.buttons["resumeAudio"]
    let toggle = app.buttons["Play/Pause"].firstMatch
    if !between {
      app.buttons["timeJump"].tap()
      if tablet {
        app.buttons["timeKey5"].tap()
        app.buttons["submitTime"].tap()
      } else {
        app.buttons["cancelTime"].tap()
      }
      XCTAssertTrue(resume.waitForExistence(timeout: 5))
      XCTAssertTrue(resume.label.contains("音频设备已断开"))
      XCTAssertEqual(toggle.label, "播放")
      if tablet { XCTAssertEqual(clock.label, "00:05") }
    } else {
      XCTAssertFalse(resume.exists)
      XCTAssertEqual(toggle.label, "暂停")
    }
    app.buttons["streamEpisodes"].tap()
    app.buttons["episode-demo/next"].tap()
    let second = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "第二集"), object: clock)
    XCTAssertEqual(XCTWaiter.wait(for: [second], timeout: 12), .completed)
    let stopped = clock.label
    sleep(2)
    print("After audio loss and switch", stopped, clock.label, toggle.label)
    XCTAssertEqual(clock.label, stopped)
    XCTAssertEqual(toggle.label, "播放")
    XCTAssertTrue(resume.waitForExistence(timeout: 3))
    XCTAssertTrue(resume.label.contains("音频设备已断开"))
    resume.tap()
    XCTAssertTrue(resume.waitForNonExistence(timeout: 3))
    sleep(2)
    XCTAssertGreaterThan(clock.label, stopped)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testCastDisclosure() throws {
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    if tablet { XCUIDevice.shared.orientation = .portrait }
    defer { if tablet { XCUIDevice.shared.orientation = .portrait } }
    let app = try launchFixture(arguments: ["-emailOnlyFixture", "-resetTestHistory", "-autoHidePlayback", "NO"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    let card = app.buttons["work-test/item"]
    card.tap()
    let cast = app.staticTexts["detailCast"]
    let more = app.buttons["toggleDetailCast"]
    XCTAssertTrue(more.waitForExistence(timeout: 6))
    XCTAssertTrue(more.label.contains("12"), more.label)
    XCTAssertTrue(app.staticTexts["detailDirector"].label.hasSuffix("林川、许晴"))
    XCTAssertTrue(cast.label.contains("顾晨、Evans, Jr.、林晚"), cast.label)
    XCTAssertTrue(cast.label.hasSuffix("程云…"), cast.label)
    XCTAssertFalse(cast.label.contains("夏晓"))
    more.tap()
    XCTAssertTrue(cast.label.hasSuffix("夏晓、秋禾、江河、林雪"), cast.label)
    if tablet {
      XCUIDevice.shared.orientation = .landscapeLeft
      let poster = app.descendants(matching: .any)["detailPoster"].firstMatch
      XCTAssertTrue(poster.waitForExistence(timeout: 5))
      XCTAssertTrue(cast.label.hasSuffix("林雪"), cast.label)
      XCTAssertGreaterThanOrEqual(cast.frame.minY, poster.frame.maxY)
    }
    XCTAssertTrue(more.wait(for: \.label, toEqual: "收起演员名单", timeout: 3))
    XCTAssertGreaterThan(cast.frame.height, app.staticTexts["detailDirector"].frame.height * 1.5)
    XCTAssertGreaterThanOrEqual(more.frame.height, 44)
    XCTAssertFalse(cast.frame.intersects(more.frame))
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "Expanded cast"
    shot.lifetime = .keepAlways
    add(shot)
    for name in ["林川", "Evans, Jr."] {
      let menu = app.buttons["searchCredits"]
      XCTAssertTrue(menu.waitForExistence(timeout: 4))
      menu.tap()
      let person = app.buttons[name].firstMatch
      XCTAssertTrue(person.waitForExistence(timeout: 4))
      person.tap()
      XCTAssertTrue(app.buttons["work-second"].waitForExistence(timeout: 6))
      XCTAssertEqual(app.textFields["onlineQuery"].value as? String, name)
      XCTAssertFalse(app.buttons["work-restricted"].exists)
      XCTAssertFalse(app.buttons["lockCreditSearch"].exists)
      if name == "林川" {
        app.buttons["work-second"].tap()
        XCTAssertTrue(app.staticTexts["日落之前"].waitForExistence(timeout: 5))
        app.buttons["stream"].tap()
        let elapsed = app.staticTexts["elapsed"]
        XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
        let advancing = NSPredicate(format: "label != %@", elapsed.label)
        expectation(for: advancing, evaluatedWith: elapsed)
        waitForExpectations(timeout: 8)
        app.buttons["minimizeStream"].tap()
        XCTAssertTrue(app.buttons["miniClose"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["work-second"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["onlineQuery"].value as? String, name)
        XCTAssertTrue(app.buttons["expandStream"].label.contains("日落之前"))
        app.buttons["miniClose"].tap()
        XCTAssertTrue(app.buttons["miniClose"].waitForNonExistence(timeout: 4))
      } else {
        app.buttons["clearQuery"].tap()
        XCTAssertTrue(app.buttons["work-second"].waitForNonExistence(timeout: 4))
      }
      app.navigationBars.buttons.firstMatch.tap()
      XCTAssertTrue(more.waitForExistence(timeout: 5))
      XCTAssertTrue(cast.label.hasSuffix("林雪"))
    }
    more.tap()
    XCTAssertTrue(cast.label.hasSuffix("程云…"))
    XCTAssertTrue(app.staticTexts["冬夜的湖面"].exists)
    app.navigationBars.buttons.firstMatch.tap()
    app.buttons["tab-search"].tap()
    XCTAssertTrue(app.staticTexts["搜索影片"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["clearQuery"].exists || app.buttons["recentSearches"].exists)
    XCTAssertFalse(app.buttons["repeatSearch"].firstMatch.exists || app.buttons["work-second"].exists)
    XCTAssertTrue(app.staticTexts["可以搜索片名、导演或演员。"].exists)
    let query = app.textFields["onlineQuery"]
    query.tap()
    query.typeText("linx\n")
    let edit = app.buttons["editSearch"]
    XCTAssertTrue(edit.waitForExistence(timeout: 6))
    XCTAssertFalse(app.buttons["expandSearch"].exists)
    edit.tap()
    XCTAssertEqual(query.value as? String, "linx")
    query.typeText(XCUIKeyboardKey.delete.rawValue + "\n")
    XCTAssertTrue(app.buttons["work-second"].waitForExistence(timeout: 6))
    XCTAssertEqual(query.value as? String, "lin")
    XCTAssertFalse(edit.exists || app.buttons["work-restricted"].exists)
    app.buttons["tab-home"].tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testCatalogCardHits() throws {
    let app = try launchFixture(arguments: ["-emailOnlyFixture", "-resetTestHistory"])
    if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
    defer { XCUIDevice.shared.orientation = .portrait }
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    let card = app.buttons["work-test/item"]
    let title = app.staticTexts["detailTitle"]
    for (x, y) in [(0.5, 0.5), (0.05, 0.1), (0.9, 0.85), (0.2, 0.81)] {
      XCTAssertTrue(card.waitForExistence(timeout: 5))
      print("Catalog hit", x, y, card.frame, card.isHittable)
      if x == 0.5 {
        XCTAssertTrue(card.isHittable)
        card.tap()
      } else {
        card.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
      }
      XCTAssertTrue(title.waitForExistence(timeout: 6))
      XCTAssertEqual(title.label, "极夜之湖")
      app.navigationBars.buttons.firstMatch.tap()
      XCTAssertTrue(title.waitForNonExistence(timeout: 4))
    }
    logoutFromCatalog(app)
  }

  @MainActor
  func testMovieVersions() throws {
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    let original = XCUIDevice.shared.orientation
    defer { if tablet { XCUIDevice.shared.orientation = original } }
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-emailOnlyFixture"])
    if tablet {
      XCUIDevice.shared.orientation = .landscapeLeft
      XCTAssertGreaterThan(app.frame.width, app.frame.height)
    }
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    let card = app.buttons["work-test/item"]
    XCTAssertTrue(card.wait(for: \.isHittable, toEqual: true, timeout: 5))
    card.tap()
    let versions = app.buttons["versions"]
    XCTAssertTrue(versions.waitForExistence(timeout: 6))
    XCTAssertTrue(versions.label.contains("1080p"), versions.label)
    XCTAssertFalse(app.staticTexts["selectedSpecs"].exists)
    app.buttons["nextVersion"].tap()
    XCTAssertTrue(versions.label.contains("2160p"), versions.label)
    let specs = app.staticTexts["selectedSpecs"]
    XCTAssertTrue(specs.label.contains("HDR10") && specs.label.contains("HEVC") && specs.label.contains("英语"), specs.label)
    XCTAssertFalse(specs.label.contains("2160p"))
    app.buttons["previousVersion"].tap()
    XCTAssertFalse(specs.exists)
    if tablet {
      XCTAssertTrue(versions.isHittable && app.buttons["stream"].isHittable)
      XCTAssertFalse(versions.frame.intersects(app.buttons["stream"].frame))
      let poster = app.descendants(matching: .any)["detailPoster"].firstMatch
      let director = app.staticTexts["detailDirector"]
      XCTAssertTrue(director.waitForExistence(timeout: 3))
      XCTAssertGreaterThanOrEqual(director.frame.minY, poster.frame.maxY)
      XCTAssertLessThan(director.frame.maxX, versions.frame.minX)
      XCTAssertTrue(app.frame.contains(director.frame))
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      let cast = app.staticTexts["detailCast"]
      let names = "许星、江月、苏远、方海、顾晨、叶明、林晚、程云"
      XCTAssertTrue(cast.label.hasSuffix(names), cast.label)
      XCTAssertGreaterThan(cast.frame.minY, director.frame.maxY)
      XCTAssertLessThanOrEqual(cast.frame.maxX, poster.frame.maxX + 1)
      shot.name = "Landscape movie detail"
      shot.lifetime = .keepAlways
      add(shot)
      app.buttons["nextVersion"].tap()
      XCTAssertTrue(versions.label.contains("2160p"))
      XCUIDevice.shared.orientation = .portrait
      XCTAssertLessThan(app.frame.width, app.frame.height)
      if app.frame.width < 840 {
        XCTAssertTrue(poster.waitForNonExistence(timeout: 5))
        XCTAssertTrue(cast.waitForExistence(timeout: 4))
        XCTAssertGreaterThan(cast.frame.minY, versions.frame.maxY)
      } else {
        XCTAssertTrue(poster.exists)
        XCTAssertLessThan(cast.frame.maxX, versions.frame.minX)
      }
      XCTAssertTrue(cast.label.hasSuffix(names))
      XCTAssertTrue(versions.label.contains("2160p"))
      XCTAssertTrue(specs.label.contains("HDR10"))
      XCTAssertTrue(app.buttons["stream"].isHittable)
      let portrait = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      portrait.name = "Portrait movie detail"
      portrait.lifetime = .keepAlways
      add(portrait)
      XCUIDevice.shared.orientation = .landscapeLeft
      XCTAssertTrue(poster.waitForExistence(timeout: 5))
      XCTAssertTrue(versions.label.contains("2160p"))
      app.buttons["previousVersion"].tap()
      XCTAssertTrue(versions.label.contains("1080p"))
      XCTAssertTrue(app.buttons["stream"].isHittable)
    }
    app.buttons["stream"].tap()
    let picker = app.buttons["streamEpisodes"]
    let clock = app.staticTexts["elapsed"]
    let play = app.buttons["Play/Pause"].firstMatch
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    func tapControl(_ control: XCUIElement) {
      guard tablet else { control.tap(); return }
      let frame = control.frame
      print("Landscape control", control.identifier, frame, app.frame)
      XCTAssertTrue(app.frame.contains(frame))
      XCTAssertGreaterThanOrEqual(frame.width, 44)
      XCTAssertGreaterThanOrEqual(frame.height, 44)
      app.coordinate(withNormalizedOffset: .zero)
        .withOffset(CGVector(dx: frame.midX - app.frame.minX, dy: frame.midY - app.frame.minY)).tap()
    }
    sleep(3)
    tapControl(play)
    XCTAssertTrue(play.wait(for: \.label, toEqual: "播放", timeout: 3))
    let before = clock.label
    XCTAssertGreaterThanOrEqual(before, "00:02")
    func choose(_ key: String, label: String, time: String) {
      XCTAssertTrue(picker.waitForExistence(timeout: 4))
      XCTAssertEqual(picker.label, "切换版本")
      XCTAssertFalse(app.buttons["streamNext"].exists || app.buttons["streamAutoplay"].exists)
      tapControl(picker)
      XCTAssertTrue(app.staticTexts["影片版本"].waitForExistence(timeout: 4))
      let row = app.buttons["episode-demo/" + key]
      XCTAssertTrue(row.waitForExistence(timeout: 4))
      row.tap()
      let changed = NSPredicate(format: "value CONTAINS %@", label)
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: clock)], timeout: 12), .completed)
      XCTAssertTrue(clock.wait(for: \.label, toEqual: time, timeout: 3), clock.label)
      XCTAssertEqual(play.label, "播放")
      print("Movie version", label, clock.label)
    }
    choose("next", label: "院线 4K", time: before)
    var director = ""
    let failure = ProcessInfo.processInfo.environment["WWP_MOVIE_FAILURE"] == "1"
    if failure {
      tapControl(picker)
      app.buttons["episode-demo/director"].tap()
      let back = app.buttons["returnToVersion"]
      XCTAssertTrue(back.waitForExistence(timeout: 10))
      XCTAssertTrue(back.label.contains("院线版") && back.label.contains(before), back.label)
      back.tap()
      XCTAssertTrue(clock.wait(for: \.label, toEqual: before, timeout: 12))
      XCTAssertEqual(play.label, "播放")
      tapControl(play)
      sleep(2)
      XCTAssertGreaterThan(clock.label, before)
    } else {
      choose("director", label: "导演剪辑", time: "00:00")
      tapControl(play)
      sleep(7)
      tapControl(play)
      director = clock.label
      XCTAssertGreaterThan(director, before)
      choose("next", label: "院线 4K", time: before)
      choose("director", label: "导演剪辑", time: director)
    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["versions"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["versions"].label.contains(failure ? "院线" : "导演剪辑"))
    app.navigationBars.buttons.firstMatch.tap()
    if failure {
      XCTAssertTrue(app.buttons["resume-demo/next"].waitForExistence(timeout: 5))
    } else {
      let card = app.buttons["resume-demo/director"]
      XCTAssertTrue(card.waitForExistence(timeout: 5))
      app.terminate()
      app.launch()
      XCTAssertTrue(card.waitForExistence(timeout: 12))
      if tablet { XCTAssertGreaterThan(app.frame.width, app.frame.height) }
      XCTAssertTrue(card.label.contains(director), card.label)
      app.buttons["allResume"].tap()
      for (key, time) in [("next", before), ("director", director)] {
        let row = app.buttons["history-demo/" + key]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains(time), row.label)
        print("Restored cut", row.label)
      }
      let quick = app.buttons["quickResume-demo/next"]
      XCTAssertTrue(quick.label.contains("院线 4K") && quick.label.contains(before), quick.label)
      quick.tap()
      if ProcessInfo.processInfo.environment["WWP_REMOVED_CUT"] == "1" {
        let notice = app.descendants(matching: .any)["missingMovieVersion"].firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 6))
        XCTAssertTrue(notice.label.contains("院线 4K") && notice.label.contains(before), notice.label)
        XCTAssertFalse(clock.waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["versions"].label.contains("导演剪辑"))
        XCTAssertEqual(app.buttons["stream"].label, "继续观看 · " + director)
        XCTAssertTrue(app.buttons["stream"].isEnabled)
      } else {
        XCTAssertTrue(clock.waitForExistence(timeout: 12))
        let resumed = clock.label
        print("Resumed cut", resumed, clock.value ?? "")
        XCTAssertTrue((clock.value as? String)?.contains("院线 4K") == true)
        XCTAssertGreaterThanOrEqual(resumed, before)
        XCTAssertLessThan(resumed, director)
        sleep(2)
        XCTAssertGreaterThan(clock.label, resumed)
        app.buttons["closeStream"].tap()
      }
      if app.buttons["versions"].waitForExistence(timeout: 3) {
        app.navigationBars.buttons.firstMatch.tap()
      }
      XCTAssertTrue(app.buttons["history-demo/director"].waitForExistence(timeout: 5))
      XCTAssertTrue(app.buttons["history-demo/director"].label.contains(director))
      app.navigationBars.buttons.firstMatch.tap()
    }
    logoutFromCatalog(app)
  }

  @MainActor
  func testSeriesVersions() throws {
    let dockQuality = ProcessInfo.processInfo.environment["WWP_DOCK_QUALITY"] == "1"
    let landscape = dockQuality && UIDevice.current.userInterfaceIdiom == .pad
    let originalOrientation = XCUIDevice.shared.orientation
    defer { if landscape { XCUIDevice.shared.orientation = originalOrientation } }
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-doubleTapSeconds", "30"] +
      (dockQuality ? ["-emailOnlyFixture"] : []))
    if landscape {
      XCUIDevice.shared.orientation = .landscapeLeft
      XCTAssertTrue(app.frame.width > app.frame.height)
    }
    if dockQuality {
      app.textFields["email"].tap()
      app.textFields["email"].typeText("viewer@example.test")
    }
    login(app)
    app.buttons["work-test/item"].tap()
    let picker = app.buttons["versions"]
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    XCTAssertFalse(app.staticTexts["seriesGap"].exists)
    let seasons = ProcessInfo.processInfo.environment["WWP_SEASON_SERIES"] == "1"
    let total = seasons ? 3 : 2
    let special = ProcessInfo.processInfo.environment["WWP_SPECIAL_SERIES"] == "1"
    let files = (seasons ? 5 : 4) + (special ? 1 : 0)
    let summary = special ? "\(files) 个文件" : "已收录 \(total) 集"
    XCTAssertTrue(picker.label.contains("\(summary) · 版本 1/2"), picker.label)
    if app.frame.width >= 390 {
      XCTAssertTrue(picker.label.contains("1080p"), picker.label)
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = "Episode resolution"
      shot.lifetime = .keepAlways
      add(shot)
    }
    let uhd = ProcessInfo.processInfo.environment["WWP_UHD_SERIES"] == "1"
    let resolution = uhd ? "2160p" : "1080p"
    let alias = ProcessInfo.processInfo.environment["WWP_ALIAS_SERIES"]
    let aliases = uhd && (alias == "1" || alias == "2160")
    let nextResolution = aliases ? (alias == "2160" ? "2160" : "4k") : resolution
    let specs = app.staticTexts["selectedSpecs"]
    XCTAssertTrue(specs.label.contains("1080p"))
    if uhd {
      picker.tap()
      if aliases {
        let query = app.textFields["episodeQuery"]
        XCTAssertTrue(query.waitForExistence(timeout: 4))
        query.tap()
        query.typeText(seasons ? "s2 4K\n" : "4K 2160p\n")
        XCTAssertTrue(app.staticTexts["episodeCount"].wait(for: \.label, toEqual: "2 / \(files) 项", timeout: 4))
        XCTAssertTrue(app.buttons["episode-demo/high-2"].exists)
        XCTAssertFalse(app.buttons["episode-demo/next"].exists)
        XCTAssertFalse(app.buttons["episode-demo/other-season"].exists)
      }
      let high = app.buttons["episode-demo/high-1"]
      XCTAssertTrue(high.waitForExistence(timeout: 4))
      XCTAssertTrue(high.label.contains(resolution))
      high.tap()
      XCTAssertTrue(picker.waitForExistence(timeout: 4))
      XCTAssertTrue(specs.label.contains(resolution))
    }
    app.buttons["nextVersion"].tap()
    XCTAssertTrue(picker.label.contains("第2集"))
    XCTAssertTrue(picker.label.contains("\(summary) · 版本 2/2"), picker.label)
    XCTAssertTrue(specs.label.contains(nextResolution))
    if seasons { XCTAssertTrue(picker.label.contains("第2季"), picker.label) }
    app.buttons["previousVersion"].tap()
    XCTAssertTrue(picker.label.contains("第1集"))
    XCTAssertTrue(specs.label.contains(resolution))
    let switching = ProcessInfo.processInfo.environment["WWP_SWITCH_QUALITY"] == "1"
    if switching {
      picker.tap()
      let original = app.buttons["episode-demo/episode"]
      if landscape {
        let selected = app.buttons["episode-demo/high-1"]
        XCTAssertTrue(selected.waitForExistence(timeout: 4))
        if !original.isHittable { selected.swipeDown() }
      }
      XCTAssertTrue(original.waitForExistence(timeout: 4))
      original.tap()
      XCTAssertTrue(specs.wait(for: \.label, toEqual: "1080p", timeout: 4))
    }
    app.buttons["stream"].tap()
    let toggle = app.buttons["streamAutoplay"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 10))
    if toggle.value as? String == "已关闭" { toggle.tap() }
    XCTAssertEqual(toggle.value as? String, "已开启")
    if switching {
      let clock = app.staticTexts["elapsed"]
      let play = app.buttons["Play/Pause"].firstMatch
      sleep(4)
      play.tap()
      let rewind = ProcessInfo.processInfo.environment["WWP_ZERO_QUALITY"] == "1"
      if rewind {
        app.typeKey("j", modifierFlags: [])
        XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:00", timeout: 3))
      }
      let before = clock.label
      if !rewind { XCTAssertTrue(before >= "00:03" && before < "00:20", before) }
      app.buttons["streamEpisodes"].tap()
      app.buttons["episode-demo/high-1"].tap()
      if ProcessInfo.processInfo.environment["WWP_QUALITY_FAILURE"] == "1" {
        let back = app.buttons["returnToVersion"]
        XCTAssertTrue(app.staticTexts["playbackCooldown"].waitForExistence(timeout: 8))
        XCTAssertFalse(back.exists)
        let inline = ProcessInfo.processInfo.environment["WWP_MINI_QUALITY"] == "1"
        if dockQuality {
          let minimize = app.buttons["minimizeStream"]
          XCTAssertTrue(minimize.waitForExistence(timeout: 2))
          minimize.tap()
          XCTAssertTrue(app.buttons["miniRecovery"].waitForExistence(timeout: 3))
          let miniBack = app.buttons["miniReturnToVersion"]
          XCTAssertFalse(app.buttons["miniRetry"].exists || miniBack.exists)
          app.buttons["tab-profile"].tap()
          XCTAssertTrue(app.buttons["miniRetry"].waitForExistence(timeout: 14))
          XCTAssertFalse(app.buttons["miniToggle"].exists)
          if inline {
            XCTAssertTrue(miniBack.waitForExistence(timeout: 3))
            XCTAssertTrue(miniBack.label.contains("1080p") && miniBack.label.contains(before), miniBack.label)
            let actions = [miniBack, app.buttons["miniRetry"], app.buttons["miniClose"]]
            for action in actions {
              XCTAssertTrue(action.isHittable, action.identifier)
              XCTAssertGreaterThanOrEqual(action.frame.width, 44)
              XCTAssertGreaterThanOrEqual(action.frame.height, 44)
              XCTAssertTrue(app.frame.contains(action.frame))
            }
            for (left, right) in zip(actions, actions.dropFirst()) {
              XCTAssertFalse(left.frame.intersects(right.frame))
            }
            print("Recovery layout", app.frame, actions.map { $0.frame })
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "Mini version recovery"
            shot.lifetime = .keepAlways
            add(shot)
            miniBack.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.12)).tap()
            XCTAssertTrue(app.buttons["miniToggle"].wait(for: \.label, toEqual: "播放", timeout: 12))
            XCTAssertFalse(miniBack.exists || app.buttons["miniRetry"].exists)
            XCTAssertTrue(app.buttons["expandStream"].label.contains(before))
          }
          app.buttons["tab-playing"].tap()
        }
        if !inline {
          XCTAssertTrue(back.waitForExistence(timeout: 9))
          XCTAssertTrue(back.label.contains("1080p"), back.label)
          back.tap()
        }
        XCTAssertTrue(clock.wait(for: \.label, toEqual: before, timeout: 12))
        XCTAssertEqual(play.label, "播放")
        play.tap()
        sleep(2)
        XCTAssertGreaterThan(clock.label, before)
        app.buttons["closeStream"].tap()
        if dockQuality { app.buttons["tab-home"].tap() }
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(specs.label.contains("1080p"))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["resume-demo/episode"].waitForExistence(timeout: 6))
        logoutFromCatalog(app)
        return
      }
      let changed = NSPredicate(format: "value CONTAINS %@", "第二季第一集")
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: clock)], timeout: 12), .completed)
      XCTAssertTrue(clock.wait(for: \.label, toEqual: before, timeout: 3), "切换前 \(before)，切换后 \(clock.label)")
      XCTAssertEqual(play.label, "播放")
      play.tap()
    }
    let natural = ProcessInfo.processInfo.environment["WWP_NATURAL_SERIES"] == "1"
    if !natural { app.typeKey(.rightArrow, modifierFlags: .command) }
    let second = NSPredicate(format: "value CONTAINS %@", seasons ? "S02E02" : (uhd ? "UHD 2" : "第二集"))
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: second,
      object: app.staticTexts["elapsed"])], timeout: natural ? 38 : 12), .completed)
    XCTAssertFalse(app.buttons["streamNext"].exists)
    XCTAssertEqual(app.buttons["streamPrevious"].value as? String, "第 1 集")
    app.buttons["streamEpisodes"].tap()
    XCTAssertTrue(app.staticTexts[special ? "版本与剧集" : summary].waitForExistence(timeout: 4))
    XCTAssertEqual(app.staticTexts["episodeCount"].label, "\(files) / \(files) 项")
    for file in ["episode", "high-1", "high-2", "next"] {
      XCTAssertTrue(app.buttons["episode-demo/" + file].waitForExistence(timeout: 4))
    }
    let current = app.buttons[uhd ? "episode-demo/high-2" : "episode-demo/next"]
    XCTAssertTrue(current.isSelected)
    current.tap()
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    XCTAssertTrue(specs.label.contains(nextResolution))
    app.navigationBars.buttons.firstMatch.tap()
    if switching {
      XCTAssertTrue(app.buttons["resume-demo/high-2"].waitForExistence(timeout: 6))
      app.buttons["allResume"].tap()
      XCTAssertTrue(app.buttons["history-demo/high-2"].waitForExistence(timeout: 5))
      XCTAssertFalse(app.buttons["history-demo/high-1"].exists)
      XCTAssertFalse(app.buttons["history-demo/episode"].exists)
      app.buttons["history-demo/high-2"].tap()
      XCTAssertTrue(picker.waitForExistence(timeout: 6))
      XCTAssertTrue(specs.label.contains(nextResolution))
      XCTAssertTrue(app.buttons["stream"].label.contains("继续观看"))
      app.navigationBars.buttons.firstMatch.tap()
      if !app.buttons["allResume"].exists { app.navigationBars.buttons.firstMatch.tap() }
    }
    logoutFromCatalog(app)
  }

  @MainActor
  func testSeriesGap() throws { try checkSeriesGap(legacy: false) }

  @MainActor
  func testLegacySeriesGap() throws { try checkSeriesGap(legacy: true) }

  @MainActor
  private func checkSeriesGap(legacy: Bool) throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-doubleTapSeconds", "30"])
    login(app)
    app.buttons["work-test/item"].tap()
    let picker = app.buttons["versions"]
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    let reason = legacy ? "季号信息不完整，无法确认下一集" : "目录中缺少第 4 集"
    XCTAssertEqual(app.staticTexts["seriesGap"].label, reason + "，播完当前文件后将停止。")
    XCTAssertFalse(app.buttons["chooseAfterGap"].exists)
    XCTAssertFalse(app.buttons["nextVersion"].isEnabled)
    let toggle = app.buttons["automaticNext"]
    if toggle.value as? String == "已关闭" { toggle.tap() }
    XCTAssertEqual(toggle.value as? String, "已开启")
    let play = app.buttons["stream"]
    play.tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["streamNext"].exists)
    let natural = ProcessInfo.processInfo.environment["WWP_NATURAL_SERIES"] == "1"
    if !natural { app.typeKey(.rightArrow, modifierFlags: .command) }
    XCTAssertTrue(clock.waitForNonExistence(timeout: natural ? 38 : 8))
    XCTAssertTrue(picker.wait(for: \.isHittable, toEqual: true, timeout: 5))
    XCTAssertFalse(app.buttons["reviewNext"].exists)
    XCTAssertTrue(picker.label.contains(legacy ? "第三集" : "第3集"))
    XCTAssertEqual(app.staticTexts["seriesGap"].label, reason + "，播放已停止。")
    app.buttons["chooseAfterGap"].tap()
    app.buttons["episode-demo/next"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    XCTAssertTrue(picker.label.contains(legacy ? "S01E05" : "第5集"))
    XCTAssertFalse(app.buttons["previousVersion"].isEnabled)
    XCTAssertFalse(app.staticTexts["seriesGap"].exists)
    play.tap()
    let second = NSPredicate(format: "value CONTAINS %@", legacy ? "S01E05" : "第二集")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: second, object: clock)],
      timeout: 10), .completed)
    XCTAssertFalse(app.buttons["streamPrevious"].exists)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testPreviousMerged() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    let picker = app.buttons["versions"]
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    picker.tap()
    app.buttons["expandEpisodes-demo/episode"].tap()
    app.buttons["startEpisode-demo/episode-2"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 10))
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 2 集")
    app.buttons["streamEpisodes"].tap()
    app.buttons["episode-demo/next"].tap()
    let second = NSPredicate(format: "value CONTAINS '第二集'")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: second, object: clock)],
      timeout: 12), .completed)
    let previous = app.buttons["streamPrevious"]
    XCTAssertEqual(previous.value as? String, "第 3 集")
    previous.tap()
    let first = NSPredicate(format: "value CONTAINS '第一集'")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: first, object: clock)],
      timeout: 12), .completed)
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 3 集")
    XCTAssertGreaterThanOrEqual(clock.label, "00:19")
    print("Previous merged episode", clock.label)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testMergedAuto() throws { try checkMergedEnd(automatic: true) }

  @MainActor
  func testMergedReview() throws { try checkMergedEnd(automatic: false) }

  @MainActor
  func testSingleIntoMerged() throws { try checkMergedEnd(automatic: false, single: true) }

  @MainActor
  private func checkMergedEnd(automatic: Bool, single: Bool = false) throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    let picker = app.buttons["versions"]
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    picker.tap()
    app.buttons["expandEpisodes-demo/next"].tap()
    app.buttons["startEpisode-demo/next-5"].tap()
    let clock = app.staticTexts["elapsed"]
    let ahead = NSPredicate(format: "value CONTAINS '第二集' AND label >= '00:12'")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ahead, object: clock)],
      timeout: 12), .completed)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    let saved = app.buttons["stream"]
    XCTAssertTrue(saved.label.contains("继续观看"), saved.label)
    print("Saved later chapter", saved.label)
    picker.tap()
    if single {
      app.buttons["episode-demo/episode"].tap()
      XCTAssertTrue(saved.waitForExistence(timeout: 5))
      saved.tap()
    } else {
      app.buttons["expandEpisodes-demo/episode"].tap()
      app.buttons["startEpisode-demo/episode-3"].tap()
    }
    let toggle = app.buttons["streamAutoplay"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 10))
    if automatic { toggle.tap() }
    XCTAssertEqual(toggle.value as? String, automatic ? "已开启" : "已关闭")
    if single {
      app.buttons["streamNext"].tap()
    } else if !automatic {
      let review = app.buttons["reviewNext"]
      XCTAssertTrue(review.waitForExistence(timeout: 12))
      XCTAssertEqual(review.label, "播放下一集 · 第 4 集")
      review.tap()
    }
    let started = NSPredicate(format: "value CONTAINS '第二集'")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: started, object: clock)],
      timeout: 15), .completed)
    let initial = clock.label
    print("First position after transition", initial)
    XCTAssertGreaterThanOrEqual(initial, "00:04")
    XCTAssertLessThan(initial, "00:08")
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 4 集")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testMergedBoundary() throws { try checkMergedBoundary(keyboard: false) }

  @MainActor
  func testMergedBoundaryKeys() throws { try checkMergedBoundary(keyboard: true) }

  @MainActor
  private func checkMergedBoundary(keyboard: Bool) throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-emailOnlyFixture", "-doubleTapSeconds", "5"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    app.buttons["work-test/item"].tap()
    let picker = app.buttons["versions"]
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    picker.tap()
    app.buttons["expandEpisodes-demo/episode"].tap()
    app.buttons["startEpisode-demo/episode-3"].tap()
    let next = app.buttons["streamNext"]
    XCTAssertTrue(next.waitForExistence(timeout: 10))
    XCTAssertEqual(next.value as? String, "第 4 集")
    next.tap()
    let clock = app.staticTexts["elapsed"]
    let at = NSPredicate(format: "value CONTAINS '第二集' AND label >= '00:04' AND label < '00:09'")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: at, object: clock)],
      timeout: 10), .completed)
    XCTAssertEqual(app.buttons["streamPrevious"].value as? String, "第 3 集")
    XCTAssertEqual(next.value as? String, "第 5 集")
    app.buttons["minimizeStream"].tap()
    let mini = app.buttons["expandStream"]
    XCTAssertTrue(mini.waitForExistence(timeout: 3))
    XCTAssertTrue(mini.label.contains("第 4 集"), mini.label)
    XCTAssertTrue(mini.label.contains("总时长 00:05、"), mini.label)
    let fifth = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '第 5 集'"), object: mini)
    XCTAssertEqual(XCTWaiter.wait(for: [fifth], timeout: 9), .completed)
    let percent = try XCTUnwrap(Int((mini.value as? String ?? "").filter { $0.isNumber }))
    XCTAssertLessThan(percent, 25)
    print("Merged episode", mini.label, percent)
    let toggle = app.buttons["miniToggle"]
    sleep(3)
    toggle.tap()
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 3))
    let detailEpisode = app.staticTexts["lastShortEpisode"]
    let detailTime = app.staticTexts["savedPlaybackTime"]
    let pausedFifth = NSPredicate(format: "label BEGINSWITH %@", "已暂停 · 第 5 集")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: pausedFifth, object: detailEpisode)],
      timeout: 4), .completed)
    let pausedTime = String(mini.label.suffix(5))
    XCTAssertEqual(detailTime.label, "本集已看 " + pausedTime + " / 00:15")
    let rewind = app.buttons["miniRewind"]
    XCTAssertTrue(rewind.isEnabled)
    rewind.tap()
    XCTAssertTrue(rewind.wait(for: \.isEnabled, toEqual: false, timeout: 4))
    XCTAssertTrue(mini.label.contains("第 5 集"), mini.label)
    XCTAssertTrue(mini.label.hasSuffix("00:00"), mini.label)
    XCTAssertTrue(detailTime.wait(for: \.label, toEqual: "本集已看 00:00 / 00:15", timeout: 4))
    XCTAssertTrue(detailEpisode.label.hasPrefix("已暂停 · 第 5 集"), detailEpisode.label)
    print("Paused merged detail", detailEpisode.label, detailTime.label)
    app.buttons["tab-profile"].tap()
    app.buttons["profileHistory"].tap()
    let row = app.buttons["history-demo/next"]
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    XCTAssertTrue(mini.label.contains("已暂停、总时长 00:15、"), mini.label)
    let position = String(mini.label.suffix(5))
    XCTAssertTrue(row.label.contains("第 5 集"), row.label)
    XCTAssertTrue(row.label.contains(position + " / 00:15"), row.label)
    print("Merged history", row.label, mini.label)
    app.navigationBars.buttons.firstMatch.tap()
    app.buttons["tab-home"].tap()
    app.buttons["tab-playing"].tap()
    XCTAssertTrue(clock.waitForExistence(timeout: 4))
    XCTAssertEqual(clock.label, "00:09")
    let jump = app.buttons["timeJump"]
    if keyboard {
      app.typeKey(.rightArrow, modifierFlags: .command)
      let feedback = app.staticTexts["tapNotice"]
      print("Merged keyboard feedback", feedback.exists ? feedback.label : "none", clock.label,
            app.buttons["Play/Pause"].firstMatch.label, app.keyboards.count)
      XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:14", timeout: 4))
      jump.press(forDuration: 0.7)
      app.buttons["rewind"].tap()
      XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:09", timeout: 4))
      app.typeKey(.leftArrow, modifierFlags: .command)
      let notice = app.staticTexts["tapNotice"]
      XCTAssertTrue(notice.wait(for: \.label, toEqual: "已到本集开头 · 00:09", timeout: 2))
      app.typeKey("l", modifierFlags: [])
      XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:14", timeout: 4))
      app.typeKey("j", modifierFlags: [])
      XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:09", timeout: 4))
    } else {
      let fullToggle = app.buttons["Play/Pause"].firstMatch
      fullToggle.tap()
      XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:11", timeout: 5))
      fullToggle.tap()
      XCTAssertTrue(fullToggle.wait(for: \.label, toEqual: "播放", timeout: 3))
      let origin = clock.label
      XCTAssertTrue(("00:11"..."00:15").contains(origin), origin)
      for _ in 0..<2 {
        jump.press(forDuration: 0.7)
        let rewindStep = app.buttons["rewind"]
        XCTAssertTrue(rewindStep.waitForExistence(timeout: 3))
        rewindStep.tap()
        let limit = app.staticTexts["tapNotice"]
        XCTAssertTrue(limit.wait(for: \.label, toEqual: "已到本集开头 · 00:09", timeout: 2))
        XCTAssertTrue(limit.waitForNonExistence(timeout: 4))
        XCTAssertTrue(rewindStep.waitForNonExistence(timeout: 3))
        XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:09", timeout: 4))
        XCTAssertEqual(fullToggle.label, "播放")
      }
      print("Touch episode rewind", origin, clock.label)
    }
    XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "播放")
    print("Full screen episode rewind", clock.label)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    app.terminate()
    app.launch()
    let card = app.buttons["resume-demo/next"]
    XCTAssertTrue(card.waitForExistence(timeout: 12))
    print("Reopened at boundary", card.label)
    XCTAssertTrue(card.label.contains("第 5 集 · 00:00"), card.label)
    app.buttons["allResume"].tap()
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    XCTAssertTrue(row.label.contains("第 5 集") && row.label.contains("00:00 / 00:15"), row.label)
    row.tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    let resume = app.buttons["stream"]
    print("Boundary resume action", resume.label)
    resume.tap()
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    let stamp = try XCTUnwrap(Int(clock.label.suffix(2)))
    print("Boundary playback", clock.label, clock.value as? String ?? "")
    XCTAssertTrue((9...12).contains(stamp))
    XCTAssertTrue((clock.value as? String)?.contains("第二集") == true)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testFreshSeries() throws { try pairedSeries(fresh: true) }

  @MainActor
  func testPairedSeries() throws { try pairedSeries(fresh: false) }

  @MainActor
  private func pairedSeries(fresh: Bool) throws {
    let app = try launchFixture()
    login(app)
    let role = try XCTUnwrap(ProcessInfo.processInfo.environment["WWP_SWIPE_ROLE"])
    let send = role == "send"
    if send {
      app.buttons["enableProgress"].tap()
      app.buttons["开启并同步"].tap()
      XCTAssertTrue(app.buttons["refreshProgress"].waitForExistence(timeout: 6))
    }
    let picker = app.buttons["versions"]
    let clock = app.staticTexts["elapsed"]
    if send || !fresh {
      app.buttons["work-test/item"].tap()
      XCTAssertTrue(picker.waitForExistence(timeout: 6))
      picker.tap()
      app.buttons["expandEpisodes-demo/next"].tap()
      app.buttons[send ? "startEpisode-demo/next-5" : "startEpisode-demo/next-4"].tap()
      let progressed = NSPredicate(format: send ? "label >= '00:12' AND label < '00:20'" : "label >= '00:06' AND label < '00:09'")
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: progressed, object: clock)],
        timeout: 12), .completed)
      app.buttons["closeStream"].tap()
      XCTAssertTrue(picker.waitForExistence(timeout: 5))
      app.navigationBars.buttons.firstMatch.tap()
    }
    if send {
      logoutFromCatalog(app)
      return
    }
    let seconds = try XCTUnwrap(Int(role))
    let relative = String(format: "00:%02d", seconds - 9)
    app.buttons["siteHistory"].tap()
    let row = app.buttons["siteResume-demo/next"]
    XCTAssertTrue(row.waitForExistence(timeout: 6))
    print("Series received", row.label)
    if fresh {
      XCTAssertTrue(row.label.contains("00:\(seconds) / 00:24"), row.label)
      XCTAssertFalse(row.label.contains("本集"))
      row.tap()
      let empty = NSPredicate(format: "label CONTAINS %@", "本机  暂无记录")
      XCTAssertTrue(app.alerts.staticTexts.matching(empty).firstMatch.waitForExistence(timeout: 3))
    } else {
      XCTAssertTrue(row.label.contains("第 5 集") && row.label.contains("本集 " + relative)
        && row.label.contains("整段 00:\(seconds)"), row.label)
      row.tap()
      XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "本机  第 4 集 · 本集")).firstMatch.exists)
    }
    app.buttons["采用并查看详情"].tap()
    let resume = app.buttons["stream"]
    XCTAssertTrue(resume.waitForExistence(timeout: 8))
    XCTAssertEqual(resume.label, "继续观看 · \(relative)")
    resume.tap()
    XCTAssertTrue(clock.waitForExistence(timeout: 10))
    XCTAssertTrue(clock.label >= "00:\(seconds)" && clock.label < "00:\(seconds + 3)", clock.label)
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 5 集")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testMergedSite() throws {
    let app = try launchFixture()
    login(app)
    app.buttons["work-test/item"].tap()
    let picker = app.buttons["versions"]
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    picker.tap()
    app.buttons["expandEpisodes-demo/next"].tap()
    app.buttons["startEpisode-demo/next-5"].tap()
    let clock = app.staticTexts["elapsed"]
    let progressed = NSPredicate(format: "label >= '00:12' AND label < '00:20'")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: progressed, object: clock)],
      timeout: 12), .completed)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    app.buttons["siteHistory"].tap()
    let row = app.buttons["siteResume-demo/next"]
    XCTAssertTrue(row.waitForExistence(timeout: 6))
    let query = app.textFields["resumeQuery"]
    query.tap()
    query.typeText("00:06")
    for expected in ["其他版本", "00:06 / 00:35"] {
      let match = NSPredicate(format: "label CONTAINS %@", expected)
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: match, object: row)],
        timeout: 5), .completed)
      print("File fallback", row.label)
      XCTAssertFalse(row.label.contains("本集"))
      XCTAssertFalse(row.label.contains("第 4 集"))
      app.buttons["refreshSiteHistory"].tap()
    }
    let resolved = NSPredicate(format: "label CONTAINS '本集 00:02'")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: resolved, object: row)],
      timeout: 5), .completed)
    XCTAssertEqual(query.value as? String, "00:06")
    print("Merged remote", row.label)
    XCTAssertTrue(row.label.contains("第 4 集") && row.label.contains("本集 00:02") && row.label.contains("整段 00:06"))
    row.tap()
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "本机  第 5 集 · 本集")).firstMatch.exists)
    app.buttons["采用并查看详情"].tap()
    let resume = app.buttons["stream"]
    XCTAssertTrue(resume.waitForExistence(timeout: 8))
    XCTAssertEqual(resume.label, "继续观看 · 00:02")
    resume.tap()
    XCTAssertTrue(clock.waitForExistence(timeout: 10))
    XCTAssertTrue(clock.label >= "00:06" && clock.label < "00:09", clock.label)
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 4 集")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  private func openPendingMergedEpisode(_ app: XCUIApplication) -> (XCUIElement, XCUIElement) {
    login(app)
    app.buttons["work-test/item"].tap()
    let picker = app.buttons["versions"]
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    picker.tap()
    app.buttons["expandEpisodes-demo/episode"].tap()
    XCTAssertFalse(app.buttons["startEpisode-demo/episode-3"].exists)
    app.buttons["startEpisode-demo/episode-2"].tap()
    XCTAssertTrue(app.staticTexts["streamStatus"].waitForExistence(timeout: 4))
    app.buttons["minimizeStream"].tap()
    let mini = app.buttons["expandStream"]
    XCTAssertTrue(mini.waitForExistence(timeout: 3))
    XCTAssertTrue(mini.label.contains("第 2 集"), mini.label)
    XCTAssertTrue((app.buttons["tab-playing"].value as? String)?.contains("第 2 集") == true)
    return (picker, mini)
  }

  @MainActor
  func testDismissDockGap() throws { try checkTruncatedAutoplay(minimize: true, dismissNotice: true) }

  @MainActor
  func testDockTruncatedAutoplay() throws { try checkTruncatedAutoplay(minimize: true) }

  @MainActor
  func testTruncatedMergedAutoplay() throws { try checkTruncatedAutoplay(minimize: false) }

  @MainActor
  private func checkTruncatedAutoplay(minimize: Bool, dismissNotice: Bool = false) throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    let picker = app.buttons["versions"]
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    let toggle = app.buttons["automaticNext"]
    if toggle.value as? String == "已关闭" { toggle.tap() }
    XCTAssertEqual(toggle.value as? String, "已开启")
    picker.tap()
    app.buttons["expandEpisodes-demo/episode"].tap()
    app.buttons["startEpisode-demo/episode-2"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 2 集")
    XCTAssertFalse(app.buttons["streamNext"].exists)
    XCTAssertFalse(app.buttons["streamAutoplay"].exists)
    if minimize {
      app.buttons["minimizeStream"].tap()
      app.buttons["tab-profile"].tap()
      let notice = app.buttons["dockChooseAfterGap"]
      XCTAssertTrue(notice.waitForExistence(timeout: 20))
      XCTAssertTrue(notice.label.contains("当前片源缺少第 3 集"), notice.label)
      XCTAssertFalse(app.buttons["expandStream"].exists)
      let playing = app.buttons["tab-playing"]
      XCTAssertTrue((playing.value as? String)?.contains("手动选集") == true)
      playing.tap()
      app.buttons["关闭"].firstMatch.tap()
      XCTAssertTrue(notice.wait(for: \.isHittable, toEqual: true, timeout: 5))
      if dismissNotice {
        app.buttons["dismissDockGap"].tap()
        XCTAssertTrue(notice.waitForNonExistence(timeout: 4))
        XCTAssertFalse((playing.value as? String)?.contains("手动选集") == true)
        app.buttons["tab-home"].tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["expandStream"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        logoutFromCatalog(app)
        return
      }
      notice.tap()
    } else {
      XCTAssertTrue(clock.waitForNonExistence(timeout: 20))
      XCTAssertTrue(picker.wait(for: \.isHittable, toEqual: true, timeout: 5))
      XCTAssertEqual(app.staticTexts["seriesGap"].label, "当前片源缺少第 3 集，播放已停止。")
      XCTAssertFalse(app.buttons["nextVersion"].isEnabled)
      XCTAssertFalse(app.buttons["reviewNext"].exists)
      app.buttons["chooseAfterGap"].tap()
    }
    app.buttons["expandEpisodes-demo/next"].tap()
    app.buttons["startEpisode-demo/next-4"].tap()
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 4 集")
    XCTAssertFalse(app.buttons["streamPrevious"].exists)
    app.buttons["closeStream"].tap()
    if minimize {
      XCTAssertTrue(app.buttons["profileHistory"].waitForExistence(timeout: 5))
      XCTAssertFalse(app.buttons["dockChooseAfterGap"].exists)
      app.buttons["tab-home"].tap()
    }
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["previousVersion"].isEnabled)
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testMissingMergedEpisode() throws { try checkMissingMerged(crossFile: false) }

  @MainActor
  func testMissingMergedCrossFile() throws { try checkMissingMerged(crossFile: true) }

  @MainActor
  private func checkMissingMerged(crossFile: Bool) throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    let picker = app.buttons["versions"]
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    picker.tap()
    let expand = app.buttons["expandEpisodes-demo/episode"]
    expand.tap()
    let missing = app.buttons["startEpisode-demo/episode-3"]
    missing.tap()
    let reselect = app.buttons["reselectMerged"]
    XCTAssertTrue(reselect.waitForExistence(timeout: 12))
    XCTAssertTrue(app.staticTexts["streamStatus"].label.contains("不含第 3 集"))
    XCTAssertFalse(app.buttons["retryStream"].exists)
    reselect.tap()
    app.buttons["关闭"].firstMatch.tap()
    XCTAssertTrue(reselect.waitForExistence(timeout: 5))
    reselect.tap()
    expand.tap()
    XCTAssertFalse(missing.exists)
    func startValid() {
      if crossFile {
        app.buttons["expandEpisodes-demo/next"].tap()
        app.buttons["startEpisode-demo/next-5"].tap()
      } else {
        app.buttons["startEpisode-demo/episode-2"].tap()
      }
      let clock = app.staticTexts["elapsed"]
      XCTAssertTrue(clock.waitForExistence(timeout: 12))
      let window = crossFile ? "00:09"..."00:14" : "00:11"..."00:16"
      XCTAssertTrue(window.contains(clock.label), clock.label)
      XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, crossFile ? "第 5 集" : "第 2 集")
    }
    startValid()
    if crossFile {
      let previous = app.buttons["streamPrevious"]
      XCTAssertEqual(previous.value as? String, "第 4 集")
      previous.tap()
      XCTAssertTrue(app.staticTexts["currentShortEpisode"].wait(for: \.label, toEqual: "第 4 集", timeout: 4))
      XCTAssertFalse(previous.exists, "Do not offer the missing third episode")
      XCTAssertEqual(app.buttons["streamNext"].value as? String, "第 5 集")
    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    picker.tap()
    expand.tap()
    XCTAssertTrue(app.buttons["startEpisode-demo/episode-2"].exists)
    XCTAssertFalse(missing.exists)
    app.buttons["关闭"].firstMatch.tap()
    app.navigationBars.buttons.firstMatch.tap()
    app.terminate()
    app.launch()
    let work = app.buttons["work-test/item"]
    XCTAssertTrue(work.waitForExistence(timeout: 12))
    work.tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    picker.tap()
    XCTAssertTrue(app.staticTexts["shortenedEpisodeNotice"].waitForExistence(timeout: 4))
    expand.tap()
    XCTAssertTrue(app.buttons["startEpisode-demo/episode-2"].exists)
    XCTAssertFalse(missing.exists)
    if crossFile {
      startValid()
      app.buttons["streamEpisodes"].tap()
      XCTAssertTrue(app.staticTexts["shortenedEpisodeNotice"].waitForExistence(timeout: 4))
      expand.tap()
      XCTAssertTrue(app.buttons["startEpisode-demo/episode-2"].exists)
      XCTAssertFalse(missing.exists)
      app.buttons["关闭"].firstMatch.tap()
      app.buttons["closeStream"].tap()
      XCTAssertTrue(picker.waitForExistence(timeout: 5))
    } else {
      app.buttons["关闭"].firstMatch.tap()
    }
    app.navigationBars.buttons.firstMatch.tap()
    if crossFile {
      app.terminate()
      app.launch()
      XCTAssertTrue(work.waitForExistence(timeout: 12))
      work.tap()
      XCTAssertTrue(picker.waitForExistence(timeout: 6))
      picker.tap()
      expand.tap()
      XCTAssertTrue(missing.waitForExistence(timeout: 4))
      XCTAssertFalse(app.staticTexts["shortenedEpisodeNotice"].exists)
      missing.tap()
      let clock = app.staticTexts["elapsed"]
      XCTAssertTrue(clock.waitForExistence(timeout: 12))
      XCTAssertTrue(("00:18"..."00:23").contains(clock.label), clock.label)
      XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 3 集")
      XCTAssertEqual(app.buttons["streamNext"].value as? String, "第 4 集")
      XCTAssertTrue(app.buttons["streamAutoplay"].exists)
      app.buttons["closeStream"].tap()
      XCTAssertTrue(picker.waitForExistence(timeout: 5))
      app.navigationBars.buttons.firstMatch.tap()
    }
    logoutFromCatalog(app)
  }

  @MainActor
  func testMergedPausedRetry() throws { try checkMergedRetry(inline: false) }

  @MainActor
  func testMergedMiniRetry() throws { try checkMergedRetry(inline: true) }

  @MainActor
  private func checkMergedRetry(inline: Bool) throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    let (picker, mini) = openPendingMergedEpisode(app)
    app.buttons["miniPauseLoading"].tap()
    let retry = app.buttons["miniRetry"]
    XCTAssertTrue(retry.waitForExistence(timeout: 15))
    let expected = "重试并保持暂停 · 第 2 集 · 00:00"
    XCTAssertEqual(retry.label, expected)
    XCTAssertTrue(mini.label.contains(expected), mini.label)
    XCTAssertTrue((app.buttons["tab-playing"].value as? String)?.contains(expected) == true)
    if inline {
      retry.tap()
      let toggle = app.buttons["miniToggle"]
      XCTAssertTrue(toggle.waitForExistence(timeout: 12))
      XCTAssertEqual(toggle.label, "播放")
      XCTAssertTrue(mini.label.contains("第 2 集"), mini.label)
      mini.tap()
    } else {
      mini.tap()
      let full = app.buttons["retryStream"]
      XCTAssertTrue(full.waitForExistence(timeout: 4))
      XCTAssertEqual(full.label, expected)
      full.tap()
    }
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "播放")
    XCTAssertEqual(clock.label, "00:11")
    sleep(2)
    XCTAssertEqual(clock.label, "00:11")
    XCTAssertEqual(app.staticTexts["shortElapsed"].label, "00:00 / 00:06")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testGapDockResume() throws {
    let app = try launchFixture()
    let (picker, mini) = openPendingMergedEpisode(app)
    XCTAssertTrue(app.buttons["miniToggle"].waitForExistence(timeout: 12))
    mini.tap()
    let pause = app.buttons["Play/Pause"].firstMatch
    XCTAssertTrue(pause.waitForExistence(timeout: 4))
    pause.tap()
    app.buttons["timeJump"].tap()
    let input = app.textFields["timeInput"]
    XCTAssertTrue(input.waitForExistence(timeout: 4))
    input.tap()
    input.typeText("16")
    app.buttons["submitTime"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:16", timeout: 4))
    app.buttons["minimizeStream"].tap()
    XCTAssertTrue(mini.waitForExistence(timeout: 4))
    XCTAssertTrue(mini.label.contains("00:16") && !mini.label.contains("第 2 集"), mini.label)
    let center = app.buttons["tab-playing"]
    let status = try XCTUnwrap(center.value as? String)
    XCTAssertTrue(status.contains("已暂停") && !status.contains("第 2 集"), status)
    center.tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:16", timeout: 4))
    XCTAssertEqual(pause.label, "播放")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    let card = app.buttons["resume-demo/episode"]
    XCTAssertTrue(card.waitForExistence(timeout: 5))
    app.terminate()
    app.launch()
    XCTAssertTrue(card.waitForExistence(timeout: 12))
    XCTAssertTrue(card.label.contains("00:16") && !card.label.contains("第 2 集"), card.label)
    center.tap()
    let row = app.buttons["history-demo/episode"]
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    XCTAssertTrue(row.label.contains("00:16") && !row.label.contains("第 2 集"), row.label)
    app.buttons["quickResume-demo/episode"].tap()
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    XCTAssertTrue(("00:16"..."00:17").contains(clock.label), clock.label)
    app.buttons["closeStream"].tap()
    if !row.waitForExistence(timeout: 2) { app.navigationBars.buttons.firstMatch.tap() }
    app.buttons["tab-profile"].tap()
    app.buttons["profileLogout"].tap()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testSingleMergedPicker() throws { try checkSingleMergedPicker(keyboard: false) }

  @MainActor
  func testSingleMergedPickerKeys() throws { try checkSingleMergedPicker(keyboard: true) }

  @MainActor
  private func checkSingleMergedPicker(keyboard: Bool) throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-doubleTapSeconds", "5"])
    let (picker, mini) = openPendingMergedEpisode(app)
    XCTAssertTrue(app.buttons["miniToggle"].waitForExistence(timeout: 12))
    XCTAssertTrue(mini.label.contains("第 2 集"), mini.label)
    mini.tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 4))
    XCTAssertTrue(("00:11"..."00:17").contains(clock.label), clock.label)
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:15", timeout: 5))
    let pause = app.buttons["Play/Pause"].firstMatch
    pause.tap()
    XCTAssertTrue(pause.wait(for: \.label, toEqual: "播放", timeout: 3))
    app.buttons["minimizeStream"].tap()
    let back = app.buttons["miniRewind"]
    XCTAssertTrue(back.waitForExistence(timeout: 4))
    XCTAssertTrue(back.isEnabled)
    back.tap()
    XCTAssertTrue(back.wait(for: \.isEnabled, toEqual: false, timeout: 4))
    XCTAssertTrue(mini.label.contains("第 2 集"), mini.label)
    mini.tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:11", timeout: 4))
    app.buttons["timeJump"].press(forDuration: 0.7)
    app.buttons["rewind"].tap()
    let limit = app.staticTexts["tapNotice"]
    XCTAssertTrue(limit.wait(for: \.label, toEqual: "已到本集开头 · 00:11", timeout: 2))
    XCTAssertTrue(limit.waitForNonExistence(timeout: 4))
    XCTAssertEqual(clock.label, "00:11")
    XCTAssertEqual(pause.label, "播放")
    if keyboard {
      app.typeKey(.rightArrow, modifierFlags: .command)
      XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:16", timeout: 4))
      app.typeKey(.leftArrow, modifierFlags: .command)
      XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:11", timeout: 4))
      app.typeKey(.leftArrow, modifierFlags: .command)
      XCTAssertTrue(limit.wait(for: \.label, toEqual: "已到本集开头 · 00:11", timeout: 2))
      XCTAssertTrue(limit.waitForNonExistence(timeout: 4))
      XCTAssertEqual(clock.label, "00:11")
      XCTAssertEqual(pause.label, "播放")
    }
    app.buttons["streamEpisodes"].tap()
    app.buttons["expandEpisodes-demo/episode"].tap()
    XCTAssertFalse(app.buttons["startEpisode-demo/episode-3"].exists)
    app.buttons["startEpisode-demo/episode-1"].tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:00", timeout: 5))
    XCTAssertEqual(pause.label, "播放")
    app.buttons["streamEpisodes"].tap()
    app.buttons["expandEpisodes-demo/episode"].tap()
    app.buttons["startEpisode-demo/episode-2"].tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:11", timeout: 5))
    let part = app.staticTexts["shortElapsed"]
    XCTAssertEqual(part.label, "00:00 / 00:06")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["lastShortEpisode"].label.contains("第 2 集"))
    XCTAssertEqual(app.staticTexts["savedPlaybackTime"].label, "本集已看 00:00 / 00:06")
    XCTAssertTrue(app.buttons["replayShort"].exists)
    app.navigationBars.buttons.firstMatch.tap()
    let card = app.buttons["resume-demo/episode"]
    XCTAssertTrue(card.waitForExistence(timeout: 5))
    XCTAssertTrue(card.label.contains("第 2 集"), card.label)
    app.terminate()
    app.launch()
    XCTAssertTrue(card.waitForExistence(timeout: 12))
    XCTAssertTrue(card.label.contains("第 2 集"), card.label)
    app.buttons["allResume"].tap()
    let history = app.buttons["history-demo/episode"]
    XCTAssertTrue(history.waitForExistence(timeout: 5))
    XCTAssertTrue(history.label.contains("第 2 集") && history.label.contains("00:00 / 00:06"), history.label)
    history.tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    XCTAssertEqual(app.staticTexts["savedPlaybackTime"].label, "本集已看 00:00 / 00:06")
    app.navigationBars.buttons.firstMatch.tap()
    if app.buttons["history-demo/episode"].exists { app.navigationBars.buttons.firstMatch.tap() }
    logoutFromCatalog(app)
  }

  @MainActor
  func testMergedPicker() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    let picker = app.buttons["versions"]
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    picker.tap()
    func pick(_ file: String, _ number: Int) {
      let expand = app.buttons["expandEpisodes-demo/" + file]
      XCTAssertTrue(expand.waitForExistence(timeout: 5))
      expand.tap()
      let row = app.buttons["startEpisode-demo/" + file + "-" + String(number)]
      XCTAssertTrue(row.waitForExistence(timeout: 4))
      XCTAssertFalse(app.buttons["startEpisode-demo/episode-3"].exists)
      XCTAssertFalse(app.buttons["startEpisode-demo/episode-4"].exists)
      row.tap()
    }
    let elapsed = app.staticTexts["elapsed"]
    func check(_ title: String, _ lower: String, _ upper: String) {
      let at = NSPredicate(format: "value CONTAINS %@ AND label >= %@ AND label <= %@", title, lower, upper)
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: at, object: elapsed)],
        timeout: 12), .completed)
      print("Merged playback", title, elapsed.label)
    }
    pick("episode", 2)
    check("第一集", "00:11", "00:16")
    let previous = app.buttons["streamPrevious"]
    let next = app.buttons["streamNext"]
    XCTAssertEqual(previous.value as? String, "第 1 集")
    XCTAssertFalse(next.exists, "Duplicate chapter 3 must not skip to file two")
    previous.tap()
    check("第一集", "00:00", "00:04")
    XCTAssertFalse(previous.exists)
    XCTAssertEqual(next.value as? String, "第 2 集")
    next.tap()
    check("第一集", "00:11", "00:16")
    app.buttons["streamEpisodes"].tap()
    pick("episode", 1)
    check("第一集", "00:00", "00:04")
    app.buttons["streamEpisodes"].tap()
    pick("next", 5)
    XCTAssertTrue(app.staticTexts["streamStatus"].waitForExistence(timeout: 3))
    app.buttons["minimizeStream"].tap()
    let mini = app.buttons["expandStream"]
    XCTAssertTrue(mini.waitForExistence(timeout: 3))
    XCTAssertTrue(app.buttons["miniPauseLoading"].exists)
    print("Pending merged title", mini.label)
    XCTAssertTrue(mini.label.contains("第 5 集"), mini.label)
    XCTAssertFalse(mini.label.contains("第 4 集"))
    XCTAssertTrue((app.buttons["tab-playing"].value as? String)?.contains("第 5 集") == true)
    XCTAssertTrue(app.buttons["miniToggle"].waitForExistence(timeout: 10))
    XCTAssertTrue(mini.label.contains("第 5 集"), mini.label)
    mini.tap()
    check("第二集", "00:09", "00:13")
    XCTAssertFalse(next.exists)
    XCTAssertEqual(previous.value as? String, "第 4 集")
    previous.tap()
    check("第二集", "00:00", "00:04")
    XCTAssertFalse(previous.exists)
    next.tap()
    check("第二集", "00:09", "00:13")
    let pause = app.buttons["Play/Pause"].firstMatch
    pause.tap()
    XCTAssertTrue(pause.wait(for: \.label, toEqual: "播放", timeout: 3))
    let slider = app.sliders["Current position"].firstMatch
    XCTAssertTrue((slider.value as? String)?.contains("第 5 集") == true)
    func drag(_ from: Double, _ to: Double, episode: Int, offset: Int) throws {
      app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.44)).press(forDuration: 0.08,
        thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.44)))
      let hint = app.staticTexts["swipeEpisode"]
      XCTAssertTrue(hint.waitForExistence(timeout: 1))
      let text = hint.label
      let timeline = app.staticTexts["swipeTimeline"].label
      print("Merged preview", text, timeline)
      XCTAssertTrue(text.hasPrefix("第 \(episode) 集 · "))
      let fileTime = try XCTUnwrap(Int(timeline.prefix(5).suffix(2)))
      let partTime = try XCTUnwrap(Int(text.suffix(2)))
      XCTAssertEqual(fileTime - partTime, offset)
      XCTAssertTrue(app.staticTexts["currentShortEpisode"].wait(for: \.label,
        toEqual: "第 \(episode) 集", timeout: 4))
      XCTAssertEqual(pause.label, "播放")
    }
    try drag(0.85, 0.12, episode: 4, offset: 0)
    try drag(0.15, 0.85, episode: 5, offset: 9)
    let part = app.staticTexts["shortElapsed"].label
    let absolute = elapsed.label
    XCTAssertTrue(part.hasSuffix(" / 00:15"))
    XCTAssertEqual(try XCTUnwrap(Int(absolute.suffix(2))) - 9, try XCTUnwrap(Int(part.prefix(5).suffix(2))))
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["lastShortEpisode"].label.contains("第 5 集"))
    XCTAssertEqual(app.staticTexts["savedPlaybackTime"].label, "本集已看 " + part)
    XCTAssertEqual(app.staticTexts["savedFileTime"].label, "整段 " + absolute + " / 00:24")
    app.navigationBars.buttons.firstMatch.tap()
    let quick = app.buttons["quickResume-demo/next"]
    XCTAssertTrue(quick.waitForExistence(timeout: 5))
    let expected = "第 5 集 · " + part.prefix(5)
    XCTAssertTrue(quick.label.contains(expected), quick.label)
    let card = app.buttons["resume-demo/next"]
    XCTAssertTrue(card.label.contains(expected), card.label)
    app.terminate()
    app.launch()
    XCTAssertTrue(card.waitForExistence(timeout: 12))
    XCTAssertTrue(card.label.contains(expected), card.label)
    print("Restored merged card", card.label)
    app.buttons["allResume"].tap()
    let history = app.buttons["history-demo/next"]
    XCTAssertTrue(history.waitForExistence(timeout: 5))
    XCTAssertTrue(history.label.contains("第 5 集") && history.label.contains(part), history.label)
    print("Ordinary series resume", history.label)
    history.tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    let resume = app.buttons["stream"]
    XCTAssertEqual(resume.label, "继续观看 · " + part.prefix(5))
    resume.tap()
    let time = try XCTUnwrap(Int(absolute.suffix(2)))
    check("第二集", absolute, String(format: "00:%02d", time + 3))
    app.buttons["closeStream"].tap()
    app.buttons["replayShort"].tap()
    check("第二集", "00:09", "00:12")
    app.buttons["closeStream"].tap()
    app.buttons["restartStream"].tap()
    check("第二集", "00:00", "00:03")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testRotatedEpisodePicker() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
    XCUIDevice.shared.orientation = .portrait
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    play.tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    let rotate = app.buttons["rotateVideo"]
    rotate.tap()
    app.buttons["streamEpisodes"].tap()
    let query = app.textFields["episodeQuery"]
    XCTAssertTrue(query.waitForExistence(timeout: 4))
    XCTAssertGreaterThan(query.frame.height, query.frame.width)
    app.buttons["episodeDigit9"].tap()
    XCTAssertEqual(app.staticTexts["episodeCount"].label, "0 / 2 项")
    app.buttons["episodeBackspace"].tap()
    XCTAssertEqual(app.staticTexts["episodeCount"].label, "2 / 2 项")
    app.buttons["episodeDigit2"].tap()
    XCTAssertEqual(query.value as? String, "#2")
    XCTAssertEqual(app.staticTexts["episodeCount"].label, "1 / 2 项")
    query.tap()
    let hide = app.buttons["hideEpisodeKeyboard"]
    XCTAssertTrue(hide.waitForExistence(timeout: 4))
    hide.tap()
    XCTAssertTrue(hide.waitForNonExistence(timeout: 4))
    XCTAssertEqual(query.value as? String, "#2")
    XCTAssertEqual(app.staticTexts["episodeCount"].label, "1 / 2 项")
    XCTAssertTrue(app.buttons["episode-demo/next"].isHittable)
    XCTAssertFalse(app.keyboards.firstMatch.exists)
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.lifetime = .keepAlways
    add(shot)
    app.buttons["episode-demo/next"].tap()
    let second = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "第二集"), object: elapsed)
    XCTAssertEqual(XCTWaiter.wait(for: [second], timeout: 10), .completed)
    XCTAssertEqual(rotate.label, "切到竖屏")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testSpeedPanelNextEpisode() throws {
    XCUIDevice.shared.orientation = .portrait
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    play.tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    app.buttons["streamAutoplay"].tap()
    let rotate = app.buttons["rotateVideo"]
    rotate.tap()
    XCTAssertTrue(rotate.wait(for: \.label, toEqual: "切到竖屏", timeout: 4))
    let speed = app.buttons["playbackSpeed"]
    speed.tap()
    app.buttons["2×"].tap()
    expectSpeed(app, "2×")
    speed.tap()
    let panel = app.buttons["关闭倍速面板"]
    XCTAssertTrue(panel.waitForExistence(timeout: 3))
    XCTAssertTrue(panel.waitForNonExistence(timeout: 16))
    let next = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "第二集"), object: elapsed)
    XCTAssertEqual(XCTWaiter.wait(for: [next], timeout: 8), .completed)
    XCTAssertFalse(panel.exists)
    XCTAssertEqual(rotate.label, "切到竖屏")
    expectSpeed(app, "2×")
    let position = try XCTUnwrap(Int(elapsed.label.suffix(2)))
    sleep(2)
    let advance = try XCTUnwrap(Int(elapsed.label.suffix(2))) - position
    print("Panel dismissed at episode end, second episode advanced", advance)
    XCTAssertTrue((3...6).contains(advance))
    speed.tap()
    app.buttons["正常速度"].tap()
    expectSpeed(app, "1×")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testLockedNextEpisode() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    play.tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    app.buttons["streamAutoplay"].tap()
    app.buttons["playbackSpeed"].tap()
    app.buttons["2×"].tap()
    app.buttons["lockPlayback"].tap()
    let unlock = app.buttons["unlockPlayback"]
    XCTAssertTrue(unlock.waitForExistence(timeout: 3))
    // Two 24-second fixtures at 2x. Inspect the second after the first ends naturally.
    sleep(10)
    XCTAssertTrue(unlock.waitForExistence(timeout: 4))
    XCTAssertFalse(app.buttons["closeStream"].exists)
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).doubleTap()
    XCTAssertFalse(app.staticTexts["tapNotice"].exists)
    unlock.tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 3))
    XCTAssertTrue((elapsed.value as? String)?.contains("第二集") == true)
    XCTAssertEqual(app.buttons["playbackSpeed"].value as? String, "2×")
    let position = try XCTUnwrap(Int(elapsed.label.suffix(2)))
    sleep(4)
    let advance = try XCTUnwrap(Int(elapsed.label.suffix(2))) - position
    print("Second episode at 2x", advance)
    XCTAssertTrue((6...10).contains(advance))
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testStopBeforeNext() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    play.tap()
    let toggle = app.buttons["streamAutoplay"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 12))
    toggle.tap()
    XCTAssertEqual(toggle.value as? String, "已开启")
    let jump = app.buttons["timeJump"]
    jump.tap()
    app.buttons["sleepTimer"].tap()
    app.buttons["本集结束时暂停"].tap()
    XCTAssertTrue(jump.waitForExistence(timeout: 4))
    XCTAssertEqual(jump.value as? String, "本集结束时暂停")
    chooseSpeed(app, "2×")
    app.buttons["lockPlayback"].tap()
    let next = app.buttons["reviewNext"]
    XCTAssertTrue(next.waitForExistence(timeout: 17))
    XCTAssertEqual(app.buttons["automaticNext"].value as? String, "已开启")
    XCTAssertEqual(play.label, "立即播放")
    sleep(2)
    XCTAssertTrue(next.exists)
    next.tap()
    XCTAssertTrue(jump.waitForExistence(timeout: 10))
    XCTAssertEqual(jump.value as? String, "未开启定时")
    XCTAssertTrue((app.staticTexts["elapsed"].value as? String)?.contains("第二集") == true)
    XCTAssertTrue(app.buttons["lockPlayback"].exists)
    expectSpeed(app, "2×")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testTapEndAuto() throws { try checkTapEnd(automatic: true) }

  @MainActor
  func testRepeatToAutoplay() throws { try checkTapEnd(automatic: true, switchToAuto: true) }

  @MainActor
  func testRepeatKeyboard() throws { try checkTapEnd(automatic: false, repeatFile: true, keyboardLoop: true) }

  @MainActor
  func testRepeatCurrentFile() throws { try checkTapEnd(automatic: false, repeatFile: true) }

  @MainActor
  func testTapEndManual() throws { try checkTapEnd(automatic: false) }

  @MainActor
  func testCancelEpisodeStop() throws { try checkTapEnd(automatic: true, cancelStop: true) }

  @MainActor
  func testSwipeEndAuto() throws { try checkTapEnd(automatic: true, swipe: true) }

  @MainActor
  func testSwipeEndManual() throws { try checkTapEnd(automatic: false, swipe: true) }

  @MainActor
  private func checkTapEnd(automatic: Bool, cancelStop: Bool = false, swipe: Bool = false, repeatFile: Bool = false, switchToAuto: Bool = false, keyboardLoop: Bool = false) throws {
    let rotate = UIDevice.current.userInterfaceIdiom == .phone
    if rotate { XCUIDevice.shared.orientation = .portrait }
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-doubleTapSeconds", "30"])
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    if !play.waitForExistence(timeout: 3) { app.swipeUp() }
    XCTAssertTrue(play.waitForExistence(timeout: 4))
    play.tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    let toggle = app.buttons["streamAutoplay"]
    XCTAssertEqual(toggle.value as? String, "已关闭")
    if automatic {
      let loop = app.buttons["repeatCurrentFile"]
      if switchToAuto {
        XCTAssertTrue(loop.waitForExistence(timeout: 3))
        loop.tap()
        XCTAssertEqual(loop.value as? String, "已开启")
      }
      toggle.tap()
      XCTAssertEqual(toggle.value as? String, "已开启")
      XCTAssertTrue(loop.waitForNonExistence(timeout: 3))
    }
    if cancelStop {
      let jump = app.buttons["timeJump"]
      let timer = app.buttons["sleepTimer"]
      jump.tap()
      timer.tap()
      app.buttons["本集结束时暂停"].tap()
      XCTAssertTrue(jump.waitForExistence(timeout: 3))
      XCTAssertEqual(jump.value as? String, "本集结束时暂停")
      jump.tap()
      timer.tap()
      app.buttons["取消定时"].tap()
      app.buttons["cancelTime"].tap()
      XCTAssertTrue(jump.waitForExistence(timeout: 3))
      XCTAssertEqual(jump.value as? String, "未开启定时")
    }
    if rotate {
      app.buttons["rotateVideo"].tap()
      sleep(1)
      XCTAssertGreaterThan(app.frame.width, app.frame.height)
    }
    let fit = app.buttons["videoFit"]
    let fullscreen = app.buttons["videoFullscreen"]
    XCTAssertEqual(fit.label, "铺满屏幕")
    if !rotate {
      XCTAssertEqual(fullscreen.label, "退出全屏")
      fullscreen.tap()
      XCTAssertEqual(fullscreen.label, "进入全屏")
    }
    fit.tap()
    XCTAssertEqual(fit.label, "原始比例")
    func jumpToEnd() {
      if (repeatFile && !keyboardLoop) || switchToAuto || (swipe && ProcessInfo.processInfo.environment["WWP_TOUCH_FINAL"] == "1") {
        let slider = app.sliders["Current position"].firstMatch
        let start = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
        let end = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: end)
      } else {
        app.typeKey(.rightArrow, modifierFlags: .command)
      }
    }
    if repeatFile {
      let loop = app.buttons["repeatCurrentFile"]
      XCTAssertTrue(loop.waitForExistence(timeout: 4))
      XCTAssertEqual(loop.value as? String, "已关闭")
      loop.tap()
      XCTAssertEqual(loop.value as? String, "已开启")
      sleep(3)
      let before = elapsed.label
      if rotate || keyboardLoop { jumpToEnd() }
      let reset = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label < %@", before), object: elapsed)
      let result = XCTWaiter.wait(for: [reset], timeout: rotate || keyboardLoop ? 6 : 28)
      print("Repeat boundary", before, elapsed.exists ? elapsed.label : "dismissed", app.buttons["reviewNext"].exists)
      XCTAssertEqual(result, .completed)
      let first = elapsed.label
      sleep(2)
      XCTAssertGreaterThan(elapsed.label, first)
      XCTAssertTrue(toggle.exists)
      XCTAssertEqual(loop.value as? String, "已开启")
      print("Repeated file", before, first, elapsed.label)
      loop.tap()
      XCTAssertEqual(loop.value as? String, "已关闭")
    }
    if swipe {
      // Reach the tail while paused, undo, then commit the same jump while playing.
      // The single-swipe cap is 60% of this 24-second fixture.
      let inReach = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= %@", "00:11"), object: elapsed)
      XCTAssertEqual(XCTWaiter.wait(for: [inReach], timeout: 16), .completed)
      let pause = app.buttons["Play/Pause"].firstMatch
      pause.tap()
      XCTAssertTrue(pause.wait(for: \.label, toEqual: "播放", timeout: 3))
      let original = elapsed.label
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.42))
      let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.42))
      start.press(forDuration: 0.08, thenDragTo: end)
      XCTAssertTrue(app.staticTexts["swipeFeedback"].label.contains("片尾"))
      sleep(1)
      print("Swipe end", original, elapsed.label)
      XCTAssertEqual(pause.label, "播放")
      app.buttons["undoPlaybackSwipe"].tap()
      XCTAssertTrue(elapsed.wait(for: \.label, toEqual: original, timeout: 3))
      XCTAssertEqual(pause.label, "播放")
      pause.tap()
      start.press(forDuration: 0.08, thenDragTo: end)
    } else {
      sleep(2)
      jumpToEnd()
    }
    if !automatic {
      let next = app.buttons["reviewNext"]
      XCTAssertTrue(next.waitForExistence(timeout: 6))
      XCTAssertEqual(play.label, "立即播放")
      XCTAssertFalse(app.buttons["restartStream"].exists)
      XCTAssertFalse(elapsed.exists)
      if rotate { XCTAssertLessThan(app.frame.width, app.frame.height) }
      next.tap()
    }
    let second = app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND value CONTAINS %@", "elapsed", "第二集")).firstMatch
    XCTAssertTrue(second.waitForExistence(timeout: 10))
    XCTAssertFalse(toggle.exists)
    XCTAssertEqual(app.buttons["repeatCurrentFile"].value as? String, "已关闭")
    sleep(2)
    XCTAssertNotEqual(second.label, "00:00")
    if rotate { XCTAssertEqual(app.frame.width > app.frame.height, automatic) }
    else { XCTAssertEqual(fullscreen.label, automatic ? "进入全屏" : "退出全屏") }
    XCTAssertEqual(fit.label, automatic ? "原始比例" : "铺满屏幕")
    jumpToEnd()
    XCTAssertTrue(second.waitForNonExistence(timeout: 6))
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    if rotate {
      sleep(1)
      XCTAssertLessThan(app.frame.width, app.frame.height)
    }
    XCTAssertFalse(app.buttons["reviewNext"].exists)
    XCTAssertTrue(app.buttons["restartStream"].waitForNonExistence(timeout: 4))
    XCTAssertEqual(play.label, "立即播放")
    print("Final episode detail", play.label, app.buttons["versions"].label)
    XCTAssertTrue(app.buttons["versions"].label.contains("第二集"))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testSegmentedRateRestore() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    for visit in 1...3 {
      app.buttons["work-test/item"].tap()
      let play = app.buttons["stream"]
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      play.tap()
      let elapsed = app.staticTexts["elapsed"]
      XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
      if visit == 1 {
        app.buttons["Play/Pause"].firstMatch.tap()
        chooseSpeed(app, "4×")
      } else {
        let speed = app.buttons["playbackSpeed"]
        let value = try XCTUnwrap(speed.value as? String)
        XCTAssertTrue(visit == 2 ? ["2×", "4×"].contains(value) : value == "4×", value)
        let before = elapsed.label
        sleep(2)
        let after = elapsed.label
        print("Segmented restore", visit, value, before, after)
        let delta = try XCTUnwrap(Int(after.suffix(2))) - XCTUnwrap(Int(before.suffix(2)))
        XCTAssertEqual(delta, value == "2×" ? 4 : 8, accuracy: 2)
      }
      app.buttons["closeStream"].tap()
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      XCTAssertTrue(play.label.contains("继续观看"), play.label)
      app.navigationBars.buttons.firstMatch.tap()
    }
    logoutFromCatalog(app)
  }

  @MainActor
  func testLimitedRateRestore() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-limitFirstRateRestore"])
    login(app)
    for expected in ["1×", "2×", "4×"] {
      app.buttons["work-test/item"].tap()
      let play = app.buttons["stream"]
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      play.tap()
      let elapsed = app.staticTexts["elapsed"]
      XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
      expectSpeed(app, expected)
      if expected == "1×" { chooseSpeed(app, "4×") }
      let before = elapsed.label
      sleep(2)
      XCTAssertGreaterThan(elapsed.label, before)
      print("Rate restore", expected, before, elapsed.label)
      app.buttons["closeStream"].tap()
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      app.navigationBars.buttons.firstMatch.tap()
    }
    logoutFromCatalog(app)
  }

  @MainActor
  func testReopenPlaybackRate() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-holdPlaybackRate", "2"])
    login(app)
    let film = app.buttons["work-test/item"]
    let play = app.buttons["stream"]
    let clock = app.staticTexts["elapsed"]
    for (visit, expected) in ["1×", "1.5×", "1×"].enumerated() {
      XCTAssertTrue(film.waitForExistence(timeout: 6))
      film.tap()
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      play.tap()
      XCTAssertTrue(clock.waitForExistence(timeout: 12))
      expectSpeed(app, expected)
      print("Reopen speed", expected, clock.label)
      if expected == "1.5×" {
        app.buttons["playbackSpeed"].tap()
        app.buttons["正常速度"].tap()
        expectSpeed(app, "1×")
      } else if visit == 0 {
        chooseSpeed(app, "1.5×")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.44)).press(forDuration: 2)
        expectSpeed(app, "1.5×")
      }
      app.buttons["closeStream"].tap()
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      app.navigationBars.buttons.firstMatch.tap()
    }
    logoutFromCatalog(app)
  }

  @MainActor
  private func checkPQSteps(_ preview: XCUIElement) throws {
    guard ProcessInfo.processInfo.environment["WWP_PQ_STEPS"] == "1" else { return }
    // prepare_hevc_pq.py scrolls eight equal-width bands. Sample their
    // quantiles so the check is independent of the exact captured frame.
    let shot = preview.screenshot()
    let attachment = XCTAttachment(screenshot: shot)
    attachment.name = "PQ preview"
    attachment.lifetime = .keepAlways
    add(attachment)
    let image = try XCTUnwrap(shot.image.cgImage)
    let row = try XCTUnwrap(image.cropping(to: CGRect(x: 0, y: image.height / 2 - 2,
      width: image.width, height: 4)))
    let context = try XCTUnwrap(CGContext(data: nil, width: 160, height: 1, bitsPerComponent: 8,
      bytesPerRow: 160, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
    context.draw(row, in: CGRect(x: 0, y: 0, width: 160, height: 1))
    let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
    let sorted = UnsafeBufferPointer(start: pixels, count: 160).sorted()
    let levels = (0..<8).map { Int(sorted[10 + 20 * $0]) }
    print("PQ preview levels", levels)
    XCTAssertGreaterThan(levels[6] - levels[5], 3)
    XCTAssertGreaterThan(levels[7] - levels[6], 3)
  }

  @MainActor
  func testStreamFrame() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let camera = app.buttons["captureFrame"]
    XCTAssertTrue(camera.waitForExistence(timeout: 12))
    sleep(2)
    let elapsed = app.staticTexts["elapsed"]
    let before = elapsed.label
    camera.tap()
    XCTAssertTrue(app.buttons["shareFrame"].waitForExistence(timeout: 6))
    let frame = app.staticTexts["frameTime"]
    let captured = frame.label
    if ProcessInfo.processInfo.environment["WWP_HEVC_SAMPLE"] != nil {
      XCTAssertEqual(frame.value as? String, "3840x2160")
      print("Initial HEVC frame", captured, frame.value as? String ?? "")
      let preview = app.images["decodedPreview"]
      XCTAssertTrue(preview.exists)
      print("Decoded color space", preview.value as? String ?? "unknown")
      if ProcessInfo.processInfo.environment["WWP_REQUIRE_PQ"] == "1" {
        XCTAssertTrue((preview.value as? String)?.contains("PQ") == true)
        try checkPQSteps(preview)
      }
    }
    XCTAssertGreaterThanOrEqual(captured, before)
    sleep(2)
    XCTAssertEqual(frame.label, captured)
    app.buttons["closeFrame"].tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 3))
    XCTAssertGreaterThan(elapsed.label, captured)
    print("Online frame", before, captured, elapsed.label)
    XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "暂停")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    if ProcessInfo.processInfo.environment["WWP_HEVC_SAMPLE"] != nil {
      let resume = app.buttons["stream"]
      XCTAssertTrue(resume.label.contains("继续"), resume.label)
      let saved = String(resume.label.suffix(5))
      XCTAssertGreaterThan(saved, captured)
      resume.tap()
      XCTAssertTrue(camera.waitForExistence(timeout: 12))
      XCTAssertTrue(elapsed.waitForExistence(timeout: 5))
      let resumed = elapsed.label
      print("HEVC position", saved, resumed)
      XCTAssertGreaterThanOrEqual(resumed, saved)
      XCTAssertLessThanOrEqual(try XCTUnwrap(Int(resumed.suffix(2))), try XCTUnwrap(Int(saved.suffix(2))) + 4)
      sleep(2)
      camera.tap()
      XCTAssertTrue(app.buttons["shareFrame"].waitForExistence(timeout: 6))
      XCTAssertEqual(frame.value as? String, "3840x2160")
      XCTAssertGreaterThan(frame.label, resumed)
      if ProcessInfo.processInfo.environment["WWP_REQUIRE_PQ"] == "1" {
        XCTAssertTrue((app.images["decodedPreview"].value as? String)?.contains("PQ") == true)
        try checkPQSteps(app.images["decodedPreview"])
      }
      print("Resumed HEVC frame", frame.label, frame.value as? String ?? "")
      app.buttons["closeFrame"].tap()
      app.buttons["closeStream"].tap()
      XCTAssertTrue(resume.waitForExistence(timeout: 4))
    }
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  private func checkNotice(_ app: XCUIApplication, _ label: String) {
    // XCTest's one-second polling can miss the 1.5-second HUD.
    let notice = app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND label == %@", "tapNotice", label)).firstMatch
    let deadline = ContinuousClock.now + .milliseconds(1200)
    while !notice.exists {
      if ContinuousClock.now >= deadline {
        print("Missing notice", app.staticTexts["tapNotice"].firstMatch.exists, app.buttons["closeStream"].exists)
        add(XCTAttachment(screenshot: XCUIScreen.main.screenshot()))
        XCTFail("Missing " + label)
        return
      }
      Thread.sleep(forTimeInterval: 0.05)
    }
  }

  @MainActor
  func testPictureTaps() throws {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-doubleTapSeconds", "30", "-emailOnlyFixture"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    let close = app.buttons["closeStream"]
    let toggle = app.buttons["Play/Pause"].firstMatch
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    func elapsedSeconds() throws -> Int {
      try clock.label.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
    }
    func point(_ x: Double, _ y: Double = 0.42) -> XCUICoordinate {
      app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }
    func check(_ x: Double, _ label: String, y: Double = 0.42) {
      point(x, y).doubleTap()
      checkNotice(app, label)
    }
    for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
      XCUIDevice.shared.orientation = orientation
      sleep(2)
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = orientation.isPortrait ? "Portrait" : "Landscape"
      shot.lifetime = .keepAlways
      add(shot)
      XCTAssertTrue(close.isHittable)
      let speed = app.buttons["playbackSpeed"]
      print("Speed target", speed.frame, speed.isHittable, speed.isEnabled)
      speed.tap()
      let dismiss = app.buttons["关闭倍速面板"].firstMatch
      XCTAssertTrue(dismiss.waitForExistence(timeout: 3))
      dismiss.tap()
      XCTAssertTrue(dismiss.waitForNonExistence(timeout: 3))
      toggle.tap()
      XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 2))
      toggle.tap()
      XCTAssertTrue(toggle.wait(for: \.label, toEqual: "暂停", timeout: 2))
      let fit = app.buttons["videoFit"]
      let initial = fit.label
      fit.tap()
      XCTAssertTrue(fit.wait(for: \.label, toEqual: initial == "原始比例" ? "铺满屏幕" : "原始比例", timeout: 2))
      fit.tap()
      XCTAssertTrue(fit.wait(for: \.label, toEqual: initial, timeout: 2))
      for x in [0.18, 0.5, 0.82] {
        check(x, "已暂停")
        XCTAssertEqual(toggle.label, "播放")
        let value = clock.label
        sleep(1)
        XCTAssertEqual(clock.label, value)
        check(x, "继续播放")
        XCTAssertEqual(toggle.label, "暂停")
      }
      // Check each edge separately: opposite accidental seeks must not cancel each other.
      for (x, y) in [(0.98, 0.29), (0.02, 0.29), (0.02, 0.71), (0.98, 0.71)] {
        let before = try elapsedSeconds()
        let started = ProcessInfo.processInfo.systemUptime
        point(0.5).tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 3))
        check(x, "已暂停", y: y)
        XCTAssertFalse(close.exists)
        sleep(2)
        XCTAssertFalse(close.exists)
        check(x, "继续播放", y: y)
        XCTAssertFalse(close.exists)
        point(0.5).tap()
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        XCTAssertEqual(toggle.label, "暂停")
        let after = try elapsedSeconds()
        let wall = ProcessInfo.processInfo.systemUptime - started
        print("Hidden edge", x, y, before, after, wall)
        XCTAssertGreaterThanOrEqual(after, before)
        XCTAssertLessThanOrEqual(Double(after - before), wall + 1)
      }
    }
    point(0.23).press(forDuration: 0.08, thenDragTo: point(0.80))
    XCTAssertTrue(app.staticTexts["swipeFeedback"].label.contains("快进"))
    close.tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testPausedJumpCancellation() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-doubleTapSeconds", "15"])
    login(app)
    app.buttons["work-test/item"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    sleep(2)
    app.typeKey(.space, modifierFlags: [])
    XCTAssertEqual(app.staticTexts["tapNotice"].label, "已暂停")
    let pausedPosition = clock.label
    app.typeKey("j", modifierFlags: .command)
    let field = app.textFields["timeInput"]
    XCTAssertTrue(field.waitForExistence(timeout: 4))
    field.tap()
    field.typeText("15")
    app.buttons["cancelTime"].tap()
    XCTAssertTrue(field.waitForNonExistence(timeout: 4))
    let toggle = app.buttons["Play/Pause"].firstMatch
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 3))
    sleep(1)
    XCTAssertEqual(clock.label, pausedPosition)
    toggle.tap()
    sleep(2)
    XCTAssertGreaterThan(clock.label, pausedPosition)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testPlaybackLetterKeys() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-doubleTapSeconds", "15"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    sleep(2)
    app.typeKey("k", modifierFlags: [])
    XCTAssertEqual(app.staticTexts["tapNotice"].label, "已暂停")
    app.typeKey("j", modifierFlags: [])
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:00", timeout: 3))
    app.typeKey("l", modifierFlags: [])
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:15", timeout: 3))
    app.buttons["lockPlayback"].tap()
    let unlock = app.buttons["unlockPlayback"]
    XCTAssertTrue(unlock.waitForExistence(timeout: 3))
    for key in ["j", "k"] { app.typeKey(key, modifierFlags: []) }
    sleep(1)
    unlock.tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:15", timeout: 3))
    XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "播放")
    app.typeKey("k", modifierFlags: [])
    sleep(2)
    XCTAssertGreaterThan(clock.label, "00:15")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testPlaybackKeys() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-doubleTapSeconds", "15"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    sleep(2)
    app.typeKey(.space, modifierFlags: [])
    XCTAssertEqual(app.staticTexts["tapNotice"].label, "已暂停")
    app.typeKey(.leftArrow, modifierFlags: .command)
    let notice = app.staticTexts["tapNotice"]
    print("Keyboard rewind", clock.label, notice.exists ? notice.label : "no notice")
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:00", timeout: 3))
    app.typeKey(.rightArrow, modifierFlags: .command)
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:15", timeout: 3))
    verifyPlaybackKeyLock(app)
    if UIDevice.current.userInterfaceIdiom == .pad {
      let close = app.buttons["关闭倍速面板"]
      app.buttons["playbackSpeed"].tap()
      XCTAssertTrue(close.waitForExistence(timeout: 3))
      for id in ["Play/Pause", "lockPlayback", "rotateVideo", "closeStream", "playbackSpeed"] {
        XCTAssertFalse(app.buttons[id].firstMatch.exists, id)
      }
      app.typeKey(.rightArrow, modifierFlags: .command)
      app.typeKey(.space, modifierFlags: [])
      app.typeKey("j", modifierFlags: .command)
      XCTAssertFalse(app.textFields["timeInput"].exists)
      XCTAssertTrue(close.exists)
      app.typeKey(".", modifierFlags: .command)
      XCTAssertTrue(close.waitForNonExistence(timeout: 3))
      print("After speed panel shortcuts", clock.label, app.buttons["Play/Pause"].firstMatch.label)
      XCTAssertEqual(clock.label, "00:15")
      XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "播放")
    }
    app.typeKey("j", modifierFlags: .command)
    let field = app.textFields["timeInput"]
    XCTAssertTrue(field.waitForExistence(timeout: 4))
    field.tap()
    field.typeText("12")
    field.typeKey(.leftArrow, modifierFlags: [])
    field.typeText("3")
    XCTAssertEqual(field.value as? String, "132")
    field.typeKey(.leftArrow, modifierFlags: .command)
    field.typeText("4")
    XCTAssertEqual(field.value as? String, "4132")
    app.buttons["cancelTime"].tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:15", timeout: 3))
    app.typeKey(.space, modifierFlags: [])
    // Keyboard animations can outlast the transient notice. Verify playback itself.
    XCTAssertTrue(app.buttons["Play/Pause"].firstMatch.wait(for: \.label, toEqual: "暂停", timeout: 3))
    sleep(2)
    XCTAssertGreaterThan(clock.label, "00:15")
    print("Resumed via keyboard", clock.label)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testDoubleTapRate() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    try verifyDoubleTapRate(app)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testDoubleTapVideo() throws {
    try verifyHiddenVideoControls(automatic: false)
  }

  @MainActor
  private func verifyTabletEdges(_ app: XCUIApplication, point: (Double, Double) -> XCUICoordinate) throws {
    let toggle = app.buttons["Play/Pause"].firstMatch
    let clock = app.staticTexts["elapsed"]
    let before = clock.label
    let left = point(0.04, 0.38)
    let right = point(0.96, 0.38)
    let center = point(0.50, 0.48)
    center.tap()
    XCTAssertTrue(toggle.waitForNonExistence(timeout: 3))
    for (from, to, action) in [(left, right, "快进"), (right, left, "后退")] {
      from.press(forDuration: 0.08, thenDragTo: to)
      let hud = app.staticTexts["swipeFeedback"]
      XCTAssertTrue(hud.waitForExistence(timeout: 1))
      print("Tablet edge swipe", hud.label)
      XCTAssertTrue(hud.label.hasPrefix(action + " 36 分钟"), hud.label)
      XCTAssertFalse(toggle.exists)
    }
    for (side, action) in [(right, "继续播放"), (left, "已暂停")] {
      side.doubleTap()
      let notice = app.staticTexts["tapNotice"]
      XCTAssertTrue(notice.waitForExistence(timeout: 1))
      print("Tablet edge tap", notice.label)
      XCTAssertEqual(notice.label, action)
      XCTAssertFalse(toggle.exists)
    }
    center.tap()
    XCTAssertTrue(toggle.waitForExistence(timeout: 3))
    XCTAssertGreaterThanOrEqual(clock.label, before)
    XCTAssertEqual(toggle.label, "播放")
  }

  @MainActor
  func testRotatedTabletGestures() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
    XCUIDevice.shared.orientation = .portrait
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-doubleTapSeconds", "5"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    let toggle = app.buttons["Play/Pause"].firstMatch
    toggle.tap()
    let rotate = app.buttons["rotateVideo"]
    rotate.tap()
    XCTAssertTrue(rotate.wait(for: \.label, toEqual: "切到竖屏", timeout: 3))
    XCTAssertEqual(toggle.label, "播放")
    let start = clock.label
    // The tablet remains portrait while the player rotates 90 degrees clockwise.
    func point(_ x: Double, _ y: Double) -> XCUICoordinate {
      app.coordinate(withNormalizedOffset: CGVector(dx: 1 - y, dy: x))
    }
    func swipe(_ x: Double, _ y: Double, _ endX: Double, _ endY: Double, _ action: String) {
      point(x, y).press(forDuration: 0.08, thenDragTo: point(endX, endY))
      let text = app.staticTexts["swipeFeedback"].label
      print("Rotated swipe", text, clock.label)
      XCTAssertTrue(text.contains(action), text)
    }
    try verifyTabletEdges(app, point: point)
    let edgePosition = clock.label
    swipe(0.25, 0.35, 0.25, 0.6, "亮度")
    swipe(0.75, 0.35, 0.75, 0.6, "系统音量")
    XCTAssertEqual(clock.label, edgePosition)
    swipe(0.32, 0.45, 0.64, 0.45, "快进")
    let advanced = clock.label
    XCTAssertGreaterThan(advanced, start)
    swipe(0.64, 0.45, 0.47, 0.45, "后退")
    let returned = clock.label
    XCTAssertLessThan(returned, advanced)
    point(0.75, 0.4).doubleTap()
    XCTAssertEqual(app.staticTexts["tapNotice"].label, "继续播放")
    point(0.25, 0.4).doubleTap()
    XCTAssertEqual(app.staticTexts["tapNotice"].label, "已暂停")
    XCTAssertEqual(toggle.label, "播放")
    let bar = app.sliders["Current position"].firstMatch
    XCTAssertGreaterThan(bar.frame.height, bar.frame.width)
    func scrub(_ from: Double, _ to: Double) throws {
      let begin = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
      let end = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to))
      begin.press(forDuration: 0.08, thenDragTo: end)
      let values = clock.label.split(separator: ":").compactMap { Int($0) }
      XCTAssertEqual(values.count, 2)
      let seconds = values.reduce(0) { $0 * 60 + $1 }
      print("Rotated bar", to, clock.label)
      XCTAssertEqual(Double(seconds), 3624 * to, accuracy: 8)
      XCTAssertEqual(toggle.label, "播放")
    }
    try scrub(0.05, 0.50)
    try scrub(0.50, 0.25)
    app.buttons["playbackSpeed"].tap()
    let rate = app.buttons["1.5×"].firstMatch
    XCTAssertTrue(rate.waitForExistence(timeout: 3))
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.lifetime = .keepAlways
    add(shot)
    XCTAssertGreaterThan(rate.frame.midY, app.buttons["1.25×"].firstMatch.frame.midY)
    rate.tap()
    expectSpeed(app, "1.5×")
    XCTAssertEqual(toggle.label, "播放")
    app.buttons["timeJump"].tap()
    let one = app.buttons["timeKey1"]
    XCTAssertTrue(one.waitForExistence(timeout: 4))
    XCTAssertGreaterThan(app.buttons["timeKey2"].frame.midY, one.frame.midY)
    for digit in ["1", ":", "3", "1", "退格", "0"] { app.buttons["timeKey" + digit].tap() }
    XCTAssertEqual(app.staticTexts["jumpPreview"].label, "将跳到 01:30")
    let keypad = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    keypad.lifetime = .keepAlways
    add(keypad)
    app.buttons["submitTime"].tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "01:30", timeout: 4))
    XCTAssertEqual(toggle.label, "播放")
    toggle.tap()
    app.buttons["timeJump"].tap()
    app.buttons["cancelTime"].tap()
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "暂停", timeout: 4))
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testTabletWindowGestures() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-doubleTapSeconds", "5", "-swipeLimitMinutes", "36", "-emailOnlyFixture"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    let route = app.descendants(matching: .any)["videoRoutePicker"]
    XCTAssertTrue(route.exists, "fullscreen")
    let screen = app.buttons["videoFullscreen"]
    let toggle = app.buttons["Play/Pause"].firstMatch
    toggle.tap()
    let rotate = app.buttons["rotateVideo"]
    let slider = app.sliders["Current position"].firstMatch
    func checkHiddenBars(_ layout: String, rotated: Bool = false, surface: CGRect? = nil) {
      let box = surface ?? app.frame
      let height = rotated ? box.width : box.height
      let origin = app.coordinate(withNormalizedOffset: .zero)
      func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        let dx = rotated ? box.maxX - y : box.minX + box.width * x
        let dy = rotated ? box.minY + box.height * x : box.minY + y
        return origin.withOffset(CGVector(dx: dx - app.frame.minX, dy: dy - app.frame.minY))
      }
      let before = clock.label
      point(0.5, height / 2).tap()
      XCTAssertTrue(toggle.waitForNonExistence(timeout: 3))
      for (y, forward) in [(CGFloat(51), true), (height - 52, false)] {
        point(forward ? 0.04 : 0.96, y).press(forDuration: 0.08, thenDragTo: point(forward ? 0.96 : 0.04, y))
        let feedback = app.staticTexts["swipeFeedback"]
        XCTAssertTrue(feedback.waitForExistence(timeout: 1))
        let message = feedback.label
        print("Hidden bars", layout, y, message)
        XCTAssertTrue(message.hasPrefix(forward ? "快进 36 分钟" : "后退 36 分钟"), message)
        XCTAssertFalse(toggle.exists)
      }
      // Use the displayed video axes, including when only the player rotates.
      for (x, label) in [(CGFloat(0.25), "亮度"), (0.75, "系统音量")] {
        var lower = 0
        for down in [true, false] {
          let y = down ? 51 : height - 52
          let end = y + (down ? 1 : -1) * height * 0.26
          point(x, y).press(forDuration: 0.08, thenDragTo: point(x, end))
          let feedback = app.staticTexts["swipeFeedback"]
          XCTAssertTrue(feedback.waitForExistence(timeout: 1))
          let message = feedback.label
          print("Hidden tablet level", layout, down ? "down" : "up", message)
          XCTAssertTrue(message.hasPrefix(label), message)
          guard let value = Int(message.filter(\.isNumber)) else {
            XCTFail(message)
            return
          }
          if down { lower = value } else { XCTAssertGreaterThan(value, lower) }
          XCTAssertFalse(toggle.exists)
        }
      }
      point(0.5, height / 2).tap()
      XCTAssertTrue(toggle.waitForExistence(timeout: 3))
      XCTAssertEqual(clock.label, before)
      XCTAssertEqual(toggle.label, "播放")
    }
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 3))
    checkHiddenBars("portrait")
    rotate.tap()
    XCTAssertTrue(rotate.wait(for: \.label, toEqual: "切到竖屏", timeout: 3))
    XCTAssertGreaterThan(slider.frame.height, slider.frame.width)
    XCTAssertTrue(route.exists, "rotated")
    checkHiddenBars("manual", rotated: true)
    XCUIDevice.shared.orientation = .landscapeLeft
    sleep(1)
    XCTAssertGreaterThan(app.frame.width, app.frame.height)
    XCTAssertGreaterThan(slider.frame.width, slider.frame.height)
    checkHiddenBars("landscape")
    XCUIDevice.shared.orientation = .portrait
    XCTAssertTrue(rotate.wait(for: \.label, toEqual: "切到横屏", timeout: 3))
    rotate.tap()
    XCTAssertTrue(rotate.wait(for: \.label, toEqual: "切到竖屏", timeout: 3))
    screen.tap()
    XCTAssertTrue(rotate.waitForNonExistence(timeout: 3))
    XCTAssertGreaterThan(slider.frame.width, slider.frame.height)
    XCTAssertEqual(screen.label, "进入全屏")
    // Wait for the window transition and the periodic transport label refresh.
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 3))
    sleep(1)
    XCTAssertTrue(route.exists, "windowed")
    let paused = clock.label
    let hud = app.staticTexts["swipeFeedback"]
    let undo = app.buttons["undoPlaybackSwipe"]
    let surface = app.descendants(matching: .any)["tabletVideo"].firstMatch.frame
    print("Window bounds", surface, app.frame)
    checkHiddenBars("window", surface: surface)
    let top = surface.minY - 8
    let bottom = surface.maxY + 8
    let middle = surface.midY
    XCTAssertGreaterThan(top, 80)
    XCTAssertLessThan(bottom, app.frame.height - 80)
    let origin = app.coordinate(withNormalizedOffset: .zero)
    func drag(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat) {
      let start = origin.withOffset(CGVector(dx: app.frame.width * x, dy: y))
      start.press(forDuration: 0.08, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)))
    }
    let close = app.buttons["closeStream"]
    print("Window controls", close.frame, screen.frame, toggle.frame)
    for (button, y) in [(toggle, bottom), (screen, top), (close, top)] {
      origin.withOffset(CGVector(dx: button.frame.midX, dy: y)).tap()
      XCTAssertTrue(close.exists)
      XCTAssertEqual(screen.label, "进入全屏")
      XCTAssertEqual(toggle.label, "播放")
    }
    for x in [surface.minX - 8, surface.maxX + 8] {
      origin.withOffset(CGVector(dx: x, dy: middle)).doubleTap()
      XCTAssertFalse(app.staticTexts["tapNotice"].exists)
      XCTAssertEqual(clock.label, paused)
    }
    // Cross each edge without lifting the finger.
    for side in [CGFloat(0.28), 0.72] {
      for y in [top, bottom] {
        drag(side, y, 0, middle - y)
        XCTAssertFalse(hud.exists)
        XCTAssertEqual(clock.label, paused)
      }
    }
    for y in [top, bottom] {
      drag(0.28, y, app.frame.width * 0.4, 0)
      XCTAssertFalse(undo.exists)
      XCTAssertEqual(clock.label, paused)
    }
    for (side, label) in [(CGFloat(0.28), "亮度"), (0.72, "音量")] {
      drag(side, middle, 0, 70)
      XCTAssertTrue(hud.waitForExistence(timeout: 2))
      XCTAssertTrue(hud.label.contains(label), hud.label)
      print("Window gesture", hud.label)
    }
    drag(0.28, middle, app.frame.width * 0.3, 0)
    XCTAssertTrue(undo.waitForExistence(timeout: 2))
    XCTAssertNotEqual(clock.label, paused)
    undo.tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: paused, timeout: 3))
    // Use the visible window as the ruler, even after a manual rotation.
    func seconds(_ time: String) throws -> Int {
      try time.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
    }
    let initialSeconds = try seconds(paused)
    for (fraction, expected) in [(CGFloat(0.50), 661), (0.88, 2160)] {
      let distance = surface.width * fraction
      drag((surface.midX - distance / 2) / app.frame.width, middle, distance, 0)
      let landed = try seconds(clock.label) - initialSeconds
      print("Window swipe", fraction, hud.label, landed)
      XCTAssertEqual(landed, expected, accuracy: fraction == 0.5 ? 5 : 0)
      XCTAssertEqual(toggle.label, "播放")
      undo.tap()
      XCTAssertTrue(clock.wait(for: \.label, toEqual: paused, timeout: 3))
    }
    // Test both taps on the same side so opposite keyboard jumps cannot cancel out.
    for x in [CGFloat(0.12), 0.50, 0.88] {
      let point = origin.withOffset(CGVector(dx: surface.minX + surface.width * x, dy: middle))
      let before = try seconds(clock.label)
      let started = ContinuousClock.now
      point.doubleTap()
      checkNotice(app, "继续播放")
      XCTAssertTrue(toggle.wait(for: \.label, toEqual: "暂停", timeout: 2))
      point.doubleTap()
      checkNotice(app, "已暂停")
      XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 2))
      let elapsed = Int(started.duration(to: .now).components.seconds)
      let delta = try seconds(clock.label) - before
      print("Window double tap", x, delta, elapsed)
      XCTAssertTrue((0...(elapsed + 1)).contains(delta))
      XCTAssertFalse(undo.exists)
    }
    try verifyTabletEdges(app) { x, y in
      origin.withOffset(CGVector(dx: surface.minX + surface.width * x, dy: surface.minY + surface.height * y))
    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testTabletSpeedDismissal() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
    XCUIDevice.shared.orientation = .portrait
    let app = try launchFixture()
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    let toggle = app.buttons["Play/Pause"].firstMatch
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    toggle.tap()
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 3))
    let paused = clock.label
    let rotate = app.buttons["rotateVideo"]
    for rotated in [false, true] {
      if rotated { rotate.tap() }
      let orientation = rotated ? "切到竖屏" : "切到横屏"
      XCTAssertTrue(rotate.wait(for: \.label, toEqual: orientation, timeout: 3))
      for id in ["lockPlayback", "rotateVideo", "skip", "closeStream"] {
        let target = app.buttons[id].frame
        app.buttons["playbackSpeed"].tap()
        let close = app.buttons["关闭倍速面板"]
        XCTAssertTrue(close.waitForExistence(timeout: 2))
        app.coordinate(withNormalizedOffset: .zero)
          .withOffset(CGVector(dx: target.midX, dy: target.midY)).tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 2), id)
        XCTAssertFalse(app.buttons["unlockPlayback"].exists, id)
        XCTAssertEqual(rotate.label, orientation, id)
        XCTAssertEqual(clock.label, paused, id)
        print("Dismissed over", id, orientation, paused)
      }
    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testTabletWindowSpeed() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    let screen = app.buttons["videoFullscreen"]
    let slider = app.sliders["Current position"].firstMatch
    let toggle = app.buttons["Play/Pause"].firstMatch
    let fit = app.buttons["videoFit"]
    func verifyRate() throws {
      expectSpeed(app, "2×")
      func seconds() throws -> Int {
        let parts = clock.label.split(separator: ":").compactMap { Int($0) }
        return try XCTUnwrap(parts.first) * 60 + XCTUnwrap(parts.last)
      }
      let start = try seconds()
      sleep(3)
      let advance = try seconds() - start
      print("Tablet playback", screen.label, start, advance)
      XCTAssertTrue((5...8).contains(advance))
    }
    chooseSpeed(app, "2×")
    let fullHeight = slider.frame.midY - screen.frame.midY
    screen.tap()
    XCTAssertEqual(screen.label, "进入全屏")
    XCTAssertLessThan(slider.frame.midY - screen.frame.midY, fullHeight * 0.8)
    try verifyRate()
    toggle.tap()
    sleep(1)
    let paused = clock.label
    XCUIDevice.shared.orientation = .landscapeLeft
    XCTAssertGreaterThan(app.frame.width, app.frame.height)
    XCTAssertEqual(screen.label, "进入全屏")
    fit.tap()
    XCTAssertEqual(fit.label, "原始比例")
    let windowHeight = slider.frame.midY - screen.frame.midY
    screen.tap()
    XCTAssertEqual(screen.label, "退出全屏")
    XCTAssertGreaterThan(slider.frame.midY - screen.frame.midY, windowHeight + 20)
    XCTAssertEqual(fit.label, "原始比例")
    XCTAssertEqual(clock.label, paused)
    app.buttons["playbackSpeed"].tap()
    let closePanel = app.buttons["关闭倍速面板"]
    XCTAssertTrue(closePanel.waitForExistence(timeout: 3))
    XCTAssertTrue(app.buttons["2×"].isSelected)
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "Fullscreen rates after window"
    shot.lifetime = .keepAlways
    add(shot)
    closePanel.tap()
    XCTAssertTrue(closePanel.waitForNonExistence(timeout: 3))
    XCTAssertEqual(clock.label, paused)
    toggle.tap()
    try verifyRate()
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testDockDisconnect() throws { try verifyDockAudio(disconnect: true) }

  @MainActor
  func testDockInterruption() throws { try verifyDockAudio(disconnect: false) }

  @MainActor
  func testLargeDockInterruption() throws { try verifyDockAudio(disconnect: false, large: true) }

  @MainActor
  private func verifyDockAudio(disconnect: Bool, large: Bool = false) throws {
    let reason = disconnect ? "音频设备已断开" : "音频中断，已暂停"
    let size = large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : []
    let app = try launchEmailViewer(arguments: [disconnect ? "-disconnectInDock" : "-interruptInDock"] + size)
    let work = app.buttons["work-test/item"]
    if large && work.frame.midY >= app.buttons["tab-search"].frame.minY { app.swipeUp() }
    work.tap()
    app.buttons["stream"].tap()
    let minimize = app.buttons["minimizeStream"]
    XCTAssertTrue(minimize.waitForExistence(timeout: 14))
    sleep(2)
    minimize.tap()
    let mini = app.buttons["expandStream"]
    let toggle = app.buttons["miniToggle"]
    let prompt = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", reason), object: mini)
    XCTAssertEqual(XCTWaiter.wait(for: [prompt], timeout: 6), .completed)
    XCTAssertEqual(toggle.label, "播放")
    XCTAssertFalse(app.buttons["miniRewind"].exists)
    let saved = mini.label
    app.buttons["tab-profile"].tap()
    sleep(3)
    XCTAssertEqual(mini.label, saved)
    if large {
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = "Dock audio alert"
      shot.lifetime = .keepAlways
      add(shot)
      for button in [mini, toggle, app.buttons["miniClose"], app.buttons["tab-playing"]] {
        XCTAssertTrue(button.isHittable)
        XCTAssertTrue(app.frame.contains(button.frame))
      }
    }
    print("Audio paused in dock", saved)
    toggle.tap()
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "暂停", timeout: 4))
    sleep(2)
    XCTAssertFalse(mini.label.contains(reason))
    XCTAssertTrue(app.buttons["miniRewind"].waitForExistence(timeout: 4))
    app.buttons["tab-playing"].tap()
    let clock = app.staticTexts["elapsed"]
    if large {
      let slider = app.sliders["Current position"]
      XCTAssertTrue(slider.waitForExistence(timeout: 5))
      XCTAssertGreaterThan(try XCTUnwrap(slider.value as? String), String(saved.suffix(5)))
    } else {
      XCTAssertTrue(clock.waitForExistence(timeout: 5))
      XCTAssertGreaterThan(clock.label, String(saved.suffix(5)))
    }
    XCTAssertFalse(app.buttons["resumeAudio"].exists)
    app.buttons["closeStream"].tap()
    if large { app.swipeUp() }
    app.buttons["profileLogout"].tap()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testDockBackground() throws {
    let app = try launchEmailViewer()
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let minimize = app.buttons["minimizeStream"]
    let clock = app.staticTexts["elapsed"]
    let toggle = app.buttons["miniToggle"]
    let center = app.buttons["tab-playing"]
    XCTAssertTrue(minimize.waitForExistence(timeout: 15))
    sleep(2)
    minimize.tap()
    app.buttons["tab-profile"].tap()
    func backgroundAndReturn() throws {
      let before = app.buttons["expandStream"].label
      let start = try XCTUnwrap(Int(before.suffix(2)))
      XCUIDevice.shared.press(.home)
      XCTAssertTrue(app.wait(for: .runningBackground, timeout: 4) || app.state == .runningBackgroundSuspended)
      sleep(5)
      app.activate()
      XCTAssertTrue(toggle.waitForExistence(timeout: 6))
      XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 3))
      XCTAssertTrue(app.buttons["profileHistory"].exists)
      center.tap()
      XCTAssertTrue(clock.waitForExistence(timeout: 4))
      let saved = clock.label
      sleep(2)
      XCTAssertEqual(clock.label, saved)
      XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "播放")
      let stopped = try XCTUnwrap(Int(saved.suffix(2)))
      XCTAssertTrue((start...start + 2).contains(stopped), before + " → " + saved)
      print("Dock returned paused", before, saved)
    }
    sleep(2)
    XCTAssertEqual(toggle.label, "暂停")
    try backgroundAndReturn()
    let first = clock.label
    minimize.tap()
    toggle.tap()
    sleep(3)
    toggle.tap()
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 3))
    let original = app.buttons["expandStream"].label
    try backgroundAndReturn()
    XCTAssertTrue(original.contains(clock.label), original)
    XCTAssertGreaterThan(clock.label, first)
    app.buttons["Play/Pause"].firstMatch.tap()
    let resumed = clock.label
    sleep(2)
    XCTAssertGreaterThan(clock.label, resumed)
    app.buttons["closeStream"].tap()
    app.buttons["profileLogout"].tap()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testDockLevels() throws {
    XCUIDevice.shared.orientation = .portrait
    let app = try launchEmailViewer(arguments: ["-lateVolumeEcho"])
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    func drag(_ x: Double, _ from: Double, _ to: Double) throws -> Int {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: from))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: to)))
      let label = app.staticTexts["swipeFeedback"].label
      XCTAssertTrue(label.contains(x < 0.5 ? "亮度" : "音量"), label)
      return try XCTUnwrap(Int(label.filter { $0.isNumber }))
    }
    XCTAssertEqual(try drag(0.25, 0.85, 0.15), 100)
    let volume = try drag(0.74, 0.3, 0.5)
    let start = clock.label
    app.buttons["minimizeStream"].tap()
    XCTAssertTrue(app.buttons["expandStream"].waitForExistence(timeout: 4))
    XCTAssertFalse(app.buttons["undoPlaybackVolume"].exists || app.buttons["restorePlaybackBrightness"].exists)
    app.buttons["tab-profile"].tap()
    sleep(2)
    app.buttons["tab-playing"].tap()
    XCTAssertTrue(clock.waitForExistence(timeout: 4))
    XCTAssertGreaterThan(clock.label, start)
    let light = try drag(0.25, 0.3, 0.5)
    XCTAssertEqual(light, volume, accuracy: 3)
    let lower = try drag(0.74, 0.3, 0.5)
    XCTAssertEqual(lower, 2 * volume - 100, accuracy: 4)
    print("Dock brightness and volume", light, volume, lower)
    app.buttons["closeStream"].tap()
    app.buttons["profileLogout"].tap()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testDockRewindExternalSeek() throws {
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    if tablet { XCUIDevice.shared.orientation = .landscapeLeft }
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = try launchEmailViewer(arguments: ["-externalSeekAfterRewind"])
    app.buttons["work-test/item"].tap()
    let stream = app.buttons["stream"]
    XCTAssertTrue(stream.waitForExistence(timeout: 5))
    if tablet { XCTAssertGreaterThan(app.frame.width, app.frame.height) }
    stream.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    sleep(4)
    app.buttons["Play/Pause"].firstMatch.tap()
    app.buttons["minimizeStream"].tap()
    let rewind = app.buttons["miniRewind"]
    XCTAssertTrue(rewind.waitForExistence(timeout: 4))
    rewind.tap()
    let undo = app.buttons["miniUndoRewind"]
    XCTAssertTrue(undo.waitForExistence(timeout: 1.5))
    let mini = app.buttons["expandStream"]
    XCTAssertTrue(mini.wait(for: \.label, toEqual: mini.label.components(separatedBy: "、").dropLast().joined(separator: "、") + "、00:18", timeout: 3))
    XCTAssertFalse(undo.exists)
    app.buttons["tab-playing"].tap()
    XCTAssertTrue(clock.waitForExistence(timeout: 4))
    XCTAssertEqual(clock.label, "00:18")
    XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "播放")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(stream.waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testDockRewind() throws {
    defer { XCUIDevice.shared.orientation = .portrait }
    XCUIDevice.shared.orientation = .portrait
    let app = try launchEmailViewer()
    app.buttons["work-test/item"].tap()
    let stream = app.buttons["stream"]
    XCTAssertTrue(stream.waitForExistence(timeout: 5))
    stream.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    let minimize = app.buttons["minimizeStream"]
    minimize.tap()
    let mini = app.buttons["expandStream"]
    let toggle = app.buttons["miniToggle"]
    let rewind = app.buttons["miniRewind"]
    XCTAssertTrue(rewind.waitForExistence(timeout: 6))
    func elapsed() throws -> Int {
      let stamp = try XCTUnwrap(mini.label.split(separator: "、").last)
      return try stamp.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
    }
    func checkControls(_ name: String) {
      let close = app.buttons["miniClose"]
      let controls = [mini, rewind, toggle, close]
      for button in controls {
        XCTAssertTrue(app.frame.contains(button.frame))
        XCTAssertGreaterThanOrEqual(button.frame.width, 44)
        XCTAssertGreaterThanOrEqual(button.frame.height, 44)
      }
      for (lhs, rhs) in zip(controls, controls.dropFirst()) {
        XCTAssertLessThanOrEqual(lhs.frame.maxX, rhs.frame.minX)
      }
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = name
      shot.lifetime = .keepAlways
      add(shot)
    }
    checkControls("Rewind portrait")
    if UIDevice.current.userInterfaceIdiom == .pad {
      XCUIDevice.shared.orientation = .landscapeLeft
      sleep(1)
      XCTAssertGreaterThan(app.frame.width, app.frame.height)
      checkControls("Rewind landscape")
    }
    sleep(12)
    toggle.tap()
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 3))
    let start = try elapsed()
    XCTAssertGreaterThan(start, 10)
    rewind.tap()
    sleep(2)
    let back = try elapsed()
    print("Mini rewind", start, back)
    XCTAssertEqual(back, start - 10, accuracy: 1)
    XCTAssertEqual(toggle.label, "播放")
    rewind.tap()
    XCTAssertTrue(rewind.wait(for: \.isEnabled, toEqual: false, timeout: 4))
    XCTAssertEqual(try elapsed(), 0)
    let undo = app.buttons["miniUndoRewind"]
    XCTAssertTrue(undo.waitForExistence(timeout: 2))
    XCTAssertGreaterThanOrEqual(undo.frame.width, 44)
    XCTAssertGreaterThanOrEqual(undo.frame.height, 44)
    XCTAssertGreaterThanOrEqual(mini.frame.width, 120)
    XCTAssertTrue(mini.label.contains("极夜之湖"))
    print("Undo frames", app.frame, mini.frame, undo.frame)
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "Mini undo"
    shot.lifetime = .keepAlways
    add(shot)
    XCTAssertLessThanOrEqual(mini.frame.maxX, undo.frame.minX)
    XCTAssertLessThanOrEqual(undo.frame.maxX, rewind.frame.minX)
    undo.tap()
    XCTAssertTrue(undo.waitForNonExistence(timeout: 2))
    XCTAssertEqual(try elapsed(), back, accuracy: 1)
    XCTAssertEqual(toggle.label, "播放")
    rewind.tap()
    XCTAssertTrue(undo.waitForExistence(timeout: 2))
    XCTAssertTrue(undo.waitForNonExistence(timeout: 8))
    XCTAssertEqual(try elapsed(), 0)
    toggle.tap()
    sleep(7)
    let playingOrigin = try elapsed()
    XCTAssertGreaterThan(playingOrigin, 5)
    rewind.tap()
    XCTAssertTrue(undo.waitForExistence(timeout: 2))
    XCTAssertLessThan(try elapsed(), 3)
    XCTAssertEqual(toggle.label, "暂停")
    undo.tap()
    XCTAssertTrue(undo.waitForNonExistence(timeout: 2))
    let restored = try elapsed()
    print("Playing rewind undo", playingOrigin, restored)
    XCTAssertGreaterThanOrEqual(restored, playingOrigin)
    XCTAssertLessThanOrEqual(restored, playingOrigin + 3)
    XCTAssertEqual(toggle.label, "暂停")
    sleep(2)
    XCTAssertGreaterThan(try elapsed(), restored)
    app.buttons["tab-playing"].tap()
    XCTAssertTrue(clock.waitForExistence(timeout: 5))
    let resumed = clock.label
    sleep(2)
    XCTAssertGreaterThan(clock.label, resumed)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(stream.waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testDockOrientation() throws {
    let phone = UIDevice.current.userInterfaceIdiom == .phone
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = try launchFixture(arguments: ["-emailOnlyFixture"])
    func checkOrientation(_ landscape: Bool) {
      let deadline = Date().addingTimeInterval(4)
      while (app.frame.width > app.frame.height) != landscape && Date() < deadline { usleep(150000) }
      XCTAssertEqual(app.frame.width > app.frame.height, landscape, "Window: " + String(describing: app.frame))
    }
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    app.buttons["work-test/item"].tap()
    let stream = app.buttons["stream"]
    XCTAssertTrue(stream.waitForExistence(timeout: 6))
    stream.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    let rotate = app.buttons["rotateVideo"]
    let minimize = app.buttons["minimizeStream"]
    XCTAssertTrue(minimize.waitForExistence(timeout: 14))
    rotate.tap()
    if phone { checkOrientation(true) }
    else { XCTAssertTrue(rotate.wait(for: \.label, toEqual: "切到竖屏", timeout: 4)) }
    let clock = app.staticTexts["elapsed"]
    sleep(2)
    let start = clock.label
    minimize.tap()
    checkOrientation(false)
    app.buttons["tab-profile"].tap()
    sleep(2)
    app.buttons["tab-playing"].tap()
    checkOrientation(phone)
    if !phone { XCTAssertEqual(rotate.label, "切到竖屏") }
    XCTAssertGreaterThan(clock.label, start)
    let toggle = app.buttons["Play/Pause"].firstMatch
    toggle.tap()
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 4))
    if app.buttons["videoFit"].label == "原始比例" { app.buttons["videoFit"].tap() }
    let menu = app.buttons["subtitles"]
    let up = app.buttons["上移横屏进度条"]
    let down = app.buttons["恢复横屏进度条位置"]
    let bar = app.sliders["Current position"].firstMatch
    func position() -> CGFloat { phone ? -bar.frame.midY : bar.frame.midX }
    menu.tap()
    if down.exists {
      down.tap()
      XCTAssertTrue(down.waitForNonExistence(timeout: 4))
      menu.tap()
    }
    XCTAssertTrue(up.waitForExistence(timeout: 4))
    let lower = position()
    up.tap()
    XCTAssertTrue(up.waitForNonExistence(timeout: 4))
    let raised = position()
    XCTAssertGreaterThan(raised - lower, 25)
    let paused = clock.label
    minimize.tap()
    checkOrientation(false)
    XCTAssertTrue(app.buttons["miniToggle"].wait(for: \.label, toEqual: "播放", timeout: 4))
    app.buttons["tab-discover"].tap()
    app.buttons["tab-playing"].tap()
    checkOrientation(phone)
    if !phone { XCTAssertEqual(rotate.label, "切到竖屏") }
    sleep(1)
    print("Dock restore", paused, clock.label, lower, raised, position())
    XCTAssertEqual(position(), raised, accuracy: 2)
    XCTAssertEqual(clock.label, paused)
    XCTAssertEqual(toggle.label, "播放")
    menu.tap()
    XCTAssertTrue(down.waitForExistence(timeout: 4))
    down.tap()
    XCTAssertTrue(down.waitForNonExistence(timeout: 4))
    XCTAssertEqual(position(), lower, accuracy: 2)
    app.buttons["closeStream"].tap()
    checkOrientation(false)
    app.buttons["tab-profile"].tap()
    app.buttons["profileLogout"].tap()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testRotateStream() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
    XCUIDevice.shared.orientation = .portrait
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    sleep(2)
    let before = try XCTUnwrap(Int(clock.label.suffix(2)))
    app.buttons["rotateVideo"].tap()
    sleep(2)
    XCTAssertGreaterThan(app.frame.width, app.frame.height)
    XCTAssertGreaterThan(try XCTUnwrap(Int(clock.label.suffix(2))), before)
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.lifetime = .keepAlways
    add(shot)
    app.buttons["playbackSpeed"].tap()
    sleep(1)
    let menuShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    menuShot.name = "Landscape speed"
    menuShot.lifetime = .keepAlways
    add(menuShot)
    for label in ["关闭倍速面板", "0.5×", "0.75×", "正常速度", "1.25×", "1.5×", "1.75×", "2×", "长按 1.5×", "长按 2×", "长按 3×", "长按 4×"] {
      let option = app.buttons[label].firstMatch
      print("Landscape rate", label, option.frame, option.isHittable)
      XCTAssertTrue(option.isHittable, label)
    }
    app.buttons["2×"].tap()
    expectSpeed(app, "2×")
    app.buttons["playbackSpeed"].tap()
    sleep(1)
    app.buttons["长按 3×"].tap()
    expectSpeed(app, "2×")
    app.buttons["playbackSpeed"].tap()
    XCTAssertTrue(app.buttons["长按 3×"].waitForExistence(timeout: 3))
    XCTAssertTrue(app.buttons["长按 3×"].isSelected)
    app.buttons["长按 2×"].tap()
    app.buttons["playbackSpeed"].tap()
    XCTAssertTrue(app.buttons["0.75×"].waitForExistence(timeout: 3))
    app.buttons["0.75×"].tap()
    expectSpeed(app, "0.75×")
    let toggle = app.buttons["Play/Pause"].firstMatch
    toggle.tap()
    XCTAssertEqual(toggle.label, "播放")
    app.buttons["playbackSpeed"].tap()
    XCTAssertTrue(app.buttons["关闭倍速面板"].waitForExistence(timeout: 3))
    app.buttons["关闭倍速面板"].tap()
    expectSpeed(app, "0.75×")
    let paused = clock.label
    let location = toggle.frame
    app.buttons["playbackSpeed"].tap()
    let close = app.buttons["关闭倍速面板"]
    XCTAssertTrue(close.waitForExistence(timeout: 3))
    for id in ["Play/Pause", "lockPlayback", "rotateVideo", "closeStream", "playbackSpeed"] {
      XCTAssertFalse(app.buttons[id].firstMatch.exists, id)
    }
    app.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: location.midX, dy: location.midY)).tap()
    XCTAssertTrue(close.waitForNonExistence(timeout: 3))
    sleep(2)
    XCTAssertEqual(clock.label, paused)
    XCTAssertEqual(toggle.label, "播放")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    sleep(1)
    XCTAssertLessThan(app.frame.width, app.frame.height)
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testIdleSpeedMenu() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "YES"], defaultVisibility: true)
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let speed = app.buttons["playbackSpeed"]
    let close = app.buttons["closeStream"]
    let choice = app.buttons["1.5×"]
    XCTAssertTrue(speed.waitForExistence(timeout: 12))
    speed.tap()
    XCTAssertTrue(choice.waitForExistence(timeout: 3))
    if UIDevice.current.userInterfaceIdiom == .phone {
      for label in ["关闭倍速面板", "0.5×", "0.75×", "正常速度", "1.25×", "1.5×", "1.75×", "2×", "3×", "4×", "8×",
                    "长按 1.5×", "长按 2×", "长按 3×", "长按 4×"] {
        XCTAssertTrue(app.buttons[label].isHittable, label)
      }
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.lifetime = .keepAlways
      add(shot)
    }
    sleep(7)
    XCTAssertTrue(choice.isHittable)
    choice.tap()
    expectSpeed(app, "1.5×")
    sleep(2)
    XCTAssertTrue(close.isHittable)
    XCTAssertTrue(close.waitForNonExistence(timeout: 6))
    XCTAssertFalse(speed.exists)
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.38, dy: 0.4)).tap()
    XCTAssertTrue(close.waitForExistence(timeout: 3))
    expectSpeed(app, "1.5×")
    close.tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testIdleVideo() throws {
    try verifyHiddenVideoControls(automatic: true)
  }

  @MainActor
  private func verifyHiddenVideoControls(automatic: Bool) throws {
    let app = try launchFixture(arguments: automatic ? [] : ["-autoHidePlayback", "NO"], defaultVisibility: automatic)
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    func tap(_ x: Double, _ label: String) {
      app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.4)).doubleTap()
      let notice = app.staticTexts["tapNotice"]
      // Sample the transient overlay immediately, including consecutive opposite seeks.
      let deadline = ContinuousClock.now.advanced(by: .seconds(1))
      repeat {
        if notice.exists, notice.label.hasPrefix(label) { return }
        Thread.sleep(forTimeInterval: 0.05)
      } while ContinuousClock.now < deadline
      XCTFail("Expected double-tap feedback: " + label)
    }
    sleep(2)
    let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.37, dy: 0.4))
    let close = app.buttons["closeStream"]
    XCTAssertTrue(close.exists)
    if !automatic {
      sleep(5)
      XCTAssertTrue(close.isHittable)
      center.tap()
    }
    XCTAssertTrue(close.waitForNonExistence(timeout: automatic ? 8 : 3))
    XCTAssertFalse(app.buttons["playbackSpeed"].exists)
    XCTAssertFalse(app.buttons["lockPlayback"].exists)
    XCTAssertFalse(app.sliders["Current position"].firstMatch.exists && app.sliders["Current position"].firstMatch.isHittable)
    let clean = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    clean.name = "Clean screen"
    clean.lifetime = .keepAlways
    add(clean)
    tap(0.5, "已暂停")
    XCTAssertFalse(close.exists)
    if automatic {
      tap(0.72, "继续播放")
      tap(0.28, "已暂停")
      tap(0.5, "继续播放")
      sleep(1)
      tap(0.5, "已暂停")
      XCTAssertFalse(close.exists)
    }
    center.tap()
    XCTAssertTrue(app.buttons["closeStream"].waitForExistence(timeout: 3))
    XCTAssertTrue(app.buttons["lockPlayback"].exists)
    XCTAssertTrue(app.buttons["playbackSpeed"].exists)
    let paused = try XCTUnwrap(Int(clock.label.suffix(2)))
    sleep(automatic ? 6 : 2)
    XCTAssertTrue(close.isHittable)
    XCTAssertEqual(Int(clock.label.suffix(2)), paused)
    tap(0.72, "继续播放")
    tap(0.28, "已暂停")
    XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "播放")
    tap(0.5, "继续播放")
    sleep(2)
    XCTAssertGreaterThan(try XCTUnwrap(Int(clock.label.suffix(2))), paused)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testPausedHoldSeek() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    let toggle = app.buttons["Play/Pause"].firstMatch
    toggle.tap()
    XCTAssertEqual(toggle.label, "播放")
    let start = clock.label
    let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.32, dy: 0.42))
    let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.42))
    left.press(forDuration: 0.8, thenDragTo: right)
    let notice = app.staticTexts["swipeFeedback"]
    XCTAssertTrue(notice.waitForExistence(timeout: 1))
    XCTAssertTrue(notice.label.contains("快进"))
    let advanced = clock.label
    XCTAssertGreaterThan(advanced, start)
    XCTAssertEqual(toggle.label, "播放")
    right.press(forDuration: 0.8, thenDragTo: left)
    XCTAssertTrue(notice.waitForExistence(timeout: 1))
    XCTAssertTrue(notice.label.contains("后退"))
    print("Paused hold round trip", start, advanced, clock.label)
    XCTAssertEqual(clock.label, start)
    sleep(2)
    XCTAssertEqual(clock.label, start)
    XCTAssertLessThan(clock.label, advanced)
    XCTAssertEqual(toggle.label, "播放")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testHoldDrift() throws {
    let app = try launchFixture(arguments: ["-holdPlaybackRate", "2", "-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    func seconds() throws -> Int {
      try clock.label.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
    }
    for id in ["playbackSpeed", "timeJump", "lockPlayback", "rotateVideo"] {
      let control = app.buttons[id]
      XCTAssertTrue(control.isHittable)
      let point = control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
      let before = try seconds()
      let began = ProcessInfo.processInfo.systemUptime
      point.press(forDuration: 4)
      if app.buttons["关闭倍速面板"].exists { app.buttons["关闭倍速面板"].tap() }
      if app.buttons["cancelTime"].exists { app.buttons["cancelTime"].tap() }
      XCTAssertTrue(clock.waitForExistence(timeout: 2))
      let advance = try seconds() - before
      let interval = ProcessInfo.processInfo.systemUptime - began
      print("Control hold", id, advance, interval)
      // The time entry sheet can pause playback after release.
      XCTAssertGreaterThanOrEqual(advance, 3)
      XCTAssertLessThanOrEqual(Double(advance), interval + 1.4)
      XCTAssertFalse(app.buttons["关闭倍速面板"].exists)
      XCTAssertFalse(app.buttons["cancelTime"].exists)
      XCTAssertFalse(app.buttons["unlockPlayback"].exists)
    }
    sleep(2)
    let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0.34, dy: 0.42))
    let destination = app.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.42))
    let vertical = CGVector(dx: 0, dy: 52)
    for (finger, point) in [(origin, destination), (origin, origin.withOffset(vertical)),
                            (destination, destination.withOffset(vertical))] {
      let start = try seconds()
      finger.press(forDuration: 2, thenDragTo: point, withVelocity: .fast, thenHoldForDuration: 2)
      let advance = try seconds() - start
      print("Hold with movement", advance)
      XCTAssertTrue((7...12).contains(advance))
      XCTAssertFalse(app.staticTexts["swipeFeedback"].exists)
      XCTAssertFalse(app.staticTexts["holdSpeed"].exists)
    }
    let released = try seconds()
    sleep(3)
    XCTAssertTrue((2...4).contains(try seconds() - released))
    origin.press(forDuration: 0.08, thenDragTo: destination)
    XCTAssertTrue(app.staticTexts["swipeFeedback"].waitForExistence(timeout: 1))
    XCTAssertTrue(app.staticTexts["swipeFeedback"].label.contains("快进"))
    XCTAssertGreaterThan(try seconds() - released, 15)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  private func finishGesturePlayback(_ app: XCUIApplication) {
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testVideoSwipes() throws {
    let app = try launchEmailViewer()
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    defer { finishGesturePlayback(app) }
    XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
    let fit = app.buttons["videoFit"]
    if UIDevice.current.userInterfaceIdiom == .pad {
        func captureMode(_ name: String) {
            let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
        let screen = app.buttons["videoFullscreen"]
        XCTAssertEqual(screen.label, "退出全屏")
        let top = screen.frame.minY
        screen.tap()
        XCTAssertEqual(screen.label, "进入全屏")
        XCTAssertGreaterThan(screen.frame.minY, top + 20)
        captureMode("Window")
        screen.tap()
        XCTAssertEqual(screen.label, "退出全屏")
        XCTAssertEqual(fit.label, "铺满屏幕")
        fit.tap()
        XCTAssertEqual(fit.label, "原始比例")
        captureMode("Fill")
    }
    func swipe(_ x: Double, _ y: Double, _ endX: Double, _ endY: Double, _ label: String) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: endX, dy: endY))
        start.press(forDuration: 0.08, thenDragTo: end)
        let hud = app.staticTexts["swipeFeedback"]
        XCTAssertTrue(hud.waitForExistence(timeout: 1))
        XCTAssertTrue(hud.label.contains(label), hud.label)
    }
    swipe(0.25, 0.38, 0.25, 0.62, "亮度")
    if UIDevice.current.userInterfaceIdiom == .pad {
        fit.tap()
        XCTAssertEqual(fit.label, "铺满屏幕")
    }
    swipe(0.25, 0.62, 0.25, 0.38, "亮度")
    swipe(0.74, 0.38, 0.74, 0.62, "音量")
    XCTAssertFalse(app.staticTexts["swipeFeedback"].label.contains("100%"))
    swipe(0.74, 0.62, 0.74, 0.30, "音量")
    XCTAssertTrue(app.staticTexts["swipeFeedback"].label.contains("100%"))
    swipe(0.26, 0.44, 0.61, 0.44, "快进")
    XCTAssertTrue(app.staticTexts["swipeTimeline"].exists)
    XCTAssertFalse(app.staticTexts["swipeEpisode"].exists)
    swipe(0.61, 0.44, 0.26, 0.44, "后退")
    let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.44))
    origin.press(forDuration: 0.08, thenDragTo: origin.withOffset(CGVector(dx: 18, dy: 0)))
    let cancelled = app.staticTexts["swipeFeedback"]
    XCTAssertTrue(cancelled.waitForExistence(timeout: 1))
    XCTAssertTrue(cancelled.label.contains("已取消跳转"), cancelled.label)
    XCTAssertFalse(app.staticTexts["swipeTimeline"].exists)
    XCUIDevice.shared.press(.home)
    XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5) || app.state == .runningBackgroundSuspended, "State after Home: \(app.state.rawValue)")
    app.activate()
    XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.staticTexts["swipeFeedback"].exists)
    swipe(0.26, 0.44, 0.61, 0.44, "快进")
  }

  @MainActor
  func testInterruptedScrub() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["WWP_INTERRUPT"] == "1",
                      "Requires simulator foreground switch during drag")
    let app = try launchEmailViewer()
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    defer { finishGesturePlayback(app) }
    let slider = app.sliders["Current position"].firstMatch
    XCTAssertTrue(slider.waitForExistence(timeout: 8))
    app.buttons["Play/Pause"].firstMatch.tap()
    XCTAssertTrue(app.buttons["Play/Pause"].firstMatch.wait(for: \.label, toEqual: "播放", timeout: 3))
    let clock = app.staticTexts["elapsed"]
    for midClip in [false, true] {
        if midClip {
            slider.coordinate(withNormalizedOffset: CGVector(dx: 0.27, dy: 0.5)).tap()
        }
        sleep(1)
        let initial = try XCTUnwrap(slider.value as? String)
        if midClip { XCTAssertTrue(["00:06", "00:07"].contains(initial), initial) }
        XCTAssertEqual(clock.label, initial)
        let start = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
        let end = start.withOffset(CGVector(dx: -slider.frame.width * 0.25, dy: -135))
        print("WWP holding swipe")
        start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 5)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 4))
        app.activate()
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["scrubPreview"].exists)
        print("Clock after interruption", initial, clock.label, slider.value ?? "", app.buttons["Play/Pause"].firstMatch.label)
        XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "播放")
        XCTAssertEqual(clock.label, initial)
        XCTAssertEqual(slider.value as? String, initial)
    }
    slider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    sleep(1)
    let after = try XCTUnwrap(slider.value as? String)
    print("Interrupted scrub, fresh seek", after)
    XCTAssertTrue((11...13).contains(try XCTUnwrap(Int(after.suffix(2)))), after)
  }

  @MainActor
  func testInterruptedVolume() throws { try checkInterruptedSwipe(.volume) }

  @MainActor
  func testInterruptedSeek() throws { try checkInterruptedSwipe(.seek) }

  @MainActor
  func testInterruptedBrightness() throws { try checkInterruptedSwipe(.brightness) }

  private enum InterruptedSwipe { case brightness, volume, seek }

  @MainActor
  private func checkInterruptedSwipe(_ kind: InterruptedSwipe) throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["WWP_INTERRUPT"] == "1",
                      "Requires simulator foreground switch during drag")
    let app = try launchEmailViewer()
    func openPlayer() {
        let work = app.buttons["work-test/item"]
        XCTAssertTrue(work.waitForExistence(timeout: 10))
        work.tap()
        app.buttons["stream"].tap()
        XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
    }
    openPlayer()
    let points: (CGVector, CGVector)
    switch kind {
    case .brightness: points = (CGVector(dx: 0.24, dy: 0.83), CGVector(dx: 0.24, dy: 0.13))
    case .volume: points = (CGVector(dx: 0.72, dy: 0.15), CGVector(dx: 0.72, dy: 0.86))
    case .seek: points = (CGVector(dx: 0.15, dy: 0.44), CGVector(dx: 0.86, dy: 0.44))
    }
    let start = app.coordinate(withNormalizedOffset: points.0)
    let end = app.coordinate(withNormalizedOffset: points.1)
    print("WWP holding swipe")
    start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 5)
    XCTAssertTrue(app.wait(for: .runningBackground, timeout: 4))
    app.activate()
    if kind == .brightness {
        XCTAssertTrue(app.buttons["closeStream"].waitForExistence(timeout: 4))
        let hud = app.staticTexts["swipeFeedback"]
        let restore = app.buttons["restorePlaybackBrightness"]
        XCTAssertFalse(hud.exists || restore.exists)
        let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0.24, dy: 0.4))
        origin.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.24, dy: 0.56)))
        XCTAssertTrue(hud.waitForExistence(timeout: 2))
        let reading = hud.label
        print("Brightness after interruption", reading)
        XCTAssertTrue(reading.contains("亮度"))
        XCTAssertTrue((65...82).contains(try XCTUnwrap(Int(reading.filter { $0.isNumber }))))
        restore.tap()
        XCTAssertFalse(restore.exists)
        finishGesturePlayback(app)
        return
    }
    if kind == .seek {
        XCTAssertTrue(app.buttons["closeStream"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["swipeTimeline"].exists)
        app.buttons["closeStream"].tap()
        let play = app.buttons["stream"]
        XCTAssertTrue(play.waitForExistence(timeout: 4))
        print("Interrupted seek result", play.label)
        XCTAssertTrue(play.label == "立即播放" || play.label.contains("00:0"), play.label)
        app.navigationBars.buttons.firstMatch.tap()
        logoutFromCatalog(app)
        return
    }
    let restore = app.buttons["restorePlaybackVolume"]
    XCTAssertTrue(restore.waitForExistence(timeout: 4))
    XCTAssertFalse(app.staticTexts["swipeFeedback"].exists)
    restore.tap()
    XCTAssertTrue(restore.waitForNonExistence(timeout: 3))
    // Mute again, then relaunch with a fresh simulated system output.
    start.press(forDuration: 0.08, thenDragTo: end)
    XCTAssertTrue(restore.waitForExistence(timeout: 3))
    app.terminate()
    app.launch()
    openPlayer()
    XCTAssertFalse(restore.exists)
    let fresh = app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.3))
    fresh.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.4)))
    let undo = app.buttons["undoPlaybackVolume"]
    XCTAssertTrue(undo.waitForExistence(timeout: 3))
    XCTAssertTrue(undo.label.contains("100%"), undo.label)
    finishGesturePlayback(app)
  }

  @MainActor
  func testInterruptedHold() throws {
      try XCTSkipUnless(ProcessInfo.processInfo.environment["WWP_INTERRUPT"] == "1",
                        "Requires simulator foreground switch during hold")
      let app = try launchEmailViewer(arguments: ["-holdPlaybackRate", "2"])
      app.buttons["work-test/item"].tap()
      app.buttons["stream"].tap()
      let slider = app.sliders["Current position"].firstMatch
      XCTAssertTrue(slider.waitForExistence(timeout: 8))
      func seconds() throws -> Int {
          let time = try XCTUnwrap(slider.value as? String)
          return try XCTUnwrap(Int(time.suffix(2)))
      }
      sleep(1)
      let start = try seconds()
      print("WWP holding swipe")
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.44)).press(forDuration: 5)
      XCTAssertTrue(app.wait(for: .runningBackground, timeout: 4))
      app.activate()
      XCTAssertTrue(slider.waitForExistence(timeout: 5))
      XCTAssertFalse(app.staticTexts["holdSpeed"].exists)
      let toggle = app.buttons["Play/Pause"].firstMatch
      let returned = try seconds()
      XCTAssertGreaterThan(returned, start)
      if toggle.label == "播放" { toggle.tap() }
      let resumed = try seconds()
      sleep(4)
      let after = try seconds()
      print("Interrupted hold", start, returned, resumed, after)
      XCTAssertTrue((3...6).contains(after - resumed))
      app.buttons["closeStream"].tap()
      XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
      app.navigationBars.buttons.firstMatch.tap()
      logoutFromCatalog(app)
  }

  @MainActor
  func testHoldDisconnect() throws {
    let app = try launchFixture(arguments: ["-disconnectDuringBoost", "-holdPlaybackRate", "2", "-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    chooseSpeed(app, "1.5×")
    sleep(2)
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.44)).press(forDuration: 5)
    let resume = app.buttons["resumeAudio"]
    XCTAssertTrue(resume.waitForExistence(timeout: 3))
    XCTAssertTrue(resume.label.contains("音频设备已断开"))
    let paused = clock.label
    sleep(2)
    XCTAssertEqual(clock.label, paused)
    let center = resume.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    center.press(forDuration: 0.08, thenDragTo: center.withOffset(CGVector(dx: 85, dy: 0)))
    sleep(2)
    print("Seek from interruption prompt", paused, clock.label)
    XCTAssertGreaterThan(clock.label, paused)
    XCTAssertTrue(resume.exists)
    let sought = clock.label
    sleep(1)
    XCTAssertEqual(clock.label, sought)
    resume.tap()
    XCTAssertTrue(resume.waitForNonExistence(timeout: 4))
    func seconds() throws -> Int {
      let parts = clock.label.split(separator: ":").compactMap { Int($0) }
      return try XCTUnwrap(parts.first) * 60 + XCTUnwrap(parts.last)
    }
    let start = try seconds()
    sleep(6)
    let advance = try seconds() - start
    print("After disconnect and manual resume", advance)
    XCTAssertEqual(advance, 9, accuracy: 1)
    XCTAssertEqual(app.buttons["playbackSpeed"].value as? String, "1.5×")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testMixedPlaybackRates() throws {
    let app = try launchFixture(arguments: ["-holdPlaybackRate", "4", "-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    XCTAssertGreaterThan(app.frame.width, app.frame.height)
    app.buttons["playbackSpeed"].tap()
    let rate = app.buttons["1.5×"]
    XCTAssertTrue(rate.waitForExistence(timeout: 3))
    XCTAssertTrue(rate.isHittable)
    if UIDevice.current.userInterfaceIdiom == .pad {
      XCTAssertTrue(app.buttons["正常速度"].isSelected)
      XCTAssertTrue(app.buttons["长按 4×"].isSelected)
      XCTAssertTrue(app.buttons["长按 2×"].isHittable)
      let panel = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      panel.name = "Tablet landscape rates"
      panel.lifetime = .keepAlways
      add(panel)
    }
    rate.tap()
    expectSpeed(app, "1.5×")
    func seconds() throws -> Int {
      try clock.label.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
    }
    let start = try seconds()
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.42)).press(forDuration: 4)
    // Allow the last periodic tick from the held rate to reach the display.
    usleep(400_000)
    let released = try seconds()
    sleep(8)
    let restored = try seconds()
    print("Mixed rates", start, released, restored)
    XCTAssertTrue((13...20).contains(released - start))
    XCTAssertTrue((10...14).contains(restored - released))
    expectSpeed(app, "1.5×")
    let toggle = app.buttons["Play/Pause"].firstMatch
    toggle.tap()
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 3))
    let paused = try seconds()
    toggle.tap()
    sleep(8)
    let resumed = try seconds()
    print("After pause", paused, resumed)
    XCTAssertTrue((10...14).contains(resumed - paused))
    expectSpeed(app, "1.5×")
    app.buttons["closeStream"].tap()
    XCUIDevice.shared.orientation = .portrait
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testHoldSpeed() throws { try verifyHoldSpeed(custom: false) }

  @MainActor
  func testCustomHoldSpeed() throws { try verifyHoldSpeed(custom: true) }

  @MainActor
  private func verifyHoldSpeed(custom: Bool) throws {
    let app = try launchFixture(arguments: custom ? ["-autoHidePlayback", "NO"] : ["-holdPlaybackRate", "2", "-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    func seconds() throws -> Int {
      let time = clock.label.split(separator: ":").compactMap { Int($0) }
      return try XCTUnwrap(time.first) * 60 + XCTUnwrap(time.last)
    }
    func chooseHold(_ rate: String) {
      app.buttons["playbackSpeed"].tap()
      let choice = app.buttons["长按 " + rate]
      XCTAssertTrue(choice.waitForExistence(timeout: 3))
      choice.tap()
      XCTAssertTrue(choice.waitForNonExistence(timeout: 3))
    }
    if custom {
      chooseHold("2×")
      chooseHold("4×")
      expectSpeed(app, "1×")
    }
    sleep(2)
    let before = try seconds()
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.44)).press(forDuration: 5)
    let after = try seconds()
    sleep(4)
    let normal = try seconds()
    print("Hold speed clock", before, after, normal)
    XCTAssertTrue((custom ? 17...23 : 8...12).contains(after - before))
    XCTAssertTrue((3...6).contains(normal - after))
    XCTAssertFalse(app.staticTexts["holdSpeed"].exists)
    let speed = app.buttons["playbackSpeed"]
    XCTAssertEqual(speed.value as? String, "1×")
    speed.tap()
    XCTAssertTrue(app.buttons["8×"].waitForExistence(timeout: 3))
    app.buttons["3×"].tap()
    XCTAssertEqual(speed.value as? String, "3×")
    let fast = try seconds()
    sleep(3)
    let delta = try seconds() - fast
    print("3x playback advance", delta)
    if custom {
      let start = try seconds()
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.44)).press(forDuration: 4)
      let advance = try seconds() - start
      XCTAssertTrue((14...19).contains(advance))
      XCTAssertEqual(speed.value as? String, "3×")
      XCTAssertFalse(app.staticTexts["holdSpeed"].exists)
      let released = try seconds()
      sleep(5)
      let restored = try seconds() - released
      print("Released 4x to 3x", restored)
      XCTAssertTrue((13...17).contains(restored))
      let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.44))
      center.doubleTap()
      sleep(1)
      let paused = try seconds()
      center.press(forDuration: 2)
      XCTAssertEqual(try seconds(), paused)
      center.doubleTap()
      sleep(1)
      let resumed = try seconds()
      sleep(4)
      let played = try seconds() - resumed
      print("Resumed at 3x", played)
      XCTAssertTrue((10...14).contains(played))
      XCTAssertEqual(speed.value as? String, "3×")
    }
    XCTAssertTrue((7...12).contains(delta))
    if custom { chooseHold("2×") }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testLargeTextScrubber() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
    XCUIDevice.shared.orientation = .portrait
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-UIPreferredContentSizeCategoryName",
                                             "UICTContentSizeCategoryAccessibilityXXXL"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let slider = app.sliders["Current position"].firstMatch
    XCTAssertTrue(slider.waitForExistence(timeout: 12))
    let toggle = app.buttons["Play/Pause"].firstMatch
    toggle.tap()
    for landscape in [false, true] {
      if landscape {
        app.buttons["rotateVideo"].tap()
        sleep(2)
      }
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = landscape ? "Landscape layout" : "Portrait layout"
      shot.lifetime = .keepAlways
      add(shot)
      print("Large text scrubber", app.frame, slider.frame, toggle.frame)
      XCTAssertEqual(app.frame.width > app.frame.height, landscape)
      XCTAssertTrue(slider.isHittable && toggle.isHittable)
      XCTAssertGreaterThanOrEqual(slider.frame.width, 120)
      XCTAssertGreaterThanOrEqual(slider.frame.minX, toggle.frame.maxX)
      for id in ["lockPlayback", "rotateVideo", "playbackSpeed", "timeJump"] {
        let button = app.buttons[id]
        print("Large text side control", id, button.frame, button.isHittable)
        XCTAssertTrue(button.isHittable, id)
        XCTAssertTrue(app.frame.contains(button.frame), id)
        XCTAssertFalse(button.frame.intersects(slider.frame), id)
        XCTAssertFalse(button.frame.intersects(toggle.frame), id)
      }
      slider.coordinate(withNormalizedOffset: CGVector(dx: landscape ? 0.25 : 0.5, dy: 0.5)).tap()
      func verifyPosition(_ target: Int) throws {
        let clock = app.staticTexts["transportTimes"]
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
          guard let position = slider.value as? String, let minute = Int(position.prefix(2)) else { return false }
          return abs(minute - target) <= 1 && clock.exists && clock.label.hasPrefix(position)
        }, object: slider)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 8), .completed)
        try assertPausedFrame(XCUIScreen.main.screenshot(), at: XCTUnwrap(slider.value as? String))
        XCTAssertFalse(app.staticTexts["scrubPreview"].exists)
      }
      try verifyPosition(landscape ? 15 : 30)
      let thumb = slider.coordinate(withNormalizedOffset: CGVector(dx: landscape ? 0.25 : 0.5, dy: 0.5))
      let destination = slider.coordinate(withNormalizedOffset: CGVector(dx: landscape ? 0.75 : 0.2, dy: 0.5))
      print("Holding scrub preview", landscape)
      thumb.press(forDuration: 0.2, thenDragTo: destination, withVelocity: .slow, thenHoldForDuration: 2)
      try verifyPosition(landscape ? 45 : 12)
    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testReopenSleepTimer() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-testSleepTimer"])
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    let jump = app.buttons["timeJump"]
    let timer = app.buttons["sleepTimer"]
    play.tap()
    XCTAssertTrue(jump.waitForExistence(timeout: 12))
    let size = jump.frame.size
    jump.tap()
    timer.tap()
    app.buttons["6 秒"].tap()
    XCTAssertTrue(timer.waitForNonExistence(timeout: 3))
    XCTAssertEqual(jump.value as? String, "定时已开启")
    XCTAssertEqual(jump.frame.size, size)
    let shot = XCTAttachment(screenshot: jump.screenshot())
    shot.name = "Active countdown"
    shot.lifetime = .keepAlways
    add(shot)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    play.tap()
    XCTAssertTrue(jump.waitForExistence(timeout: 12))
    XCTAssertEqual(jump.value as? String, "未开启定时")
    let clock = app.staticTexts["elapsed"]
    let start = clock.label
    sleep(7)
    XCTAssertFalse(app.buttons["resumeAudio"].exists)
    XCTAssertGreaterThan(clock.label, start)
    print("Reopened without timer", start, clock.label)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testSleepTimer() throws { try sleepTimer(switchEpisode: false) }

  @MainActor
  func testSleepTimerEpisode() throws { try sleepTimer(switchEpisode: true) }

  @MainActor
  func testLockedSleepTimer() throws { try sleepTimer(switchEpisode: false, lock: true) }

  @MainActor
  func testPanelSleepTimer() throws { try sleepTimer(switchEpisode: false, panel: true) }

  @MainActor
  func testSpeedPanelTimer() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
    try sleepTimer(switchEpisode: false, speedPanel: true)
  }

  @MainActor
  private func sleepTimer(switchEpisode: Bool, lock: Bool = false, panel: Bool = false, speedPanel: Bool = false) throws {
    let rotated = UIDevice.current.userInterfaceIdiom == .pad && !switchEpisode && !lock && !panel && !speedPanel
    if rotated { XCUIDevice.shared.orientation = .portrait }
    let app = try launchFixture(arguments: ["-testSleepTimer"])
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    play.tap()
    let jump = app.buttons["timeJump"]
    XCTAssertTrue(jump.waitForExistence(timeout: 12))
    let timer = app.buttons["sleepTimer"]
    if rotated {
      let rotate = app.buttons["rotateVideo"]
      rotate.tap()
      XCTAssertTrue(rotate.wait(for: \.label, toEqual: "切到竖屏", timeout: 3))
    }
    jump.tap()
    timer.tap()
    if rotated {
      let first = app.buttons["15 分钟"]
      XCTAssertTrue(first.waitForExistence(timeout: 3))
      XCTAssertLessThanOrEqual(first.frame.maxY, app.buttons["30 分钟"].frame.minY)
    }
    app.buttons["15 分钟"].tap()
    XCTAssertTrue(timer.waitForNonExistence(timeout: 3))
    jump.tap()
    timer.tap()
    app.buttons["取消定时"].tap()
    timer.tap()
    XCTAssertFalse(app.buttons["取消定时"].exists)
    app.buttons["6 秒"].tap()
    XCTAssertTrue(timer.waitForNonExistence(timeout: 3))
    let toggle = app.buttons["Play/Pause"].firstMatch
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "暂停", timeout: 3))
    let closeSpeed = app.buttons["关闭倍速面板"]
    if speedPanel {
      app.buttons["playbackSpeed"].tap()
      XCTAssertTrue(closeSpeed.waitForExistence(timeout: 2))
    } else if lock {
      app.buttons["lockPlayback"].tap()
      XCTAssertTrue(app.buttons["unlockPlayback"].waitForExistence(timeout: 2))
      XCTAssertFalse(jump.exists)
    } else if panel {
      jump.tap()
      XCTAssertTrue(timer.waitForExistence(timeout: 2))
      let input = app.textFields["timeInput"]
      input.tap()
      input.typeText("12")
      sleep(6)
      app.buttons["cancelTime"].tap()
      XCTAssertTrue(timer.waitForNonExistence(timeout: 3))
    } else if switchEpisode {
      app.buttons["streamEpisodes"].tap()
      app.buttons["episode-demo/next"].tap()
      let second = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "第二集"),
                                             object: app.staticTexts["elapsed"])
      XCTAssertEqual(XCTWaiter.wait(for: [second], timeout: 12), .completed)
    }
    let resume = app.buttons["resumeAudio"]
    XCTAssertTrue(resume.waitForExistence(timeout: 9))
    XCTAssertEqual(resume.label, "定时已到，继续播放")
    if speedPanel {
      XCTAssertFalse(closeSpeed.exists)
      XCTAssertTrue(resume.isHittable)
      app.buttons["playbackSpeed"].tap()
      XCTAssertTrue(closeSpeed.waitForExistence(timeout: 3))
      XCTAssertFalse(resume.exists)
      app.buttons["1.5×"].tap()
      XCTAssertTrue(resume.waitForExistence(timeout: 3))
      expectSpeed(app, "1.5×")
    }
    XCTAssertFalse(app.buttons["unlockPlayback"].exists)
    do {
      let button = app.buttons["lockPlayback"]
      let origin = app.coordinate(withNormalizedOffset: .zero)
      print("Timer lock", app.frame, button.frame)
      origin.withOffset(CGVector(dx: button.frame.midX - app.frame.minX, dy: button.frame.midY - app.frame.minY)).tap()
      let unlock = app.buttons["unlockPlayback"]
      XCTAssertTrue(unlock.waitForExistence(timeout: 3))
      unlock.tap()
      XCTAssertTrue(resume.waitForExistence(timeout: 3))
    }
    XCTAssertEqual(jump.value as? String, "未开启定时")
    XCTAssertEqual(toggle.label, "播放")
    let clock = app.staticTexts["elapsed"]
    let stopped = clock.label
    sleep(2)
    XCTAssertEqual(clock.label, stopped)
    resume.tap()
    XCTAssertTrue(resume.waitForNonExistence(timeout: 3))
    sleep(2)
    XCTAssertGreaterThan(clock.label, stopped)
    print("Sleep timer paused and resumed", stopped, clock.label)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testPausedStepEnd() throws { try pausedStepEnd(delayed: false) }

  @MainActor
  func testPausedTailNotification() throws { try pausedStepEnd(delayed: true) }

  @MainActor
  private func pausedStepEnd(delayed: Bool) throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-doubleTapSeconds", "10"] +
      (delayed ? ["-lateEndWhilePaused"] : []))
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    play.tap()
    let elapsed = app.staticTexts["elapsed"]
    let toggle = app.buttons["Play/Pause"].firstMatch
    let jump = app.buttons["timeJump"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    toggle.tap()
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 3))
    func step(_ action: String) {
      jump.press(forDuration: 0.7)
      app.buttons[action].tap()
    }
    step("rewind")
    step("skip")
    step("skip")
    XCTAssertTrue(elapsed.wait(for: \.label, toEqual: "00:20", timeout: 3))
    step("skip")
    if delayed {
      let close = app.buttons["closeStream"]
      let ignored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "ignoredEarlyEnd"), object: close)
      XCTAssertEqual(XCTWaiter.wait(for: [ignored], timeout: 5), .completed)
      step("skip")
    } else {
      sleep(17)
    }
    XCTAssertTrue(jump.exists)
    XCTAssertEqual(toggle.label, "播放")
    XCTAssertEqual(elapsed.label, "00:23")
    step("rewind")
    XCTAssertTrue(elapsed.wait(for: \.label, toEqual: "00:13", timeout: 3), elapsed.label)
    XCTAssertEqual(toggle.label, "播放")
    if delayed {
      step("skip")
      XCTAssertTrue(elapsed.wait(for: \.label, toEqual: "00:23", timeout: 3))
      toggle.tap()
      XCTAssertTrue(elapsed.waitForNonExistence(timeout: 5))
    } else {
      app.buttons["closeStream"].tap()
    }
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    if delayed { XCTAssertEqual(play.label, "立即播放") }
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testPlayingStepMenu() throws {
    XCUIDevice.shared.orientation = .portrait
    let app = try launchEmailViewer(arguments: ["-autoHidePlayback", "YES"])
    app.buttons["work-test/item"].tap()
    let stream = app.buttons["stream"]
    XCTAssertTrue(stream.waitForExistence(timeout: 5))
    stream.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    let clock = app.staticTexts["elapsed"]
    let jump = app.buttons["timeJump"]
    let skip = app.buttons["skip"]
    let close = app.buttons["closeStream"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    if UIDevice.current.userInterfaceIdiom == .pad {
      let rotate = app.buttons["rotateVideo"]
      rotate.tap()
      XCTAssertTrue(rotate.wait(for: \.label, toEqual: "切到竖屏", timeout: 3))
    }
    func seconds() throws -> Int {
      try clock.label.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
    }
    let start = try seconds()
    let began = ProcessInfo.processInfo.systemUptime
    jump.press(forDuration: 0.7)
    XCTAssertTrue(skip.waitForExistence(timeout: 3))
    sleep(7)
    XCTAssertTrue(skip.exists)
    skip.tap()
    XCTAssertTrue(skip.waitForNonExistence(timeout: 3))
    XCTAssertTrue(close.exists)
    let after = try seconds()
    let runtime = ProcessInfo.processInfo.systemUptime - began
    let skipAmount = Double(after - start) - runtime
    print("Step menu kept open", start, after, runtime, skipAmount)
    XCTAssertEqual(skipAmount, 10, accuracy: 2)
    XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "暂停")
    XCTAssertTrue(close.waitForNonExistence(timeout: 8))
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.45)).tap()
    XCTAssertTrue(close.waitForExistence(timeout: 4))
    XCTAssertGreaterThan(try seconds(), after)
    close.tap()
    XCTAssertTrue(stream.waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testPausedStepMenu() throws {
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    XCUIDevice.shared.orientation = .portrait
    let app = try launchEmailViewer()
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    play.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    let elapsed = app.staticTexts["elapsed"]
    let toggle = app.buttons["Play/Pause"].firstMatch
    let jump = app.buttons["timeJump"]
    let slider = app.sliders["Current position"].firstMatch
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    toggle.tap()
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 3))
    let rotate = app.buttons["rotateVideo"]
    if tablet {
      rotate.tap()
      XCTAssertTrue(rotate.wait(for: \.label, toEqual: "切到竖屏", timeout: 3))
    }
    for (action, target) in [("rewind", "00:00"), ("skip", "00:10"), ("skip", "00:20"), ("rewind", "00:10")] {
      jump.press(forDuration: 0.7)
      XCTAssertFalse(app.buttons["cancelTime"].exists)
      if tablet && target == "00:00" {
        let back = app.buttons["rewind"]
        let forward = app.buttons["skip"]
        XCTAssertTrue(back.waitForExistence(timeout: 4))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Rotated step buttons"
        shot.lifetime = .keepAlways
        add(shot)
        print("Rotated steps", back.frame, forward.frame)
        XCTAssertLessThanOrEqual(back.frame.maxY, forward.frame.minY)
      }
      app.buttons[action].tap()
      if target == "00:00" {
        XCTAssertTrue(app.staticTexts["tapNotice"].wait(for: \.label, toEqual: "已到片头 · 00:00", timeout: 2))
      }
      XCTAssertTrue(elapsed.wait(for: \.label, toEqual: target, timeout: 5), elapsed.label)
      XCTAssertEqual(toggle.label, "播放")
      XCTAssertEqual(slider.value as? String, target)
    }
    if tablet {
      rotate.tap()
      XCTAssertTrue(rotate.wait(for: \.label, toEqual: "切到横屏", timeout: 3))
    }
    jump.tap()
    app.buttons["cancelTime"].tap()
    sleep(2)
    XCTAssertEqual(toggle.label, "播放")
    XCTAssertEqual(elapsed.label, "00:10")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    XCTAssertTrue(play.label.hasSuffix("00:10"), play.label)
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    play.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    XCTAssertGreaterThanOrEqual(elapsed.label, "00:10")
    XCTAssertLessThan(elapsed.label, "00:15")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testFastJumpPause() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-doubleTapSeconds", "10"])
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    play.tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    chooseSpeed(app, "8×")
    let pause = app.buttons["Play/Pause"].firstMatch
    let slider = app.sliders["Current position"].firstMatch
    var stopped = ""
    for x in [0.73, 0.27, 0.73] {
      if !stopped.isEmpty { pause.tap() }
      app.typeKey(x > 0.5 ? .rightArrow : .leftArrow, modifierFlags: .command)
      pause.tap()
      sleep(2)
      XCTAssertEqual(pause.label, "播放")
      stopped = try XCTUnwrap(slider.value as? String)
      print("Paused clock", stopped, elapsed.label)
      XCTAssertEqual(elapsed.label, stopped)
    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    XCTAssertTrue(play.label.hasSuffix(stopped), play.label)
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testFastJumpProgress() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-doubleTapSeconds", "10"])
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    play.tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    chooseSpeed(app, "8×")
    app.typeKey(.rightArrow, modifierFlags: .command)
    XCTAssertTrue(app.staticTexts["tapNotice"].waitForExistence(timeout: 1))
    func seconds(_ label: String) throws -> Int {
      let parts = label.suffix(5).split(separator: ":")
      return try XCTUnwrap(Int(parts.first ?? "")) * 60 + XCTUnwrap(Int(parts.last ?? ""))
    }
    let target = try seconds(elapsed.label)
    sleep(3)
    let advanced = try seconds(elapsed.label)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    print("Fast jump", target, advanced, play.label)
    XCTAssertGreaterThan(advanced, target + 8)
    XCTAssertGreaterThanOrEqual(try seconds(play.label), advanced)
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testHourScrubber() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "YES"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let slider = app.sliders["Current position"].firstMatch
    XCTAssertTrue(slider.waitForExistence(timeout: 12))
    app.buttons["Play/Pause"].firstMatch.tap()
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    if tablet {
      XCUIDevice.shared.orientation = .landscapeLeft
      XCTAssertGreaterThan(app.frame.width, app.frame.height)
      sleep(1)
      print("Landscape scrub geometry", app.frame, slider.frame, slider.isHittable, app.buttons["Play/Pause"].firstMatch.frame)
      let shot = XCTAttachment(screenshot: app.screenshot())
      shot.name = "Landscape bar"
      shot.lifetime = .keepAlways
      add(shot)
      XCTAssertEqual(slider.label, "播放进度")
      XCTAssertTrue(slider.isEnabled)
      slider.adjust(toNormalizedSliderPosition: 0.25)
      let quarter = app.staticTexts["elapsed"]
      sleep(1)
      print("Quarter slider", quarter.label, slider.value as? String ?? "")
      let seconds = quarter.label.split(separator: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 }
      // Normalized adjustment synthesizes a drag. Measure its error in track points.
      XCTAssertEqual(Double(seconds) / 3624 * slider.frame.width, slider.frame.width / 4, accuracy: 3)
      XCTAssertEqual(slider.frame.height, 44, accuracy: 1)
      XCTAssertEqual(slider.value as? String, quarter.label)
      let point = slider.frame
      let mid = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.midX, dy: point.midY))
      mid.withOffset(CGVector(dx: -80, dy: 0)).press(forDuration: 0.1, thenDragTo: mid)
      sleep(1)
      let actual = app.staticTexts["elapsed"].label
      print("Landscape drag landed", actual)
      XCTAssertTrue(actual.hasPrefix("30:") || actual.hasPrefix("29:"), actual)
      slider.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
      sleep(1)
      let exact = quarter.label.split(separator: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 }
      print("Quarter tap", quarter.label)
      XCTAssertEqual(exact, 906, accuracy: 3)
      XCTAssertEqual(slider.value as? String, quarter.label)
    }
    defer { if tablet { XCUIDevice.shared.orientation = .portrait } }
    let initial = slider.frame
    app.buttons["timeJump"].tap()
    let input = app.textFields["timeInput"]
    XCTAssertTrue(input.waitForExistence(timeout: 5))
    input.tap()
    input.typeText("1:00:05")
    app.buttons["submitTime"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "1:00:05", timeout: 6))
    sleep(1)
    let hour = slider.frame
    print("Hour slider", initial, hour)
    if app.frame.width < 460 {
      XCTAssertGreaterThanOrEqual(hour.width, app.frame.width - 235)
      XCTAssertGreaterThanOrEqual(hour.height, 44)
    }
    XCTAssertEqual(initial.minX, hour.minX, accuracy: 1)
    XCTAssertEqual(initial.width, hour.width, accuracy: 1)
    // The visible thumb is inset from the edge even when progress is almost 100%.
    let nearEnd = slider.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
      .withOffset(CGVector(dx: -8, dy: 0))
    nearEnd.press(forDuration: 0.12, thenDragTo: nearEnd.withOffset(CGVector(dx: 0, dy: -100)))
    sleep(1)
    print("Vertical lift near end", clock.label)
    XCTAssertEqual(clock.label, "1:00:05")
    let start = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5))
    let middle = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    start.press(forDuration: 0.1, thenDragTo: middle, withVelocity: .fast, thenHoldForDuration: 6)
    XCTAssertFalse(app.staticTexts["scrubPreview"].exists)
    XCTAssertTrue(clock.label.hasPrefix("30:") || clock.label.hasPrefix("29:"), clock.label)
    let paused = clock.label
    sleep(2)
    XCTAssertEqual(clock.label, paused)
    let thumbEdge = middle.withOffset(CGVector(dx: 5, dy: 0))
    thumbEdge.press(forDuration: 0.12, thenDragTo: thumbEdge.withOffset(CGVector(dx: 0, dy: -100)))
    sleep(1)
    print("Vertical lift at midpoint", paused, clock.label)
    XCTAssertEqual(clock.label, paused)
    // A natural upward lift may drift by a couple of points before fine mode starts.
    thumbEdge.press(forDuration: 0.12, thenDragTo: thumbEdge.withOffset(CGVector(dx: -2, dy: -100)))
    sleep(1)
    print("Slight drift while paused", paused, clock.label)
    XCTAssertEqual(clock.label, paused)
    app.buttons["Play/Pause"].firstMatch.tap()
    middle.press(forDuration: 0.1, thenDragTo: middle.withOffset(CGVector(dx: 2, dy: -100)),
                 withVelocity: .slow, thenHoldForDuration: 4)
    sleep(1)
    let before = paused.split(separator: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 }
    let after = clock.label.split(separator: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 }
    print("Lift while playing", paused, clock.label)
    XCTAssertTrue((4...10).contains(after - before))
    middle.press(forDuration: 0.1, thenDragTo: middle.withOffset(CGVector(dx: 8, dy: -180)),
                 withVelocity: .slow, thenHoldForDuration: 4)
    sleep(1)
    let held = clock.label.split(separator: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 }
    print("Held forward fine scrub", after, held)
    XCTAssertTrue((4...10).contains(held - after))
    XCTAssertFalse(app.buttons["undoPlaybackSwipe"].exists)
    app.buttons["Play/Pause"].firstMatch.tap()
    let lifted = middle.withOffset(CGVector(dx: initial.width * 0.35, dy: -160))
    middle.press(forDuration: 0.1, thenDragTo: lifted, withVelocity: .slow, thenHoldForDuration: 0.4)
    sleep(1)
    let parts = clock.label.split(separator: ":").compactMap { Int($0) }
    XCTAssertEqual(parts.count, 2)
    print("Fine scrub result", clock.label)
    XCTAssertTrue((31...39).contains(try XCTUnwrap(parts.first)), clock.label)
    XCTAssertFalse(app.staticTexts["scrubPreview"].exists)
    // Only active playback starts the five-second idle timer.
    app.buttons["Play/Pause"].firstMatch.tap()
    let resumed = clock.label
    sleep(2)
    XCTAssertNotEqual(clock.label, resumed)
    let backward = middle.withOffset(CGVector(dx: -initial.width * 0.35, dy: -160))
    middle.press(forDuration: 0.1, thenDragTo: backward, withVelocity: .slow, thenHoldForDuration: 6)
    XCTAssertTrue(slider.exists)
    XCTAssertFalse(app.staticTexts["scrubPreview"].exists)
    let playing = clock.label
    let minutes = try XCTUnwrap(Int(playing.prefix(2)))
    print("Playing backward fine scrub", playing)
    XCTAssertTrue((21...29).contains(minutes), playing)
    sleep(2)
    XCTAssertTrue(slider.exists)
    XCTAssertGreaterThan(clock.label, playing)
    XCTAssertTrue(slider.waitForNonExistence(timeout: 7))
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.37, dy: 0.4)).tap()
    XCTAssertTrue(slider.waitForExistence(timeout: 3))
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testLargeDock() throws {
    continueAfterFailure = false
    let series = ProcessInfo.processInfo.environment["WWP_LARGE_SERIES"]
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    if tablet { XCUIDevice.shared.orientation = .landscapeLeft }
    defer { if XCUIDevice.shared.orientation.isLandscape { XCUIDevice.shared.orientation = .portrait } }
    let app = try launchFixture(arguments: ["-emailOnlyFixture", "-autoHidePlayback", "NO", "-UIPreferredContentSizeCategoryName",
                                            "UICTContentSizeCategoryAccessibilityXXXL"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    let work = app.buttons["work-test/item"]
    if work.frame.midY >= app.buttons["tab-search"].frame.minY { app.swipeUp() }
    work.tap()
    let title = app.staticTexts["detailTitle"]
    XCTAssertTrue(title.waitForExistence(timeout: 5))
    if app.frame.width < 600 {
      XCTAssertGreaterThan(title.frame.width, app.frame.width * 0.75)
    }
    let detailShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    detailShot.name = "Large detail"
    detailShot.lifetime = .keepAlways
    add(detailShot)
    if tablet {
      let poster = app.descendants(matching: .any)["detailPoster"].firstMatch
      XCTAssertGreaterThan(app.frame.width, app.frame.height)
      XCTAssertTrue(poster.exists)
      XCTAssertLessThan(poster.frame.maxX, title.frame.minX)
    }
    let play = app.buttons["stream"]
    print("Large detail frames", app.frame, title.frame, play.frame, app.buttons["tab-search"].frame)
    if series == "1" || series == "2" {
      XCTAssertTrue(app.staticTexts["selectedSpecs"].label.contains("2160"))
      if tablet { XCTAssertTrue(app.buttons["versions"].label.contains("2160"), app.buttons["versions"].label) }
      if series == "2" {
        let next = app.buttons["nextVersion"]
        XCTAssertTrue(next.isHittable)
        next.tap()
        XCTAssertFalse(next.isEnabled)
        XCTAssertTrue(app.staticTexts["selectedSpecs"].label.contains("1080"))
        if tablet {
          let poster = app.descendants(matching: .any)["detailPoster"].firstMatch
          for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            let landscape = orientation == .landscapeLeft
            XCTAssertEqual(app.frame.width > app.frame.height, landscape)
            if landscape {
              XCTAssertTrue(poster.waitForExistence(timeout: 4))
              XCTAssertLessThan(poster.frame.maxX, title.frame.minX)
            } else {
              XCTAssertTrue(poster.waitForNonExistence(timeout: 4))
            }
            XCTAssertFalse(next.isEnabled)
            XCTAssertTrue(app.staticTexts["selectedSpecs"].label.contains("1080"))
            XCTAssertTrue(play.isHittable)
            XCTAssertLessThanOrEqual(play.frame.maxY, app.buttons["tab-search"].frame.minY)
            let picker = app.buttons["versions"]
            if landscape {
              XCTAssertTrue(picker.label.contains("1080"), picker.label)
              XCTAssertFalse(picker.label.contains("2160"))
            }
            print("Rotated detail", app.frame, title.frame, play.frame, picker.label)
          }
        }
      }
      XCTAssertGreaterThan(app.buttons["automaticNext"].frame.minY, play.frame.maxY)
    }
    XCTAssertTrue(play.isHittable)
    XCTAssertLessThanOrEqual(play.frame.maxY, app.buttons["tab-search"].frame.minY)
    app.buttons["stream"].tap()
    let minimize = app.buttons["minimizeStream"]
    XCTAssertTrue(minimize.waitForExistence(timeout: 15))
    minimize.tap()
    let expand = app.buttons["expandStream"]
    XCTAssertTrue(expand.waitForExistence(timeout: 5))
    XCTAssertTrue(expand.label.contains("Polar Lake"))
    XCTAssertTrue(expand.label.contains(series == "2" ? "第二集" : "第一集"))
    let toggle = app.buttons["miniToggle"]
    toggle.tap()
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 4))
    let rewind = app.buttons["miniRewind"]
    XCTAssertTrue(rewind.waitForExistence(timeout: 4))
    XCTAssertTrue(expand.label.contains("已暂停、总时长 1:00:24、"), expand.label)
    print("Large mini controls", expand.frame, rewind.frame, toggle.frame, app.buttons["miniClose"].frame)
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "Large dock"
    shot.lifetime = .keepAlways
    add(shot)
    XCTAssertLessThanOrEqual(expand.frame.maxX, rewind.frame.minX)
    XCTAssertLessThanOrEqual(rewind.frame.maxX, toggle.frame.minX)
    XCTAssertGreaterThanOrEqual(rewind.frame.width, 44)
    XCTAssertGreaterThanOrEqual(rewind.frame.height, 44)
    for button in [expand, rewind, toggle, app.buttons["miniClose"], app.buttons["tab-playing"]] {
      XCTAssertTrue(button.isHittable)
    }
    if series == "2" {
      let center = app.buttons["tab-playing"]
      app.buttons["tab-discover"].tap()
      XCTAssertTrue((center.value as? String)?.hasSuffix("，第二集") == true)
      if tablet {
        let pausedLabel = expand.label
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
          XCUIDevice.shared.orientation = orientation
          XCTAssertEqual(app.frame.width > app.frame.height, orientation.isLandscape)
          XCTAssertTrue(expand.waitForExistence(timeout: 5))
          XCTAssertEqual(expand.label, pausedLabel)
          XCTAssertEqual(toggle.label, "播放")
          XCTAssertTrue((center.value as? String)?.hasSuffix("，第二集") == true)
          XCTAssertLessThanOrEqual(expand.frame.maxX, rewind.frame.minX)
          XCTAssertLessThanOrEqual(app.buttons["miniClose"].frame.maxY, center.frame.minY)
          for button in [expand, rewind, toggle, app.buttons["miniClose"], center] {
            XCTAssertTrue(button.isHittable, button.identifier)
          }
          if orientation == .portrait {
            let portrait = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            let result = app.buttons["work-test/item"]
            XCTAssertTrue(result.waitForExistence(timeout: 5))
            XCTAssertTrue(result.label.contains("已看 <1%"), result.label)
            portrait.name = "Portrait dock"
            portrait.lifetime = .keepAlways
            add(portrait)
          }
        }
      }
      center.tap()
      let elapsed = app.sliders["Current position"].firstMatch
      XCTAssertTrue(elapsed.waitForExistence(timeout: 5))
      let toggleFull = app.buttons["Play/Pause"].firstMatch
      XCTAssertEqual(toggleFull.label, "播放")
      let initial = try XCTUnwrap(elapsed.value as? String)
      toggleFull.tap()
      sleep(3)
      toggleFull.tap()
      let stopped = try XCTUnwrap(elapsed.value as? String)
      XCTAssertNotEqual(stopped, initial)
      minimize.tap()
      app.buttons["tab-home"].tap()
      center.tap()
      XCTAssertTrue(elapsed.waitForExistence(timeout: 5))
      XCTAssertEqual(elapsed.value as? String, stopped)
      XCTAssertEqual(toggleFull.label, "播放")
    } else {
      expand.tap()
    }
    XCTAssertTrue(minimize.waitForExistence(timeout: 5))
    app.buttons["closeStream"].tap()
    if app.frame.width < 600 {
      app.swipeUp()
      let want = app.buttons["mark-wantToWatch"]
      let watched = app.buttons["mark-watched"]
      XCTAssertTrue(want.waitForExistence(timeout: 4))
      XCTAssertGreaterThanOrEqual(watched.frame.minY, want.frame.maxY)
    }
    app.buttons["tab-profile"].tap()
    app.swipeUp()
    app.buttons["profileLogout"].tap()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
    if tablet {
      let email = app.textFields["email"]
      XCTAssertTrue(email.waitForExistence(timeout: 4))
      XCUIDevice.shared.orientation = .portrait
      XCTAssertLessThan(app.frame.width, app.frame.height)
      email.tap()
      email.typeText("viewer@example.test")
      XCTAssertEqual(email.value as? String, "viewer@example.test")
    }
  }

  @MainActor
  func testDockZone() throws {
    continueAfterFailure = false
    let capture = ProcessInfo.processInfo.environment["WWP_CAPTURE_ZONE"] == "1"
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"] + (capture ? ["-simulatePrivateCapture"] : []))
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let minimize = app.buttons["minimizeStream"]
    XCTAssertTrue(minimize.waitForExistence(timeout: 15))
    sleep(2)
    let start = app.staticTexts["elapsed"].label
    if capture {
      app.buttons["lockPlayback"].tap()
      app.buttons["unlockPlayback"].tap()
    }
    minimize.tap()
    app.navigationBars.buttons.firstMatch.tap()
    let zone = app.buttons["openZone"]
    XCTAssertTrue(zone.waitForExistence(timeout: 5))
    zone.tap()
    let alert = app.alerts.firstMatch
    XCTAssertTrue(alert.waitForExistence(timeout: 4))
    XCTAssertFalse(app.secureTextFields["parentPIN"].exists)
    func cancelEntry() {
      XCTAssertTrue(alert.waitForExistence(timeout: 4))
      XCTAssertEqual(alert.buttons["停止播放并继续"].exists, !capture)
      alert.buttons[capture ? "知道了" : "取消"].tap()
      XCTAssertTrue(app.buttons["miniToggle"].waitForExistence(timeout: 4))
    }
    cancelEntry()
    app.buttons["tab-profile"].tap()
    app.buttons["profileZone"].tap()
    cancelEntry()
    app.buttons["tab-home"].tap()
    app.buttons["tab-playing"].tap()
    XCTAssertTrue(minimize.waitForExistence(timeout: 4))
    XCTAssertGreaterThan(app.staticTexts["elapsed"].label, start)
    if capture {
      app.buttons["closeStream"].tap()
      zone.tap()
      XCTAssertTrue(app.staticTexts["privateCaptureNotice"].waitForExistence(timeout: 5))
      app.buttons["endTestCapture"].tap()
    } else {
      minimize.tap()
      zone.tap()
      alert.buttons["停止播放并继续"].tap()
    }
    if capture {
      // This fixture has no PIN yet. Capture revokes the post-login setup window.
      XCTAssertTrue(app.buttons["verifySetup"].waitForExistence(timeout: 6))
      XCTAssertFalse(app.secureTextFields["parentPIN"].exists)
    } else {
      XCTAssertTrue(app.secureTextFields["parentPIN"].waitForExistence(timeout: 6))
    }
    XCTAssertFalse(app.buttons["expandStream"].exists)
    XCTAssertFalse(app.buttons["zone-bl"].exists)
    app.buttons["cancelZone"].tap()
    XCTAssertTrue(zone.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["miniToggle"].exists)
    app.buttons["tab-profile"].tap()
    app.buttons["profileLogout"].tap()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testPlaybackDock() throws {
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    XCUIDevice.shared.orientation = tablet ? .landscapeLeft : .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    let tabs = ["home","search","playing","discover","profile"].map { app.buttons["tab-" + $0] }
    func rotateDock(_ orientation: UIDeviceOrientation) {
      guard tablet else { return }
      XCUIDevice.shared.orientation = orientation
      let deadline = Date().addingTimeInterval(5)
      while (app.frame.width > app.frame.height) != orientation.isLandscape && Date() < deadline {
        usleep(100_000)
      }
      XCTAssertEqual(app.frame.width > app.frame.height, orientation.isLandscape)
      for button in tabs + [app.buttons["miniToggle"], app.buttons["miniClose"]] {
        XCTAssertTrue(button.isHittable, button.identifier)
      }
    }
    func capture(_ name: String) {
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = name + " layout"
      shot.lifetime = .keepAlways
      add(shot)
    }
    for tab in tabs {
      XCTAssertTrue(tab.isHittable)
      XCTAssertGreaterThan(tab.frame.midY, app.frame.height * 0.78)
    }
    XCTAssertFalse(app.buttons["本地片库"].exists)
    capture("Home")
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    XCTAssertTrue(play.waitForExistence(timeout: 8))
    if tablet {
      let poster = app.descendants(matching: .any)["detailPoster"].firstMatch
      XCTAssertTrue(poster.waitForExistence(timeout: 5))
      XCTAssertLessThan(poster.frame.maxX, play.frame.minX)
      XCTAssertGreaterThan(poster.frame.width, 200)
    }
    capture("Detail")
    play.tap()
    let close = app.buttons["closeStream"]
    let minimize = app.buttons["minimizeStream"]
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(minimize.waitForExistence(timeout: 15))
    sleep(2)
    let initial = elapsed.label
    let title = app.staticTexts["playingTitle"]
    XCTAssertEqual(title.label, "极夜之湖")
    XCTAssertGreaterThanOrEqual(title.frame.width, 58)
    XCTAssertLessThanOrEqual(title.frame.maxX, app.frame.width)
    XCTAssertTrue(minimize.isHittable)
    print("Header frames", app.frame, title.frame, minimize.frame)
    capture("Player")
    minimize.tap()
    XCTAssertTrue(tabs[2].waitForExistence(timeout: 4))
    XCTAssertTrue(app.buttons["miniToggle"].waitForExistence(timeout: 4))
    if close.exists { print("Collapsed player close", close.frame, close.isEnabled, close.isHittable) }
    XCTAssertFalse(close.exists && close.isHittable && close.isEnabled)
    tabs[4].tap()
    XCTAssertTrue(app.buttons["profileHistory"].waitForExistence(timeout: 4))
    sleep(3)
    rotateDock(.portrait)
    capture("Dock")
    tabs[2].tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 4))
    XCTAssertGreaterThan(elapsed.label, initial)
    print("Restored live player", initial, elapsed.label)
    let toggle = app.buttons["Play/Pause"].firstMatch
    toggle.tap()
    var stopped = elapsed.label
    minimize.tap()
    tabs[0].tap()
    let miniTitle = app.buttons["expandStream"]
    XCTAssertTrue(miniTitle.label.contains("已暂停、总时长 1:00:24、"), miniTitle.label)
    XCTAssertTrue(miniTitle.label.hasSuffix(stopped), miniTitle.label)
    capture("Paused dock")
    XCTAssertEqual(play.label, "返回播放")
    play.tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 4))
    XCTAssertEqual(toggle.label, "播放")
    XCTAssertEqual(elapsed.label, stopped)
    minimize.tap()
    tabs[3].tap()
    XCTAssertTrue(app.buttons["shuffleAgain"].waitForExistence(timeout: 5))
    tabs[1].tap()
    let query = app.textFields["onlineQuery"]
    XCTAssertTrue(query.waitForExistence(timeout: 5))
    query.tap()
    query.typeText("a+")
    XCTAssertTrue(tabs[2].isHittable)
    XCTAssertTrue((tabs[2].value as? String)?.contains("已暂停") == true)
    tabs[2].tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 4))
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
    XCTAssertEqual(toggle.label, "播放")
    XCTAssertEqual(elapsed.label, stopped)
    minimize.tap()
    XCTAssertTrue(query.waitForExistence(timeout: 4))
    XCTAssertEqual(query.value as? String, "a+")
    query.tap()
    query.typeText("b\n")
    let hit = app.buttons.matching(NSPredicate(format: "label CONTAINS '搜索命中'")).firstMatch
    XCTAssertTrue(hit.waitForExistence(timeout: 6))
    tabs[3].tap()
    XCTAssertTrue(app.buttons["shuffleAgain"].isHittable)
    XCTAssertFalse(hit.exists && hit.isHittable)
    tabs[1].tap()
    rotateDock(.landscapeRight)
    XCTAssertEqual(query.value as? String, "a+b")
    XCTAssertTrue(hit.isHittable)
    if ProcessInfo.processInfo.environment["WWP_LIVE_POSTER"] == "1" {
      func expectBadge(_ amount: String, timeout: TimeInterval = 4) {
        let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已看 " + amount), object: hit)
        XCTAssertEqual(XCTWaiter.wait(for: [match], timeout: timeout), .completed, hit.label)
      }
      expectBadge("<1%")
      let miniToggle = app.buttons["miniToggle"]
      miniToggle.tap()
      expectBadge("1%", timeout: 40)
      miniToggle.tap()
      XCTAssertTrue(miniToggle.wait(for: \.label, toEqual: "播放", timeout: 3))
      print("Live poster", miniTitle.label, hit.label)
      app.buttons["miniRewind"].tap()
      expectBadge("<1%")
      app.buttons["miniUndoRewind"].tap()
      expectBadge("1%")
      tabs[2].tap()
      XCTAssertTrue(elapsed.waitForExistence(timeout: 4))
      stopped = elapsed.label
      XCTAssertTrue(stopped >= "00:36" && stopped < "00:46", stopped)
      minimize.tap()
      XCTAssertTrue(hit.waitForExistence(timeout: 5))
    }
    hit.tap()
    XCTAssertEqual(play.label, "返回播放")
    tabs[4].tap()
    tabs[1].tap()
    XCTAssertEqual(play.label, "返回播放")
    tabs[2].tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 5))
    XCTAssertEqual(elapsed.label, stopped)
    XCTAssertEqual(toggle.label, "播放")
    minimize.tap()
    app.buttons["miniToggle"].tap()
    sleep(2)
    tabs[2].tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 4))
    XCTAssertGreaterThan(elapsed.label, stopped)
    close.tap()
    XCTAssertTrue(tabs[0].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["miniClose"].exists)
    tabs[4].tap()
    app.buttons["profileLogout"].tap()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testDockHistoryAuto() throws {
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    if tablet { XCUIDevice.shared.orientation = .landscapeLeft }
    defer { if tablet { XCUIDevice.shared.orientation = .portrait } }
    try verifyDockAuto(cancel: false, history: true)
  }

  @MainActor
  func testDockHistoryCancel() throws { try verifyDockAuto(cancel: true, history: true) }

  @MainActor
  func testDockAuto() throws { try verifyDockAuto(cancel: false) }

  @MainActor
  func testDockCancelAuto() throws { try verifyDockAuto(cancel: true) }

  @MainActor
  func testDockReopenAuto() throws { try verifyDockAuto(cancel: true, immediate: true) }

  @MainActor
  private func verifyDockAuto(cancel: Bool, immediate: Bool = false, history: Bool = false) throws {
    let app = try launchEmailViewer()
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    play.tap()
    let auto = app.buttons["streamAutoplay"]
    XCTAssertTrue(auto.waitForExistence(timeout: 12))
    auto.tap()
    app.buttons["minimizeStream"].tap()
    let mini = app.buttons["expandStream"]
    XCTAssertTrue(mini.label.contains("第一集"))
    func percent() -> Int? {
      Int((mini.value as? String ?? "").filter { $0.isNumber })
    }
    let initial = try XCTUnwrap(percent())
    sleep(2)
    let advanced = try XCTUnwrap(percent())
    XCTAssertGreaterThan(advanced, initial)
    let firstRow = app.buttons["history-demo/episode"]
    let nextRow = app.buttons["history-demo/next"]
    func verifyActive(_ row: XCUIElement, episode: String) {
      let predicate = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", episode, "正在播放")
      let active = XCTNSPredicateExpectation(predicate: predicate, object: row)
      XCTAssertEqual(XCTWaiter.wait(for: [active], timeout: 5), .completed)
      print("History during autoplay", row.label)
    }
    if history {
      app.navigationBars.buttons.firstMatch.tap()
      app.buttons["tab-profile"].tap()
      app.buttons["profileHistory"].tap()
      verifyActive(firstRow, episode: "第一集")
    }
    let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "第二集"), object: mini)
    XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 32), .completed)
    let newSpeed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label MATCHES %@", #".*第二集、设备 ↓ [0-9]+[.,][0-9] [KM]B/s"#), object: mini)
    XCTAssertEqual(XCTWaiter.wait(for: [newSpeed], timeout: 3), .completed)
    XCTAssertNil(percent())
    XCTAssertFalse(app.buttons["miniReconnect"].exists)
    print("Waiting for second episode", mini.label)
    if history {
      XCTAssertFalse(firstRow.exists && firstRow.label.contains("正在播放"))
      XCTAssertFalse(app.staticTexts["暂无观看进度"].exists)
      let back = app.buttons["historyReturnToPlayer"]
      XCTAssertTrue(back.waitForExistence(timeout: 1))
      XCTAssertEqual(back.label, "返回播放，极夜之湖")
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = "History waiting"
      shot.lifetime = .keepAlways
      add(shot)
      XCTAssertTrue(mini.label.contains("B/s"))
      if cancel {
        app.buttons["miniClose"].tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 3))
        let empty = app.staticTexts["暂无观看进度"]
        XCTAssertTrue(empty.waitForExistence(timeout: 3))
        sleep(6) // Wait beyond the delayed grant to catch late playback.
        XCTAssertFalse(back.exists || mini.exists || app.buttons["closeStream"].exists)
        XCTAssertFalse(firstRow.exists || nextRow.exists)
        XCTAssertTrue(empty.exists)
        XCTAssertEqual(app.buttons["tab-playing"].value as? String, "当前没有播放中的影片")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["profileLogout"].tap()
        XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
        return
      }
      back.tap()
      let minimize = app.buttons["minimizeStream"]
      XCTAssertTrue(minimize.waitForExistence(timeout: 3))
      minimize.tap()
      XCTAssertTrue(mini.waitForExistence(timeout: 3))
    }
    if cancel {
      app.buttons["miniClose"].tap()
      XCTAssertTrue(mini.waitForNonExistence(timeout: 3))
      if !immediate { sleep(6) }
      XCTAssertFalse(mini.exists || app.buttons["closeStream"].exists)
      XCTAssertTrue(play.isEnabled)
      XCTAssertNotEqual(play.label, "返回播放")
      XCTAssertTrue(app.buttons["versions"].label.contains("第二集"))
      play.tap()
      let clock = app.staticTexts["elapsed"]
      XCTAssertTrue(clock.waitForExistence(timeout: 10))
      XCTAssertTrue((clock.value as? String)?.contains("第二集") == true)
      let start = clock.label
      sleep(immediate ? 6 : 2)
      XCTAssertGreaterThan(clock.label, start)
      XCTAssertFalse(mini.exists || app.buttons["retryStream"].exists)
      print("Manually restarted episode", start, clock.label)
      app.buttons["closeStream"].tap()
      app.buttons["tab-profile"].tap()
      app.buttons["profileLogout"].tap()
      XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
      return
    }
    let deadline = Date().addingTimeInterval(10)
    while percent() == nil && Date() < deadline { usleep(150000) }
    let next = try XCTUnwrap(percent())
    print("Mini progress", initial, advanced, next)
    XCTAssertLessThan(next, advanced)
    XCTAssertTrue(mini.label.contains("第二集"))
    XCTAssertFalse(mini.label.contains("B/s"), mini.label)
    if history {
      verifyActive(nextRow, episode: "第二集")
      XCTAssertFalse(app.buttons["historyReturnToPlayer"].exists)
      XCTAssertFalse(firstRow.exists && firstRow.label.contains("正在播放"))
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = "History switch"
      shot.lifetime = .keepAlways
      add(shot)
      app.buttons["tab-playing"].tap()
    } else {
      XCTAssertEqual(play.label, "返回播放")
      play.tap()
    }
    let second = app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND value CONTAINS %@", "elapsed", "第二集")).firstMatch
    XCTAssertTrue(second.waitForExistence(timeout: 8))
    app.buttons["closeStream"].tap()
    if history { app.navigationBars.buttons.firstMatch.tap() }
    app.buttons["tab-profile"].tap()
    app.buttons["profileLogout"].tap()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testHomeCardPlayback() throws {
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    XCUIDevice.shared.orientation = tablet ? .landscapeLeft : .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let size = tablet ? [] : ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    let app = try launchFixture(arguments: ["-emailOnlyFixture"] + size)
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app, passwordPromptWait: 4)
    let home = app.buttons["tab-home"]
    func reveal(_ button: XCUIElement) {
      XCTAssertTrue(button.waitForExistence(timeout: 6))
      for _ in 0..<4 {
        let bottom = app.buttons["miniToggle"].exists ? app.buttons["miniToggle"].frame.minY : home.frame.minY
        if button.frame.maxY < bottom && button.isHittable { break }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.65))
          .press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.4)),
                 withVelocity: .slow, thenHoldForDuration: 0.3)
      }
      XCTAssertTrue(button.isHittable)
    }
    let work = app.buttons["work-test/item"]
    reveal(work)
    work.tap()
    let stream = app.buttons["stream"]
    XCTAssertTrue(stream.waitForExistence(timeout: 6))
    stream.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    let clock = app.staticTexts[tablet ? "elapsed" : "transportTimes"]
    func position() -> String { clock.label.components(separatedBy: " / ")[0] }
    let toggle = app.buttons["Play/Pause"].firstMatch
    let quick = app.buttons["quickResume-demo/episode"]
    let remove = app.buttons["remove-demo/episode"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    sleep(5)
    toggle.tap()
    let saved = position()
    XCTAssertGreaterThanOrEqual(saved, "00:04")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(stream.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    app.buttons["tab-playing"].tap()
    let history = app.buttons["history-demo/episode"]
    XCTAssertTrue(history.waitForExistence(timeout: 5))
    XCTAssertTrue(history.label.contains(saved + " / 1:00:24"), history.label)
    XCTAssertTrue(quick.isHittable && remove.isHittable)
    XCTAssertFalse(history.frame.intersects(quick.frame) || history.frame.intersects(remove.frame))
    if !tablet { XCTAssertLessThanOrEqual(history.frame.maxY, quick.frame.minY) }
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "Playback history"
    shot.lifetime = .keepAlways
    add(shot)
    remove.tap()
    XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 4))
    app.alerts.buttons["取消"].tap()
    XCTAssertTrue(history.exists)
    if tablet {
      app.buttons["tab-profile"].tap()
      app.buttons["profileHistory"].tap()
      XCTAssertTrue(history.waitForExistence(timeout: 5))
      XCTAssertTrue(history.label.contains(saved + " / 1:00:24"), history.label)
      XCTAssertTrue(quick.isHittable && remove.isHittable)
      XCTAssertFalse(history.frame.intersects(quick.frame) || history.frame.intersects(remove.frame))
      app.navigationBars.buttons.firstMatch.tap()
    }
    home.tap()
    reveal(quick)
    XCTAssertTrue(quick.label.contains(saved) && quick.label.contains("继续播放"), quick.label)
    XCTAssertTrue(remove.isEnabled)
    quick.tap()
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    let resumed = position()
    print("Home playback", saved, resumed)
    XCTAssertGreaterThanOrEqual(resumed, saved)
    sleep(2)
    XCTAssertGreaterThan(position(), resumed)
    toggle.tap()
    let paused = position()
    app.buttons["minimizeStream"].tap()
    XCTAssertTrue(app.buttons["miniToggle"].waitForExistence(timeout: 5))
    if !quick.exists { app.navigationBars.buttons.firstMatch.tap() }
    reveal(quick)
    XCTAssertTrue(quick.label.contains(paused) && quick.label.contains("返回播放"), quick.label)
    XCTAssertFalse(remove.isEnabled)
    quick.tap()
    XCTAssertTrue(clock.waitForExistence(timeout: 5))
    XCTAssertEqual(position(), paused)
    XCTAssertEqual(toggle.label, "播放")
    print("Home returned paused", paused)
    app.buttons["closeStream"].tap()
    if !home.waitForExistence(timeout: 4) { XCTFail("Home tab missing"); return }
    if !quick.exists { app.navigationBars.buttons.firstMatch.tap() }
    logoutFromCatalog(app)
  }

  @MainActor
  func testDockResume() throws {
    let app = try launchEmailViewer()
    let center = app.buttons["tab-playing"]
    func showsDestination(_ value: String) -> Bool {
      app.buttons.matching(NSPredicate(format: "identifier == %@ AND value == %@", "tab-playing", value))
        .firstMatch.waitForExistence(timeout: 3)
    }
    XCTAssertEqual(center.value as? String, "当前没有播放中的影片")
    center.tap()
    XCTAssertTrue(app.buttons["findMovie"].waitForExistence(timeout: 4))
    app.buttons["tab-home"].tap()
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let minimize = app.buttons["minimizeStream"]
    XCTAssertTrue(minimize.waitForExistence(timeout: 12))
    let slider = app.sliders["Current position"].firstMatch
    XCTAssertTrue(slider.waitForExistence(timeout: 3))
    sleep(2)
    minimize.tap()
    XCTAssertTrue(slider.waitForNonExistence(timeout: 3))
    app.navigationBars.buttons.firstMatch.tap()
    app.buttons["tab-profile"].tap()
    app.buttons["profileHistory"].tap()
    let liveRow = app.buttons["history-demo/episode"]
    XCTAssertTrue(liveRow.waitForExistence(timeout: 5))
    func checkHistoryStatus(_ status: String) {
      let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", status), object: liveRow)
      XCTAssertEqual(XCTWaiter.wait(for: [match], timeout: 4), .completed)
      print("Live status", liveRow.label)
    }
    checkHistoryStatus("正在播放")
    let previous = liveRow.label
    sleep(6)
    XCTAssertNotEqual(previous, liveRow.label)
    let toggle = app.buttons["miniToggle"]
    XCTAssertEqual(center.value as? String, "返回播放，极夜之湖")
    toggle.tap()
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 3))
    XCTAssertTrue(showsDestination("已暂停，返回播放，极夜之湖"))
    checkHistoryStatus("已暂停")
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "Active history"
    shot.lifetime = .keepAlways
    add(shot)
    center.tap()
    XCTAssertTrue(minimize.waitForExistence(timeout: 4))
    XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "播放")
    XCTAssertTrue(slider.waitForExistence(timeout: 3))
    XCTAssertEqual(slider.value as? String, app.staticTexts["elapsed"].label)
    minimize.tap()
    XCTAssertTrue(slider.waitForNonExistence(timeout: 3))
    toggle.tap()
    XCTAssertTrue(showsDestination("返回播放，极夜之湖"))
    checkHistoryStatus("正在播放")
    XCTAssertFalse(app.buttons["expandStream"].label.contains("已暂停"))
    toggle.tap()
    XCTAssertTrue(showsDestination("已暂停，返回播放，极夜之湖"))
    sleep(1)
    let mini = app.buttons["expandStream"]
    XCTAssertTrue(mini.label.contains("已暂停、总时长 1:00:24、"), mini.label)
    let time = try XCTUnwrap(mini.label.split(separator: "、").last.map(String.init))
    XCTAssertTrue(time.hasPrefix("00:") && time >= "00:08", mini.label)
    XCTAssertTrue(liveRow.label.contains(time), liveRow.label)
    print("Live history", previous, liveRow.label, mini.label)
    app.navigationBars.buttons.firstMatch.tap()
    app.buttons["tab-home"].tap()
    let quick = app.buttons["quickResume-demo/episode"]
    XCTAssertTrue(quick.waitForExistence(timeout: 5))
    let clear = app.buttons["remove-demo/episode"]
    XCTAssertTrue(clear.exists)
    XCTAssertFalse(clear.isEnabled)
    XCTAssertTrue(quick.label.contains("返回播放"))
    XCTAssertTrue(quick.label.contains(time), quick.label)
    XCTAssertTrue(app.buttons["resume-demo/episode"].label.contains(time))
    quick.tap()
    XCTAssertTrue(minimize.waitForExistence(timeout: 4))
    XCTAssertEqual(app.staticTexts["elapsed"].label, time)
    XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "播放")
    minimize.tap()
    app.buttons["miniClose"].tap()
    XCTAssertEqual(center.value as? String, "最近播放")
    center.tap()
    let row = app.buttons["history-demo/episode"]
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    XCTAssertFalse(row.label.contains("已暂停") || row.label.contains("正在播放"))
    print("Saved progress", time, row.label)
    XCTAssertTrue(row.label.contains(time))
    XCTAssertTrue(clear.isHittable && clear.isEnabled)
    XCTAssertFalse(clear.frame.intersects(row.frame))
    clear.tap()
    XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 4))
    app.alerts.buttons["取消"].tap()
    XCTAssertTrue(row.label.contains(time))
    app.buttons["quickResume-demo/episode"].tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    XCTAssertGreaterThanOrEqual(elapsed.label, time)
    sleep(2)
    XCTAssertGreaterThan(elapsed.label, time)
    app.buttons["closeStream"].tap()
    if !row.waitForExistence(timeout: 2) { app.navigationBars.buttons.firstMatch.tap() }
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    clear.tap()
    app.alerts.buttons["清除"].tap()
    XCTAssertTrue(app.buttons["findMovie"].waitForExistence(timeout: 4))
    XCTAssertTrue(showsDestination("当前没有播放中的影片"))
    app.buttons["tab-home"].tap()
    XCTAssertFalse(quick.exists || clear.exists)
    app.buttons["tab-profile"].tap()
    app.buttons["profilePlayback"].tap()
    let help = app.descendants(matching: .any)["minimizeHelp"].firstMatch
    XCTAssertTrue(help.waitForExistence(timeout: 5))
    if !help.isHittable { app.swipeUp() }
    XCTAssertTrue(help.label.contains("正在播放") && help.label.contains("专区影片不能收起"), help.label)
    app.buttons["closePlaybackHelp"].tap()
    app.buttons["profileLogout"].tap()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testDockReplacement() throws {
    let app = try launchEmailViewer()
    let minimize = app.buttons["minimizeStream"]
    let miniClose = app.buttons["miniClose"]
    func start(_ key: String) {
      app.buttons["work-" + key].tap()
      app.buttons["stream"].tap()
      XCTAssertTrue(minimize.waitForExistence(timeout: 15))
      sleep(2)
      minimize.tap()
      XCTAssertTrue(miniClose.waitForExistence(timeout: 4))
    }
    start("test/item")
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(app.buttons["work-second"].waitForExistence(timeout: 5))
    app.buttons["tab-playing"].tap()
    minimize.tap()
    start("second")
    XCTAssertTrue(app.buttons["expandStream"].label.contains("日落之前"))
    miniClose.tap()
    XCTAssertTrue(miniClose.waitForNonExistence(timeout: 4))
    app.buttons["tab-profile"].tap()
    app.buttons["profileLogout"].tap()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testNativeScrubber() throws { try checkNativeScrubber(paused: false) }

  @MainActor
  func testPausedNativeScrubber() throws { try checkNativeScrubber(paused: true) }

  @MainActor
  func testLateEndAfterRewind() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-lateEndAfterRewind"])
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    play.tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    sleep(6)
    let before = elapsed.label
    app.buttons["timeJump"].tap()
    let input = app.textFields["timeInput"]
    XCTAssertTrue(input.waitForExistence(timeout: 4))
    input.tap()
    input.typeText("0:01")
    app.buttons["submitTime"].tap()
    let rewind = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label MATCHES '00:0[1-3]'"), object: elapsed)
    XCTAssertEqual(XCTWaiter.wait(for: [rewind], timeout: 4), .completed)
    sleep(3)
    XCTAssertTrue(elapsed.exists)
    XCTAssertEqual(app.buttons["closeStream"].value as? String, "ignoredEarlyEnd")
    let after = elapsed.label
    XCTAssertGreaterThanOrEqual(after, "00:04")
    XCTAssertLessThan(after, before)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    XCTAssertTrue(play.label.contains("继续观看"), play.label)
    print("Rewind after delayed end", before, after, play.label)
    play.tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    XCTAssertGreaterThanOrEqual(elapsed.label, after)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testNativeRewind() throws { try checkNativeScrubber(paused: true, rewind: true) }

  @MainActor
  func testRestartStream() throws { try checkNativeScrubber(paused: true, restart: true) }

  @MainActor
  private func checkNativeScrubber(paused: Bool, rewind: Bool = false, restart: Bool = false) throws {
    let app = try launchFixture()
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    XCTAssertTrue(app.descendants(matching: .any)["videoRoutePicker"].exists)
    let slider = app.sliders["Current position"].firstMatch
    if !app.buttons["Play/Pause"].firstMatch.exists {
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.31, dy: 0.38)).tap()
    }
    XCTAssertTrue(slider.waitForExistence(timeout: 3))
    let undo = app.buttons["undoPlaybackSwipe"]
    if paused {
      let pause = app.buttons["Play/Pause"].firstMatch
      XCTAssertTrue(pause.waitForExistence(timeout: 3))
      pause.tap()
      let swipe = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.38))
      swipe.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.38, dy: 0.38)))
      XCTAssertTrue(undo.waitForExistence(timeout: 2))
      print("Paused swipe", undo.label)
      if !app.buttons["Play/Pause"].firstMatch.exists {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.31, dy: 0.38)).tap()
      }
    }
    let origin = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
    let target = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.51, dy: 0.5))
    // Freeze screen coordinates before lock hides the system controls.
    let topLeft = app.coordinate(withNormalizedOffset: .zero)
    func fixed(_ coordinate: XCUICoordinate) -> XCUICoordinate {
      let point = coordinate.screenPoint
      return topLeft.withOffset(CGVector(dx: point.x - app.frame.minX, dy: point.y - app.frame.minY))
    }
    let lockedStart = fixed(target)
    let lockedEnd = fixed(origin)
    let beforeDrag = elapsed.label
    if paused {
      origin.press(forDuration: 0.15, thenDragTo: target)
      XCTAssertTrue(undo.waitForExistence(timeout: 2))
      XCTAssertTrue(undo.label.contains(beforeDrag), undo.label + " expected " + beforeDrag)
      XCTAssertNotEqual(elapsed.label, beforeDrag)
      let positionAfterDrag = elapsed.label
      let undoLabel = undo.label
      target.tap()
      XCTAssertEqual(elapsed.label, positionAfterDrag)
      XCTAssertTrue(undo.exists, "Touching the thumb without seeking must preserve undo")
      XCTAssertEqual(undo.label, undoLabel)
      undo.tap()
      XCTAssertTrue(undo.waitForNonExistence(timeout: 2))
      XCTAssertTrue(elapsed.wait(for: \.label, toEqual: beforeDrag, timeout: 3))
      XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "播放")
      print("Restored scrub origin", beforeDrag)
      origin.press(forDuration: 0.15, thenDragTo: target)
      XCTAssertTrue(undo.waitForExistence(timeout: 2))
      sleep(2)
      target.tap()
      XCTAssertTrue(undo.exists)
      XCTAssertTrue(undo.waitForNonExistence(timeout: 4), "A tap must not restart the five-second undo timer")
    } else {
      origin.press(forDuration: 0.1, thenDragTo: target, withVelocity: .fast, thenHoldForDuration: 4)
      XCTAssertTrue(undo.waitForExistence(timeout: 2))
      let startSeconds = try XCTUnwrap(Int(beforeDrag.suffix(2)))
      let undoSeconds = try XCTUnwrap(Int(undo.label.suffix(2)))
      print("Playing scrub origin", beforeDrag, undo.label)
      XCTAssertEqual(Double(undoSeconds), Double(startSeconds), accuracy: 2)
      XCTAssertTrue(undo.waitForNonExistence(timeout: 7))
      XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "暂停")
      XCTAssertFalse(app.staticTexts["swipeFeedback"].exists)
    }
    let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label MATCHES %@", "(2[5-9]|3[0-5]):[0-5][0-9]"), object: elapsed)
    let result = XCTWaiter.wait(for: [moved], timeout: 5)
    func seconds() throws -> Int {
      let parts = elapsed.label.split(separator: ":").compactMap { Int($0) }
      return try XCTUnwrap(parts.first) * 60 + XCTUnwrap(parts.last)
    }
    let before = try seconds()
    let started = ProcessInfo.processInfo.systemUptime
    print("Native scrubber", elapsed.label)
    XCTAssertEqual(result, .completed)
    if UIDevice.current.userInterfaceIdiom == .pad && !paused {
      let screen = app.buttons["videoFullscreen"]
      let fit = app.buttons["videoFit"]
      let surface = app.descendants(matching: .any)["tabletVideo"].firstMatch
      surface.pinch(withScale: 1.6, velocity: 2)
      XCTAssertEqual(fit.label, "原始比例")
      screen.tap()
      XCTAssertEqual(screen.label, "进入全屏")
      sleep(2)
      let windowTime = try seconds()
      XCTAssertGreaterThan(windowTime, before)
      screen.tap()
      XCTAssertEqual(screen.label, "退出全屏")
      XCTAssertEqual(fit.label, "原始比例")
      XCTAssertGreaterThanOrEqual(try seconds(), windowTime)
      print("Window playback", before, windowTime, elapsed.label)
      surface.pinch(withScale: 0.6, velocity: -2)
      XCTAssertEqual(fit.label, "铺满屏幕")
      XCTAssertFalse(app.staticTexts["swipeFeedback"].exists)
    }
    app.buttons["lockPlayback"].tap()
    let unlock = app.buttons["unlockPlayback"]
    XCTAssertTrue(unlock.waitForExistence(timeout: 3))
    XCTAssertTrue(slider.waitForNonExistence(timeout: 3))
    lockedStart.press(forDuration: 0.15, thenDragTo: lockedEnd)
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.46))
    start.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.46)))
    unlock.tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 4))
    XCTAssertFalse(app.buttons["undoPlaybackSwipe"].exists)
    let after = try seconds()
    XCTAssertTrue((before...before + Int(ProcessInfo.processInfo.systemUptime - started) + 2).contains(after))
    if paused {
      XCTAssertEqual(after, before)
      XCTAssertTrue(slider.waitForExistence(timeout: 3))
      XCTAssertEqual(slider.value as? String, elapsed.label)
    }
    if rewind {
      if !app.buttons["Play/Pause"].firstMatch.exists {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.31, dy: 0.38)).tap()
      }
      XCTAssertTrue(slider.waitForExistence(timeout: 3))
      let thumb = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
      let beginning = slider.coordinate(withNormalizedOffset: CGVector(dx: -0.06, dy: 0.5))
      thumb.press(forDuration: 0.15, thenDragTo: beginning)
      let zero = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "00:00"), object: elapsed)
      XCTAssertEqual(XCTWaiter.wait(for: [zero], timeout: 4), .completed)
      XCTAssertEqual(slider.value as? String, elapsed.label)
    }
    let finalTime = elapsed.label
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    if rewind {
      let play = app.buttons["stream"]
      print("After native rewind", play.label)
      XCTAssertEqual(play.label, "立即播放")
      play.tap()
      XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
      XCTAssertLessThan(try seconds(), 6)
      app.buttons["closeStream"].tap()
      XCTAssertTrue(play.waitForExistence(timeout: 5))
    } else if paused {
      XCTAssertTrue(app.buttons["stream"].label.contains(finalTime), app.buttons["stream"].label)
    }
    if restart {
      let button = app.buttons["restartStream"]
      XCTAssertTrue(button.isHittable)
      XCTAssertFalse(button.frame.intersects(app.buttons["stream"].frame))
      print("Restart from", finalTime, button.label)
      button.tap()
      XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
      XCTAssertLessThan(try seconds(), 6)
      let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= %@", "00:02"), object: elapsed)
      XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 6), .completed)
      app.buttons["closeStream"].tap()
      XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
      XCTAssertTrue(app.buttons["stream"].label.contains("00:0"), app.buttons["stream"].label)
    }
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testLargeSubtitlePanel() throws {
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = try launchFixture(arguments: ["-emailOnlyFixture", "-UIPreferredContentSizeCategoryName",
                                            "UICTContentSizeCategoryAccessibilityXXXL"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    let work = app.buttons["work-test/item"]
    if work.frame.midY >= app.buttons["tab-search"].frame.minY { app.swipeUp() }
    work.tap()
    let stream = app.buttons["stream"]
    XCTAssertTrue(stream.waitForExistence(timeout: 6))
    stream.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    let clock = app.staticTexts["transportTimes"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    let toggle = app.buttons["Play/Pause"].firstMatch
    toggle.tap()
    XCTAssertEqual(toggle.label, "播放")
    XCUIDevice.shared.orientation = .landscapeLeft
    XCTAssertGreaterThan(app.frame.width, app.frame.height)
    sleep(1)
    if app.buttons["videoFit"].label == "原始比例" { app.buttons["videoFit"].tap() }
    let before = clock.label
    let bar = app.sliders["Current position"].firstMatch
    let y = bar.frame.midY
    let menu = app.buttons["subtitles"]
    menu.tap()
    let file = app.buttons["从文件载入字幕…"]
    XCTAssertTrue(file.waitForExistence(timeout: 4))
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "Large subtitle panel"
    shot.lifetime = .keepAlways
    add(shot)
    print("Large file button", file.frame, app.frame)
    file.tap()
    let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["取消", "Cancel"])).firstMatch
    XCTAssertTrue(cancel.waitForExistence(timeout: 6))
    cancel.tap()
    XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
    let up = "上移横屏进度条"
    let down = "恢复横屏进度条位置"
    menu.tap()
    let raised = app.buttons[down].exists
    app.buttons[raised ? down : up].tap()
    XCTAssertTrue(file.waitForNonExistence(timeout: 4))
    XCTAssertGreaterThan(abs(bar.frame.midY - y), 25)
    menu.tap()
    app.buttons[raised ? up : down].tap()
    XCTAssertTrue(file.waitForNonExistence(timeout: 4))
    XCTAssertEqual(bar.frame.midY, y, accuracy: 2)
    if tablet {
      XCUIDevice.shared.orientation = .portrait
      sleep(1)
      app.buttons["rotateVideo"].tap()
      XCTAssertTrue(app.buttons["rotateVideo"].wait(for: \.label, toEqual: "切到竖屏", timeout: 4))
      menu.tap()
      let close = app.buttons["closeSubtitlePanel"]
      XCTAssertTrue(close.waitForExistence(timeout: 4))
      XCTAssertTrue(file.exists)
      let rotated = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      rotated.name = "Large rotated subtitles"
      rotated.lifetime = .keepAlways
      add(rotated)
      close.tap()
      XCTAssertTrue(close.waitForNonExistence(timeout: 4))
      menu.tap()
      XCTAssertTrue(file.waitForExistence(timeout: 4))
      file.tap()
      XCTAssertTrue(cancel.waitForExistence(timeout: 6))
      cancel.tap()
      XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
      XCTAssertFalse(close.exists)
    }
    XCTAssertEqual(toggle.label, "播放")
    XCTAssertEqual(clock.label, before)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    XCUIDevice.shared.orientation = .portrait
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testLandscapeLongSwipe() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
    XCUIDevice.shared.orientation = .portrait
    let app = try launchFixture(arguments: ["-doubleTapSeconds", "10", "-emailOnlyFixture", "-autoHidePlayback", "NO"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    let toggle = app.buttons["Play/Pause"].firstMatch
    toggle.tap()
    XCTAssertEqual(toggle.label, "播放")
    func seconds() throws -> Int {
      try clock.label.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
    }
    let initial = try seconds()
    func halfSwipe() throws -> Int {
      let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.34))
      let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.34))
      from.press(forDuration: 0.08, thenDragTo: to)
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = app.frame.width > app.frame.height ? "Seek landscape" : "Seek portrait"
      shot.lifetime = .keepAlways
      add(shot)
      let remaining = app.staticTexts["swipeRemaining"]
      let timeline = app.staticTexts["swipeTimeline"]
      let action = app.staticTexts["swipeFeedback"]
      let preview = action.frame.union(timeline.frame).union(remaining.frame)
      print("Seek preview", preview, remaining.label)
      XCTAssertTrue(app.frame.contains(preview))
      XCTAssertLessThanOrEqual(timeline.frame.maxY, remaining.frame.minY)
      XCTAssertTrue(remaining.label.hasPrefix("剩余 "))
      let undo = app.buttons["undoPlaybackSwipe"]
      XCTAssertTrue(undo.waitForExistence(timeout: 2))
      XCTAssertFalse(undo.frame.intersects(preview))
      XCTAssertFalse(app.sliders["Current position"].firstMatch.frame.intersects(preview))
      let moved = try seconds() - initial
      undo.tap()
      XCTAssertTrue(undo.waitForNonExistence(timeout: 2))
      XCTAssertEqual(try seconds(), initial, accuracy: 2)
      return moved
    }
    let portrait = try halfSwipe()
    app.buttons["rotateVideo"].tap()
    sleep(2)
    XCTAssertGreaterThan(app.frame.width, app.frame.height)
    let marginLeft = app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.34))
    let marginRight = app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.34))
    let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48))
    // Hidden toolbars must not leave dead strips on the picture.
    middle.tap()
    XCTAssertTrue(toggle.waitForNonExistence(timeout: 3))
    for (y, forward) in [(36.0, true), (app.frame.height - 48, false)] {
      let origin = app.coordinate(withNormalizedOffset: .zero)
      let start = origin.withOffset(CGVector(dx: app.frame.width * (forward ? 0.25 : 0.75), dy: y))
      start.press(forDuration: 0.08, thenDragTo: start.withOffset(CGVector(dx: app.frame.width * (forward ? 0.5 : -0.5), dy: 0)))
      let feedback = app.staticTexts["swipeFeedback"]
      XCTAssertTrue(feedback.waitForExistence(timeout: 1))
      print("Hidden toolbar swipe", y, feedback.label)
      XCTAssertTrue(feedback.label.hasPrefix(forward ? "快进" : "后退"))
      XCTAssertFalse(toggle.exists)
    }
    for (x, label) in [(0.25, "亮度"), (0.75, "系统音量")] {
      let origin = app.coordinate(withNormalizedOffset: .zero)
      var low = -1
      for down in [true, false] {
        let y = down ? 40.0 : app.frame.height - 52
        let start = origin.withOffset(CGVector(dx: app.frame.width * x, dy: y))
        start.press(forDuration: 0.08, thenDragTo: start.withOffset(CGVector(dx: 0, dy: down ? 110 : -110)))
        let hud = app.staticTexts["swipeFeedback"]
        XCTAssertTrue(hud.waitForExistence(timeout: 1))
        let text = hud.label
        print("Hidden level", y, text)
        XCTAssertTrue(text.hasPrefix(label), text)
        let value = try XCTUnwrap(Int(text.filter(\.isNumber)))
        if down { low = value } else { XCTAssertGreaterThan(value, low) }
        XCTAssertFalse(toggle.exists)
      }
    }
    middle.tap()
    XCTAssertTrue(toggle.waitForExistence(timeout: 3))
    XCTAssertEqual(try seconds(), initial, accuracy: 2)
    XCTAssertEqual(toggle.label, "播放")
    for hidden in [false, true] {
      if hidden {
        middle.tap()
        XCTAssertTrue(toggle.waitForNonExistence(timeout: 3))
      }
      marginRight.doubleTap()
      checkNotice(app, "继续播放")
      marginLeft.doubleTap()
      checkNotice(app, "已暂停")
      if hidden {
        XCTAssertFalse(toggle.exists)
        middle.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
      }
      XCTAssertEqual(try seconds(), initial, accuracy: 4)
      XCTAssertEqual(toggle.label, "播放")
    }
    let bar = app.sliders["Current position"].firstMatch
    let subtitles = app.buttons["subtitles"]
    func moveBar(_ title: String) {
      let option = app.buttons[title]
      XCTAssertTrue(option.waitForExistence(timeout: 3))
      let rect = option.frame
      print("Bar menu", title, rect, app.frame)
      option.tap()
      XCTAssertTrue(option.waitForNonExistence(timeout: 3))
    }
    if app.buttons["videoFit"].label == "原始比例" { app.buttons["videoFit"].tap() }
    subtitles.tap()
    if app.buttons["恢复横屏进度条位置"].exists {
      moveBar("恢复横屏进度条位置")
      subtitles.tap()
    }
    let lowerY = bar.frame.midY
    moveBar("上移横屏进度条")
    print("Landscape bar", lowerY, bar.frame.midY)
    XCTAssertGreaterThan(lowerY - bar.frame.midY, 25)
    XCTAssertEqual(app.buttons["videoFit"].label, "铺满屏幕")
    let landscape = try halfSwipe()
    subtitles.tap()
    moveBar("恢复横屏进度条位置")
    XCTAssertEqual(bar.frame.midY, lowerY, accuracy: 2)
    print("Half width portrait and landscape", portrait, landscape)
    XCTAssertEqual(portrait, 661, accuracy: 6)
    XCTAssertEqual(landscape, portrait, accuracy: 6)
    let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.42))
    let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.42))
    left.press(forDuration: 0.08, thenDragTo: right)
    let notice = app.staticTexts["swipeFeedback"]
    XCTAssertTrue(notice.waitForExistence(timeout: 1))
    let distance = try seconds() - initial
    print("Landscape forward", distance, notice.label)
    XCTAssertTrue((1800...2160).contains(distance))
    XCTAssertTrue(notice.label.contains("分钟"))
    for id in ["playbackSpeed", "timeJump"] {
      let start = app.buttons[id].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
      start.press(forDuration: 0.08, thenDragTo: start.withOffset(CGVector(dx: -app.frame.width * 0.8, dy: 0)))
      XCTAssertFalse(app.buttons["关闭倍速面板"].exists)
      XCTAssertFalse(app.buttons["cancelTime"].exists)
      print("Reverse from", id, clock.label)
      XCTAssertEqual(try seconds(), initial, accuracy: 2)
      let undo = app.buttons["undoPlaybackSwipe"]
      XCTAssertTrue(undo.waitForExistence(timeout: 2))
      undo.tap()
      XCTAssertTrue(undo.waitForNonExistence(timeout: 2))
      XCTAssertEqual(try seconds(), initial + distance, accuracy: 2)
    }
    app.buttons["playbackSpeed"].tap()
    app.buttons["关闭倍速面板"].tap()
    app.buttons["timeJump"].tap()
    app.buttons["cancelTime"].tap()
    XCTAssertTrue(toggle.waitForExistence(timeout: 3))
    XCTAssertEqual(toggle.label, "播放")
    // With controls hidden, the same drag can also start on either side rail.
    let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48))
    center.tap()
    XCTAssertTrue(toggle.waitForNonExistence(timeout: 3))
    let backward = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.42))
    backward.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.42)))
    XCTAssertTrue(notice.label.contains("后退"), notice.label)
    center.tap()
    XCTAssertTrue(toggle.waitForExistence(timeout: 3))
    print("Landscape return", initial, clock.label)
    XCTAssertEqual(try seconds(), initial, accuracy: 2)
    XCTAssertEqual(toggle.label, "播放")
    let lock = app.buttons["lockPlayback"]
    let unlock = app.buttons["unlockPlayback"]
    for control in [lock, app.buttons["rotateVideo"]] {
      let start = control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
      start.press(forDuration: 0.08, thenDragTo: start.withOffset(CGVector(dx: app.frame.width * 0.8, dy: 0)))
      XCTAssertTrue(lock.exists)
      XCTAssertGreaterThan(app.frame.width, app.frame.height)
      let undo = app.buttons["undoPlaybackSwipe"]
      XCTAssertTrue(undo.waitForExistence(timeout: 2))
      print("Side control drag", control.identifier, clock.label)
      XCTAssertTrue((1800...2160).contains(try seconds() - initial))
      undo.tap()
      XCTAssertTrue(undo.waitForNonExistence(timeout: 2))
      XCTAssertEqual(try seconds(), initial, accuracy: 2)
    }
    let edgeLeft = app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.34))
    let edgeRight = app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.34))
    edgeLeft.press(forDuration: 0.08, thenDragTo: edgeRight)
    print("Edge forward", clock.label)
    XCTAssertEqual(try seconds(), initial + 2160, accuracy: 2)
    center.tap()
    XCTAssertTrue(toggle.waitForNonExistence(timeout: 3))
    edgeRight.press(forDuration: 0.08, thenDragTo: edgeLeft)
    XCTAssertTrue(notice.waitForExistence(timeout: 1))
    XCTAssertTrue(notice.label.contains("后退"), notice.label)
    center.tap()
    XCTAssertTrue(toggle.waitForExistence(timeout: 3))
    print("Edge backward", clock.label)
    XCTAssertEqual(try seconds(), initial, accuracy: 2)
    lock.tap()
    XCTAssertTrue(unlock.waitForExistence(timeout: 3))
    left.press(forDuration: 0.08, thenDragTo: right)
    XCTAssertTrue(unlock.exists)
    unlock.tap()
    XCTAssertTrue(lock.waitForExistence(timeout: 3))
    XCTAssertEqual(try seconds(), initial, accuracy: 2)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  private func selectSwipeLimit(_ minutes: Int, in app: XCUIApplication) {
    let segments = app.segmentedControls["swipeLimitMinutes"].firstMatch
    let label = "\(minutes) 分钟"
    if segments.waitForExistence(timeout: 2) {
      let option = segments.buttons[label]
      XCTAssertTrue(option.wait(for: \.isHittable, toEqual: true, timeout: 3))
      option.tap()
      if !option.wait(for: \.isSelected, toEqual: true, timeout: 3) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Swipe limit after selecting " + label
        add(screenshot)
        XCTFail("Expected " + label + " in " + segments.debugDescription)
      }
    } else {
      // Upgrade tests also run against 301–306, which use a menu.
      let menu = app.buttons["swipeLimitMinutes"].firstMatch
      XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 3))
      menu.tap()
      let choice = app.buttons[label].firstMatch
      XCTAssertTrue(choice.wait(for: \.isHittable, toEqual: true, timeout: 3))
      choice.tap()
      XCTAssertTrue(choice.waitForNonExistence(timeout: 3))
      // Old menus expose an empty value. The post-upgrade drag verifies the stored limit.
    }
  }

  @MainActor
  private func chooseLimit(_ minutes: Int, in app: XCUIApplication, expectedMinutes: Int? = nil) {
    app.buttons["timeJump"].tap()
    app.buttons["timePlaybackHelp"].tap()
    selectSwipeLimit(minutes, in: app)
    if let expectedMinutes {
      let example = app.staticTexts["swipeExample"]
      XCTAssertTrue(example.waitForExistence(timeout: 3))
      print("Swipe example", example.label)
      XCTAssertTrue(example.label.hasSuffix("约跳 \(expectedMinutes) 分钟。"))
    }
    for id in ["closePlaybackHelp", "cancelTime"] {
      let button = app.buttons[id]
      XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 3))
      button.tap()
      XCTAssertTrue(button.waitForNonExistence(timeout: 3))
    }
    let jump = app.buttons["timeJump"]
    XCTAssertTrue(jump.waitForExistence(timeout: 3))
    // Overlay controls may report a missing hit point even when they work.
    if !jump.isHittable {
      jump.tap()
      let cancel = app.buttons["cancelTime"]
      XCTAssertTrue(cancel.waitForExistence(timeout: 3))
      cancel.tap()
      XCTAssertTrue(cancel.waitForNonExistence(timeout: 3))
    }
  }

  @MainActor
  func testPlayingSwipeShort() throws { try playingSwipe(expected: 60) }

  @MainActor
  func testPlayingSwipeEpisode() throws { try playingSwipe(expected: 720) }

  @MainActor
  func testPlayingSwipeMovie() throws { try playingSwipe(expected: 2160) }

  @MainActor
  private func playingSwipe(expected: Int) throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-swipeLimitMinutes", "36"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    func seconds() throws -> Int {
      try elapsed.label.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
    }
    let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.34))
    let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.34))
    chooseLimit(36, in: app, expectedMinutes: expected / 60)
    for (from, to, delta) in [(left, right, expected), (right, left, -expected)] {
      let start = try seconds()
      from.press(forDuration: 0.08, thenDragTo: to)
      sleep(1)
      let landed = try seconds()
      sleep(3)
      let playing = try seconds()
      print("Playing swipe", start, delta, landed, playing)
      XCTAssertEqual(landed - start, delta, accuracy: 4)
      XCTAssertTrue((2...5).contains(playing - landed))
    }
    app.buttons["closeStream"].tap()
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testPausedSwipeBounds() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-emailOnlyFixture", "-resetTestHistory"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    let toggle = app.buttons["Play/Pause"].firstMatch
    toggle.tap()
    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 3))
    // A prior run may have left the simulator at 10 or 20 minutes.
    chooseLimit(36, in: app)
    let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.34))
    let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.34))
    func drag(_ forward: Bool, _ expected: String) throws {
      (forward ? left : right).press(forDuration: 0.08, thenDragTo: forward ? right : left)
      let hud = app.staticTexts["swipeFeedback"].label
      let timeline = app.staticTexts["swipeTimeline"].label
      print("Paused boundary", hud, timeline, elapsed.label)
      XCTAssertTrue(hud.contains(expected), hud)
      let target = try XCTUnwrap(timeline.components(separatedBy: " / ").first)
      let remaining = app.staticTexts["swipeRemaining"]
      if ProcessInfo.processInfo.environment["WWP_SHORT_BOUNDS"] == "1" {
        XCTAssertFalse(remaining.exists)
      } else {
        func seconds(_ clock: String) -> Int {
          clock.split(separator: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 }
        }
        let total = try XCTUnwrap(timeline.components(separatedBy: " / ").last)
        let text = remaining.label
        XCTAssertTrue(text.hasPrefix("剩余 "), text)
        XCTAssertEqual(seconds(String(text.dropFirst(3))), seconds(total) - seconds(target), text)
        print("Remaining preview", timeline, text)
      }
      XCTAssertTrue(elapsed.wait(for: \.label, toEqual: target, timeout: 3), elapsed.label)
      XCTAssertEqual(toggle.label, "播放")
    }
    try drag(false, "片头")
    try drag(false, "已到片头")
    XCTAssertEqual(elapsed.label, "00:00")
    try drag(true, "快进")
    let undo = app.buttons["undoPlaybackSwipe"]
    func undoTo(_ time: String) {
      XCTAssertTrue(undo.exists)
      // XCUI reports this overlay as non-hittable on the paused video.
      undo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
      XCTAssertTrue(elapsed.wait(for: \.label, toEqual: time, timeout: 3), elapsed.label)
      XCTAssertEqual(toggle.label, "播放")
      XCTAssertFalse(undo.exists)
    }
    undoTo("00:00")
    try drag(true, "快进")
    XCTAssertTrue(undo.exists)
    let position = elapsed.label
    let lockStart = ContinuousClock.now
    app.buttons["lockPlayback"].tap()
    XCTAssertFalse(undo.exists)
    app.buttons["unlockPlayback"].tap()
    XCTAssertFalse(undo.exists)
    print("Swipe lock cycle", ContinuousClock.now - lockStart, position)
    XCTAssertEqual(elapsed.label, position)
    XCTAssertEqual(toggle.label, "播放")
    try drag(true, "片尾")
    undoTo(position)
    try drag(true, "片尾")
    try drag(true, "已到片尾")
    try drag(false, "后退")
    try drag(false, "片头")
    XCTAssertEqual(elapsed.label, "00:00")
    if ProcessInfo.processInfo.environment["WWP_SHORT_BOUNDS"] != "1" {
      for minutes in [10, 20, 36] {
        chooseLimit(minutes, in: app, expectedMinutes: minutes)
        try drag(true, "快进 \(minutes) 分钟")
        XCTAssertEqual(elapsed.label, "\(minutes):00")
        try drag(false, "片头")
      }
    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testLongSwipe() throws {
    let app = try launchFixture(arguments: ["-emailOnlyFixture", "-autoHidePlayback", "NO"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    func swipe(_ from: Double, _ to: Double, _ direction: String, _ expected: ClosedRange<Int>) throws {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.34))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.34)))
      let hud = app.staticTexts["swipeFeedback"]
      XCTAssertTrue(hud.waitForExistence(timeout: 1))
      let label = hud.label
      print("Long swipe", label)
      XCTAssertTrue(label.contains(direction))
      let parts = label.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
      let amount = try XCTUnwrap(parts.first)
      let seconds = label.contains("分钟") ? amount * 60 + (parts.dropFirst().first ?? 0) : amount
      XCTAssertTrue(expected.contains(seconds), label)
      sleep(2)
    }
    let fineStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.44))
    for sign in [1.0, -1.0] {
      fineStart.press(forDuration: 0.08, thenDragTo: fineStart.withOffset(CGVector(dx: sign * 23, dy: 0)),
                      withVelocity: .slow, thenHoldForDuration: 0.2)
      let feedback = app.staticTexts["swipeFeedback"]
      XCTAssertTrue(feedback.waitForExistence(timeout: 1))
      let label = feedback.label
      print("Fine swipe", label)
      XCTAssertTrue(label.contains(sign > 0 ? "快进" : "后退") && label.contains("不到 1 秒"), label)
      sleep(2)
    }
    try swipe(0.35, 0.45, "快进", 5...7)
    try swipe(0.45, 0.35, "后退", 5...7)
    let before = try XCTUnwrap(Int(elapsed.label.suffix(2)))
    let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.44))
    origin.press(forDuration: 0.08, thenDragTo: origin.withOffset(CGVector(dx: -18, dy: 0)),
                 withVelocity: .slow, thenHoldForDuration: 4)
    XCTAssertTrue(app.staticTexts["swipeFeedback"].label.contains("已取消跳转"))
    sleep(1)
    let after = try XCTUnwrap(Int(elapsed.label.suffix(2)))
    print("Playback during cancelled swipe", before, after)
    XCTAssertGreaterThanOrEqual(after - before, 4)
    origin.press(forDuration: 0.08, thenDragTo: origin.withOffset(CGVector(dx: 23, dy: 0)),
                 withVelocity: .slow, thenHoldForDuration: 4)
    XCTAssertEqual(app.staticTexts["swipeFeedback"].label, "已播过目标位置")
    sleep(1)
    let continued = try XCTUnwrap(Int(elapsed.label.suffix(2)))
    print("Playback during held forward swipe", after, continued)
    XCTAssertGreaterThanOrEqual(continued - after, 4)
    try swipe(0.75, 0.20, "片头", 1...90)
    try swipe(0.06, 0.94, "快进", 2160...2160)
    XCTAssertTrue(elapsed.label.hasPrefix("36:"), elapsed.label)
    try swipe(0.74, 0.24, "后退", 650...672)
    try swipe(0.24, 0.74, "快进", 650...672)
    XCTAssertTrue(elapsed.label.hasPrefix("36:"), elapsed.label)
    let jump = app.buttons["timeJump"]
    jump.tap()
    let position = app.staticTexts["jumpPosition"]
    XCTAssertTrue(position.waitForExistence(timeout: 4))
    let label = position.label
    XCTAssertTrue(label.hasPrefix("当前 36:") && label.contains(" / 1:00:"), label)
    let paused = try XCTUnwrap(Int(label.dropFirst(6).prefix(2)))
    app.buttons["timePlaybackHelp"].tap()
    XCTAssertTrue(app.buttons["closePlaybackHelp"].waitForExistence(timeout: 4))
    let hint = app.staticTexts["左右滑"]
    for _ in 0..<3 {
      if hint.exists { break }
      app.swipeUp()
    }
    XCTAssertTrue(hint.exists)
    sleep(4)
    app.buttons["closePlaybackHelp"].tap()
    app.buttons["cancelTime"].tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 4))
    let returned = try XCTUnwrap(Int(elapsed.label.suffix(2)))
    print("Help pause", label, elapsed.label)
    XCTAssertEqual(returned, paused, accuracy: 2)
    jump.tap()
    let input = app.textFields["timeInput"]
    input.tap()
    let submit = app.buttons["submitTime"]
    input.typeText("1:")
    XCTAssertTrue(app.staticTexts["jumpIncomplete"].waitForExistence(timeout: 3))
    XCTAssertFalse(submit.isEnabled || app.staticTexts["jumpFormatError"].exists)
    input.typeText("65")
    XCTAssertTrue(app.staticTexts["jumpFormatError"].waitForExistence(timeout: 3))
    XCTAssertFalse(submit.isEnabled)
    app.buttons["clearTime"].tap()
    input.typeText("1:10:00")
    let range = app.staticTexts["jumpRangeError"]
    XCTAssertTrue(range.waitForExistence(timeout: 3))
    print("Long time range", range.label)
    XCTAssertTrue(range.label.hasPrefix("最晚可跳到 1:00:"), range.label)
    XCTAssertFalse(app.staticTexts["jumpFormatError"].exists || app.staticTexts["jumpPreview"].exists)
    XCTAssertFalse(submit.isEnabled)
    let fill = app.buttons["fillLatestTime"]
    XCTAssertEqual(fill.label, "填入 1:00:23")
    fill.tap()
    XCTAssertEqual(input.value as? String, "1:00:23")
    XCTAssertTrue(submit.isEnabled)
    XCTAssertEqual(app.staticTexts["jumpPreview"].label, "将跳到 1:00:23")
    XCTAssertFalse(range.exists || fill.exists)
    app.buttons["clearTime"].tap()
    input.typeText("130")
    XCTAssertEqual(app.staticTexts["jumpPreview"].label, "将跳到 02:10")
    XCTAssertTrue(submit.isEnabled)
    app.buttons["timePlaybackHelp"].tap()
    app.buttons["closePlaybackHelp"].tap()
    XCTAssertEqual(input.value as? String, "130")
    let originalTime = try XCTUnwrap(position.label.split(separator: " ").dropFirst().first.map(String.init))
    submit.tap()
    let undoTime = app.buttons["undoPlaybackSwipe"]
    XCTAssertTrue(undoTime.waitForExistence(timeout: 3))
    XCTAssertTrue(undoTime.label.contains(originalTime), undoTime.label)
    XCTAssertTrue(elapsed.label.hasPrefix("02:1"), elapsed.label)
    undoTime.tap()
    XCTAssertTrue(undoTime.waitForNonExistence(timeout: 2))
    let restored = elapsed.label
    XCTAssertTrue(restored.hasPrefix("36:"), restored)
    sleep(2)
    XCTAssertGreaterThan(elapsed.label, restored)
    print("Time entry undo", originalTime, restored, elapsed.label)
    jump.tap()
    XCTAssertTrue(input.waitForExistence(timeout: 4))
    input.tap()
    input.typeText("130")
    app.buttons["submitTime"].tap()
    let target = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label MATCHES %@", "02:1[0-9]"), object: elapsed)
    XCTAssertEqual(XCTWaiter.wait(for: [target], timeout: 8), .completed)
    let resumed = elapsed.label
    sleep(2)
    XCTAssertGreaterThan(elapsed.label, resumed)
    XCTAssertTrue(undoTime.waitForNonExistence(timeout: 6))
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    XCTAssertTrue(app.buttons["stream"].label.contains("02:"))
    let play = app.buttons["stream"]
    let saved = play.label
    for attempt in 0..<2 {
      XCTAssertEqual(play.label, saved)
      play.tap()
      let restart = app.buttons["retryStream"]
      XCTAssertTrue(restart.waitForExistence(timeout: 12))
      XCTAssertEqual(restart.label, "从头播放")
      XCTAssertTrue(app.staticTexts["streamStatus"].label.contains("超出当前影片时长"))
      if attempt == 0 {
        app.buttons["returnToDetail"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
      } else {
        restart.tap()
        XCTAssertTrue(elapsed.waitForExistence(timeout: 10))
        sleep(2)
        XCTAssertTrue(elapsed.label > "00:00" && elapsed.label < "00:10", elapsed.label)
        app.buttons["closeStream"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
      }
    }
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  private enum StalledSeekAction {
    case jump, delayedEnd, doubleReconnect, resumeBlocked, exitResumeBlocked, externalPause, zeroReplacement, pausedExpiry, externalExpiry, pausedReconnect, doubleTap, exitAfterTaps, terminateAfterSwipe, exitAfterSwipe, exitAfterUndo, tapAfterSwipe
  }

  @MainActor
  func testStalledJump() throws { try stalledSeek(.jump) }

  @MainActor
  func testLargeFailureLandscape() throws {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    try blockedScrub(undo: false, playing: true, swipe: true, slowReplacement: true, exhaust: true, returnBeforeJump: true, largeFailure: true)
  }

  @MainActor
  func testReturnBeforeFailedSwipe() throws {
    try blockedScrub(undo: false, playing: true, swipe: true, slowReplacement: true, exhaust: true, returnBeforeJump: true)
  }

  @MainActor
  func testTerminateReplacementLimit() throws {
    try blockedScrub(undo: false, playing: true, swipe: true, slowReplacement: true, exhaust: true, terminateOnFailure: true)
  }

  @MainActor
  func testSwipeReplacementLimit() throws {
    try blockedScrub(undo: false, playing: true, swipe: true, slowReplacement: true, exhaust: true)
  }

  @MainActor
  func testBackgroundReplacementTimeout() throws {
    try blockedScrub(undo: false, playing: true, swipe: true, slowReplacement: true, backgroundRetry: true)
  }

  @MainActor
  func testSwipeGrantDisconnect() throws {
    try blockedScrub(undo: false, playing: true, swipe: true, slowReplacement: true, grantDisconnect: true)
  }

  @MainActor
  func testManualReplacementRange() throws {
    try blockedScrub(undo: false, playing: true, swipe: true, slowReplacement: true, manualRange: .recover)
  }

  @MainActor
  func testExitManualRange() throws {
    try blockedScrub(undo: false, playing: true, swipe: true, slowReplacement: true, manualRange: .exit)
  }

  private enum ManualRange { case recover, exit }

  @MainActor
  func testPrivateSwipeRange() throws {
    try blockedScrub(undo: false, playing: true, swipe: true, slowReplacement: true, rangeTimeout: true, protected: true)
  }

  @MainActor
  func testSwipeReplacementRange() throws {
    try blockedScrub(undo: false, playing: true, swipe: true, slowReplacement: true, rangeTimeout: true)
  }

  @MainActor
  func testSwipeReplacementTimeout() throws {
    try blockedScrub(undo: false, playing: true, swipe: true, slowReplacement: true)
  }

  @MainActor
  func testPlayingSwipeReconnect() throws { try blockedScrub(undo: false, playing: true, swipe: true) }

  @MainActor
  private func assertPausedFrame(_ surface: XCUIElement, at label: String) throws {
    try assertPausedFrame(surface.screenshot(), at: label)
  }

  @MainActor
  private func assertPausedFrame(_ shot: XCUIScreenshot, at label: String) throws {
    let evidence = XCTAttachment(screenshot: shot)
    evidence.name = "Paused frame " + label
    evidence.lifetime = .keepAlways
    add(evidence)
    // Landscape screen captures can store rotation in UIImage metadata.
    let source = shot.image
    let upright = source.imageOrientation == .up ? source : UIGraphicsImageRenderer(size: source.size).image { _ in
      source.draw(at: .zero)
    }
    let image = try XCTUnwrap(upright.cgImage)
    let width = min(image.width, image.height * 16 / 9)
    let row = try XCTUnwrap(image.cropping(to: CGRect(x: (image.width - width) / 2,
      y: image.height / 2 - 2, width: width, height: 4)))
    let context = try XCTUnwrap(CGContext(data: nil, width: 160, height: 1, bitsPerComponent: 8,
      bytesPerRow: 160, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
    context.draw(row, in: CGRect(x: 0, y: 0, width: 160, height: 1))
    let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
    let seconds = try label.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
    var frame = 0
    for bit in 0..<12 where pixels[25 + bit * 10] > 127 { frame |= 1 << bit }
    print("Decoded video seconds", frame, "player seconds", seconds)
    XCTAssertEqual(frame, seconds, accuracy: 1)
  }

  @MainActor
  func testPausedGrantDisconnect() throws {
    try blockedScrub(undo: false, swipe: true, slowReplacement: true)
  }

  @MainActor
  func testPausedGrantLimit() throws {
    try blockedScrub(undo: false, swipe: true, slowReplacement: true, exhaust: true)
  }

  @MainActor
  func testPausedReturnBeforeFailedSwipe() throws {
    try blockedScrub(undo: false, swipe: true, slowReplacement: true, exhaust: true, returnBeforeJump: true)
  }

  @MainActor
  func testPausedManualRecovery() throws {
    try blockedScrub(undo: false, swipe: true, slowReplacement: true, exhaust: true)
  }

  @MainActor
  func testPausedReplacementTimeout() throws {
    try blockedScrub(undo: false, swipe: true, slowReplacement: true)
  }

  @MainActor
  func testPausedSwipeReconnect() throws { try blockedScrub(undo: false, swipe: true) }

  @MainActor
  func testPausedScrubReconnect() throws { try blockedScrub(undo: false) }

  @MainActor
  func testUndoPausedSwipe() throws { try blockedScrub(undo: true, swipe: true) }

  @MainActor
  func testUndoBlockedScrub() throws { try blockedScrub(undo: true) }

  @MainActor
  func testUndoPlayingScrub() throws { try blockedScrub(undo: true, playing: true) }

  @MainActor
  func testTapDuringPlayingScrub() throws {
    try blockedScrub(undo: true, playing: true, tap: true)
  }

  @MainActor
  func testSwipeDuringPlayingScrub() throws {
    try blockedScrub(undo: true, playing: true, swipe: true)
  }

  @MainActor
  func testExitMixedScrub() throws {
    try blockedScrub(undo: true, playing: true, swipe: true, reopen: true)
  }

  @MainActor
  private func blockedScrub(undo: Bool, playing: Bool = false, tap: Bool = false, swipe: Bool = false, reopen: Bool = false, slowReplacement: Bool = false, exhaust: Bool = false, terminateOnFailure: Bool = false, returnBeforeJump: Bool = false, largeFailure: Bool = false, backgroundRetry: Bool = false, grantDisconnect: Bool = false, rangeTimeout: Bool = false, manualRange: ManualRange? = nil, partial: Bool = false, protected: Bool = false) throws {
    let expired = ProcessInfo.processInfo.environment["WWP_SWIPE_EXPIRED"] == "1" && swipe && !undo
    let minutes = expired ? 10 : 36
    let app = try launchFixture(arguments: ["-doubleTapSeconds", "5", "-swipeLimitMinutes", String(minutes)] + (partial ? ["-partialJumpRange"] : []) + (largeFailure ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : []), defaultVisibility: true)
    app.buttons["邮箱"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("buffer@example.test")
    login(app, protected: protected)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    play.tap()
    let clock = app.staticTexts[largeFailure ? "transportTimes" : "elapsed"]
    func visiblePosition() -> String {
      largeFailure ? (app.sliders["Current position"].firstMatch.value as? String ?? "") : clock.label
    }
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    let toggle = app.buttons["Play/Pause"].firstMatch
    if expired {
      let started = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= %@", "00:02"), object: clock)
      XCTAssertEqual(XCTWaiter.wait(for: [started], timeout: 8), .completed)
    }
    if playing {
      chooseSpeed(app, "1.5×")
    } else {
      if !expired { sleep(2) }
      toggle.tap()
      XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 2))
    }
    let slider = app.sliders["Current position"].firstMatch
    let reconnect = app.buttons["reconnectStream"]
    let waiting = app.staticTexts["streamWaiting"]
    func drag(_ from: Double, _ to: Double) throws -> String {
      let start = slider.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.5))
      let end = slider.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.5))
      start.press(forDuration: 0.1, thenDragTo: end)
      XCTAssertFalse(reconnect.exists)
      let target = visiblePosition()
      let seconds = try target.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
      XCTAssertEqual(Double(seconds), 3624 * to, accuracy: 24)
      if !playing { XCTAssertEqual(toggle.label, "播放") }
      if undo {
        XCTAssertTrue(waiting.waitForExistence(timeout: 4))
        XCTAssertTrue(waiting.label.hasSuffix("B/s"), waiting.label)
      XCTAssertEqual(visiblePosition(), target)
        XCTAssertEqual(slider.value as? String, target)
        return target
      }
      let numeric = NSPredicate(format: "label MATCHES %@", #"^(设备|影片) ↓ [0-9]+[.,][0-9] [KM]B/s$"#)
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: numeric, object: waiting)], timeout: 4), .completed)
      print("Scrub transfer", waiting.label)
      XCTAssertTrue(reconnect.waitForExistence(timeout: 13))
      XCTAssertTrue(waiting.label.hasSuffix("B/s"), waiting.label)
      XCTAssertEqual(visiblePosition(), target)
      print("Pending scrub", target)
      return target
    }
    let original = visiblePosition()
    let swipeOnly = swipe && !undo
    let undoPausedSwipe = swipe && undo && !playing
    let first: String
    if undoPausedSwipe {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.4))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.4)))
      first = clock.label
      XCTAssertEqual(first, "36:" + original.suffix(2))
      XCTAssertTrue(waiting.waitForExistence(timeout: 4))
      XCTAssertTrue(waiting.label.hasSuffix("B/s"), waiting.label)
      XCTAssertEqual(clock.label, first)
    } else {
      first = swipeOnly ? original : try drag(0.1, 0.85)
    }
    func shifted(_ offset: Int) throws -> String {
      let seconds = try first.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) } + offset
      return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
    func seconds(_ label: String) throws -> Int {
      try label.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
    }
    func checkSeekReport(_ lines: [String], target: String, manual: Bool = false) throws {
      let line = try XCTUnwrap(lines.dropFirst().first)
      let fields = line.components(separatedBy: " ")
      if protected {
        XCTAssertEqual(Array(fields.prefix(5)), ["#1", "start", "seekTimeout", "buffered=no", "via=swipe"])
        XCTAssertEqual(fields.count, 7)
        guard fields.count == 7 else { return }
        XCTAssertTrue(["state=waiting", "state=playing", "state=paused"].contains(fields[5]))
        XCTAssertNotNil(fields[6].range(of: #"^age=(1[5-9]|[2-9][0-9]|[1-9][0-9]{2,})s$"#, options: .regularExpression))
        print("Private seek report", line)
        return
      }
      XCTAssertEqual(Array(fields.prefix(4)), ["#1", "start", manual ? "manualReconnect" : "seekTimeout", "@" + target])
      XCTAssertEqual(fields.count, 10)
      guard fields.count == 10 else { return }
      XCTAssertTrue(fields[4].hasPrefix("from="))
      XCTAssertEqual(try seconds(String(fields[4].dropFirst(5))), try seconds(original), accuracy: 3)
      XCTAssertNotNil(fields[5].range(of: #"^clock=([0-9]+:)?[0-5][0-9]:[0-5][0-9]$"#, options: .regularExpression))
      XCTAssertEqual(fields[6], "buffered=no")
      XCTAssertEqual(fields[7], swipeOnly ? "via=swipe" : "via=scrub")
      if playing {
        XCTAssertTrue(["state=waiting", "state=playing", "state=paused"].contains(fields[8]))
      } else {
        XCTAssertEqual(fields[8], "state=paused")
      }
      XCTAssertTrue(fields[9].hasPrefix("age=") && fields[9].hasSuffix("s"))
      XCTAssertGreaterThanOrEqual(try XCTUnwrap(Int(fields[9].dropFirst(4).dropLast())), manual ? 8 : 15)
      print("Blocked seek report", line)
    }
    var copiedReference: String?
    if playing && swipeOnly {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.4))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.4)))
      let target = visiblePosition()
      if returnBeforeJump {
        let undo = app.buttons["undoPlaybackSwipe"]
        XCTAssertEqual(try seconds(String(undo.label.suffix(5))), try seconds(target) - minutes * 60)
      }
      XCTAssertEqual(try seconds(target) - seconds(original), minutes * 60, accuracy: 3)
      if expired {
        let progress = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label > %@", target), object: clock)
        XCTAssertEqual(XCTWaiter.wait(for: [progress], timeout: 30), .completed)
      } else {
        XCTAssertTrue(reconnect.waitForExistence(timeout: 14))
        XCTAssertTrue(waiting.label.hasSuffix("B/s"), waiting.label)
        XCTAssertEqual(visiblePosition(), target)
        if partial {
          let camera = app.buttons["captureFrame"]
          XCTAssertTrue(camera.exists)
          XCTAssertFalse(camera.isEnabled)
          XCTAssertEqual(slider.value as? String, target)
          app.buttons["closeStream"].tap()
          XCTAssertTrue(play.waitForExistence(timeout: 5))
          XCTAssertTrue(play.label.hasSuffix(target), play.label)
          print("Closed with a partially buffered target", target, play.label)
          play.tap()
          XCTAssertTrue(clock.waitForExistence(timeout: 12))
          let advancing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label > %@", target), object: clock)
          XCTAssertEqual(XCTWaiter.wait(for: [advancing], timeout: 6), .completed)
          XCTAssertLessThan(try seconds(clock.label) - seconds(target), 8)
          XCTAssertTrue(camera.wait(for: \.isEnabled, toEqual: true, timeout: 4))
          camera.tap()
          XCTAssertTrue(app.buttons["shareFrame"].waitForExistence(timeout: 5))
          let captured = app.staticTexts["frameTime"].label
          XCTAssertGreaterThanOrEqual(try seconds(captured), try seconds(target) - 1)
          try assertPausedFrame(app.images["视频截图"].firstMatch, at: captured)
          app.buttons["closeFrame"].tap()
          XCTAssertTrue(clock.waitForExistence(timeout: 3))
          XCTAssertLessThanOrEqual(try seconds(captured), try seconds(clock.label) + 1)
          app.buttons["closeStream"].tap()
          XCTAssertTrue(play.waitForExistence(timeout: 6))
          app.navigationBars.buttons.firstMatch.tap()
          logoutFromCatalog(app)
          return
        }
        if manualRange != nil { reconnect.tap() }
        XCTAssertTrue(reconnect.waitForNonExistence(timeout: 15))
        if manualRange != nil {
          XCTAssertTrue(waiting.waitForExistence(timeout: 5))
          sleep(2)
          XCTAssertFalse(toggle.exists)
          XCTAssertTrue(waiting.label.hasSuffix("B/s"))
          if manualRange == .exit {
            app.buttons["closeStream"].tap()
            XCTAssertTrue(play.waitForExistence(timeout: 5))
            XCTAssertTrue(play.label.hasSuffix(target), play.label)
            print("Closed during manual replacement", target, play.label)
            app.navigationBars.buttons.firstMatch.tap()
            logoutFromCatalog(app)
            return
          }
        }
      }
      if backgroundRetry {
        XCTAssertTrue(waiting.waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 4) || app.state == .runningBackgroundSuspended)
        sleep(19)
        app.activate()
        let resume = app.buttons["resumeAudio"]
        XCTAssertTrue(resume.waitForExistence(timeout: 25))
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        sleep(2)
        XCTAssertEqual(visiblePosition(), target)
        XCTAssertEqual(toggle.label, "播放")
        resume.tap()
      }
      if exhaust {
        let retry = app.buttons["retryStream"]
        XCTAssertTrue(retry.waitForExistence(timeout: 48))
        XCTAssertTrue(retry.label.contains(target), retry.label)
        XCTAssertFalse(retry.label.contains("保持暂停"))
        if returnBeforeJump {
          let back = app.buttons["retryBeforeJump"]
          if largeFailure {
            for landscape in [true, false] {
              XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
              let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                (app.frame.width > app.frame.height) == landscape
              }, object: app)
              XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 5), .completed)
              // The reported device frame changes before the rotation animation ends.
              sleep(1)
              let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
              shot.name = landscape ? "Failure layout" : "Portrait layout"
              shot.lifetime = .keepAlways
              add(shot)
              for control in [retry, back, app.buttons["returnToDetail"], app.buttons["copyPlaybackReference"]] {
                print("Failure control", control.identifier, control.frame, control.isHittable)
                XCTAssertTrue(control.isHittable)
                XCTAssertTrue(app.frame.contains(control.frame), control.identifier)
              }
            }
          }
          // Verify an actual touch in the failure scroll view and check the decoded frame below.
          XCTAssertTrue(back.isEnabled && !back.frame.isEmpty && app.frame.contains(back.frame))
          XCTAssertFalse(back.frame.intersects(retry.frame))
          let origin = try seconds(String(back.label.suffix(5)))
          print("Return before failed swipe", target, back.label)
          XCTAssertEqual(origin, try seconds(target) - minutes * 60)
          app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: back.frame.midX - app.frame.minX, dy: back.frame.midY - app.frame.minY)).tap()
          XCTAssertTrue(toggle.waitForExistence(timeout: 15))
          expectSpeed(app, "1.5×")
          sleep(2)
          toggle.tap()
          XCTAssertEqual(toggle.label, "播放")
          let actual = try seconds(visiblePosition())
          XCTAssertTrue((1...10).contains(actual - origin))
          try assertPausedFrame(app, at: visiblePosition())
          app.buttons["closeStream"].tap()
          XCTAssertTrue(play.waitForExistence(timeout: 5))
          XCTAssertTrue(play.label.hasSuffix(String(format: "00:%02d", actual)), play.label)
          app.navigationBars.buttons.firstMatch.tap()
          logoutFromCatalog(app)
          return
        }
        let previous = app.buttons["copyPreviousReference"]
        if !terminateOnFailure {
          let copy = app.buttons["copyPlaybackReference"]
          copy.tap()
          let lines = try XCTUnwrap(copy.value as? String).components(separatedBy: "\n")
          XCTAssertEqual(lines.count, 4)
          XCTAssertTrue(lines[0].hasSuffix(" · 3"))
          try checkSeekReport(lines, target: target)
          XCTAssertEqual(Array(lines.dropFirst(2)), ["#2 automatic loadTimeout @" + target, "#3 automatic loadTimeout @" + target])
          print("Bounded swipe recovery", target, retry.label)
          app.buttons["returnToDetail"].tap()
          XCTAssertTrue(play.waitForExistence(timeout: 5))
          XCTAssertTrue(play.label.contains(target), play.label)
          XCTAssertTrue(previous.waitForExistence(timeout: 5))
          previous.tap()
          XCTAssertEqual(previous.value as? String, lines.joined(separator: "\n"))
          XCUIDevice.shared.press(.home)
          XCTAssertTrue(app.wait(for: .runningBackground, timeout: 4) || app.state == .runningBackgroundSuspended)
          app.activate()
          XCTAssertTrue(play.waitForExistence(timeout: 5))
          XCTAssertFalse(previous.exists)
        }
        app.terminate()
        app.launch()
        let item = app.buttons["work-test/item"]
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        item.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 6))
        XCTAssertTrue(play.label.contains(target), play.label)
        XCTAssertFalse(previous.exists)
        play.tap()
        XCTAssertTrue(clock.waitForExistence(timeout: 12))
        let resumed = clock.label
        XCTAssertTrue((0...4).contains(try seconds(resumed) - seconds(target)))
        sleep(2)
        let advanced = clock.label
        print("Replay after exhausted retries", target, resumed, advanced)
        XCTAssertTrue((1...5).contains(try seconds(advanced) - seconds(resumed)))
        toggle.tap()
        XCTAssertEqual(toggle.label, "播放")
        try assertPausedFrame(app, at: clock.label)
        app.buttons["closeStream"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 6))
        app.navigationBars.buttons.firstMatch.tap()
        logoutFromCatalog(app)
        return
      }
      XCTAssertTrue(toggle.waitForExistence(timeout: slowReplacement ? 38 : 14))
      expectSpeed(app, "1.5×")
      let restored = clock.label
      XCTAssertTrue((0...6).contains(try seconds(restored) - seconds(target)))
      let began = ProcessInfo.processInfo.systemUptime
      sleep(4)
      if !clock.exists {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        XCTAssertTrue(clock.waitForExistence(timeout: 2))
      }
      let advanced = clock.label
      let interval = ProcessInfo.processInfo.systemUptime - began
      print("Swipe recovery", original, target, restored, advanced, interval)
      if slowReplacement && rangeTimeout && !protected && manualRange == nil {
        let position = try XCTUnwrap(slider.value as? String)
        let afterRead = clock.label
        XCTAssertGreaterThanOrEqual(try seconds(position), try seconds(advanced))
        XCTAssertLessThanOrEqual(try seconds(position), try seconds(afterRead))
        XCTAssertFalse(reconnect.exists)
        print("Recovered track", advanced, position, afterRead)
      }
      XCTAssertEqual(Double(try seconds(advanced) - seconds(restored)), interval * 1.5, accuracy: 1.3)
      XCTAssertFalse(waiting.exists)
      if slowReplacement {
        let copy = app.buttons["copyPlaybackReference"]
        copy.tap()
        let lines = try XCTUnwrap(copy.value as? String).components(separatedBy: "\n")
        if !protected { copiedReference = lines.joined(separator: "\n") }
        XCTAssertTrue(lines.first?.hasSuffix(" · 3") == true)
        if manualRange == .recover {
          XCTAssertEqual(Array(lines.dropFirst()), ["#2 manual seekTimeout @" + target])
        } else {
          try checkSeekReport(lines, target: target)
          XCTAssertEqual(Array(lines.dropFirst(2)), ["#2 automatic " + (grantDisconnect ? "network" : rangeTimeout ? "seekTimeout" : "loadTimeout") + (protected ? "" : " @" + target)])
        }
        XCTAssertEqual(toggle.label, "暂停")
      }
    } else if swipe && undo && playing {
      sleep(2)
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.4))
      let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.4))
      start.press(forDuration: 0.1, thenDragTo: end)
      let back = app.buttons["undoPlaybackSwipe"]
      XCTAssertTrue(back.waitForExistence(timeout: 2))
      XCTAssertTrue(back.label.contains(first), back.label)
      let latest = clock.label
      let startSeconds = try first.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
      let endSeconds = try latest.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
      XCTAssertEqual(startSeconds - endSeconds, 661, accuracy: 8)
      back.tap()
      XCTAssertEqual(clock.label, first)
      app.buttons["timeJump"].tap()
      let position = app.staticTexts["jumpPosition"]
      XCTAssertTrue(position.waitForExistence(timeout: 4))
      XCTAssertTrue(position.label.hasPrefix("当前 " + first + " / "), position.label)
      print("Swipe, undo and jump panel", first, latest, position.label)
      app.buttons["cancelTime"].tap()
      XCTAssertTrue(position.waitForNonExistence(timeout: 4))
      app.buttons["timeJump"].press(forDuration: 0.7)
      app.buttons["skip"].tap()
      XCTAssertEqual(clock.label, try shifted(10))
      print("Step forward", clock.label)
      sleep(1)
      app.buttons["timeJump"].press(forDuration: 0.7)
      app.buttons["rewind"].tap()
      XCTAssertEqual(clock.label, first)
      XCTAssertEqual(slider.value as? String, first)
      print("Step back", clock.label)
    } else if tap {
      let expected = try shifted(5)
      sleep(2)
      app.typeKey(.rightArrow, modifierFlags: .command)
      XCTAssertEqual(clock.label, expected)
      XCTAssertEqual(slider.value as? String, expected)
      XCTAssertFalse(app.buttons["undoPlaybackSwipe"].exists)
      print("Tap during pending scrub", first, clock.label)
    } else if undo {
      let back = app.buttons["undoPlaybackSwipe"]
      XCTAssertTrue(back.isHittable)
      if playing {
        let origin = try XCTUnwrap(Int(back.label.suffix(2)))
        back.tap()
        XCTAssertTrue(waiting.waitForNonExistence(timeout: 2))
        XCTAssertEqual(app.buttons["playbackSpeed"].value as? String, "1.5×")
        sleep(3)
        print("Playing after undo", origin, clock.label, waiting.exists ? waiting.label : "ready")
        XCTAssertTrue(clock.label.hasPrefix("00:"))
        let advanced = try XCTUnwrap(Int(clock.label.suffix(2))) - origin
        XCTAssertTrue((3...8).contains(advanced))
        XCTAssertFalse(waiting.exists)
        if !app.buttons["closeStream"].exists {
          app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        }
      } else {
        XCTAssertTrue(back.label.contains(original), back.label)
        back.tap()
        XCTAssertTrue(clock.wait(for: \.label, toEqual: original, timeout: 3))
        XCTAssertTrue(waiting.waitForNonExistence(timeout: 2))
        XCTAssertFalse(back.exists)
        // Wait beyond the automatic retry deadline to catch a stale seek.
        sleep(17)
        XCTAssertFalse(waiting.exists)
        XCTAssertFalse(reconnect.exists)
        if undoPausedSwipe { try assertPausedFrame(app, at: original) }
        print("Cancelled pending scrub", first, clock.label)
      }
    } else {
      let latest: String
      if swipeOnly {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.4))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.4))
        start.press(forDuration: 0.08, thenDragTo: end)
        latest = try shifted(minutes * 60)
        XCTAssertEqual(clock.label, latest)
        if expired {
          XCTAssertTrue(reconnect.waitForExistence(timeout: 14))
          if ProcessInfo.processInfo.environment["WWP_DENY_REPLACEMENT"] == "1" {
            let retry = app.buttons["retryStream"]
            XCTAssertTrue(retry.waitForExistence(timeout: 40))
            sleep(3)
            XCTAssertTrue(retry.isHittable)
            XCTAssertEqual(retry.label, "重试并保持暂停 · " + latest)
            print("Stopped after one retry", retry.label)
            app.buttons["returnToDetail"].tap()
            XCTAssertTrue(play.waitForExistence(timeout: 6))
            XCTAssertTrue(play.label.contains(latest), play.label)
            app.navigationBars.buttons.firstMatch.tap()
            logoutFromCatalog(app)
            return
          }
          XCTAssertTrue(waiting.waitForNonExistence(timeout: 18))
          XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        } else {
          XCTAssertTrue(reconnect.waitForExistence(timeout: 14))
          XCTAssertTrue(waiting.label.hasSuffix("B/s"), waiting.label)
      XCTAssertEqual(clock.label, latest)
        }
        XCTAssertEqual(toggle.label, "播放")
        print("Pending paused swipe", original, latest)
      } else {
        latest = try drag(0.85, 0.72)
      }
      XCTAssertNotEqual(first, latest)
      if !expired && !slowReplacement { reconnect.tap() }
      XCTAssertTrue(reconnect.waitForNonExistence(timeout: slowReplacement ? 15 : 3))
      if exhaust {
        let retry = app.buttons["retryStream"]
        XCTAssertTrue(retry.waitForExistence(timeout: 42))
        XCTAssertEqual(retry.label, "重试并保持暂停 · " + latest)
        if returnBeforeJump {
          let back = app.buttons["retryBeforeJump"]
          XCTAssertTrue(back.isHittable)
          print("Paused fallback", original, latest, back.label)
          XCTAssertTrue(back.label.hasSuffix(original), back.label)
          back.tap()
          XCTAssertTrue(slider.waitForExistence(timeout: 15))
          XCTAssertEqual(toggle.label, "播放")
          sleep(3)
          XCTAssertEqual(clock.label, original)
          XCTAssertEqual(toggle.label, "播放")
          try assertPausedFrame(app, at: original)
          app.buttons["closeStream"].tap()
          XCTAssertTrue(play.waitForExistence(timeout: 5))
          XCTAssertTrue(play.label.hasSuffix(original), play.label)
          app.terminate()
          app.launch()
          let item = app.buttons["work-test/item"]
          XCTAssertTrue(item.waitForExistence(timeout: 10))
          item.tap()
          XCTAssertTrue(play.waitForExistence(timeout: 5))
          print("Paused fallback after restart", play.label)
          XCTAssertTrue(play.label.hasSuffix(original), play.label)
          app.navigationBars.buttons.firstMatch.tap()
          logoutFromCatalog(app)
          return
        }
        retry.tap()
      }
      XCTAssertTrue(slider.waitForExistence(timeout: slowReplacement ? 38 : 14))
      if slowReplacement { XCTAssertEqual(toggle.label, "播放") }
      sleep(3)
      XCTAssertEqual(clock.label, latest)
      print("Restored paused scrub", clock.label)
      if !exhaust && !expired && (swipeOnly || !tap) {
        let copy = app.buttons["copyPlaybackReference"]
        XCTAssertTrue(copy.waitForExistence(timeout: 4))
        copy.tap()
        let lines = try XCTUnwrap(copy.value as? String).components(separatedBy: "\n")
        try checkSeekReport(lines, target: latest, manual: !slowReplacement)
        XCTAssertEqual(toggle.label, "播放")
      }
      if swipeOnly || !tap { try assertPausedFrame(app, at: latest) }
    }
    if protected {
      XCTAssertTrue(app.buttons["exitPrivatePlayback"].exists)
      for id in ["captureFrame", "shareFrame", "minimizeStream"] {
        XCTAssertFalse(app.buttons[id].exists, id)
      }
    } else if slowReplacement {
      let before = clock.label
      app.buttons["captureFrame"].tap()
      XCTAssertTrue(app.buttons["shareFrame"].waitForExistence(timeout: 5))
      let captured = app.staticTexts["frameTime"].label
      // The preview toolbar shifts the picture down on compact screens.
      try assertPausedFrame(app.images["视频截图"].firstMatch, at: captured)
      app.buttons["closeFrame"].tap()
      XCTAssertTrue(clock.waitForExistence(timeout: 3))
      let after = clock.label
      print("Replacement frame", before, captured, after)
      XCTAssertGreaterThanOrEqual(try seconds(captured), try seconds(before) - 1)
      XCTAssertLessThanOrEqual(try seconds(captured), try seconds(after) + 1)
      if !playing { XCTAssertEqual(before, after) }
      XCTAssertEqual(toggle.label, playing ? "暂停" : "播放")
    }
    if !playing {
      let latest = clock.label
      if undo { XCTAssertEqual(latest, original) }
      XCTAssertEqual(slider.value as? String, latest)
      XCTAssertEqual(toggle.label, "播放")
      XCTAssertFalse(waiting.exists)
      let tabletScrub = UIDevice.current.userInterfaceIdiom == .pad && !swipe && !slowReplacement
      if (undo && UIDevice.current.userInterfaceIdiom == .pad) || tabletScrub {
        app.coordinate(withNormalizedOffset: CGVector(dx: undo ? 0.5 : 0.83, dy: 0.4)).doubleTap()
      } else {
        toggle.tap()
      }
      let progress = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label > %@", latest), object: clock)
      let resumed = XCTWaiter.wait(for: [progress], timeout: 4)
      print("Progress after resume", latest, clock.label, toggle.label, waiting.exists ? waiting.label : "ready")
      XCTAssertEqual(resumed, .completed)
      if tabletScrub && !undo {
        XCTAssertEqual(toggle.label, "暂停")
        XCTAssertLessThan(try seconds(clock.label) - seconds(latest), 5)
      }
      XCTAssertFalse(reconnect.exists)
      if slowReplacement {
        sleep(2)
        XCTAssertGreaterThan(clock.label, latest)
        XCTAssertEqual(toggle.label, "暂停")
      }
      if expired && ProcessInfo.processInfo.environment["WWP_REPEAT_SWIPE"] == "1" {
        sleep(2)
        toggle.tap()
        XCTAssertEqual(toggle.label, "播放")
        let previous = clock.label
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.4))
        start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.4)))
        let next = "20:" + previous.suffix(2)
        XCTAssertEqual(clock.label, next)
        XCTAssertTrue(reconnect.waitForExistence(timeout: 14))
        XCTAssertTrue(waiting.waitForNonExistence(timeout: 18))
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        sleep(3)
        XCTAssertEqual(toggle.label, "播放")
        XCTAssertEqual(clock.label, next)
        try assertPausedFrame(app, at: next)
        toggle.tap()
        let advancing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label > %@", next), object: clock)
        XCTAssertEqual(XCTWaiter.wait(for: [advancing], timeout: 5), .completed)
        print("Second recovery", previous, next, clock.label)
      }
    }
    if reopen {
      app.typeKey(.rightArrow, modifierFlags: .command)
      let destination = try shifted(5)
      XCTAssertTrue(clock.wait(for: \.label, toEqual: destination, timeout: 2))
      XCTAssertEqual(slider.value as? String, destination)
      app.buttons["closeStream"].tap()
      XCTAssertTrue(play.waitForExistence(timeout: 6))
      XCTAssertTrue(play.label.hasSuffix(destination), play.label)
      print("Mixed seek saved", destination, play.label)
      play.tap()
      XCTAssertTrue(clock.waitForExistence(timeout: 15))
      expectSpeed(app, "1.5×")
      let resumed = clock.label
      let start = try destination.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
      let current = try resumed.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
      XCTAssertTrue((0...5).contains(current - start), resumed)
      sleep(2)
      print("Mixed seek resumed", resumed, clock.label)
      XCTAssertGreaterThan(clock.label, resumed)
      XCTAssertFalse(waiting.exists)
    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    if protected { XCTAssertFalse(app.buttons["copyPreviousReference"].exists) }
    if let copiedReference {
      let previous = app.buttons["copyPreviousReference"]
      XCTAssertTrue(previous.waitForExistence(timeout: 5))
      previous.tap()
      XCTAssertEqual(previous.value as? String, copiedReference)
      app.navigationBars.buttons.firstMatch.tap()
      app.buttons["work-test/item"].tap()
      XCTAssertTrue(play.waitForExistence(timeout: 6))
      XCTAssertFalse(previous.exists)
    }
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testExternalPauseManualRetry() throws { try stalledSeek(.externalPause) }

  @MainActor
  func testPausedZeroReplacement() throws { try stalledSeek(.zeroReplacement) }

  @MainActor
  func testDockExternalSeekExpiry() throws {
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    if tablet { XCUIDevice.shared.orientation = .landscapeLeft }
    defer { XCUIDevice.shared.orientation = .portrait }
    try stalledSeek(.externalExpiry, docked: true)
  }

  @MainActor
  func testExternalPausedSeekExpiry() throws { try stalledSeek(.externalExpiry) }

  @MainActor
  func testPausedSeekExpiry() throws { try stalledSeek(.pausedExpiry) }

  @MainActor
  func testPausedDoubleReconnect() throws { try stalledSeek(.doubleReconnect) }

  @MainActor
  func testPausedSeekReconnect() throws { try stalledSeek(.pausedReconnect) }

  @MainActor
  func testStalledDoubleTap() throws { try stalledSeek(.doubleTap) }

  @MainActor
  func testResumeBlockedRange() throws { try stalledSeek(.resumeBlocked) }

  @MainActor
  func testExitResumeBlockedRange() throws { try stalledSeek(.exitResumeBlocked) }

  @MainActor
  func testExitPendingSeek() throws { try stalledSeek(.exitAfterTaps) }

  @MainActor
  func testDelayedEndDuringSeek() throws { try stalledSeek(.delayedEnd) }

  @MainActor
  func testExitPartialJump() throws { try blockedScrub(undo: false, playing: true, swipe: true, partial: true) }

  @MainActor
  func testTerminatePendingSwipe() throws { try stalledSeek(.terminateAfterSwipe) }

  @MainActor
  func testExitPendingSwipe() throws { try stalledSeek(.exitAfterSwipe) }

  @MainActor
  func testUndoPendingSwipe() throws { try stalledSeek(.exitAfterUndo) }

  @MainActor
  func testTapAfterPendingSwipe() throws { try stalledSeek(.tapAfterSwipe) }

  @MainActor
  private func stalledSeek(_ action: StalledSeekAction, docked: Bool = false) throws {
    let repeated = action == .doubleTap || action == .exitAfterTaps
    let swipe = action == .terminateAfterSwipe || action == .exitAfterSwipe || action == .exitAfterUndo || action == .tapAfterSwipe
    let blockedResume = action == .resumeBlocked || action == .exitResumeBlocked
    let delayedEnd = action == .delayedEnd
    let reopen = swipe || action == .exitAfterTaps || blockedResume || delayedEnd
    let twice = action == .doubleReconnect
    let external = action == .externalPause
    let zero = action == .zeroReplacement || external
    let expire = action == .pausedExpiry || action == .externalExpiry
    var options = ["-autoHidePlayback", "NO", "-doubleTapSeconds", action == .tapAfterSwipe ? "1" : "5"]
    if delayedEnd { options.append("-delayedEndDuringSeek") }
    if twice || external || action == .externalExpiry { options.append("-externalPause") }
    if zero { options.append("-stallZeroSeek") }
    if expire { options.append("-expirePausedSeek") }
    if docked { options.append("-emailOnlyFixture") }
    let app = try launchFixture(arguments: options)
    if !docked { app.buttons["邮箱"].tap() }
    app.textFields["email"].tap()
    app.textFields["email"].typeText("buffer@example.test")
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    play.tap()
    let elapsed = app.staticTexts["elapsed"]
    func expect(_ view: XCUIElement, _ pattern: String, _ timeout: TimeInterval) {
      let condition = NSPredicate(format: "label MATCHES %@", pattern)
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: condition, object: view)],
        timeout: timeout), .completed, view.exists ? view.label : "missing")
    }
    expect(elapsed, "00:0[2-9]", 15)
    chooseSpeed(app, "1.25×")
    let toggle = app.buttons["Play/Pause"].firstMatch
    if twice || action == .pausedReconnect || expire || zero {
      toggle.tap()
      XCTAssertEqual(toggle.label, "播放")
    }
    app.buttons["timeJump"].tap()
    let input = app.textFields["timeInput"]
    XCTAssertTrue(input.waitForExistence(timeout: 5))
    input.tap()
    input.typeText(zero ? "0:00" : repeated ? "1:00:00" : "1:00:10")
    app.buttons["submitTime"].tap()
    if docked {
      if UIDevice.current.userInterfaceIdiom == .pad { XCTAssertGreaterThan(app.frame.width, app.frame.height) }
      app.buttons["minimizeStream"].tap()
      let bar = app.buttons["expandStream"]
      XCTAssertTrue(bar.waitForExistence(timeout: 4))
      app.buttons["tab-profile"].tap()
      let center = app.buttons["tab-playing"]
      // Do not mistake the pre-stall seek target for a recovered frame.
      expect(bar, ".*(设备|影片) ↓ [0-9]+[.,][0-9] [KM]B/s.*", 6)
      print("Dock during blocked seek", bar.label)
      expect(bar, ".*总时长 .*、1:00:10", 25)
      XCTAssertTrue((center.value as? String)?.hasPrefix("已暂停，") == true)
      XCTAssertEqual(app.buttons["miniToggle"].label, "播放")
      print("Dock after replacement", bar.label, center.value as? String ?? "")
      center.tap()
      XCTAssertTrue(toggle.waitForExistence(timeout: 5))
    }
    if zero {
      XCTAssertTrue(toggle.waitForNonExistence(timeout: 6))
      if external {
        let retry = app.buttons["retryStream"]
        XCTAssertTrue(retry.waitForExistence(timeout: 43))
        XCTAssertEqual(retry.label, "重试并保持暂停")
        retry.tap()
      }
      XCTAssertTrue(toggle.waitForExistence(timeout: 30))
      sleep(2)
      XCTAssertEqual(toggle.label, "播放")
      XCTAssertEqual(elapsed.label, "00:00")
      expectSpeed(app, "1.25×")
      toggle.tap()
      expect(elapsed, "00:0[2-9]", 10)
      app.buttons["closeStream"].tap()
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      app.navigationBars.buttons.firstMatch.tap()
      logoutFromCatalog(app)
      return
    }
    if repeated {
      XCTAssertTrue(app.buttons["reconnectStream"].waitForExistence(timeout: 14))
      if action == .doubleTap {
        for x in [0.73, 0.73, 0.73, 0.27] {
          app.typeKey(x > 0.5 ? .rightArrow : .leftArrow, modifierFlags: .command)
        }
        XCTAssertEqual(elapsed.label, "1:00:10")
        let notice = app.staticTexts["tapNotice"]
        XCTAssertTrue(notice.label.hasSuffix("1:00:10"), notice.label)
      } else {
        for (x, goal) in [(0.73, "1:00:05"), (0.73, "1:00:10"), (0.27, "1:00:05"), (0.73, "1:00:10")] {
          app.typeKey(x > 0.5 ? .rightArrow : .leftArrow, modifierFlags: .command)
          let notice = app.staticTexts["tapNotice"]
          XCTAssertTrue(notice.waitForExistence(timeout: 1))
          print("Pending seek", notice.label, elapsed.label)
          XCTAssertTrue(notice.label.hasSuffix(goal), notice.label)
          XCTAssertEqual(elapsed.label, goal)
        }
      }
    }
    if !docked { XCTAssertTrue(app.buttons["reconnectStream"].waitForExistence(timeout: 14)) }
    if delayedEnd {
      // Allow one full polling interval for the simulated queued end notification.
      sleep(2)
      XCTAssertEqual(app.buttons["closeStream"].value as? String, "ignoredEarlyEnd")
      XCTAssertTrue(app.buttons["reconnectStream"].exists)
    }
    XCTAssertEqual(elapsed.label, "1:00:10")
    if twice || action == .pausedReconnect || expire {
      let reconnect = app.buttons["reconnectStream"]
      if !expire {
        XCTAssertTrue(reconnect.isHittable)
        // The single-reconnect case also covers waiting past the automatic retry threshold.
        if !twice { sleep(8) }
        XCTAssertTrue(reconnect.isHittable)
        XCTAssertEqual(toggle.label, "播放")
        reconnect.tap()
      }
      XCTAssertTrue(reconnect.waitForNonExistence(timeout: expire ? 6 : 3))
      if twice {
        XCTAssertTrue(reconnect.waitForExistence(timeout: 12))
        XCTAssertFalse(toggle.exists)
        reconnect.tap()
        XCTAssertTrue(reconnect.waitForNonExistence(timeout: 3))
      }
      XCTAssertTrue(toggle.waitForExistence(timeout: 12))
      sleep(3)
      print("Paused after seek reconnect", elapsed.label, toggle.label)
      XCTAssertEqual(elapsed.label, "1:00:10")
      XCTAssertEqual(toggle.label, "播放")
      expectSpeed(app, "1.25×")
      toggle.tap()
    }
    if swipe {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.44))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.44)))
      let undo = app.buttons["undoPlaybackSwipe"]
      XCTAssertTrue(undo.waitForExistence(timeout: 2))
      XCTAssertTrue(undo.label.contains("1:00:10"), undo.label)
      print("Pending swipe", undo.label, elapsed.label)
      XCTAssertTrue(["1:00:03", "1:00:04", "1:00:05"].contains(elapsed.label))
      if action == .tapAfterSwipe {
        let origin = try XCTUnwrap(Int(elapsed.label.suffix(2)))
        // Change direction before the previous seek receives any media.
        for (x, offset, notice) in [(0.73, 1, "快进 1 秒"), (0.27, 0, "后退 1 秒"), (0.27, -1, "后退 2 秒")] {
          let goal = "1:00:0" + String(origin + offset)
          app.typeKey(x > 0.5 ? .rightArrow : .leftArrow, modifierFlags: .command)
          XCTAssertFalse(undo.exists)
          XCTAssertEqual(app.staticTexts["tapNotice"].label, notice + " · " + goal)
          XCTAssertEqual(elapsed.label, goal)
          print("Pending target after tap", notice, goal)
        }
      }
      if action == .exitAfterUndo {
        undo.tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 2))
        XCTAssertEqual(elapsed.label, "1:00:10")
      }
    }
    let destination = elapsed.label
    var resumeStart = 0.0
    if reopen {
      if action == .terminateAfterSwipe {
        app.terminate()
        app.launch()
        let item = app.buttons["work-test/item"]
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        item.tap()
      } else {
        app.buttons["closeStream"].tap()
      }
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      print("Closed during seek", play.label)
      XCTAssertTrue(play.label.hasSuffix(destination), play.label)
      resumeStart = ProcessInfo.processInfo.systemUptime
      play.tap()
    }
    if blockedResume {
      let waiting = app.staticTexts["streamWaiting"]
      XCTAssertTrue(waiting.waitForExistence(timeout: 6))
      sleep(2)
      XCTAssertTrue(waiting.label.hasSuffix("B/s"))
      XCTAssertFalse(toggle.exists)
      if action == .exitResumeBlocked {
        app.buttons["closeStream"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertTrue(play.label.hasSuffix(destination), play.label)
        print("Closed during blocked resume", play.label)
        app.navigationBars.buttons.firstMatch.tap()
        logoutFromCatalog(app)
        return
      }
    }
    if action == .terminateAfterSwipe || action == .exitAfterSwipe || action == .tapAfterSwipe { expect(elapsed, "1:00:0[6-9]", 15) }
    expect(elapsed, "1:00:1[1-9]", 35)
    if blockedResume {
      let recovery = ProcessInfo.processInfo.systemUptime - resumeStart
      print("Blocked resume to advancing clock", recovery, elapsed.label)
      XCTAssertLessThan(recovery, 24)
    }
    XCTAssertFalse(app.staticTexts["streamWaiting"].exists)
    if action == .terminateAfterSwipe {
      // Title-specific rates are scoped to the current app session.
      expectSpeed(app, "1×")
      toggle.tap()
      XCTAssertEqual(toggle.label, "播放")
      try assertPausedFrame(app, at: elapsed.label)
    } else {
      expectSpeed(app, "1.25×")
    }
    app.buttons["closeStream"].tap()
    if docked { app.buttons["tab-home"].tap() }
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    XCTAssertTrue(play.label.contains("1:00:1"), play.label)
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testBufferRetryLimit() throws { try checkBuffer(reconnect: false, secondBuffer: true, third: true) }

  @MainActor
  func testBriefBufferRecovery() throws { try checkBuffer(reconnect: false, secondBuffer: true, brief: true) }

  @MainActor
  func testBriefMediaFailure() throws {
    try checkBuffer(reconnect: false, secondBuffer: true, brief: true, mediaFailure: true)
  }

  @MainActor
  func testLaterMediaFailure() throws { try checkBuffer(reconnect: false, secondBuffer: true, mediaFailure: true) }

  @MainActor
  func testSecondBufferTimeout() throws { try checkBuffer(reconnect: false, secondBuffer: true) }

  @MainActor
  func testExitPausedBuffer() throws { try checkBuffer(reconnect: false, pause: true, reopenPaused: true) }

  @MainActor
  func testPauseMidstreamBuffer() throws { try checkBuffer(reconnect: false, pause: true) }

  @MainActor
  func testMidstreamBuffer() throws { try checkBuffer(reconnect: false) }

  @MainActor
  func testHiddenReconnect() throws { try checkBuffer(reconnect: true, hidden: true) }

  @MainActor
  func testManualReconnect() throws { try checkBuffer(reconnect: true) }

  @MainActor
  func testCancelReconnect() throws { try checkBuffer(reconnect: true, cancel: true) }

  @MainActor
  func testLockedBufferFailure() throws { try checkBuffer(reconnect: false, lockedFailure: true) }

  @MainActor
  func testLockedBufferReturn() throws { try checkBuffer(reconnect: false, lockedFailure: true, leave: true) }

  @MainActor
  func testDockBufferFailure() throws { try checkDockFailure(inline: false) }

  @MainActor
  func testDockInlineRetry() throws { try checkDockFailure(inline: true) }

  @MainActor
  func testDockRateLimit() throws { try checkDockFailure(inline: true, delayed: true) }

  @MainActor
  func testDockMissingRetryAfter() throws { try checkDockFailure(inline: true, delayed: true) }

  @MainActor
  func testDockServiceDelay() throws { try checkDockFailure(inline: true, delayed: true) }

  @MainActor
  func testDockRetryDisconnect() throws { try checkDockFailure(inline: true, disconnect: true) }

  @MainActor
  func testDockCancelRetry() throws { try checkDockFailure(inline: true, cancel: true) }

  @MainActor
  func testDockReplaceRetry() throws { try checkDockFailure(inline: true, replace: true) }

  @MainActor
  func testDockRestartRetry() throws { try checkDockFailure(inline: true, restart: true) }

  @MainActor
  func testHistoryPlayingRetry() throws {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    try checkDockFailure(inline: true, delayed: true, historyRetry: true)
  }

  @MainActor
  func testHistoryPendingPauseRetry() throws {
    try checkDockFailure(inline: true, delayed: true, loadingPause: .keep, historyRetry: true)
  }

  @MainActor
  func testDockPendingPauseRetry() throws {
    try checkDockFailure(inline: true, delayed: true, loadingPause: .keep)
  }

  @MainActor
  func testDockUndoPendingPauseRetry() throws {
    try checkDockFailure(inline: true, delayed: true, loadingPause: .undo)
  }

  private enum LoadingPause { case keep, undo }

  @MainActor
  private func checkDockFailure(inline: Bool, delayed: Bool = false, loadingPause: LoadingPause? = nil, disconnect: Bool = false,
                                cancel: Bool = false, replace: Bool = false, restart: Bool = false, historyRetry: Bool = false) throws {
    let extra = disconnect ? ["-disconnectDuringReconnect"] : []
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-emailOnlyFixture", "-resetTestHistory"] + extra)
    app.textFields["email"].tap()
    app.textFields["email"].typeText("buffer@example.test")
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    sleep(2)
    app.buttons["minimizeStream"].tap()
    let bar = app.buttons["expandStream"]
    let speed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label MATCHES %@", #".*[0-9]+[.,][0-9] [KM]B/s.*"#), object: bar)
    XCTAssertEqual(XCTWaiter.wait(for: [speed], timeout: 24), .completed)
    print("Dock speed", bar.label)
    let recovery = app.buttons["miniRetry"]
    let pausePending = loadingPause == .keep
    let inHistory = historyRetry || pausePending
    let row = app.buttons["history-demo/episode"]
    let retryRow = app.buttons["historyRetry-demo/episode"]
    func verifyHistory(_ status: String) {
      let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", status), object: row)
      XCTAssertEqual(XCTWaiter.wait(for: [match], timeout: 3), .completed)
      print("Recovery history", row.label)
    }
    if let loadingPause {
      let pause = app.buttons["miniPauseLoading"]
      XCTAssertTrue(pause.waitForExistence(timeout: 42))
      pause.tap()
      XCTAssertTrue(pause.wait(for: \.label, toEqual: "撤销等待期间的暂停", timeout: 2))
      XCTAssertTrue(bar.label.contains("已暂停 · ") && bar.label.hasSuffix("B/s"), bar.label)
      print("Paused while reconnecting", bar.label)
      if loadingPause == .undo {
        pause.tap()
        XCTAssertTrue(pause.wait(for: \.label, toEqual: "暂停", timeout: 2))
        XCTAssertFalse(bar.label.contains("已暂停"), bar.label)
        XCTAssertTrue(bar.label.hasSuffix("B/s"), bar.label)
        print("Undid pause while reconnecting", bar.label)
      }
    }
    var countdownPosition: String?
    if delayed {
      let details = app.buttons["miniRecovery"]
      XCTAssertTrue(details.waitForExistence(timeout: 42))
      XCTAssertTrue(bar.label.contains("秒后可重试"), bar.label)
      XCTAssertFalse(recovery.exists || app.buttons["miniToggle"].exists)
      XCTAssertTrue((app.buttons["tab-playing"].value as? String)?.contains("秒后可重试") == true)
      let first = bar.label
      let suffix = try XCTUnwrap(first.components(separatedBy: "秒后可重试 · ").dropFirst().first)
      XCTAssertTrue(suffix.hasPrefix("00:"), first)
      countdownPosition = suffix
      XCTAssertTrue((app.buttons["tab-playing"].value as? String)?.contains("秒后可重试 · " + suffix) == true)
      app.buttons["tab-profile"].tap()
      if inHistory {
        app.buttons["profileHistory"].tap()
        verifyHistory("秒后可重试 · " + suffix)
        XCTAssertFalse(retryRow.exists)
      }
      sleep(2)
      XCTAssertTrue(details.isHittable)
      XCTAssertFalse(recovery.exists)
      XCTAssertTrue(bar.label.contains("秒后可重试"))
      XCTAssertNotEqual(first, bar.label)
      print("Dock cooldown", first, bar.label)
      XCTAssertTrue(recovery.waitForExistence(timeout: 14))
      XCTAssertFalse(details.exists || bar.label.contains("秒后可重试"))
    } else {
      XCTAssertTrue(recovery.waitForExistence(timeout: 42))
    }
    XCTAssertTrue((bar.value as? String ?? "").isEmpty)
    XCTAssertTrue(bar.label.contains("播放中断"))
    let action = recovery.label
    if pausePending {
      XCTAssertTrue(action.hasPrefix("重试并保持暂停 · 00:"), action)
    } else {
      XCTAssertTrue(action.hasPrefix("从 00:") && action.hasSuffix(" 重试"), action)
    }
    XCTAssertTrue(bar.label.contains(action))
    XCTAssertEqual(app.buttons["tab-playing"].value as? String, "查看播放中断详情，极夜之湖，" + action)
    if let countdownPosition { XCTAssertTrue(action.contains(countdownPosition), action) }
    print("Dock retry position", action)
    if inHistory {
      verifyHistory(action)
      XCTAssertTrue(retryRow.waitForExistence(timeout: 2))
      XCTAssertEqual(retryRow.label, action)
      XCTAssertTrue(retryRow.isHittable)
      XCTAssertFalse(retryRow.frame.intersects(row.frame))
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = "Retry history"
      shot.lifetime = .keepAlways
      add(shot)
    }
    XCTAssertFalse(app.buttons["miniToggle"].exists)
    var firstPlayingSample: (String, TimeInterval)?
    if inline {
      if !delayed { app.buttons["tab-profile"].tap() }
      (historyRetry ? retryRow : recovery).tap()
      if cancel || disconnect || replace || restart {
        XCTAssertTrue(bar.wait(for: \.isHittable, toEqual: true, timeout: 3))
        XCTAssertFalse(app.buttons["miniToggle"].exists)
        XCTAssertTrue(app.buttons["miniClose"].isHittable)
        XCTAssertFalse(recovery.exists)
      }
      if replace || restart {
        app.buttons["tab-home"].tap()
        if restart {
          let replay = app.buttons["restartStream"]
          XCTAssertTrue(replay.waitForExistence(timeout: 5))
          replay.tap()
        } else {
          app.navigationBars.buttons.firstMatch.tap()
          let second = app.buttons["work-second"]
          XCTAssertTrue(second.waitForExistence(timeout: 5))
          second.tap()
          app.buttons["stream"].tap()
        }
        XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
        XCTAssertLessThan(elapsed.label, "00:05")
        let first = elapsed.label
        sleep(2)
        XCTAssertGreaterThan(elapsed.label, first)
        app.buttons["minimizeStream"].tap()
        XCTAssertTrue(bar.waitForExistence(timeout: 4))
        XCTAssertTrue(bar.label.contains(restart ? "极夜之湖" : "日落之前"), bar.label)
        XCTAssertFalse(recovery.exists || app.buttons["miniRecovery"].exists)
        let toggle = app.buttons["miniToggle"]
        toggle.tap()
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 4))
        app.buttons["tab-playing"].tap()
        XCTAssertTrue(elapsed.waitForExistence(timeout: 4))
        let stopped = elapsed.label
        sleep(2)
        XCTAssertEqual(elapsed.label, stopped)
        print("Replacement started and paused", first, stopped)
        app.buttons["closeStream"].tap()
        let saved = app.buttons["stream"]
        XCTAssertTrue(saved.waitForExistence(timeout: 4))
        XCTAssertTrue(saved.label.contains(stopped), saved.label)
        app.buttons["tab-profile"].tap()
        app.buttons["profileLogout"].tap()
        XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
        return
      }
      if cancel {
        sleep(1)
        app.buttons["miniClose"].tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.buttons["tab-profile"].isSelected)
        app.buttons["tab-home"].tap()
        let play = app.buttons["stream"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertNotEqual(play.label, "返回播放")
        play.tap()
        XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
        XCTAssertGreaterThanOrEqual(elapsed.label, "00:02")
        print("Reopened after dock cancellation", elapsed.label)
        app.buttons["closeStream"].tap()
        app.buttons["tab-profile"].tap()
        app.buttons["profileLogout"].tap()
        XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
        return
      }
      let resumed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value MATCHES %@", ".*[0-9]+.*"), object: bar)
      XCTAssertEqual(XCTWaiter.wait(for: [resumed], timeout: 12), .completed)
      if historyRetry && !pausePending {
        let clock = try XCTUnwrap(bar.label.split(separator: "、").last)
        firstPlayingSample = (String(clock), ProcessInfo.processInfo.systemUptime)
        print("First recovered time", clock)
      }
      XCTAssertTrue(app.buttons["tab-profile"].isSelected)
      XCTAssertTrue(app.buttons["miniToggle"].isHittable)
      XCTAssertFalse(recovery.exists)
      XCTAssertFalse(elapsed.exists)
      XCTAssertFalse(app.buttons["closeStream"].exists)
      if historyRetry && !pausePending {
        verifyHistory("正在播放")
        XCTAssertFalse(retryRow.exists || row.label.contains("播放中断"))
      }
      if loadingPause == .undo || (historyRetry && !pausePending) {
        XCTAssertEqual(app.buttons["miniToggle"].label, "暂停")
      }
      if pausePending {
        let toggle = app.buttons["miniToggle"]
        XCTAssertEqual(toggle.label, "播放")
        let stopped = bar.label
        sleep(3)
        XCTAssertEqual(bar.label, stopped)
        XCTAssertEqual(toggle.label, "播放")
        XCTAssertTrue(stopped.contains(String(action.suffix(5))), stopped)
        print("Pending pause survived retry", stopped)
        verifyHistory("已暂停")
        XCTAssertFalse(retryRow.exists)
        XCTAssertTrue(row.label.contains(String(action.suffix(5))), row.label)
        XCTAssertFalse(row.label.contains("播放中断"))
        toggle.tap()
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "暂停", timeout: 5))
      }
      if disconnect {
        let toggle = app.buttons["miniToggle"]
        XCTAssertEqual(toggle.label, "播放")
        let stopped = bar.label
        XCTAssertTrue(stopped.contains("音频设备已断开"), stopped)
        sleep(3)
        XCTAssertEqual(bar.label, stopped)
        print("Dock retry stayed paused", stopped)
        toggle.tap()
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "暂停", timeout: 5))
        XCTAssertFalse(bar.label.contains("音频设备已断开"))
      }
      app.buttons["tab-playing"].tap()
    } else {
      app.buttons["tab-playing"].tap()
      let retry = app.buttons["retryStream"]
      XCTAssertTrue(retry.waitForExistence(timeout: 4))
      XCTAssertEqual(retry.label, action)
      retry.tap()
    }
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    let start = elapsed.label
    if delayed {
      let target = try XCTUnwrap(pausePending ? action.split(separator: " ").last : action.split(separator: " ").dropFirst().first)
      func seconds(_ clock: String) throws -> Int {
        let fields = clock.split(separator: ":")
        XCTAssertEqual(fields.count, 2)
        return try fields.reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
      }
      let delta = try seconds(firstPlayingSample?.0 ?? start) - seconds(String(target))
      if let (sample, uptime) = firstPlayingSample {
        let elapsedWall = ProcessInfo.processInfo.systemUptime - uptime
        let played = try seconds(start) - seconds(sample)
        print("Playback during navigation", played, elapsedWall)
        XCTAssertGreaterThanOrEqual(played, 0)
        XCTAssertEqual(Double(played), elapsedWall, accuracy: 1.5)
      }
      print("Dock resumed", target, start)
      XCTAssertTrue((0...5).contains(delta), "Unexpected resume offset: \(delta)s")
    }
    sleep(3)
    XCTAssertGreaterThan(elapsed.label, start)
    app.buttons["minimizeStream"].tap()
    XCTAssertFalse(recovery.exists)
    XCTAssertFalse((bar.value as? String ?? "").isEmpty)
    XCTAssertFalse(bar.label.contains("B/s"))
    app.buttons["miniClose"].tap()
    if inHistory { app.navigationBars.buttons.firstMatch.tap() }
    app.buttons["tab-profile"].tap()
    let logout = app.buttons["profileLogout"]
    for _ in 0..<3 {
      if logout.exists && logout.isHittable { break }
      app.buttons["profileShelf"].swipeUp()
    }
    XCTAssertTrue(logout.isHittable)
    logout.tap()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  private func checkBuffer(reconnect: Bool, cancel: Bool = false, lockedFailure: Bool = false, leave: Bool = false,
                           hidden: Bool = false, pause: Bool = false, reopenPaused: Bool = false, secondBuffer: Bool = false, brief: Bool = false, third: Bool = false, mediaFailure: Bool = false) throws {
    let mode = ProcessInfo.processInfo.environment["WWP_MINI_RECONNECT"] ?? ""
    let expandDuringReconnect = mode == "expandDisconnect"
    let disconnect = mode == "disconnect" || expandDuringReconnect
    let largePause = mode == "largePause"
    if largePause { XCUIDevice.shared.orientation = .portrait }
    var arguments = disconnect ? ["-disconnectDuringReconnect"] : []
    if mode == "slowSample" || mode == "slowMiniSample" { arguments.append("-delayTransferSample") }
    if mediaFailure { arguments.append("-failReplacementMedia") }
    if largePause { arguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
    let app = try launchFixture(arguments: arguments + ["-emailOnlyFixture"], defaultVisibility: hidden)
    app.textFields["email"].tap()
    app.textFields["email"].typeText("buffer@example.test")
    login(app)
    let work = app.buttons["work-test/item"]
    if largePause && work.frame.midY >= app.buttons["tab-search"].frame.minY { app.swipeUp() }
    work.tap()
    let play = app.buttons["stream"]
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    play.tap()
    let windowed = largePause && UIDevice.current.userInterfaceIdiom == .pad
    let landscape = !windowed && (largePause || UIDevice.current.userInterfaceIdiom == .pad) && reconnect && !hidden && !cancel
    if landscape { XCUIDevice.shared.orientation = .landscapeLeft }
    defer { if landscape { XCUIDevice.shared.orientation = .portrait } }
    let elapsed = app.staticTexts[largePause ? "transportTimes" : "elapsed"]
    let waiting = app.staticTexts["streamWaiting"]
    func expect(_ view: XCUIElement, _ format: String, _ value: String, _ timeout: TimeInterval) {
      let condition = NSPredicate(format: format, value)
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: condition, object: view)],
        timeout: timeout), .completed, view.exists ? view.label : "missing")
    }
    expect(elapsed, "label >= %@", "00:02", 10)
    let fullscreen = app.buttons["videoFullscreen"]
    let surface = app.descendants(matching: .any)["tabletVideo"].firstMatch
    if windowed {
      fullscreen.tap()
      XCTAssertTrue(fullscreen.wait(for: \.label, toEqual: "进入全屏", timeout: 4))
    }
    if hidden {
      let slider = app.sliders["Current position"].firstMatch
      XCTAssertTrue(slider.isHittable)
      let track = XCTAttachment(screenshot: slider.screenshot())
      track.name = "Partially buffered track"
      track.lifetime = .keepAlways
      add(track)
    }
    if hidden {
      XCTAssertTrue(app.buttons["closeStream"].waitForNonExistence(timeout: 8))
      XCTAssertFalse(elapsed.exists)
    }
    if landscape {
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = "Landscape playback"
      shot.lifetime = .keepAlways
      add(shot)
    }
    if reconnect && (mode == "early" || mode == "slowMiniSample") {
      app.buttons["minimizeStream"].tap()
      let bar = app.buttons["expandStream"]
      let retry = app.buttons["miniReconnect"]
      XCTAssertTrue(bar.waitForExistence(timeout: 4))
      XCTAssertFalse(retry.exists)
      app.buttons["tab-profile"].tap()
      expect(bar, "label CONTAINS %@", "B/s", 24)
      XCTAssertFalse(retry.exists)
      let playingTab = app.buttons["tab-playing"]
      XCTAssertFalse(try XCTUnwrap(playingTab.value as? String).contains("可手动重连"))
      if mode == "slowMiniSample" {
        let measured = #".*(设备|影片) ↓ [0-9]+[.,][0-9] [KM]B/s.*"#
        expect(bar, "label MATCHES %@", measured, 4)
        print("Mini measured", bar.label)
        expect(bar, "label CONTAINS %@", "— KB/s", 6)
        print("Mini expired", bar.label)
        expect(bar, "label MATCHES %@", measured, 5)
        print("Mini fresh", bar.label)
      }
      XCTAssertTrue(retry.waitForExistence(timeout: 12))
      XCTAssertTrue(try XCTUnwrap(playingTab.value as? String).hasSuffix("，可手动重连"))
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = "Mini reconnect"
      shot.lifetime = .keepAlways
      add(shot)
      XCTAssertTrue(bar.label.contains("B/s"))
      retry.tap()
      XCTAssertTrue(retry.waitForNonExistence(timeout: 4))
      expect(bar, "NOT (label CONTAINS %@)", "B/s", 12)
      let first = bar.label
      expect(bar, "label != %@", first, 5)
      XCTAssertFalse(retry.exists)
      XCTAssertFalse(try XCTUnwrap(playingTab.value as? String).contains("可手动重连"))
      print("Mini resumed", first, bar.label, playingTab.value ?? "")
      app.buttons["tab-playing"].tap()
      XCTAssertTrue(elapsed.waitForExistence(timeout: 5))
      XCTAssertFalse(waiting.exists)
      XCTAssertFalse(app.buttons["reconnectStream"].exists)
      app.buttons["closeStream"].tap()
      XCTAssertTrue(app.buttons["profileHistory"].waitForExistence(timeout: 5))
      app.buttons["profileLogout"].tap()
      XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
      return
    }
    expect(waiting, "label MATCHES %@", #"^(设备|影片) ↓ [0-9]+[.,][0-9] [KM]B/s$"#, 24)
    print("First transfer", waiting.label)
    if mode == "slowSample" {
      expect(waiting, "label == %@", "— KB/s", 6)
      print("Expired transfer", waiting.label)
      expect(waiting, "label MATCHES %@", #"^(设备|影片) ↓ [0-9]+[.,][0-9] [KM]B/s$"#, 5)
      print("Fresh transfer", waiting.label)
    }
    if hidden {
      let close = app.buttons["closeStream"]
      XCTAssertTrue(close.waitForExistence(timeout: 2))
      XCTAssertTrue(close.isHittable)
      XCTAssertFalse(app.buttons["reconnectStream"].exists)
      print("Buffering controls visible before slow warning", elapsed.label)
    }
    var stopped = elapsed.label
    let button = app.buttons["reconnectStream"]
    XCTAssertTrue(button.waitForExistence(timeout: 11))
    XCTAssertTrue(waiting.label.hasSuffix("B/s"))
    print("Stalled transfer", waiting.label)
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "Stalled transfer"
    shot.lifetime = .keepAlways
    add(shot)
    XCTAssertEqual(elapsed.label, stopped)
    print("Stalled frames", app.frame, app.buttons["closeStream"].frame, button.frame)
    let viewport = windowed ? surface.frame : app.frame
    if largePause {
      print("Buffer viewport", viewport, waiting.frame, elapsed.frame)
      XCTAssertTrue(viewport.contains(button.frame) && viewport.contains(waiting.frame))
      XCTAssertTrue(viewport.contains(elapsed.frame))
      if windowed { XCTAssertLessThan(button.frame.height, 90) }
      XCTAssertFalse(elapsed.frame.intersects(button.frame))
      XCTAssertFalse(elapsed.frame.intersects(waiting.frame))
    }
    XCTAssertTrue(app.buttons["closeStream"].isHittable)
    XCTAssertTrue(button.isHittable)
    if secondBuffer {
      XCTAssertTrue(button.waitForNonExistence(timeout: 32))
      expect(elapsed, "label >= %@", brief ? "00:20" : "00:45", 60)
      XCTAssertTrue(button.waitForExistence(timeout: 40))
      stopped = elapsed.label
      print("Second buffer at", stopped)
      XCTAssertTrue(button.waitForNonExistence(timeout: mediaFailure ? 10 : 32))
      if third {
        expect(elapsed, "label >= %@", "01:35", 65)
        XCTAssertTrue(button.waitForExistence(timeout: 45))
        stopped = elapsed.label
        print("Third buffer at", stopped)
        XCTAssertTrue(button.waitForNonExistence(timeout: 32))
      }
      if brief || third {
        let retry = app.buttons["retryStream"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        XCTAssertTrue(retry.label.contains(stopped), retry.label)
        retry.tap()
      }
      XCTAssertTrue(elapsed.waitForExistence(timeout: 15))
      XCTAssertFalse(app.buttons["retryStream"].exists)
    }
    if pause {
      let toggle = app.buttons["Play/Pause"].firstMatch
      let picture = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
      picture.doubleTap()
      XCTAssertTrue(waiting.waitForNonExistence(timeout: 3))
      XCTAssertFalse(button.exists)
      XCTAssertEqual(toggle.label, "播放")
      if reopenPaused {
        app.buttons["closeStream"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertTrue(play.label.contains(stopped), play.label)
        print("Closed paused buffer", stopped, play.label)
        play.tap()
        XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
        XCTAssertGreaterThanOrEqual(elapsed.label, stopped)
        XCTAssertEqual(toggle.label, "暂停")
      } else {
        // The server resumes after 29 seconds. The warning appeared at least
        // eight seconds into buffering, after the initial playable segment.
        sleep(23)
        XCTAssertEqual(toggle.label, "播放")
        XCTAssertEqual(elapsed.label, stopped)
        XCTAssertFalse(waiting.exists)
        XCTAssertFalse(button.exists)
        print("Paused through buffer recovery", elapsed.label)
        picture.doubleTap()
      }
    }
    if lockedFailure {
      app.buttons["lockPlayback"].tap()
      XCTAssertTrue(app.buttons["unlockPlayback"].waitForExistence(timeout: 3))
      XCTAssertFalse(button.exists)
      XCTAssertFalse(app.buttons["closeStream"].exists)
      let retry = app.buttons["retryStream"]
      XCTAssertTrue(retry.waitForExistence(timeout: 32))
      XCTAssertTrue(retry.isHittable)
      XCTAssertTrue(app.buttons["returnToDetail"].isHittable)
      XCTAssertTrue(app.buttons["closeStream"].isHittable)
      XCTAssertFalse(app.buttons["unlockPlayback"].exists)
      print("Unlocked on failure", stopped, retry.label)
      XCTAssertTrue(retry.label.contains(stopped))
      if leave {
        app.buttons["returnToDetail"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertTrue(play.label.contains(stopped), play.label)
        print("Returned after failure", play.label)
        play.tap()
      } else {
        retry.tap()
      }
      XCTAssertTrue(elapsed.waitForExistence(timeout: 10))
      XCTAssertGreaterThanOrEqual(elapsed.label, stopped)
      XCTAssertTrue(app.buttons["lockPlayback"].isHittable)
    }
    if cancel {
      app.buttons["lockPlayback"].tap()
      XCTAssertTrue(button.waitForNonExistence(timeout: 2))
      XCTAssertFalse(app.buttons["closeStream"].exists)
      app.buttons["unlockPlayback"].tap()
      XCTAssertTrue(button.waitForExistence(timeout: 2))
      XCTAssertEqual(elapsed.label, stopped)
    }
    if hidden {
      XCTAssertEqual(button.frame.midX, app.frame.midX, accuracy: 8)
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.lifetime = .keepAlways
      add(shot)
    }
    let replace = cancel && mode == "replace"
    let expandUndo = mode == "expandUndo"
    let pauseLoading = expandUndo || replace || disconnect || ["pause", "heldReturn", "undo"].contains(mode)
    let doubleReconnect = ProcessInfo.processInfo.environment["WWP_DOUBLE_RECONNECT"] == "1"
    let fromMini = pauseLoading || mode == "1"
    if reconnect {
      print("Reconnecting at", stopped)
      if fromMini {
        app.buttons["minimizeStream"].tap()
        let reconnect = app.buttons["miniReconnect"]
        XCTAssertTrue(reconnect.waitForExistence(timeout: 4))
        let mini = app.buttons["expandStream"]
        XCTAssertTrue(mini.label.contains("B/s"), mini.label)
        for control in [reconnect, mini, app.buttons["miniToggle"], app.buttons["miniClose"]] {
          XCTAssertTrue(control.isHittable)
        }
        if doubleReconnect {
          print("Double reconnect from mini")
          reconnect.doubleTap()
        } else {
          reconnect.tap()
        }
        XCTAssertTrue(reconnect.waitForNonExistence(timeout: 4))
        XCTAssertTrue(mini.exists)
        let pauseButton = app.buttons["miniPauseLoading"]
        if disconnect {
          expect(mini, "label CONTAINS %@", "音频设备已断开", 3)
          XCTAssertTrue(mini.label.contains("B/s"), mini.label)
          XCTAssertFalse(pauseButton.exists)
          XCTAssertFalse(app.buttons["miniToggle"].exists)
          print("Disconnected during loading", mini.label)
        } else if pauseLoading {
          XCTAssertTrue(pauseButton.isHittable)
          pauseButton.tap()
          XCTAssertEqual(pauseButton.label, "撤销等待期间的暂停")
          if mode == "heldReturn" {
            expect(mini, "label CONTAINS %@", "已暂停", 3)
            XCTAssertTrue(mini.label.contains("B/s"), mini.label)
          } else if !expandUndo && !replace && mode != "pause" {
            pauseButton.tap()
            XCTAssertEqual(pauseButton.label, "暂停")
          }
          XCTAssertTrue(mini.label.contains("B/s"))
        }
        if cancel {
          XCTAssertFalse(app.buttons["miniToggle"].exists)
          XCTAssertFalse(app.buttons["miniRetry"].exists)
          XCTAssertTrue(mini.label.contains("B/s"), mini.label)
          if replace {
            app.buttons["nextVersion"].tap()
            play.tap()
            XCTAssertTrue(elapsed.waitForExistence(timeout: 10))
            let start = elapsed.label
            XCTAssertLessThan(start, "00:05")
            expect(elapsed, "label > %@", start, 4)
            print("Switched during reconnect", stopped, start, elapsed.label)
            app.buttons["closeStream"].tap()
            app.buttons["previousVersion"].tap()
            XCTAssertTrue(play.label.contains(stopped), play.label)
            app.navigationBars.buttons.firstMatch.tap()
            logoutFromCatalog(app)
            return
          }
          app.buttons["miniClose"].tap()
          XCTAssertTrue(mini.waitForNonExistence(timeout: 4))
          XCTAssertEqual(app.buttons["tab-playing"].value as? String, "最近播放")
        } else if expandUndo {
          app.buttons["tab-playing"].tap()
          let undo = app.buttons["undoLoadingPause"]
          XCTAssertTrue(undo.waitForExistence(timeout: 3))
          XCTAssertTrue(app.staticTexts["streamStatus"].label.contains("B/s"))
          XCTAssertEqual(undo.label, "撤销暂停")
          undo.tap()
          XCTAssertTrue(undo.waitForNonExistence(timeout: 2))
          XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
          XCTAssertGreaterThanOrEqual(elapsed.label, stopped)
          XCTAssertFalse(app.buttons["resumeAudio"].exists)
        } else if expandDuringReconnect {
          app.buttons["tab-playing"].tap()
          XCTAssertTrue(app.staticTexts["streamStatus"].waitForExistence(timeout: 3))
          XCTAssertFalse(app.buttons["undoLoadingPause"].exists || app.buttons["pauseLoading"].exists)
          let resume = app.buttons["resumeAudio"]
          XCTAssertTrue(resume.waitForExistence(timeout: 12))
          XCTAssertEqual(resume.label, "音频设备已断开，继续播放")
          XCTAssertTrue(elapsed.waitForExistence(timeout: 3))
          XCTAssertEqual(elapsed.label, stopped)
          sleep(2)
          XCTAssertEqual(elapsed.label, stopped)
          print("Held after expanding", elapsed.label, resume.label)
          resume.tap()
          XCTAssertTrue(resume.waitForNonExistence(timeout: 4))
        } else {
          let toggle = app.buttons["miniToggle"]
          XCTAssertTrue(toggle.waitForExistence(timeout: 12))
          if mode == "undo" {
            XCTAssertTrue(toggle.wait(for: \.label, toEqual: "暂停", timeout: 4))
          } else if pauseLoading {
            XCTAssertFalse(pauseButton.exists)
            XCTAssertEqual(toggle.label, "播放")
            sleep(3)
            if mode == "disconnect" { XCTAssertTrue(mini.label.contains("音频设备已断开"), mini.label) }
            XCTAssertTrue(mini.label.hasSuffix(stopped), mini.label)
            print("Held during reconnect", mini.label)
            if mode == "heldReturn" {
              XCTAssertTrue(mini.label.contains("已暂停"), mini.label)
              XCTAssertFalse(mini.label.contains("B/s"), mini.label)
              expect(app.buttons["tab-playing"], "value CONTAINS %@", "已暂停", 3)
            } else {
              toggle.tap()
            }
          }
          app.buttons["tab-playing"].tap()
          XCTAssertTrue(elapsed.waitForExistence(timeout: 5))
          if mode == "heldReturn" {
            XCTAssertEqual(elapsed.label, stopped)
            let resume = app.buttons["Play/Pause"].firstMatch
            XCTAssertEqual(resume.label, "播放")
            sleep(2)
            XCTAssertEqual(elapsed.label, stopped)
            print("Held after returning from dock", elapsed.label)
            resume.tap()
          }
        }
      } else {
        if doubleReconnect {
          print("Double reconnect from fullscreen")
          button.doubleTap()
        } else {
          button.tap()
        }
        if largePause || mode == "fullPause" || mode == "tapPause" {
          let pause = app.buttons["pauseLoading"]
          XCTAssertTrue(pause.waitForExistence(timeout: 3))
          XCTAssertTrue(app.staticTexts["streamStatus"].label.contains("B/s"))
          if largePause {
            let renew = app.buttons["renewAddress"]
            XCTAssertTrue(renew.waitForExistence(timeout: 10))
            let speed = app.staticTexts["streamStatus"]
            print("Loading controls", app.frame, speed.frame, pause.frame, renew.frame)
            XCTAssertTrue(viewport.contains(renew.frame) && viewport.contains(pause.frame) && viewport.contains(speed.frame))
            XCTAssertFalse(speed.frame.intersects(pause.frame) || pause.frame.intersects(renew.frame))
            pause.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
          } else if mode == "tapPause" {
            for (index, x) in [0.12, 0.5, 0.88].enumerated() {
              app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.4)).doubleTap()
              let expected = index == 1 ? pause : app.buttons["undoLoadingPause"]
              XCTAssertTrue(expected.waitForExistence(timeout: 2))
              print("Loading double tap", x, expected.label)
            }
          } else {
            pause.tap()
          }
          XCTAssertTrue(app.buttons["undoLoadingPause"].waitForExistence(timeout: 2))
          XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
          XCTAssertEqual(elapsed.label, stopped)
          sleep(2)
          XCTAssertEqual(elapsed.label, stopped)
          if windowed { XCTAssertEqual(fullscreen.label, "进入全屏") }
          print("Held after loading pause", elapsed.label)
          app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42)).doubleTap()
        }
      }
      XCTAssertTrue(button.waitForNonExistence(timeout: 3))
    }
    if cancel {
      if !fromMini {
        XCTAssertTrue(app.staticTexts["streamStatus"].waitForExistence(timeout: 9))
        app.buttons["closeStream"].tap()
      }
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      print("Cancelled during reconnect", play.label)
      XCTAssertTrue(play.label.contains(stopped), play.label)
      XCTAssertFalse(app.staticTexts["streamStatus"].exists)
      play.tap()
      XCTAssertTrue(elapsed.waitForExistence(timeout: 10))
      XCTAssertGreaterThanOrEqual(elapsed.label, stopped)
    }
    XCTAssertTrue(waiting.waitForNonExistence(timeout: 16))
    XCTAssertFalse(waiting.exists)
    expect(elapsed, "label > %@", stopped, 6)
    XCTAssertFalse(button.exists)
    print("Recovered at", elapsed.label)
    if hidden {
      let close = app.buttons["closeStream"]
      XCTAssertTrue(close.waitForNonExistence(timeout: 8))
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42)).tap()
      XCTAssertTrue(close.waitForExistence(timeout: 3))
    }
    var copied: String?
    if reconnect && !cancel {
      let copy = app.buttons["copyPlaybackReference"]
      XCTAssertTrue(copy.waitForExistence(timeout: 3))
      copy.tap()
      let code = try XCTUnwrap(copy.value as? String)
      let lines = code.components(separatedBy: "\n")
      XCTAssertEqual(lines.count, 2)
      XCTAssertTrue(lines[0].hasSuffix(" · 2"))
      XCTAssertNotNil(lines.last?.range(of: "^#1 start manualReconnect @" + String(stopped.prefix { $0 != " " }) + " via=buffer age=([89]|[1-9][0-9]+)s$", options: .regularExpression))
      copied = code
    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    XCTAssertTrue(play.label.contains("继续观看"))
    if let copied {
      let previous = app.buttons["copyPreviousReference"]
      XCTAssertTrue(previous.waitForExistence(timeout: 3))
      previous.tap()
      XCTAssertEqual(previous.value as? String, copied)
    }
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  private func expectSpeed(_ app: XCUIApplication, _ value: String) {
    let button = app.buttons.matching(NSPredicate(format: "identifier == %@ AND value == %@", "playbackSpeed", value)).firstMatch
    XCTAssertTrue(button.waitForExistence(timeout: 5), "Expected playback speed " + value)
  }

  @MainActor
  private func chooseSpeed(_ app: XCUIApplication, _ value: String) {
    app.buttons["playbackSpeed"].tap()
    app.buttons[value].tap()
    expectSpeed(app, value)
  }

  @MainActor
  private func shortCatalog(sync: Bool, returning: Bool, arguments: [String] = []) throws -> XCUIApplication {
    let app = try launchFixture(arguments: arguments)
    if !arguments.contains("-emailOnlyFixture") { app.buttons["邮箱"].tap() }
    app.textFields["email"].tap()
    app.textFields["email"].typeText("bl@example.test")
    login(app, protected: true)
    if returning {
      XCTAssertTrue(app.buttons["refreshProgress"].waitForExistence(timeout: 6))
    } else if sync {
      app.buttons["enableProgress"].tap()
      app.buttons["开启并同步"].tap()
      XCTAssertTrue(app.buttons["refreshProgress"].waitForExistence(timeout: 6))
    }
    return app
  }

  @MainActor
  private func startShort96(sync: Bool = false, returning: Bool = false, arguments: [String] = []) throws -> XCUIApplication {
    let app = try shortCatalog(sync: sync, returning: returning, arguments: arguments)
    try selectShort(app, number: 96)
    return app
  }

  @MainActor
  private func selectShort(_ app: XCUIApplication, number: Int, clockID: String = "elapsed") throws {
    let item = app.buttons["work-test/item"]
    XCTAssertTrue(item.waitForExistence(timeout: 6))
    item.tap()
    let picker = app.buttons["allShortEpisodes"]
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    XCTAssertTrue(picker.label.contains("120 集"))
    picker.tap()
    let filter = app.textFields["shortEpisodeQuery"]
    XCTAssertTrue(filter.waitForExistence(timeout: 5))
    filter.tap()
    filter.typeText(String(number))
    let target = app.buttons["shortEpisode-demo/part-\(number)#\(number)"]
    XCTAssertTrue(target.waitForExistence(timeout: 5))
    target.tap()
    XCTAssertTrue(app.staticTexts[clockID].waitForExistence(timeout: 10))
  }

  @MainActor
  func testPairedHistory() throws {
    let role = try XCTUnwrap(ProcessInfo.processInfo.environment["WWP_SWIPE_ROLE"])
    let app: XCUIApplication
    if role == "receive" {
      app = try launchFixture()
      app.buttons["邮箱"].tap()
      app.textFields["email"].tap()
      app.textFields["email"].typeText("cinema@example.test")
      login(app)
      XCTAssertFalse(app.buttons["channel-extras"].exists)
      app.buttons["enableProgress"].tap()
      app.buttons["开启并同步"].tap()
      XCTAssertTrue(app.buttons["refreshProgress"].waitForExistence(timeout: 8))
      XCTAssertFalse(app.buttons["resume-demo/part-97"].exists)
      app.terminate()
      app.launch()
      XCTAssertTrue(app.buttons["channel-extras"].waitForExistence(timeout: 8))
      XCTAssertTrue(app.buttons["lockLibrary"].exists)
    } else {
      app = try shortCatalog(sync: true, returning: role == "verify")
    }
    let latest = app.buttons["resume-demo/part-96"]
    let older = app.buttons["resume-demo/part-97"]
    let clock = app.staticTexts["elapsed"]
    if role == "verify" {
      XCTAssertTrue(latest.waitForExistence(timeout: 6))
      XCTAssertFalse(older.exists)
      app.buttons["allResume"].tap()
      XCTAssertTrue(app.buttons["history-demo/part-97"].waitForExistence(timeout: 5))
      XCTAssertTrue(app.buttons["history-demo/part-96"].exists)
      app.navigationBars.buttons.firstMatch.tap()
      latest.tap()
      app.buttons["stream"].tap()
      XCTAssertTrue(clock.waitForExistence(timeout: 8))
      XCTAssertGreaterThanOrEqual(clock.label, "00:03")
    } else {
      if role == "receive" { XCTAssertTrue(older.waitForExistence(timeout: 6)) }
      try selectShort(app, number: role == "send" ? 97 : 96)
      sleep(4)
    }
    let episode = app.staticTexts["currentShortEpisode"].label
    print("History playback", role, episode, clock.label)
    XCTAssertEqual(episode, role == "send" ? "第 97 集" : "第 96 集")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testResumeAccess() throws {
    let app = try startShort96()
    let progressed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH '00:04' OR label BEGINSWITH '00:05'"), object: app.staticTexts["elapsed"])
    XCTAssertEqual(XCTWaiter.wait(for: [progressed], timeout: 12), .completed, app.debugDescription)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    let card = app.buttons["resume-demo/part-96"]
    XCTAssertTrue(card.waitForExistence(timeout: 5), app.debugDescription)
    let label = card.label
    let range = try XCTUnwrap(label.range(of: "00:[0-9]{2}", options: .regularExpression))
    let saved = String(label[range])
    app.buttons["quickResume-demo/part-96"].tap()
    for (message, action) in [("当前账号暂时无法访问这部影片。", "重新检查权限"), ("该片目已下架或不可访问。", "重试")] {
      let error = app.staticTexts["detailFailure"]
      let expected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", message), object: error)
      XCTAssertEqual(XCTWaiter.wait(for: [expected], timeout: 6), .completed)
      let info = app.staticTexts["unavailableResume"].label
      XCTAssertTrue(info.contains("第 96 集") && info.contains(saved), info)
      XCTAssertFalse(app.buttons["stream"].exists)
      let retry = app.buttons["retryDetail"]
      XCTAssertEqual(retry.label, action)
      retry.tap()
    }
    let waiting = app.staticTexts["detailWaiting"]
    XCTAssertTrue(waiting.waitForExistence(timeout: 6))
    let info = app.staticTexts["unavailableResume"].label
    XCTAssertTrue(info.contains("第 96 集") && info.contains(saved), info)
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(card.waitForExistence(timeout: 5))
    card.tap()
    let reload = app.buttons["reloadDetail"]
    XCTAssertTrue(reload.waitForExistence(timeout: 12))
    XCTAssertFalse(app.buttons["stream"].exists)
    reload.tap()
    XCTAssertTrue(reload.waitForNonExistence(timeout: 3))
    XCTAssertTrue(waiting.waitForExistence(timeout: 6))
    XCTAssertTrue(app.staticTexts["unavailableResume"].label.contains(saved))
    let play = app.buttons["stream"]
    XCTAssertTrue(play.waitForExistence(timeout: 30))
    XCTAssertTrue(play.label.contains(saved), play.label)
    play.tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 8))
    XCTAssertGreaterThanOrEqual(clock.label, saved)
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 96 集")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testResumeList() throws {
    let app = try startShort96()
    let clock = app.staticTexts["elapsed"]
    for number in [96, 97] {
      if number == 97 { app.buttons["streamNext"].tap() }
      let current = app.staticTexts["currentShortEpisode"]
      let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "第 \(number) 集"), object: current)
      XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 8), .completed)
      XCTAssertTrue(clock.waitForExistence(timeout: 6))
      sleep(3)
    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    let all = app.buttons["allResume"]
    XCTAssertTrue(all.waitForExistence(timeout: 5))
    let card96 = app.buttons["resume-demo/part-96"]
    let card97 = app.buttons["resume-demo/part-97"]
    XCTAssertTrue(card97.exists)
    XCTAssertFalse(card96.exists)
    all.tap()
    let first = app.buttons["history-demo/part-96"]
    let second = app.buttons["history-demo/part-97"]
    XCTAssertTrue(first.waitForExistence(timeout: 5))
    XCTAssertTrue(second.exists)
    let search = app.searchFields.firstMatch
    search.tap()
    search.typeText("lake ")
    XCTAssertTrue(first.exists)
    XCTAssertTrue(second.exists)
    search.typeText("96")
    XCTAssertTrue(second.waitForNonExistence(timeout: 3))
    XCTAssertTrue(first.exists)
    search.typeText(" missing")
    XCTAssertTrue(first.waitForNonExistence(timeout: 3))
    search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8))
    XCTAssertTrue(first.waitForExistence(timeout: 3))
    XCTAssertFalse(second.exists)
    let quick = app.buttons["quickResume-demo/part-96"]
    XCTAssertTrue(quick.label.contains("第 96 集"), quick.label)
    XCTAssertFalse(quick.frame.intersects(first.frame))
    quick.tap()
    let play = app.buttons["stream"]
    XCTAssertTrue(clock.waitForExistence(timeout: 10))
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 96 集")
    XCTAssertGreaterThanOrEqual(clock.label, "00:02")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(first.waitForExistence(timeout: 5))
    first.tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    XCTAssertTrue(play.label.contains("继续观看"), play.label)
    XCTAssertFalse(clock.exists)
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(first.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(card96.waitForExistence(timeout: 5))
    XCTAssertFalse(card97.exists)
    all.tap()
    XCTAssertTrue(second.waitForExistence(timeout: 5))
    second.swipeLeft()
    app.buttons["forget-demo/part-97"].tap()
    XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 3))
    app.alerts.buttons["取消"].tap()
    XCTAssertTrue(second.exists)
    second.swipeLeft()
    app.buttons["forget-demo/part-97"].tap()
    app.alerts.buttons["清除"].tap()
    XCTAssertTrue(second.waitForNonExistence(timeout: 3))
    XCTAssertTrue(first.exists)
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(card96.waitForExistence(timeout: 5))
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testPairedSwipe() throws {
    let role = ProcessInfo.processInfo.environment["WWP_SWIPE_ROLE"]
    XCTAssertTrue(role == "send" || role == "receive" || role == "verify")
    let send = role == "send"
    let app = try startShort96(sync: true, returning: role == "verify")
    let clock = app.staticTexts["elapsed"]
    let start = try XCTUnwrap(Int(clock.label.suffix(2)))
    print("Paired playback start", role ?? "", start)
    if role == "verify" {
      XCTAssertLessThanOrEqual(start, 5)
      app.buttons["closeStream"].tap()
    } else {
      if send { XCTAssertLessThan(start, 6) } else { XCTAssertTrue((8...17).contains(start)) }
      let from = app.coordinate(withNormalizedOffset: CGVector(dx: send ? 0.30 : 0.88, dy: 0.44))
      from.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: send ? 0.68 : 0.10, dy: 0.44)))
      let preview = app.staticTexts["swipeTimeline"].label
      app.buttons["closeStream"].tap()
      if !send { XCTAssertTrue(preview.hasPrefix("00:00"), preview) }
    }
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testSwipeResume() throws {
    let app = try startShort96()
    let picker = app.buttons["allShortEpisodes"]
    let episode = app.buttons["shortEpisode-demo/part-96#96"]
    let clock = app.staticTexts["elapsed"]
    func jumpAndClose(_ from: Double, _ to: Double) throws -> Int {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.44))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.44)))
      let text = app.staticTexts["swipeTimeline"].label
      app.buttons["closeStream"].tap()
      let range = try XCTUnwrap(text.range(of: "00:[0-9]{2}", options: .regularExpression))
      return try XCTUnwrap(Int(text[range].suffix(2)))
    }
    func openList() {
      XCTAssertTrue(picker.waitForExistence(timeout: 5))
      picker.tap()
      let query = app.textFields["shortEpisodeQuery"]
      XCTAssertTrue(query.waitForExistence(timeout: 5))
      query.tap()
      query.typeText("96")
      XCTAssertTrue(episode.waitForExistence(timeout: 5))
    }
    let target = try jumpAndClose(0.30, 0.68)
    XCTAssertGreaterThanOrEqual(target, 8)
    openList()
    let saved = try XCTUnwrap(episode.label.range(of: "00:[0-9]{2}", options: .regularExpression))
    let seconds = try XCTUnwrap(Int(episode.label[saved].suffix(2)))
    XCTAssertTrue((target...target + 4).contains(seconds))
    episode.tap()
    XCTAssertTrue(clock.waitForExistence(timeout: 8))
    let resumed = try XCTUnwrap(Int(clock.label.suffix(2)))
    XCTAssertTrue((seconds...seconds + 4).contains(resumed))
    let rewind = try jumpAndClose(0.88, 0.10)
    XCTAssertEqual(rewind, 0)
    openList()
    print("Swipe resume", target, seconds, resumed, episode.label)
    if let position = episode.label.range(of: "00:[0-9]{2}", options: .regularExpression) {
      XCTAssertLessThanOrEqual(try XCTUnwrap(Int(episode.label[position].suffix(2))), 4)
    }
    episode.tap()
    XCTAssertTrue(clock.waitForExistence(timeout: 8))
    XCTAssertLessThanOrEqual(try XCTUnwrap(Int(clock.label.suffix(2))), 5)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    app.buttons["tab-profile"].tap()
    app.buttons["profilePlayback"].tap()
    XCTAssertTrue(app.staticTexts["左右滑"].waitForExistence(timeout: 3))
    app.swipeUp()
    let version = app.staticTexts["appVersion"]
    XCTAssertTrue(version.waitForExistence(timeout: 3))
    XCTAssertTrue(version.label.hasPrefix("WWP "))
    print("Signed-in version", version.label)
    app.buttons["closePlaybackHelp"].tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testMixedProgressChoices() throws { try mixedChoices(retry: false) }

  @MainActor
  func testLostProgressAck() throws { try mixedChoices(retry: true) }

  @MainActor
  func testRetryProgressChoices() throws { try mixedChoices(retry: true) }

  @MainActor
  private func mixedChoices(retry: Bool) throws {
    let restart = ProcessInfo.processInfo.environment["WWP_ACK_RESTART"] == "1"
    let changedAfterAck = ProcessInfo.processInfo.environment["WWP_ACK_CHANGED"] == "1"
    let app = try startShort96()
    sleep(2)
    app.buttons["streamNext"].tap()
    let current = app.staticTexts["currentShortEpisode"]
    let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "第 97 集"), object: current)
    XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 10), .completed)
    sleep(2)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    app.buttons["enableProgress"].tap()
    app.buttons["开启并同步"].tap()
    let apply = app.buttons["applyProgressChoices"]
    let first = app.buttons["progressChoice-local-demo/part-96"]
    let second = app.buttons["progressChoice-site-demo/part-97"]
    let toggle = app.buttons["toggleProgressChoices"]
    let fromRecent = ProcessInfo.processInfo.environment["WWP_CHOICES_FROM_RECENT"] == "1"
    for seconds in ["16", "19"] {
      let inList = fromRecent && seconds == "19"
      if inList { app.buttons["allResume"].tap() }
      XCTAssertTrue(toggle.waitForExistence(timeout: 6))
      XCTAssertTrue(toggle.label.contains("已选 0/2"), toggle.label)
      XCTAssertFalse(apply.exists)
      if !inList { XCTAssertTrue(app.buttons["allResume"].isHittable) }
      toggle.tap()
      let remote = app.staticTexts["站点  第 97 集 · 整段 00:" + seconds + " / 00:24"]
      XCTAssertTrue(remote.waitForExistence(timeout: 6))
      XCTAssertFalse(apply.isEnabled)
      XCTAssertFalse(first.isSelected)
      first.tap()
      XCTAssertTrue(first.isSelected)
      XCTAssertFalse(apply.isEnabled)
      toggle.tap()
      XCTAssertFalse(first.exists)
      XCTAssertTrue(toggle.label.contains("已选 1/2"), toggle.label)
      if seconds == "16" {
        let query = app.textFields["onlineQuery"]
        query.tap()
        query.typeText("lake\n")
        XCTAssertTrue(toggle.waitForNonExistence(timeout: 3))
        app.buttons["clearQuery"].tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertTrue(toggle.label.contains("已选 1/2"), toggle.label)
        let refresh = app.buttons["refreshProgress"]
        refresh.tap()
        XCTAssertTrue(refresh.waitForExistence(timeout: 5))
        XCTAssertTrue(toggle.label.contains("已选 1/2"), toggle.label)
      }
      toggle.tap()
      XCTAssertTrue(first.isSelected)
      second.tap()
      XCTAssertTrue(second.isSelected)
      XCTAssertTrue(apply.isEnabled)
      apply.tap()
      if retry && seconds == "19" {
        let message = app.staticTexts["同步未确认，已保留选择。请再次应用，系统会先核对最新进度。"]
        XCTAssertTrue(message.waitForExistence(timeout: 6))
        XCTAssertTrue(first.isSelected && second.isSelected && apply.isEnabled)
        if restart {
          app.terminate()
          app.launch()
          openZone(app)
          unlockFixture(app)
          chooseZone(app)
          XCTAssertTrue(app.buttons["refreshProgress"].waitForExistence(timeout: 10))
          let useSite = app.buttons["冲突项使用站点"]
          if changedAfterAck {
            XCTAssertTrue(useSite.waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["站点  第 97 集 · 整段 00:21 / 00:24"].exists)
            useSite.tap()
            XCTAssertTrue(useSite.waitForNonExistence(timeout: 5))
          }
          XCTAssertFalse(useSite.exists)
          XCTAssertFalse(toggle.exists)
          break
        }
        apply.tap()
      }
      XCTAssertTrue(apply.waitForNonExistence(timeout: 6))
    }
    XCTAssertTrue(toggle.waitForNonExistence(timeout: 6))
    if fromRecent && !restart { app.navigationBars.buttons.firstMatch.tap() }
    let refresh = app.buttons["refreshProgress"]
    XCTAssertTrue(refresh.waitForExistence(timeout: 5))
    refresh.tap()
    XCTAssertTrue(refresh.waitForExistence(timeout: 5))
    XCTAssertFalse(apply.exists)
    app.buttons["allResume"].tap()
    let history = app.buttons["history-demo/part-97"]
    XCTAssertTrue(history.waitForExistence(timeout: 5))
    XCTAssertTrue(history.label.contains(changedAfterAck ? "00:21" : "00:19"), history.label)
    XCTAssertTrue(app.buttons["history-demo/part-96"].label.contains("00:0"))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testSiteChapterTime() throws { try siteChapterTime(recover: false) }

  @MainActor
  func testSiteAdoptionRevoked() throws { try siteChapterTime(recover: true, revoke: true) }

  @MainActor
  func testSiteAdoptionRetry() throws { try siteChapterTime(recover: true) }

  @MainActor
  func testCancelSiteAdoption() throws { try siteChapterTime(recover: false, cancel: true) }

  @MainActor
  func testSiteProgressHold() throws { try siteChapterTime(recover: false, hold: true) }

  @MainActor
  func testRestartAfterAdoption() throws { try siteChapterTime(recover: false, restart: true) }

  @MainActor
  private func siteChapterTime(recover: Bool, cancel: Bool = false, hold: Bool = false, restart: Bool = false, revoke: Bool = false) throws {
    let app = try startShort96(arguments: revoke ? ["-emailOnlyFixture", "-refreshDuringAdoption"] :
      (restart ? ["-stopBeforeAdoptedDetail"] : []))
    sleep(2)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    app.buttons["siteHistory"].tap()
    let row = app.buttons["siteResume-demo/part-96"]
    let adopt = app.buttons["采用并查看详情"]
    if hold {
      let retry = app.buttons["retrySiteHistory"]
      XCTAssertTrue(retry.waitForExistence(timeout: 5))
      XCTAssertFalse(retry.isEnabled)
      XCTAssertTrue(retry.wait(for: \.isEnabled, toEqual: true, timeout: 10))
      retry.tap()
    }
    for (part, file) in [("04", "16"), ("07", "19")] {
      XCTAssertTrue(row.waitForExistence(timeout: 6))
      print("Site row", row.label)
      XCTAssertTrue(row.label.contains("第 97 集"))
      XCTAssertTrue(row.label.contains("本集 00:" + part))
      XCTAssertTrue(row.label.contains("整段 00:" + file))
      let query = app.textFields["resumeQuery"]
      query.tap()
      query.typeText("97 00:" + part)
      XCTAssertTrue(row.waitForExistence(timeout: 3))
      row.tap()
      XCTAssertTrue(adopt.waitForExistence(timeout: 3))
      let text = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "站点  第 97 集 · 本集 00:" + part)).firstMatch
      XCTAssertTrue(text.exists)
      if cancel && part == "07" {
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "本机  第 96 集")).firstMatch.exists)
      }
      adopt.tap()
      if cancel && part == "04" {
        sleep(1)
        app.buttons["关闭"].tap()
        XCTAssertTrue(app.buttons["siteHistory"].waitForExistence(timeout: 4))
        app.buttons["siteHistory"].tap()
        continue
      }
      let retry = app.buttons["retrySiteAdoption"]
      if recover || (hold && part == "04") {
        XCTAssertTrue(retry.waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "第 97 集 · 本集 00:" + part)).firstMatch.exists)
        if revoke {
          let refresh = app.buttons["refreshAdoptionAccess"]
          XCTAssertTrue(refresh.waitForExistence(timeout: 4))
          refresh.tap()
          XCTAssertTrue(app.buttons["tab-playing"].waitForExistence(timeout: 8))
          XCTAssertFalse(retry.exists || refresh.exists || row.exists || query.exists)
          XCTAssertFalse(app.buttons["returnSiteResults"].exists)
          for phrase in ["第 97 集", "极夜之湖", "00:04"] {
            XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", phrase)).firstMatch.exists)
          }
          app.buttons["tab-playing"].tap()
          XCTAssertTrue(app.buttons["findMovie"].waitForExistence(timeout: 4))
          app.buttons["tab-profile"].tap()
          app.buttons["profileLogout"].tap()
          XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
          return
        }
        if part == "04" {
          XCTAssertFalse(retry.isEnabled)
          XCTAssertTrue(retry.wait(for: \.isEnabled, toEqual: true, timeout: 10))
          retry.tap()
        } else {
          XCTAssertTrue(retry.isEnabled)
          app.buttons["returnSiteResults"].tap()
          XCTAssertTrue(row.waitForExistence(timeout: 4))
          XCTAssertEqual(query.value as? String, "97 00:07")
          row.tap()
          XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "本机  第 96 集")).firstMatch.exists)
          adopt.tap()
        }
      }
      if part == "04" {
        XCTAssertTrue(app.staticTexts["进度已变化，请刷新记录后重新选择。"].waitForExistence(timeout: 6))
        XCTAssertFalse(retry.exists)
        app.buttons["refreshSiteHistory"].tap()
      }
    }
    if restart {
      XCTAssertTrue(app.buttons["siteHistory"].waitForExistence(timeout: 5))
      XCTAssertFalse(app.buttons["stream"].exists)
      app.terminate()
      app.launch()
      openZone(app)
      unlockFixture(app)
      chooseZone(app)
      let card = app.buttons["resume-demo/part-96"]
      XCTAssertTrue(card.waitForExistence(timeout: 10))
      print("Restored before opening detail", card.label)
      XCTAssertTrue(card.label.contains("第 97 集") && card.label.contains("00:07"), card.label)
      card.tap()
    }
    let play = app.buttons["stream"]
    XCTAssertTrue(play.waitForExistence(timeout: 8))
    XCTAssertTrue(play.label.hasSuffix("00:07"), play.label)
    play.tap()
    let episode = app.staticTexts["currentShortEpisode"]
    XCTAssertTrue(episode.waitForExistence(timeout: 8))
    XCTAssertEqual(episode.label, "第 97 集")
    let clock = app.staticTexts["shortElapsed"].label
    print("Site replay", clock)
    XCTAssertTrue((7...11).contains(try XCTUnwrap(Int(clock.prefix(5).suffix(2)))))
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testKeepLocalProgress() throws { try resolveConflict(local: true) }

  @MainActor
  func testKeepSiteProgress() throws { try resolveConflict(local: false) }

  @MainActor
  private func resolveConflict(local: Bool) throws {
    let app = try startShort96()
    sleep(2)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    let card = app.buttons["resume-demo/part-96"]
    XCTAssertTrue(card.waitForExistence(timeout: 5))
    let original = card.label
    XCTAssertTrue(original.contains("第 96 集"), original)
    app.buttons["enableProgress"].tap()
    app.buttons["开启并同步"].tap()
    let choose = app.buttons[local ? "冲突项保留本机" : "冲突项使用站点"]
    for seconds in ["16", "19"] {
      let relative = seconds == "16" ? "04" : "07"
      let remote = app.staticTexts["站点  第 97 集 · 本集 00:" + relative + " · 整段 00:" + seconds + " / 00:24"]
      XCTAssertTrue(remote.waitForExistence(timeout: 6))
      let here = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "本机  第 96 集 · 本集 ")).firstMatch
      XCTAssertTrue(here.exists)
      print("Conflict", here.label, remote.label)
      XCTAssertEqual(card.label, original)
      choose.tap()
    }
    XCTAssertTrue(choose.waitForNonExistence(timeout: 5))
    let refresh = app.buttons["refreshProgress"]
    XCTAssertTrue(refresh.waitForExistence(timeout: 5))
    refresh.tap()
    XCTAssertTrue(refresh.waitForExistence(timeout: 5))
    XCTAssertFalse(choose.exists)
    if local { XCTAssertEqual(card.label, original) }
    else { XCTAssertTrue(card.label.contains("第 97 集 · 00:07"), card.label) }
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testUploadShortMarker() throws { try checkShortMarker(restricted: false) }

  @MainActor
  func testRestrictedConflict() throws { try checkShortMarker(restricted: true) }

  @MainActor
  private func checkShortMarker(restricted: Bool) throws {
    let app = try shortCatalog(sync: false, returning: false, arguments: ["-emailOnlyFixture"])
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    XCTAssertTrue(app.staticTexts["currentShortEpisode"].waitForExistence(timeout: 10))
    sleep(3)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(app.buttons["resume-demo/first"].waitForExistence(timeout: 5))
    if restricted {
      app.terminate()
      app.launch()
      XCTAssertTrue(app.buttons["enableProgress"].waitForExistence(timeout: 8))
      XCTAssertFalse(app.buttons["resume-demo/first"].exists)
    }
    app.buttons["enableProgress"].tap()
    app.buttons["开启并同步"].tap()
    XCTAssertTrue(app.buttons["refreshProgress"].waitForExistence(timeout: 8))
    if restricted {
      for section in ["tab-home", "tab-playing"] {
        if section == "tab-playing" { app.buttons[section].tap() }
        XCTAssertTrue(app.staticTexts["restrictedConflict"].waitForExistence(timeout: 6))
        for text in ["受限片名", "受限集名", "00:17", "本机  ", "站点  ", "极夜之湖"] {
          let leaked = NSPredicate(format: "label CONTAINS %@", text)
          XCTAssertFalse(app.staticTexts.matching(leaked).firstMatch.exists, text)
          XCTAssertFalse(app.buttons.matching(leaked).firstMatch.exists, text)
        }
      }
      app.buttons["冲突项使用站点"].tap()
      XCTAssertTrue(app.staticTexts["restrictedConflict"].waitForNonExistence(timeout: 6))
      app.buttons["tab-home"].tap()
      XCTAssertTrue(app.buttons["resume-film-one"].waitForExistence(timeout: 6))
      XCTAssertFalse(app.buttons["resume-demo/first"].exists)
      logoutFromCatalog(app)
      return
    }
    app.buttons["siteHistory"].tap()
    XCTAssertTrue(app.buttons["siteResume-demo/first"].waitForExistence(timeout: 6))
    app.buttons["closeSiteHistory"].tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testRemoteChannelFilter() throws {
    let app = try launchFixture()
    app.buttons["邮箱"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("cinema@example.test")
    login(app)
    XCTAssertFalse(app.buttons["channel-extras"].exists)
    app.buttons["siteHistory"].tap()
    XCTAssertTrue(app.buttons["siteResume-film-one"].waitForExistence(timeout: 6))
    XCTAssertFalse(app.buttons["siteResume-episode-one"].exists)
    app.buttons["closeSiteHistory"].tap()
    app.buttons["enableProgress"].tap()
    app.buttons["开启并同步"].tap()
    XCTAssertTrue(app.buttons["resume-film-one"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["resume-episode-one"].exists)
    app.buttons["allResume"].tap()
    XCTAssertTrue(app.buttons["history-film-one"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["history-episode-one"].exists)
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testSyncedIntro() throws { try syncedIntro(relaunch: false) }

  @MainActor
  func testRestartSyncedIntro() throws { try syncedIntro(relaunch: true) }

  @MainActor
  func testRelabeledIntro() throws { try syncedIntro(relaunch: true, relabeled: true) }

  @MainActor
  private func syncedIntro(relaunch: Bool, relabeled: Bool = false) throws {
    let app = try shortCatalog(sync: true, returning: false)
    let card = app.buttons["resume-demo/first"]
    XCTAssertTrue(card.waitForExistence(timeout: 8))
    card.tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(card.waitForExistence(timeout: 6))
    XCTAssertTrue(card.label.contains("00:06"), card.label)
    if relaunch {
      app.terminate()
      app.launch()
      openZone(app)
      unlockFixture(app)
      chooseZone(app)
      XCTAssertTrue(card.waitForExistence(timeout: 8))
    } else {
      app.buttons["refreshProgress"].tap()
    }
    let changed = NSPredicate(format: "NOT (label CONTAINS %@)", "00:06")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: card)], timeout: 6), .completed)
    print("Synced intro", card.label)
    XCTAssertTrue(card.label.contains(relabeled ? "第 2 集 · 00:15" : "第 1 集 · 00:12"), card.label)
    app.buttons["allResume"].tap()
    let history = app.buttons["history-demo/first"]
    XCTAssertTrue(history.waitForExistence(timeout: 5))
    XCTAssertTrue(history.label.contains(relabeled ? "00:15 / 00:24" : "00:12 / 00:21"), history.label)
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testSyncedChapter() throws {
    let app = try shortCatalog(sync: true, returning: false)
    let card = app.buttons["resume-demo/episode"]
    XCTAssertTrue(card.waitForExistence(timeout: 8))
    XCTAssertTrue(card.label.contains("00:16"), card.label)
    XCTAssertTrue(card.label.contains("第 26 集"), card.label)
    card.tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    app.buttons["allShortEpisodes"].tap()
    let filter = app.textFields["shortEpisodeQuery"]
    XCTAssertTrue(filter.waitForExistence(timeout: 4))
    let count = app.staticTexts["shortEpisodeCount"]
    let original = count.label
    filter.tap()
    filter.typeText("#27")
    XCTAssertTrue(count.label.hasPrefix("1 / "), count.label)
    XCTAssertTrue(app.buttons["shortEpisode-demo/episode#27"].exists)
    XCTAssertFalse(app.buttons["shortEpisode-demo/episode#26"].exists)
    filter.typeText(" missing")
    XCTAssertTrue(count.label.hasPrefix("0 / "), count.label)
    app.buttons["clearShortEpisodeQuery"].tap()
    XCTAssertEqual(count.label, original)
    XCTAssertTrue(app.buttons["shortEpisode-demo/episode#27"].isSelected)
    XCTAssertTrue(app.buttons["shortEpisode-demo/episode#26"].exists)
    app.buttons["关闭"].tap()
    XCTAssertTrue(filter.waitForNonExistence(timeout: 4))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(card.waitForExistence(timeout: 5))
    print("Synced chapter", card.label)
    XCTAssertTrue(card.label.contains("00:04"), card.label)
    XCTAssertTrue(card.label.contains("第 27 集 · 湖心"), card.label)
    app.buttons["allResume"].tap()
    let history = app.buttons["history-demo/episode"]
    XCTAssertTrue(history.waitForExistence(timeout: 5))
    XCTAssertTrue(history.label.contains("00:04 / 00:11"), history.label)
    XCTAssertTrue(history.label.contains("第 27 集 · 湖心"), history.label)
    let search = app.searchFields.firstMatch
    search.tap()
    search.typeText("26")
    XCTAssertTrue(history.waitForNonExistence(timeout: 3))
    search.typeText(XCUIKeyboardKey.delete.rawValue + "7")
    XCTAssertTrue(history.waitForExistence(timeout: 3))
    app.navigationBars.buttons.firstMatch.tap()
    // The first navigation action may only dismiss the active search field.
    if !card.waitForExistence(timeout: 2), history.exists {
      app.navigationBars.buttons.firstMatch.tap()
    }
    XCTAssertTrue(card.waitForExistence(timeout: 5))
    app.buttons["siteHistory"].tap()
    let remote = app.buttons["siteResume-demo/episode"]
    XCTAssertTrue(remote.waitForExistence(timeout: 5))
    XCTAssertTrue(remote.label.contains("第 26 集 · 旧标题"), remote.label)
    XCTAssertFalse(remote.label.contains("本集"), remote.label)
    remote.tap()
    let alert = app.alerts.firstMatch
    XCTAssertTrue(alert.waitForExistence(timeout: 4))
    let message = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
    print("Compare progress", message)
    XCTAssertTrue(message.contains("站点  第 26 集 · 旧标题 · 整段 00:16 / 00:24"))
    XCTAssertTrue(message.contains("本机  第 27 集 · 湖心 · 本集 00:04 · 整段 00:16 / 00:24"))
    alert.buttons["取消"].tap()
    app.buttons["closeSiteHistory"].tap()
    XCTAssertTrue(card.waitForExistence(timeout: 5))
    XCTAssertTrue(card.label.contains("第 27 集 · 湖心"), card.label)
    logoutFromCatalog(app)
  }

  @MainActor
  func testQuickResume() throws { try checkQuickResume(delayed: false) }

  @MainActor
  func testQuickResumeDelay() throws { try checkQuickResume(delayed: true) }

  @MainActor
  private func checkQuickResume(delayed: Bool) throws {
    let app = try startShort96()
    let current = app.staticTexts["currentShortEpisode"]
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.44))
    start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.44)))
    let landed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "第 97 集"), object: current)
    XCTAssertEqual(XCTWaiter.wait(for: [landed], timeout: 4), .completed)
    app.buttons["closeStream"].tap()
    let play = app.buttons["stream"]
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    let saved = String(play.label.suffix(5))
    app.navigationBars.buttons.firstMatch.tap()
    let quick = app.buttons["quickResume-demo/part-96"]
    XCTAssertTrue(quick.waitForExistence(timeout: 5))
    XCTAssertTrue(quick.label.contains("第 97 集") && quick.label.contains(saved), quick.label)
    XCTAssertFalse(quick.frame.intersects(app.buttons["resume-demo/part-96"].frame))
    quick.tap()
    if delayed {
      let retry = app.buttons["retryDetail"]
      XCTAssertTrue(retry.waitForExistence(timeout: 5))
      XCTAssertFalse(retry.isEnabled)
      let info = app.staticTexts["unavailableResume"].label
      print("Delayed resume", saved, info)
      XCTAssertTrue(info.contains("第 97 集") && info.contains(saved), info)
      XCTAssertTrue(retry.wait(for: \.isEnabled, toEqual: true, timeout: 12))
      retry.tap()
      XCTAssertTrue(app.staticTexts["manualResumeNotice"].waitForExistence(timeout: 3))
      XCTAssertTrue(play.waitForExistence(timeout: 8))
      XCTAssertTrue(play.label.contains(saved), play.label)
      sleep(2)
      XCTAssertFalse(current.exists)
      XCTAssertTrue(play.isHittable)
      play.tap()
    }
    XCTAssertTrue(current.waitForExistence(timeout: 12))
    XCTAssertEqual(current.label, "第 97 集")
    let time = String(app.staticTexts["shortElapsed"].label.prefix(5))
    print("Quick resume", saved, time)
    XCTAssertGreaterThanOrEqual(time, saved)
    if delayed {
      let difference = try XCTUnwrap(Int(time.suffix(2))) - XCTUnwrap(Int(saved.suffix(2)))
      XCTAssertTrue((0...4).contains(difference))
    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    if delayed {
      logoutFromCatalog(app)
      return
    }
    for cancel in [true, false] {
      XCTAssertTrue(quick.waitForExistence(timeout: 5))
      quick.tap()
      let stop = app.buttons["cancelQuickResume"]
      XCTAssertTrue(stop.waitForExistence(timeout: 3))
      if cancel { stop.tap() }
      XCTAssertTrue(app.staticTexts["manualResumeNotice"].waitForExistence(timeout: 10))
      XCTAssertTrue(play.waitForExistence(timeout: 6))
      XCTAssertTrue(play.label.contains("继续观看"), play.label)
      XCTAssertTrue(play.isHittable)
      XCTAssertFalse(current.exists)
      app.navigationBars.buttons.firstMatch.tap()
    }
    app.buttons["resume-demo/part-96"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    XCTAssertFalse(current.exists)
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testChapterRetry() throws { try checkChapterRetry(limited: false) }

  @MainActor
  func testChapterRateLimit() throws { try checkChapterRetry(limited: true) }

  @MainActor
  func testChapterPrivateCooldown() throws { try checkChapterRetry(limited: true, relock: true) }

  @MainActor
  func testChapterServiceDelay() throws { try checkChapterRetry(limited: true) }

  @MainActor
  func testChapterConnectionLost() throws { try checkChapterRetry(limited: false, disconnected: true) }

  @MainActor
  func testChapterRepeatedDisconnect() throws { try checkChapterRetry(limited: false, disconnected: true, repeated: true) }

  @MainActor
  private func checkChapterRetry(limited: Bool, disconnected: Bool = false, repeated: Bool = false, relock: Bool = false) throws {
    let app = try startShort96(arguments: relock ? ["-resetTestHistory", "-emailOnlyFixture"] : [])
    let episode = app.staticTexts["currentShortEpisode"]
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.44))
    start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.44)))
    let landed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "第 97 集"), object: episode)
    XCTAssertEqual(XCTWaiter.wait(for: [landed], timeout: 4), .completed)
    app.buttons["closeStream"].tap()
    let play = app.buttons["stream"]
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    let saved = String(play.label.suffix(5))
    XCTAssertTrue(saved.hasPrefix("00:0"), play.label)
    play.tap()
    let retry = app.buttons["retryStream"]
    if limited {
      let countdown = app.staticTexts["playbackCooldown"]
      let position = app.staticTexts["cooldownPosition"]
      XCTAssertTrue(countdown.waitForExistence(timeout: 4))
      XCTAssertEqual(position.label, "续播位置 · 第 97 集 · " + saved)
      XCTAssertFalse(position.frame.intersects(countdown.frame))
      XCTAssertFalse(retry.exists)
      XCTAssertTrue(app.buttons["copyPlaybackReference"].exists)
      print("Grant hold", countdown.label)
      if relock {
        func assertPrivatePlaybackHidden() {
          XCTAssertFalse(position.exists || countdown.exists || retry.exists || episode.exists)
          XCTAssertFalse(app.buttons["copyPlaybackReference"].exists || app.buttons["miniRecovery"].exists)
          XCTAssertFalse(app.buttons["resume-demo/part-96"].exists || app.buttons["work-test/item"].exists)
          let leak = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "第 97 集", "第 97 集")
          XCTAssertFalse(app.descendants(matching: .any).matching(leak).firstMatch.exists)
        }
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 4) || app.state == .runningBackgroundSuspended)
        app.activate()
        XCTAssertTrue(app.secureTextFields["parentPIN"].waitForExistence(timeout: 6))
        assertPrivatePlaybackHidden()
        app.buttons["cancelZone"].tap()
        XCTAssertTrue(app.buttons["openZone"].waitForExistence(timeout: 6))
        assertPrivatePlaybackHidden()
        XCTAssertEqual(app.buttons["tab-playing"].value as? String, "当前没有播放中的影片")
        openZone(app)
        unlockFixture(app)
        chooseZone(app)
        let card = app.buttons["resume-demo/part-96"]
        XCTAssertTrue(card.waitForExistence(timeout: 6))
        card.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertTrue(play.label.hasSuffix(saved), play.label)
        play.tap()
      } else {
        app.buttons["returnToDetail"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 4))
        play.tap()
        XCTAssertTrue(countdown.waitForExistence(timeout: 3))
        XCTAssertEqual(position.label, "续播位置 · 第 97 集 · " + saved)
        XCTAssertFalse(app.buttons["copyPlaybackReference"].exists)
        XCTAssertFalse(retry.exists)
        XCTAssertTrue(countdown.waitForNonExistence(timeout: 12))
        XCTAssertFalse(position.exists)
      }
    }
    var originalReference: [String]?
    if !relock && (!disconnected || repeated) {
      XCTAssertTrue(retry.waitForExistence(timeout: 6))
      if disconnected {
        XCTAssertTrue(app.staticTexts["获取影片地址时连接中断，请在网络恢复后重试。"].exists)
      }
      if !limited {
        let copy = app.buttons["copyPlaybackReference"]
        XCTAssertTrue(copy.isHittable)
        XCTAssertFalse(copy.frame.intersects(app.buttons["returnToDetail"].frame))
        let port = try XCTUnwrap(ProcessInfo.processInfo.environment["WWP_FIXTURE_PORT"])
        let data = try Data(contentsOf: URL(string: "http://127.0.0.1:" + port + "/test/failed-grant")!)
        let expected = try XCTUnwrap(JSONDecoder().decode([String: String].self, from: data)["reference"])
        copy.tap()
        let value = try XCTUnwrap(copy.value as? String)
        let lines = value.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, repeated ? 3 : 2)
        XCTAssertTrue(lines[0].hasSuffix(" · " + String(expected.dropLast()) + (repeated ? "2" : "1")))
        let reason = disconnected ? "network" : "serviceUnavailable"
        let suffix = disconnected ? " via=grant urlError=-1005" : ""
        XCTAssertEqual(lines[1], "#1 start " + reason + suffix)
        if repeated {
          XCTAssertEqual(lines[2], lines[1].replacingOccurrences(of: "#1 start", with: "#2 automatic"))
        }
        originalReference = lines
        XCTAssertNotNil(lines[0].range(of: #"^WWP [0-9.]+ \([0-9]+\) · [0-9a-f-]{36} · [12]$"#, options: .regularExpression))
      }
      print("Retry chapter", saved, retry.label)
      XCTAssertTrue(retry.label.contains("第 97 集 · " + saved))
      retry.tap()
    }
    XCTAssertTrue(episode.waitForExistence(timeout: 10))
    XCTAssertEqual(episode.label, "第 97 集")
    let restored = app.staticTexts["shortElapsed"].label
    let seconds = try XCTUnwrap(Int(restored.prefix(5).suffix(2)))
    let expected = try XCTUnwrap(Int(saved.suffix(2)))
    XCTAssertTrue((expected...expected + 3).contains(seconds), restored)
    if let originalReference {
      let copy = app.buttons["copyPlaybackReference"]
      XCTAssertTrue(copy.isHittable)
      copy.tap()
      let recovered = try XCTUnwrap(copy.value as? String).components(separatedBy: "\n")
      XCTAssertEqual(recovered.first, String(originalReference[0].dropLast()) + (repeated ? "3" : "2"))
      XCTAssertEqual(recovered.dropFirst(), originalReference.dropFirst())
    } else if disconnected {
      let copy = app.buttons["copyPlaybackReference"]
      copy.tap()
      let lines = try XCTUnwrap(copy.value as? String).components(separatedBy: "\n")
      XCTAssertEqual(lines.count, 2)
      XCTAssertTrue(lines[0].hasSuffix(" · 2"))
      XCTAssertEqual(lines[1], "#1 start network via=grant urlError=-1005")
      print("Automatic grant recovery", saved, restored)

    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testChapterStop() throws { try checkChapterStop(retry: false) }

  @MainActor
  func testChapterStopRetry() throws { try checkChapterStop(retry: true) }

  @MainActor
  func testBackwardChapterStop() throws { try checkBackwardStop(fileEnd: false) }

  @MainActor
  func testLastChapterStop() throws { try checkBackwardStop(fileEnd: true) }

  @MainActor
  private func checkBackwardStop(fileEnd: Bool) throws {
    let app = try startShort96()
    let pause = app.buttons["Play/Pause"].firstMatch
    pause.tap()
    let jump = app.buttons["timeJump"]
    func seek(_ time: String) {
      jump.tap()
      let input = app.textFields["timeInput"]
      XCTAssertTrue(input.waitForExistence(timeout: 4))
      input.tap()
      input.typeText(time)
      app.buttons["submitTime"].tap()
      XCTAssertTrue(app.staticTexts["elapsed"].wait(for: \.label, toEqual: "00:" + time, timeout: 4))
    }
    func armStop() {
      jump.tap()
      app.buttons["sleepTimer"].tap()
      app.buttons["本集结束时暂停"].tap()
      XCTAssertTrue(jump.waitForExistence(timeout: 4))
      XCTAssertEqual(jump.value as? String, "本集结束时暂停")
    }
    seek("16")
    armStop()
    seek("12")
    XCTAssertEqual(jump.value as? String, "本集结束时暂停")
    seek("11")
    XCTAssertEqual(jump.value as? String, "未开启定时")
    XCTAssertEqual(pause.label, "播放")
    if fileEnd {
      let toggle = app.buttons["streamAutoplay"]
      if toggle.value as? String != "已开启" { toggle.tap() }
      XCTAssertEqual(toggle.value as? String, "已开启")
      seek("21")
      armStop()
      pause.tap()
      // Detail controls can be present behind the player before the file finishes.
      XCTAssertTrue(jump.waitForNonExistence(timeout: 10))
      XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 5))
      XCTAssertTrue(app.buttons["automaticNext"].isHittable)
      XCTAssertEqual(app.buttons["automaticNext"].value as? String, "已开启")
      XCTAssertFalse(jump.exists)
    } else {
      app.buttons["closeStream"].tap()
      XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 5))
    }
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testExplicitChapterStop() throws { try checkChapterStop(retry: false, explicitEnd: true) }

  @MainActor
  private func checkChapterStop(retry: Bool, explicitEnd: Bool = false) throws {
    let largeTablet = !retry && UIDevice.current.userInterfaceIdiom == .pad
    if largeTablet { XCUIDevice.shared.orientation = .portrait }
    let size = largeTablet ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : []
    let app = try shortCatalog(sync: false, returning: false,
                               arguments: retry ? ["-expireDuringChapterStop"] : size)
    try selectShort(app, number: 96, clockID: largeTablet ? "transportTimes" : "elapsed")
    let jump = app.buttons["timeJump"]
    XCTAssertTrue(jump.waitForExistence(timeout: 10))
    if largeTablet {
      let rotate = app.buttons["rotateVideo"]
      rotate.tap()
      XCTAssertTrue(rotate.wait(for: \.label, toEqual: "切到竖屏", timeout: 3))
    }
    jump.tap()
    app.buttons["sleepTimer"].tap()
    if largeTablet {
      let option = app.buttons["本集结束时暂停"]
      XCTAssertTrue(option.waitForExistence(timeout: 4))
      print("Large episode timer", option.frame, app.buttons["15 分钟"].frame)
      XCTAssertGreaterThan(option.frame.height, 300)
      XCTAssertEqual(option.frame.height, app.buttons["15 分钟"].frame.height, accuracy: 1)
      XCTAssertGreaterThanOrEqual(option.frame.width, 48)
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = "Large rotated timer"
      shot.lifetime = .keepAlways
      add(shot)
    }
    app.buttons["本集结束时暂停"].tap()
    XCTAssertTrue(jump.waitForExistence(timeout: 4))
    XCTAssertEqual(jump.value as? String, "本集结束时暂停")
    let resume = app.buttons["resumeAudio"]
    XCTAssertTrue(resume.waitForExistence(timeout: 14))
    XCTAssertEqual(resume.label, "本集已结束，继续播放")
    XCTAssertEqual(jump.value as? String, "未开启定时")
    let clock = app.staticTexts[largeTablet ? "transportTimes" : "elapsed"]
    let stopped = String(clock.label.prefix(5))
    print("Stopped at merged episode boundary", stopped)
    XCTAssertTrue((explicitEnd ? ["00:08", "00:09"] : ["00:11", "00:12"]).contains(stopped), stopped)
    if explicitEnd { XCTAssertFalse(app.staticTexts["currentShortEpisode"].exists) }
    sleep(2)
    XCTAssertEqual(String(clock.label.prefix(5)), stopped)
    resume.tap()
    if explicitEnd {
      XCTAssertTrue(app.staticTexts["currentShortEpisode"].wait(for: \.label, toEqual: "第 97 集", timeout: 6))
    } else { sleep(2) }
    XCTAssertGreaterThan(String(clock.label.prefix(5)), stopped)
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 97 集")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testRotatedChapterTime() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
    XCUIDevice.shared.orientation = .portrait
    let app = try startShort96()
    let pause = app.buttons["Play/Pause"].firstMatch
    pause.tap()
    XCTAssertEqual(pause.label, "播放")
    let rotate = app.buttons["rotateVideo"]
    rotate.tap()
    XCTAssertTrue(rotate.wait(for: \.label, toEqual: "切到竖屏", timeout: 4))
    let initial = app.staticTexts["elapsed"].label
    app.buttons["timeJump"].tap()
    let one = app.buttons["timeKey1"]
    XCTAssertTrue(one.waitForExistence(timeout: 5))
    XCTAssertEqual(app.staticTexts["timeInput"].label, "输入整段视频的时间")
    XCTAssertEqual(app.staticTexts["timeExample"].label, "例如 10、00:10")
    let submit = app.buttons["submitTime"]
    one.tap()
    app.buttons["timeKey:"].tap()
    XCTAssertTrue(app.staticTexts["jumpIncomplete"].exists)
    XCTAssertFalse(submit.isEnabled)
    app.buttons["timeKey6"].tap()
    app.buttons["timeKey5"].tap()
    XCTAssertTrue(app.staticTexts["jumpFormatError"].exists)
    XCTAssertFalse(submit.isEnabled || app.staticTexts["jumpTargetEpisode"].exists)
    app.buttons["clearTime"].tap()
    app.buttons["timeKey9"].tap()
    app.buttons["timeKey9"].tap()
    let range = app.staticTexts["jumpRangeError"]
    XCTAssertTrue(range.exists)
    XCTAssertEqual(range.label, "最晚可跳到 00:23")
    XCTAssertFalse(submit.isEnabled || app.staticTexts["jumpPreview"].exists)
    let fill = app.buttons["fillLatestTime"]
    XCTAssertEqual(fill.label, "填入 00:23")
    fill.tap()
    XCTAssertEqual(app.staticTexts["timeInput"].label, "00:23")
    XCTAssertEqual(app.staticTexts["jumpTargetEpisode"].label, "第 97 集 · 00:11")
    XCTAssertTrue(submit.isEnabled)
    XCTAssertFalse(range.exists || fill.exists)
    app.buttons["cancelTime"].tap()
    XCTAssertTrue(pause.waitForExistence(timeout: 4))
    XCTAssertEqual(pause.label, "播放")
    XCTAssertEqual(app.staticTexts["elapsed"].label, initial)
    app.buttons["timeJump"].tap()
    XCTAssertTrue(one.waitForExistence(timeout: 4))
    XCTAssertTrue(app.staticTexts["timeExample"].exists)
    let start = one.frame
    one.tap()
    let target = app.staticTexts["jumpTargetEpisode"]
    XCTAssertTrue(target.waitForExistence(timeout: 3))
    XCTAssertEqual(one.frame.midX, start.midX, accuracy: 1)
    one.tap()
    XCTAssertFalse(target.exists, "11 至 11.5 秒为空档")
    XCTAssertEqual(app.staticTexts["jumpPreview"].label, "将跳到 00:11")
    app.buttons["timeKey退格"].tap()
    app.buttons["timeKey2"].tap()
    XCTAssertEqual(target.label, "第 97 集 · 00:00")
    XCTAssertEqual(app.staticTexts["jumpPreview"].label, "跨集跳到 00:12")
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Rotated chapter"
    shot.lifetime = .keepAlways
    add(shot)
    app.buttons["submitTime"].tap()
    XCTAssertTrue(app.staticTexts["elapsed"].wait(for: \.label, toEqual: "00:12", timeout: 5))
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 97 集")
    XCTAssertEqual(pause.label, "播放")
    let undo = app.buttons["undoPlaybackSwipe"]
    XCTAssertTrue(undo.waitForExistence(timeout: 3))
    XCTAssertTrue(undo.label.contains("第 96 集"), undo.label)
    undo.tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.wait(for: \.label, toEqual: initial, timeout: 4))
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 96 集")
    XCTAssertEqual(pause.label, "播放")
    app.buttons["timeJump"].tap()
    XCTAssertTrue(one.waitForExistence(timeout: 4))
    app.buttons["timeKey9"].tap()
    app.buttons["timeKey9"].tap()
    fill.tap()
    submit.tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:23", timeout: 4))
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 97 集")
    XCTAssertEqual(pause.label, "播放")
    let frame = XCTAttachment(screenshot: app.screenshot())
    frame.name = "Last second"
    frame.lifetime = .keepAlways
    add(frame)
    XCTAssertTrue(undo.label.contains("第 96 集"), undo.label)
    undo.tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: initial, timeout: 4))
    XCTAssertEqual(pause.label, "播放")
    XCTAssertFalse(undo.exists)
    app.buttons["timeJump"].tap()
    XCTAssertTrue(one.waitForExistence(timeout: 4))
    let scope = app.segmentedControls["jumpScope"]
    scope.buttons["本集"].tap()
    XCTAssertEqual(app.staticTexts["timeInput"].label, "输入本集时间")
    one.tap()
    app.buttons["timeKey2"].tap()
    XCTAssertFalse(submit.isEnabled)
    XCTAssertEqual(range.label, "本集最晚 00:10")
    scope.buttons["整段视频"].tap()
    XCTAssertTrue(submit.isEnabled)
    XCTAssertEqual(target.label, "第 97 集 · 00:00")
    submit.tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:12", timeout: 4))
    app.buttons["timeJump"].tap()
    XCTAssertTrue(one.waitForExistence(timeout: 4))
    scope.buttons["本集"].tap()
    app.buttons["timeKey6"].tap()
    XCTAssertEqual(target.label, "第 97 集 · 00:06")
    XCTAssertEqual(app.staticTexts["jumpPreview"].label, "整段位置 00:17")
    submit.tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:17", timeout: 4))
    XCTAssertEqual(pause.label, "播放")
    XCTAssertTrue(undo.waitForExistence(timeout: 3))
    undo.tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:12", timeout: 4))
    app.buttons["timeJump"].tap()
    XCTAssertTrue(one.waitForExistence(timeout: 4))
    one.tap()
    one.tap()
    submit.tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:11", timeout: 4))
    XCTAssertFalse(app.staticTexts["currentShortEpisode"].exists)
    XCTAssertFalse(app.staticTexts["shortElapsed"].exists)
    app.buttons["timeJump"].tap()
    XCTAssertTrue(one.waitForExistence(timeout: 4))
    XCTAssertFalse(scope.exists)
    one.tap()
    app.buttons["timeKey2"].tap()
    XCTAssertEqual(target.label, "第 97 集 · 00:00")
    XCTAssertEqual(app.staticTexts["jumpPreview"].label, "将跳到 00:12")
    let submitted = ContinuousClock.now
    submit.tap()
    app.buttons["timeJump"].tap()
    app.buttons["cancelTime"].tap()
    XCTAssertTrue(undo.exists)
    XCTAssertLessThan(submitted.duration(to: .now), .seconds(5))
    XCTAssertEqual(undo.label, "撤销 · 00:11")
    undo.tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:11", timeout: 4))
    XCTAssertFalse(app.staticTexts["currentShortEpisode"].exists)
    app.buttons["timeJump"].tap()
    one.tap()
    app.buttons["timeKey2"].tap()
    submit.tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:12", timeout: 4))
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 97 集")
    app.buttons["timeJump"].tap()
    one.tap()
    one.tap()
    submit.tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: "00:11", timeout: 4))
    rotate.tap()
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 5))
    let saved = app.staticTexts["savedPlaybackTime"]
    XCTAssertTrue(saved.waitForExistence(timeout: 4))
    XCTAssertTrue(saved.label.hasPrefix("已看 00:11 / "), saved.label)
    XCTAssertFalse(app.staticTexts["lastShortEpisode"].exists)
    XCTAssertTrue(app.buttons["restartStream"].exists)
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testHeldChapterSwipe() throws {
    let app = try startShort96()
    let clock = app.staticTexts["elapsed"]
    let toggle = app.buttons["Play/Pause"].firstMatch
    XCTAssertTrue(toggle.waitForExistence(timeout: 4))
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.40, dy: 0.44))
    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.44))
    func holdForward() {
      start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 4)
    }
    let before = try XCTUnwrap(Int(clock.label.suffix(2)))
    holdForward()
    let feedback = app.staticTexts["swipeFeedback"]
    XCTAssertEqual(feedback.label, "已播过目标位置")
    XCTAssertFalse(app.buttons["undoPlaybackSwipe"].exists)
    let after = try XCTUnwrap(Int(clock.label.suffix(2)))
    XCTAssertGreaterThanOrEqual(after - before, 4)
    toggle.tap()
    XCTAssertEqual(toggle.label, "播放")
    let paused = clock.label
    holdForward()
    let preview = app.staticTexts["swipeTimeline"].label
    XCTAssertTrue(feedback.label.contains("快进"), feedback.label)
    let landed = clock.label
    let delta = try XCTUnwrap(Int(landed.suffix(2))) - XCTUnwrap(Int(paused.suffix(2)))
    print("Held chapter swipe", before, after, paused, landed, preview)
    XCTAssertTrue((2...3).contains(delta))
    XCTAssertTrue(preview.hasPrefix(landed + " / "))
    XCTAssertEqual(toggle.label, "播放")
    app.buttons["undoPlaybackSwipe"].tap()
    XCTAssertTrue(clock.wait(for: \.label, toEqual: paused, timeout: 3))
    XCTAssertEqual(toggle.label, "播放")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testChapterSwipe() throws {
    let app = try startShort96()
    func checkProgress(_ number: Int) throws {
      let part = app.staticTexts["shortElapsed"]
      XCTAssertTrue(part.waitForExistence(timeout: 3))
      let label = part.label
      let total = app.staticTexts["elapsed"].label
      print("Chapter progress", number, label, total)
      XCTAssertTrue(label.hasSuffix(number == 97 ? "/ 00:12" : "/ 00:11"), label)
      let relative = try XCTUnwrap(Int(label.prefix(5).suffix(2)))
      let absolute = try XCTUnwrap(Int(total.suffix(2)))
      XCTAssertEqual(absolute - relative, number == 97 ? 12 : 0, accuracy: 1)
    }
    func swipe(_ from: Double, _ to: Double, _ number: Int) throws {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.44))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.44)))
      let released = ProcessInfo.processInfo.systemUptime
      let episode = app.staticTexts["swipeEpisode"]
      XCTAssertTrue(episode.waitForExistence(timeout: 1))
      let preview = episode.label
      let timeline = app.staticTexts["swipeTimeline"].label
      let movement = app.staticTexts["swipeFeedback"].label
      XCTAssertTrue(movement.hasPrefix(to > from ? "跨集快进" : "跨集后退"), movement)
      print("Chapter swipe", movement, preview, timeline)
      XCTAssertTrue(preview.hasPrefix("第 \(number) 集 · 00:"), preview)
      let absolute = try XCTUnwrap(Int(timeline.prefix(5).suffix(2)))
      let relative = try XCTUnwrap(Int(preview.suffix(2)))
      if number == 97 { XCTAssertTrue((11...12).contains(absolute - relative)) }
      else { XCTAssertEqual(absolute, relative) }
      let current = app.staticTexts["currentShortEpisode"]
      let landed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "第 \(number) 集"), object: current)
      XCTAssertEqual(XCTWaiter.wait(for: [landed], timeout: 4), .completed)
      try checkProgress(number)
      let actual = try XCTUnwrap(Int(app.staticTexts["elapsed"].label.suffix(2)))
      // Playback continues while XCTest polls. Both displayed clocks truncate whole seconds.
      let elapsed = ProcessInfo.processInfo.systemUptime - released
      print("Swipe landing", absolute, actual, elapsed)
      XCTAssertEqual(Double(actual - absolute), elapsed, accuracy: 1.5)
    }
    // The transport seeks in file time, while the preview and title use chapter time.
    let toggle = app.buttons["Play/Pause"].firstMatch
    XCTAssertTrue(toggle.waitForExistence(timeout: 4))
    toggle.tap()
    let slider = app.sliders["Current position"].firstMatch
    XCTAssertTrue(slider.waitForExistence(timeout: 4))
    let left = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5))
    let right = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.76, dy: 0.5))
    print("Begin chapter scrub")
    left.press(forDuration: 0.1, thenDragTo: right, withVelocity: .fast, thenHoldForDuration: 5)
    let chapter = app.staticTexts["currentShortEpisode"]
    XCTAssertEqual(chapter.label, "第 97 集")
    try checkProgress(97)
    let landedAt = app.staticTexts["elapsed"].label
    XCTAssertEqual(landedAt, "00:18")
    let description = try XCTUnwrap(slider.value as? String)
    print("Chapter slider", description)
    XCTAssertTrue(description.contains("第 97 集") && description.contains("00:06") &&
                  description.contains("整段 00:18"), description)
    sleep(1)
    XCTAssertEqual(app.staticTexts["elapsed"].label, landedAt)
    // A full backward swipe lands in the previous chapter. Undo must restore
    // the original file position and display the episode-relative time.
    let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.44))
    edge.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.44)))
    // The 76% slider position minus the 60% per-swipe limit leaves 16% of 24 s.
    XCTAssertEqual(app.staticTexts["swipeFeedback"].label, "跨集后退 14 秒")
    XCTAssertEqual(app.staticTexts["swipeEpisode"].label, "第 96 集 · 00:03")
    XCTAssertEqual(app.staticTexts["elapsed"].label, "00:03")
    XCTAssertEqual(chapter.label, "第 96 集")
    let chapterUndo = app.buttons["undoPlaybackSwipe"]
    print("Cross-chapter undo", chapterUndo.label)
    XCTAssertTrue(chapterUndo.label.contains("第 97 集 · 00:06"))
    chapterUndo.tap()
    XCTAssertTrue(chapter.wait(for: \.label, toEqual: "第 97 集", timeout: 3))
    XCTAssertEqual(app.staticTexts["elapsed"].label, landedAt)
    XCTAssertEqual(toggle.label, "播放")
    try checkProgress(97)
    app.buttons["streamEpisodes"].tap()
    let activeRow = app.buttons["shortEpisode-demo/part-96#97"]
    XCTAssertTrue(activeRow.waitForExistence(timeout: 5))
    print("Paused chapter picker", activeRow.label)
    XCTAssertTrue(activeRow.label.contains("已暂停"), activeRow.label)
    XCTAssertTrue(activeRow.isSelected && activeRow.label.contains("00:06 / 00:12"), activeRow.label)
    activeRow.tap()
    XCTAssertTrue(app.textFields["shortEpisodeQuery"].waitForNonExistence(timeout: 4))
    XCTAssertEqual(app.staticTexts["elapsed"].label, landedAt)
    XCTAssertEqual(toggle.label, "播放")
    // Clamp to the last playable frame without leaving the paused episode.
    let leading = app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.44))
    leading.press(forDuration: 0.08, thenDragTo: edge)
    XCTAssertFalse(app.staticTexts["swipeFeedback"].label.contains("跨集"))
    let endPreview = app.staticTexts["swipeEpisode"].label
    let endTimeline = app.staticTexts["swipeTimeline"].label
    let endClock = app.staticTexts["elapsed"].label
    let endPart = app.staticTexts["shortElapsed"].label
    print("Paused chapter end", endPreview, endTimeline, endClock, endPart)
    XCTAssertEqual(endClock, "00:23")
    XCTAssertTrue(endTimeline.hasPrefix(endClock + " / "))
    XCTAssertEqual(endPreview, "第 97 集 · " + endPart.prefix(5))
    XCTAssertEqual(toggle.label, "播放")
    chapterUndo.tap()
    XCTAssertTrue(app.staticTexts["elapsed"].wait(for: \.label, toEqual: landedAt, timeout: 3))
    XCTAssertEqual(chapter.label, "第 97 集")
    XCTAssertEqual(toggle.label, "播放")
    right.press(forDuration: 0.1, thenDragTo: left)
    XCTAssertEqual(chapter.label, "第 96 集")
    try checkProgress(96)
    // A short drag within a merged file must preserve the paused chapter.
    let fineOrigin = app.staticTexts["elapsed"].label
    let fineStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.40, dy: 0.44))
    let fineEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.44))
    fineStart.press(forDuration: 0.08, thenDragTo: fineEnd)
    let preview = app.staticTexts["swipeEpisode"]
    XCTAssertTrue(preview.waitForExistence(timeout: 1))
    XCTAssertTrue(preview.label.hasPrefix("第 96 集"))
    let fineTarget = app.staticTexts["elapsed"].label
    let delta = try XCTUnwrap(Int(fineTarget.suffix(2))) - XCTUnwrap(Int(fineOrigin.suffix(2)))
    XCTAssertTrue(app.staticTexts["swipeFeedback"].label.hasPrefix("快进"))
    print("Fine chapter swipe", fineOrigin, fineTarget, preview.label)
    XCTAssertEqual(preview.label, "第 96 集 · " + fineTarget)
    XCTAssertTrue((2...3).contains(delta))
    XCTAssertEqual(chapter.label, "第 96 集")
    XCTAssertEqual(toggle.label, "播放")
    let revert = app.buttons["undoPlaybackSwipe"]
    XCTAssertTrue(revert.waitForExistence(timeout: 2))
    fineEnd.press(forDuration: 0.08, thenDragTo: fineEnd.withOffset(CGVector(dx: -18, dy: 0)))
    XCTAssertEqual(app.staticTexts["swipeFeedback"].label, "已取消跳转")
    XCTAssertEqual(app.staticTexts["elapsed"].label, fineTarget)
    XCTAssertTrue(revert.waitForExistence(timeout: 1))
    print("Undo after cancelled swipe", revert.label)
    revert.tap()
    XCTAssertTrue(revert.waitForNonExistence(timeout: 2))
    XCTAssertEqual(app.staticTexts["elapsed"].label, fineOrigin)
    XCTAssertEqual(toggle.label, "播放")
    toggle.tap()
    try swipe(0.20, 0.75, 97)
    // A cancelled drag must leave playback in the same chapter, with no stale preview.
    let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.44))
    let before = try XCTUnwrap(Int(app.staticTexts["elapsed"].label.suffix(2)))
    origin.press(forDuration: 0.08, thenDragTo: origin.withOffset(CGVector(dx: -18, dy: 0)))
    XCTAssertEqual(app.staticTexts["swipeFeedback"].label, "已取消跳转")
    XCTAssertFalse(app.staticTexts["swipeTimeline"].exists)
    XCTAssertFalse(app.staticTexts["swipeEpisode"].exists)
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 97 集")
    let after = try XCTUnwrap(Int(app.staticTexts["elapsed"].label.suffix(2)))
    XCTAssertTrue((before...before + 3).contains(after), "Cancelled: \(before) → \(after)")
    try swipe(0.85, 0.12, 96)
    app.buttons["timeJump"].tap()
    let input = app.textFields["timeInput"]
    XCTAssertTrue(input.waitForExistence(timeout: 4))
    XCTAssertTrue(app.staticTexts["jumpCurrentEpisode"].label.hasPrefix("第 96 集"))
    XCTAssertEqual(input.placeholderValue, "输入整段视频的时间")
    app.buttons["timePlaybackHelp"].tap()
    let example = app.staticTexts["swipeExample"]
    XCTAssertTrue(example.waitForExistence(timeout: 4))
    print("Merged swipe example", example.label)
    XCTAssertEqual(example.label, "横滑按整段视频计算，可以跨集。滑过半屏约跳 12 秒，滑过 85% 画面约跳 14 秒。")
    XCTAssertFalse(app.staticTexts["swipeMovieExample"].exists)
    app.buttons["closePlaybackHelp"].tap()
    XCTAssertTrue(input.waitForExistence(timeout: 4))
    let target = app.staticTexts["jumpTargetEpisode"]
    input.tap()
    input.typeText("11")
    XCTAssertEqual(target.label, "第 96 集 · 00:11")
    XCTAssertEqual(app.staticTexts["jumpPreview"].label, "将跳到 00:11")
    app.buttons["clearTime"].tap()
    XCTAssertFalse(target.exists)
    input.typeText("12")
    XCTAssertEqual(target.label, "第 97 集 · 00:00")
    XCTAssertEqual(app.staticTexts["jumpPreview"].label, "跨集跳到 00:12")
    let scope = app.segmentedControls["jumpScope"]
    scope.buttons["本集"].tap()
    XCTAssertEqual(input.placeholderValue, "输入本集时间")
    XCTAssertEqual(input.value as? String, "12")
    XCTAssertFalse(app.buttons["submitTime"].isEnabled)
    XCTAssertEqual(app.staticTexts["jumpRangeError"].label, "本集最晚 00:11")
    app.buttons["fillLatestTime"].tap()
    XCTAssertEqual(target.label, "第 96 集 · 00:11")
    XCTAssertEqual(app.staticTexts["jumpPreview"].label, "整段位置 00:11")
    scope.buttons["整段视频"].tap()
    app.buttons["clearTime"].tap()
    input.typeText("12")
    XCTAssertEqual(target.label, "第 97 集 · 00:00")
    app.buttons["submitTime"].tap()
    let landed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "第 97 集"),
      object: app.staticTexts["currentShortEpisode"])
    XCTAssertEqual(XCTWaiter.wait(for: [landed], timeout: 5), .completed)
    try checkProgress(97)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    let card = app.buttons["resume-demo/part-96"]
    XCTAssertTrue(card.waitForExistence(timeout: 5))
    print("Chapter resume", card.label)
    XCTAssertTrue(card.label.contains("第 97 集") && card.label.contains("00:0"), card.label)
    app.buttons["allResume"].tap()
    let history = app.buttons["history-demo/part-96"]
    XCTAssertTrue(history.waitForExistence(timeout: 5))
    XCTAssertTrue(history.label.contains("/ 00:12"), history.label)
    history.tap()
    let play = app.buttons["stream"]
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    play.tap()
    XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 10))
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 97 集")
    try checkProgress(97)
    // Undo should describe the original chapter but seek in the full file.
    let undo = app.buttons["undoPlaybackSwipe"]
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.44))
    start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.44)))
    XCTAssertTrue(undo.waitForExistence(timeout: 2))
    let original = undo.label
    print("Chapter undo", original)
    XCTAssertTrue(original.contains("第 97 集"), original)
    let seconds = try XCTUnwrap(Int(original.suffix(2)))
    XCTAssertLessThan(seconds, 13)
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 96 集")
    undo.tap()
    let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "第 97 集"),
      object: app.staticTexts["currentShortEpisode"])
    XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 3), .completed)
    let restoredTime = try XCTUnwrap(Int(app.staticTexts["shortElapsed"].label.prefix(5).suffix(2)))
    XCTAssertEqual(restoredTime, seconds, accuracy: 2)
    XCTAssertFalse(undo.exists)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(history.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testMissingShort() throws { try recoverMissingShort(to: 98) }

  @MainActor
  func testMissingShortSameFile() throws { try recoverMissingShort(to: 96) }

  @MainActor
  private func recoverMissingShort(to number: Int) throws {
    let app = try shortCatalog(sync: false, returning: false)
    app.buttons["work-test/item"].tap()
    let picker = app.buttons["allShortEpisodes"]
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    XCTAssertTrue(picker.label.contains("120 集"))
    picker.tap()
    let filter = app.textFields["shortEpisodeQuery"]
    XCTAssertTrue(filter.waitForExistence(timeout: 5))
    filter.tap()
    filter.typeText("97")
    app.buttons["shortEpisode-demo/part-96#97"].tap()
    let reselect = app.buttons["reselectShort"]
    XCTAssertTrue(reselect.waitForExistence(timeout: 12))
    XCTAssertTrue(app.staticTexts["streamStatus"].label.contains("不含第 97 集"))
    XCTAssertFalse(app.buttons["retryStream"].exists)
    XCTAssertFalse(app.staticTexts["elapsed"].exists)
    reselect.tap()
    XCTAssertTrue(filter.waitForExistence(timeout: 5))
    app.buttons["关闭"].firstMatch.tap()
    XCTAssertTrue(reselect.waitForExistence(timeout: 5))
    reselect.tap()
    let next = app.buttons["shortEpisode-demo/part-\(number)#\(number)"]
    XCTAssertTrue(next.waitForExistence(timeout: 5))
    XCTAssertTrue(next.isHittable)
    XCTAssertFalse(app.buttons["shortEpisode-demo/part-96#97"].exists)
    next.tap()
    let current = app.staticTexts["currentShortEpisode"]
    XCTAssertTrue(current.waitForExistence(timeout: 10))
    XCTAssertEqual(current.label, "第 \(number) 集")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    XCTAssertTrue(picker.label.contains("119 集"), picker.label)
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testStartupToggle() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let toggle = app.buttons["Play/Pause"].firstMatch
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 12))
    for index in 0..<7 {
      let expected = index.isMultiple(of: 2) ? "播放" : "暂停"
      toggle.tap()
      let immediate = toggle.label
      print("Startup toggle", index, expected, immediate)
      XCTAssertEqual(immediate, expected)
    }
    let stopped = clock.label
    sleep(2)
    XCTAssertEqual(clock.label, stopped)
    XCTAssertEqual(toggle.label, "播放")
    print("Stopped at", stopped)
    let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
    let notice = app.staticTexts["tapNotice"]
    for (message, button) in [("继续播放", "播放"), ("已暂停", "暂停")] {
      center.doubleTap()
      // Read immediately so XCTest polling does not consume the 1.5-second notice.
      XCTAssertEqual(notice.label, message)
      toggle.tap()
      XCTAssertEqual(toggle.label, button)
      print("Mixed controls", message, button, notice.exists ? notice.label : "cleared")
      XCTAssertFalse(notice.exists)
      if button == "播放" { toggle.tap() }
    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testPausedEpisodeSwitch() throws {
    let app = try startShort96()
    let toggle = app.buttons["Play/Pause"].firstMatch
    let clock = app.staticTexts["elapsed"]
    let episode = app.staticTexts["currentShortEpisode"]
    toggle.tap()
    XCTAssertEqual(toggle.label, "播放")
    let episodeActions = ["chapters", "streamEpisodes", "streamPrevious", "streamNext", "streamAutoplay"]
    let frames = episodeActions.map { app.buttons[$0].frame }
    print("Episode toolbar", app.frame, frames)
    for (id, frame) in zip(episodeActions, frames) {
      XCTAssertTrue(app.buttons[id].isHittable, id)
      XCTAssertGreaterThanOrEqual(frame.width, 44, id)
      XCTAssertGreaterThanOrEqual(frame.height, 44, id)
      XCTAssertTrue(app.frame.contains(frame), id)
    }
    for (left, right) in zip(frames, frames.dropFirst()) {
      XCTAssertFalse(left.intersects(right))
    }
    chooseSpeed(app, "1.5×")
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    let fullscreen = app.buttons["videoFullscreen"]
    let fit = app.buttons["videoFit"]
    let surface = app.descendants(matching: .any)[tablet ? "tabletVideo" : "phoneVideo"].firstMatch
    if tablet {
      fullscreen.tap()
      XCTAssertTrue(fullscreen.wait(for: \.label, toEqual: "进入全屏", timeout: 3))
    }
    fit.tap()
    XCTAssertTrue(fit.wait(for: \.label, toEqual: "原始比例", timeout: 3))
    sleep(1)
    let bounds = surface.frame
    if tablet { XCTAssertLessThan(bounds.height, app.frame.height * 0.9) }
    for number in [97, 98] {
      app.buttons["streamNext"].coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.12)).tap()
      XCTAssertTrue(episode.wait(for: \.label, toEqual: "第 \(number) 集", timeout: 12))
      let stopped = clock.label
      sleep(2)
      print("Paused episode", number, stopped, clock.label, toggle.label)
      XCTAssertEqual(clock.label, stopped)
      XCTAssertEqual(toggle.label, "播放")
      XCTAssertEqual(fit.label, "原始比例")
      if tablet { XCTAssertEqual(fullscreen.label, "进入全屏") }
      print("Episode surface", number, surface.frame, fit.label)
      XCTAssertEqual(surface.frame.width, bounds.width, accuracy: 1)
      XCTAssertEqual(surface.frame.height, bounds.height, accuracy: 1)
      expectSpeed(app, "1.5×")
    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    try selectShort(app, number: 98)
    let start = clock.label
    sleep(2)
    print("Fresh playback", start, clock.label, toggle.label)
    XCTAssertGreaterThan(clock.label, start)
    XCTAssertEqual(toggle.label, "暂停")
    XCTAssertEqual(fit.label, "铺满屏幕")
    print("Reopened surface", surface.frame, fit.label)
    if tablet {
      XCTAssertEqual(fullscreen.label, "退出全屏")
      XCTAssertGreaterThan(surface.frame.height, bounds.height)
    }
    expectSpeed(app, "1.5×")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testSwipeUndoEpisodeSwitch() throws {
    let app = try shortCatalog(sync: false, returning: false, arguments: ["-uiTests", "-resetTestHistory"])
    try selectShort(app, number: 96)
    let restore = app.buttons["restorePlaybackVolume"]
    let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.30))
    let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.98))
    top.press(forDuration: 0.08, thenDragTo: bottom)
    XCTAssertTrue(restore.waitForExistence(timeout: 2))
    let undo = app.buttons["undoPlaybackSwipe"]
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.44))
    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.60, dy: 0.44))
    start.press(forDuration: 0.08, thenDragTo: end)
    XCTAssertTrue(undo.waitForExistence(timeout: 2))
    XCTAssertTrue(restore.isHittable && undo.isHittable)
    XCTAssertFalse(restore.frame.intersects(undo.frame))
    for id in ["streamPrevious", "streamNext", "streamEpisodes", "streamAutoplay"] {
      let button = app.buttons[id]
      if button.exists {
        print("Stream toolbar", id, button.frame)
        XCTAssertFalse(undo.frame.intersects(button.frame), id)
        XCTAssertFalse(restore.frame.intersects(button.frame), id)
      }
    }
    print("Stream actions", undo.frame, restore.frame)
    undo.tap()
    XCTAssertTrue(restore.isHittable)
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 3))
    XCTAssertTrue(elapsed.label.hasPrefix("00:0"), elapsed.label)
    start.press(forDuration: 0.08, thenDragTo: end)
    XCTAssertTrue(undo.waitForExistence(timeout: 2))
    XCTAssertTrue(restore.isHittable)
    app.buttons["streamNext"].tap()
    XCTAssertTrue(undo.waitForNonExistence(timeout: 2))
    let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "第 98 集"),
      object: app.staticTexts["currentShortEpisode"])
    XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 10), .completed)
    XCTAssertFalse(undo.exists)
    XCTAssertTrue(restore.waitForExistence(timeout: 3))
    restore.tap()
    XCTAssertTrue(restore.waitForNonExistence(timeout: 2))
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  private func checkControls(_ app: XCUIApplication) throws {
    let side = ["subtitles", "playbackSpeed", "audioTracks", "timeJump"]
    let toolbar = ["closeStream", "rewind", "skip", "chapters", "streamEpisodes",
                   "streamPrevious", "streamNext", "streamAutoplay"]
    var frames = [String: CGRect]()
    func visit(_ node: XCUIElementSnapshot) {
      if node.elementType == .button && (side + toolbar).contains(node.identifier) {
        frames[node.identifier] = node.frame
      }
      node.children.forEach(visit)
    }
    visit(try app.snapshot())
    print("Video controls", app.frame, frames)
    for id in ["subtitles", "playbackSpeed", "timeJump", "streamEpisodes", "skip"] {
      XCTAssertNotNil(frames[id], id)
    }
    for id in side {
      guard let frame = frames[id] else { continue }
      XCTAssertTrue(app.frame.contains(frame), id)
      for other in toolbar {
        if let rect = frames[other] {
          XCTAssertFalse(frame.intersects(rect), other + " overlaps " + id)
        }
      }
    }
  }

  @MainActor
  func testLateAudioLanguage() throws {
    XCUIDevice.shared.orientation = .portrait
    let app = try shortCatalog(sync: false, returning: false,
      arguments: ["-uiTests", "-resetTestHistory", "-delayAudioLookup"])
    try selectShort(app, number: 96)
    let menu = app.buttons["audioTracks"]
    let clock = app.staticTexts["elapsed"]
    let english = "音轨 1 · 英语"
    let japanese = "音轨 2 · 日语"
    func choose(_ track: String) {
      XCTAssertTrue(menu.waitForExistence(timeout: 3))
      menu.tap()
      app.buttons[track].tap()
      let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", track), object: menu)
      XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 3), .completed)
    }
    choose(japanese)
    let start = ProcessInfo.processInfo.systemUptime
    app.buttons["streamNext"].tap()
    let current = app.staticTexts["currentShortEpisode"]
    let playing = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
      current.exists && current.label == "第 97 集" && clock.exists && clock.label > "00:00"
    }, object: current)
    XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 8), .completed)
    let before = clock.label
    print("Playback before metadata", ProcessInfo.processInfo.systemUptime - start, before)
    XCTAssertEqual(menu.value as? String, english)
    let french = "音轨 3 · 法语"
    choose(french)
    XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 12)
    // The previous episode's Japanese preference must not be applied by a late callback.
    sleep(13)
    XCTAssertEqual(menu.value as? String, french)
    XCTAssertGreaterThan(clock.label, before)
    print("Playback after metadata", clock.label, menu.value as? String ?? "")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testEpisodeAudioLanguage() throws { try episodeAudio(stalled: false) }

  @MainActor
  func testEpisodeAudioTimeout() throws { try episodeAudio(stalled: true) }

  @MainActor
  private func episodeAudio(stalled: Bool) throws {
    XCUIDevice.shared.orientation = .portrait
    let app = try shortCatalog(sync: false, returning: false, arguments: ["-uiTests", "-resetTestHistory"])
    try selectShort(app, number: 96)
    let menu = app.buttons["audioTracks"]
    func checkLanguage(_ expected: String) {
      let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: menu)
      XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
      print("Episode audio", app.staticTexts["currentShortEpisode"].label, menu.value as? String ?? "")
    }
    func next(_ number: Int) {
      app.buttons["streamNext"].tap()
      let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "第 \(number) 集"),
        object: app.staticTexts["currentShortEpisode"])
      if stalled && number == 98 {
        XCTAssertTrue(app.buttons["reconnectStream"].waitForExistence(timeout: 13))
      }
      XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 14), .completed)
    }
    checkLanguage("音轨 1 · 英语")
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    if tablet { app.buttons["rotateVideo"].tap() }
    menu.tap()
    if tablet {
      let japanese = app.buttons["音轨 2 · 日语"]
      XCTAssertTrue(japanese.waitForExistence(timeout: 4))
      XCTAssertGreaterThan(japanese.frame.height, japanese.frame.width)
    }
    app.buttons["音轨 2 · 日语"].tap()
    checkLanguage("音轨 2 · 日语")
    next(97)
    checkLanguage("音轨 1 · 英语")
    next(98)
    checkLanguage("音轨 1 · 日语")
    menu.tap()
    app.buttons["恢复自动选择"].tap()
    checkLanguage("音轨 2 · 英语")
    next(99)
    checkLanguage("音轨 1 · 英语")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testDualAudioSwipe() throws {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = try shortCatalog(sync: false, returning: false, arguments: ["-uiTests", "-resetTestHistory"])
    try selectShort(app, number: 96)
    let menu = app.buttons["audioTracks"]
    let restore = app.buttons["restorePlaybackVolume"]
    let elapsed = app.staticTexts["elapsed"]
    func seconds() throws -> Int { try XCTUnwrap(Int(elapsed.label.suffix(2))) }
    func switchLanguage(from source: String, to target: String) throws {
      XCTAssertTrue(menu.waitForExistence(timeout: 4))
      XCTAssertTrue(menu.isHittable)
      try checkControls(app)
      let current = try XCTUnwrap(menu.value as? String)
      XCTAssertEqual(current, source)
      let before = try seconds()
      let start = ProcessInfo.processInfo.systemUptime
      menu.tap()
      let option = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", target)).firstMatch
      XCTAssertTrue(option.waitForExistence(timeout: 3))
      option.tap()
      let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH %@", target), object: menu)
      XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 4), .completed)
      XCTAssertTrue(restore.isHittable)
      let after = try seconds()
      print("Audio change", current, menu.value as? String ?? "", before, after)
      XCTAssertGreaterThan(after, before)
      XCTAssertLessThanOrEqual(Double(after - before), ProcessInfo.processInfo.systemUptime - start + 2)
    }
    let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.15))
    top.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.86)))
    XCTAssertTrue(restore.waitForExistence(timeout: 2))
    XCTAssertGreaterThan(app.frame.height, app.frame.width)
    try switchLanguage(from: "音轨 1 · 英语", to: "音轨 2 · 日语")
    XCUIDevice.shared.orientation = .landscapeLeft
    let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
      app.frame.width > app.frame.height && menu.isHittable
    }, object: app)
    XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 5), .completed)
    try switchLanguage(from: "音轨 2 · 日语", to: "音轨 1 · 英语")
    restore.tap()
    XCTAssertTrue(restore.waitForNonExistence(timeout: 2))
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testMutedEpisodeSwitch() throws {
    XCUIDevice.shared.orientation = .portrait
    let app = try shortCatalog(sync: false, returning: false, arguments: ["-uiTests", "-resetTestHistory", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    try selectShort(app, number: 96)
    XCTAssertGreaterThan(app.frame.height, app.frame.width)
    try checkControls(app)
    let restore = app.buttons["restorePlaybackVolume"]
    func dragDown(_ end: Double) {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.30))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: end)))
    }
    let hud = app.staticTexts["swipeFeedback"]
    func slideLight(_ from: Double, _ to: Double) throws -> Int {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.24, dy: from))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.24, dy: to)))
      XCTAssertTrue(hud.waitForExistence(timeout: 1))
      XCTAssertTrue(hud.label.contains("亮度"), hud.label)
      return try XCTUnwrap(Int(hud.label.filter { $0.isNumber }))
    }
    // Start at a known limit, then move away from it so a reset is observable.
    XCTAssertEqual(try slideLight(0.30, 0.97), 3)
    let beforeLight = try slideLight(0.61, 0.45)
    XCTAssertTrue((20...35).contains(beforeLight))
    dragDown(0.53)
    XCTAssertTrue(hud.waitForExistence(timeout: 1))
    let prior = try XCTUnwrap(Int(hud.label.filter { $0.isNumber }))
    XCTAssertTrue((50...70).contains(prior))
    dragDown(0.78)
    XCTAssertTrue(restore.waitForExistence(timeout: 2))
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
      app.frame.width > app.frame.height && app.buttons["streamEpisodes"].isHittable
    }, object: app)
    XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 5), .completed)
    try checkControls(app)
    app.buttons["streamEpisodes"].tap()
    let next = app.buttons["shortEpisode-demo/part-98#98"]
    XCTAssertTrue(next.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["shortEpisode-demo/part-96#97"].exists)
    next.tap()
    let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "第 98 集"),
      object: app.staticTexts["currentShortEpisode"])
    XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 10), .completed)
    XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 8))
    let previous = app.buttons["streamPrevious"]
    XCTAssertTrue(previous.waitForExistence(timeout: 4))
    XCTAssertEqual(previous.value as? String, "第 96 集")
    XCTAssertTrue(restore.waitForExistence(timeout: 3))
    XCTAssertTrue(restore.isHittable)
    restore.tap()
    XCTAssertTrue(restore.waitForNonExistence(timeout: 2))
    XCUIDevice.shared.orientation = .portrait
    // Wait for rotation and the video surface to settle before replaying the same drag.
    XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 5))
    XCTAssertGreaterThan(app.frame.height, app.frame.width)
    sleep(1)
    dragDown(0.53)
    XCTAssertTrue(hud.waitForExistence(timeout: 1))
    let after = try XCTUnwrap(Int(hud.label.filter { $0.isNumber }))
    print("Episode volume", prior, after)
    XCTAssertEqual(after, 2 * prior - 100, accuracy: 3)
    let afterLight = try slideLight(0.61, 0.45)
    print("Episode brightness", beforeLight, afterLight)
    XCTAssertEqual(afterLight, 2 * beforeLight - 3, accuracy: 3)
    app.buttons["restorePlaybackBrightness"].tap()
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 6))
    XCTAssertTrue(app.buttons["allShortEpisodes"].label.contains("119 集"))
    XCTAssertTrue(app.buttons["previousShort"].label.contains("第 96 集"))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  private func checkFinishedAnchor(_ app: XCUIApplication, number: Int) {
    app.buttons["allShortEpisodes"].tap()
    let target = app.buttons["shortEpisode-demo/part-\(number)#\(number)"]
    XCTAssertTrue(target.waitForExistence(timeout: 4))
    XCTAssertTrue(target.isHittable)
    XCTAssertFalse(target.isSelected)
    app.buttons["关闭"].firstMatch.tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testClearFinishedShort() throws { try verifyFinalShort(clear: true) }

  @MainActor
  func testReopenFinalShort() throws { try verifyFinalShort(clear: false) }

  @MainActor
  private func verifyFinalShort(clear: Bool) throws {
    let app = try shortCatalog(sync: false, returning: false)
    try selectShort(app, number: 120)
    XCTAssertTrue(app.staticTexts["elapsed"].waitForNonExistence(timeout: 38))
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 5))
    app.terminate()
    app.launch()
    openZone(app)
    unlockFixture(app)
    chooseZone(app)
    let item = app.buttons["work-test/item"]
    XCTAssertTrue(item.waitForExistence(timeout: 5))
    item.tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["reviewNext"].exists)
    XCTAssertFalse(app.buttons["nextShort"].isEnabled)
    XCTAssertTrue(app.buttons["previousShort"].label.contains("第 119 集"))
    checkFinishedAnchor(app, number: 120)
    if clear {
      let reset = app.buttons["clearShortCompletion"]
      XCTAssertTrue(reset.waitForExistence(timeout: 5))
      if !reset.isHittable { app.swipeUp() }
      reset.tap()
      app.alerts.buttons["取消"].tap()
      XCTAssertTrue(reset.exists)
      XCTAssertTrue(app.buttons["previousShort"].label.contains("第 119 集"))
      reset.tap()
      app.alerts.buttons["清除"].tap()
      XCTAssertTrue(reset.waitForNonExistence(timeout: 4))
      XCTAssertTrue(app.buttons["nextShort"].label.contains("第 2 集"))
      app.terminate()
      app.launch()
      openZone(app)
      unlockFixture(app)
      chooseZone(app)
      XCTAssertTrue(item.waitForExistence(timeout: 6))
      item.tap()
      XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
      XCTAssertFalse(reset.exists)
      XCTAssertTrue(app.buttons["nextShort"].label.contains("第 2 集"))
      app.buttons["stream"].tap()
      let episode = app.staticTexts["currentShortEpisode"]
      XCTAssertTrue(episode.waitForExistence(timeout: 10))
      XCTAssertEqual(episode.label, "第 1 集")
      app.buttons["closeStream"].tap()
      XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
      app.navigationBars.buttons.firstMatch.tap()
      logoutFromCatalog(app)
      return
    }
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    app.buttons["邮箱"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("second@example.test")
    login(app, protected: true)
    item.tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["nextShort"].label.contains("第 2 集"))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testKeepNextChapter() throws { try checkChapterSelection(resume: false) }

  @MainActor
  func testChapterPickerResume() throws { try checkChapterSelection(resume: true) }

  @MainActor
  func testChapterBoundaryResume() throws { try checkChapterSelection(resume: true, boundary: true) }

  @MainActor
  private func checkChapterSelection(resume: Bool, boundary: Bool = false) throws {
    let app = try startShort96(arguments: ["-emailOnlyFixture"])
    let episode = app.staticTexts["currentShortEpisode"]
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.20, dy: 0.44))
    start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.44)))
    let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "第 97 集"), object: episode)
    XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 4), .completed)
    if boundary {
      let toggle = app.buttons["Play/Pause"].firstMatch
      toggle.tap()
      XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 4))
      let clock = app.staticTexts["elapsed"]
      for _ in 0..<5 where clock.label != "00:11" {
        app.buttons["timeJump"].press(forDuration: 0.7)
        app.buttons["rewind"].tap()
        sleep(1)
      }
      XCTAssertEqual(clock.label, "00:11")
      XCTAssertEqual(episode.label, "第 97 集")
      XCTAssertEqual(toggle.label, "播放")
    }
    app.buttons["closeStream"].tap()
    let picker = app.buttons["allShortEpisodes"]
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["lastShortEpisode"].label.contains("第 97 集"))
    picker.tap()
    let prior = app.buttons["shortEpisode-demo/part-95#95"]
    XCTAssertTrue(prior.waitForExistence(timeout: 5))
    prior.tap()
    XCTAssertTrue(episode.waitForExistence(timeout: 10))
    XCTAssertEqual(episode.label, "第 95 集")
    if resume {
      let elapsed = app.staticTexts["elapsed"]
      let progressed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= %@", "00:02"), object: elapsed)
      XCTAssertEqual(XCTWaiter.wait(for: [progressed], timeout: 6), .completed)
      app.buttons["closeStream"].tap()
      XCTAssertTrue(picker.waitForExistence(timeout: 5))
      picker.tap()
      let saved = app.buttons["continueShort-demo/part-96#97"]
      XCTAssertTrue(app.buttons["shortEpisode-demo/part-95#95"].waitForExistence(timeout: 5))
      XCTAssertFalse(app.buttons["continueShort-demo/part-96#96"].exists)
      XCTAssertFalse(app.buttons["continueShort-demo/part-95#95"].exists)
      if boundary {
        let start = app.buttons["shortEpisode-demo/part-96#97"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(saved.exists)
        start.tap()
      } else {
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        print("Saved chapter", saved.label)
        saved.tap()
      }
      XCTAssertTrue(episode.waitForExistence(timeout: 10))
      XCTAssertEqual(episode.label, "第 97 集")
      if boundary {
        print("Short boundary restored", episode.label, elapsed.label)
        XCTAssertTrue(("00:11"..."00:14").contains(elapsed.label))
      } else { XCTAssertGreaterThanOrEqual(elapsed.label, "00:13") }
    } else {
      app.buttons["streamNext"].tap()
      let landed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "第 96 集"), object: episode)
      XCTAssertEqual(XCTWaiter.wait(for: [landed], timeout: 10), .completed)
      let clock = app.staticTexts["elapsed"].label
      print("Chapter after 95", episode.label, clock)
      XCTAssertLessThan(clock, "00:06")
    }
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testShortNextResume() throws { try checkShortNextResume(automatic: false) }

  @MainActor
  func testAutoShortNextResume() throws { try checkShortNextResume(automatic: true) }

  @MainActor
  func testStreamPickerResume() throws { try checkShortNextResume(automatic: false, picker: true) }

  @MainActor
  private func checkShortNextResume(automatic: Bool, picker: Bool = false) throws {
    let app = try shortCatalog(sync: false, returning: false)
    try selectShort(app, number: 97)
    let elapsed = app.staticTexts["elapsed"]
    let episode = app.staticTexts["currentShortEpisode"]
    func waitForEpisode(_ number: Int, timeout: Double) {
      let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "第 \(number) 集"), object: episode)
      XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: timeout), .completed)
    }
    app.buttons["timeJump"].press(forDuration: 0.7)
    app.buttons["skip"].tap()
    let progressed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= %@", "00:10"), object: elapsed)
    XCTAssertEqual(XCTWaiter.wait(for: [progressed], timeout: 5), .completed)
    let prior = elapsed.label
    app.buttons["streamPrevious"].tap()
    waitForEpisode(96, timeout: 10)
    if picker {
      let tablet = UIDevice.current.userInterfaceIdiom == .pad
      if tablet { app.buttons["rotateVideo"].tap() }
      app.buttons["streamEpisodes"].tap()
      let resume = app.buttons["continueShort-demo/part-97#97"]
      XCTAssertTrue(resume.waitForExistence(timeout: 5))
      XCTAssertTrue(resume.label.contains("00:1"), resume.label)
      XCTAssertFalse(app.buttons["continueShort-demo/part-96#96"].exists)
      if tablet {
        let query = app.textFields["shortEpisodeQuery"]
        XCTAssertGreaterThan(query.frame.height, query.frame.width)
        app.buttons["episodeDigit9"].tap()
        app.buttons["episodeDigit7"].tap()
        XCTAssertEqual(query.value as? String, "97")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        XCTAssertTrue(resume.isHittable)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.lifetime = .keepAlways
        add(shot)
      }
      resume.tap()
    } else {
      if automatic { app.buttons["streamAutoplay"].tap() }
      app.buttons["timeJump"].press(forDuration: 0.7)
      app.buttons["skip"].tap()
      if !automatic {
        let review = app.buttons["reviewNext"]
        XCTAssertTrue(review.waitForExistence(timeout: 22))
        XCTAssertTrue(review.label.contains("第 97 集") && review.label.contains("00:1"), review.label)
        review.tap()
      }
    }
    waitForEpisode(97, timeout: automatic ? 25 : 10)
    XCTAssertTrue(elapsed.waitForExistence(timeout: 5))
    print("Next short resume", automatic, prior, elapsed.label)
    XCTAssertGreaterThanOrEqual(elapsed.label, prior)
    XCTAssertLessThan(elapsed.label, "00:21")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testClearWithOlderProgress() throws { try verifyOlderResume(clear: true) }

  @MainActor
  func testOlderResumeAndNextShort() throws { try verifyOlderResume(clear: false) }

  @MainActor
  private func verifyOlderResume(clear: Bool) throws {
    let app = try shortCatalog(sync: false, returning: false)
    func backToLibrary() {
      let back = app.navigationBars.buttons.firstMatch
      let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in back.exists && back.isHittable }, object: back)
      XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
      back.tap()
    }
    try selectShort(app, number: 94)
    let elapsed = app.staticTexts["elapsed"]
    let progressed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= %@", "00:03"), object: elapsed)
    XCTAssertEqual(XCTWaiter.wait(for: [progressed], timeout: 6), .completed)
    app.buttons["closeStream"].tap()
    let picker = app.buttons["allShortEpisodes"]
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    let resume = app.buttons["stream"]
    let saved = resume.label
    XCTAssertTrue(saved.contains("继续观看"), saved)
    backToLibrary()
    try selectShort(app, number: 96)
    let next = app.buttons["reviewNext"]
    XCTAssertTrue(next.waitForExistence(timeout: 38))
    backToLibrary()
    let item = app.buttons["work-test/item"]
    XCTAssertTrue(item.waitForExistence(timeout: 5))
    item.tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    XCTAssertEqual(resume.label, saved)
    XCTAssertTrue(app.staticTexts["lastShortEpisode"].label.contains("第 94 集"))
    XCTAssertTrue(next.waitForExistence(timeout: 3))
    print("Resume and next", saved, next.label)
    XCTAssertTrue(next.label.contains("第 96 集") && next.label.contains("第 97 集"), next.label)
    if clear {
      let reset = app.buttons["clearShortCompletion"]
      XCTAssertTrue(reset.waitForExistence(timeout: 5))
      if !reset.isHittable { app.swipeUp() }
      reset.tap()
      app.alerts.buttons["清除"].tap()
      XCTAssertTrue(reset.waitForNonExistence(timeout: 5))
      XCTAssertFalse(next.exists)
      XCTAssertEqual(resume.label, saved)
      backToLibrary()
      item.tap()
      XCTAssertTrue(resume.waitForExistence(timeout: 6))
      XCTAssertEqual(resume.label, saved)
      XCTAssertFalse(reset.exists || next.exists)
      resume.tap()
      let episode = app.staticTexts["currentShortEpisode"]
      XCTAssertTrue(episode.waitForExistence(timeout: 10))
      XCTAssertEqual(episode.label, "第 94 集")
      XCTAssertGreaterThanOrEqual(elapsed.label, String(saved.suffix(5)))
      app.buttons["closeStream"].tap()
      XCTAssertTrue(picker.waitForExistence(timeout: 6))
      backToLibrary()
      logoutFromCatalog(app)
      return
    }
    next.tap()
    let episode = app.staticTexts["currentShortEpisode"]
    XCTAssertTrue(episode.waitForExistence(timeout: 10))
    XCTAssertEqual(episode.label, "第 97 集")
    let watching = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= %@", "00:02"), object: elapsed)
    XCTAssertEqual(XCTWaiter.wait(for: [watching], timeout: 6), .completed)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    backToLibrary()
    app.buttons["allResume"].tap()
    let old = app.buttons["history-demo/part-94"]
    XCTAssertTrue(old.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["history-demo/part-97"].exists)
    old.tap()
    XCTAssertTrue(resume.waitForExistence(timeout: 6))
    XCTAssertEqual(resume.label, saved)
    resume.tap()
    XCTAssertTrue(episode.waitForExistence(timeout: 10))
    XCTAssertEqual(episode.label, "第 94 集")
    XCTAssertGreaterThanOrEqual(elapsed.label, String(saved.suffix(5)))
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 6))
    backToLibrary()
    XCTAssertTrue(old.waitForExistence(timeout: 5))
    backToLibrary()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testRestartFinishedShort() throws { try reopenAfterCompletion(nextNumber: 97, previous: 96, restart: true) }

  @MainActor
  func testReopenFinishedShort() throws { try reopenAfterCompletion(nextNumber: 97, previous: 96) }

  @MainActor
  func testReopenMergedShort() throws { try reopenAfterCompletion(nextNumber: 98, previous: 97, restart: true) }

  @MainActor
  func testReopenTruncatedShort() throws { try reopenAfterCompletion(nextNumber: 98, previous: 96, restart: true) }

  @MainActor
  private func reopenAfterCompletion(nextNumber: Int, previous: Int, restart: Bool = false) throws {
    let app = try startShort96()
    let next = app.buttons["reviewNext"]
    let item = app.buttons["work-test/item"]
    func reopen() {
      app.navigationBars.buttons.firstMatch.tap()
      XCTAssertTrue(item.waitForExistence(timeout: 6))
      item.tap()
      XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 6))
    }
    // Let the media reach its end without seeking through the time panel.
    XCTAssertTrue(next.waitForExistence(timeout: 38))
    XCTAssertTrue(next.label.contains("第 \(nextNumber) 集"), next.label)
    if restart {
      app.terminate()
      if previous == 96 { app.launchArguments.append("-testDamagedShortRecords") }
      app.launch()
      openZone(app)
      XCTAssertFalse(item.exists || next.exists)
      unlockFixture(app)
      chooseZone(app)
      XCTAssertTrue(item.waitForExistence(timeout: 8))
      XCTAssertFalse(app.buttons["resume-demo/part-96"].exists)
      item.tap()
      XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 6))
    } else {
      reopen()
    }
    XCTAssertTrue(next.waitForExistence(timeout: 4))
    XCTAssertTrue(next.label.contains("第 \(nextNumber) 集"), next.label)
    let count = nextNumber == 98 && previous == 96 ? 119 : 120
    let picker = app.buttons["allShortEpisodes"]
    XCTAssertTrue(picker.label.contains("\(count) 集"), picker.label)
    checkFinishedAnchor(app, number: nextNumber)
    next.tap()
    let episode = app.staticTexts["currentShortEpisode"]
    XCTAssertTrue(episode.waitForExistence(timeout: 10))
    XCTAssertEqual(episode.label, "第 \(nextNumber) 集")
    let elapsed = app.staticTexts["elapsed"]
    let progressed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= %@", "00:02"), object: elapsed)
    XCTAssertEqual(XCTWaiter.wait(for: [progressed], timeout: 6), .completed)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["allShortEpisodes"].waitForExistence(timeout: 6))
    reopen()
    XCTAssertFalse(next.exists)
    XCTAssertTrue(picker.label.contains("\(count) 集"), picker.label)
    XCTAssertTrue(app.buttons["stream"].label.contains("继续观看"), app.buttons["stream"].label)
    XCTAssertTrue(app.buttons["previousShort"].label.contains("第 \(previous) 集"))
    if count == 119 {
      // A changed catalog duration invalidates the old file's measured cutoff.
      reopen()
      XCTAssertTrue(picker.label.contains("120 集"), picker.label)
      XCTAssertTrue(app.buttons["previousShort"].label.contains("第 97 集"))
    }
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testLongShortPicker() throws {
    let app = try startShort96()
    let picker = app.buttons["allShortEpisodes"]
    let filter = app.textFields["shortEpisodeQuery"]
    let target = app.buttons["shortEpisode-demo/part-96#96"]
    sleep(3)
    chooseSpeed(app, "1.5×")
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let previous = app.buttons["streamPrevious"]
    XCTAssertTrue(previous.waitForExistence(timeout: 5))
    XCTAssertTrue(previous.isHittable)
    XCTAssertEqual(previous.value as? String, "第 95 集")
    previous.tap()
    let current = app.staticTexts["currentShortEpisode"]
    for number in [95, 96] {
      if number == 96 { app.buttons["streamNext"].tap() }
      let expected = NSPredicate(format: "label == %@", "第 \(number) 集")
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: expected, object: current)],
        timeout: 10), .completed)
      if number == 95 {
        let clock = app.staticTexts["elapsed"]
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.26, dy: 0.44))
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.66, dy: 0.44))
        func seconds() throws -> Int { try XCTUnwrap(Int(clock.label.suffix(2))) }
        func seek(_ from: XCUICoordinate, _ to: XCUICoordinate, _ direction: String) throws -> Int {
          from.press(forDuration: 0.08, thenDragTo: to)
          let feedback = app.staticTexts["swipeFeedback"]
          XCTAssertTrue(feedback.waitForExistence(timeout: 1))
          print("Swipe preview", feedback.label)
          XCTAssertTrue(feedback.label.contains(direction))
          XCTAssertTrue(feedback.label.contains("秒"))
          let timeline = app.staticTexts["swipeTimeline"].label
          let match = try XCTUnwrap(timeline.range(of: "00:[0-9]{2}", options: .regularExpression))
          let target = try XCTUnwrap(Int(timeline[match].suffix(2)))
          let within = NSPredicate(format: "label >= %@ AND label <= %@",
            String(format: "00:%02d", target), String(format: "00:%02d", target + 4))
          XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: within, object: clock)],
            timeout: 3), .completed, clock.label)
          return try seconds()
        }
        let before = try seconds()
        let after = try seek(left, right, "快进")
        let back = try seek(right, left, "后退")
        print("Landscape video swipe:", before, after, back)
        XCTAssertGreaterThanOrEqual(after, before + 8)
        XCTAssertLessThanOrEqual(back, after - 5)
      }
      expectSpeed(app, "1.5×")
    }
    // Episode 96 resumes its earlier timestamp. Leave room for both picker
    // interactions even when rotation takes several seconds at 1.5x.
    let toggle = app.buttons["Play/Pause"].firstMatch
    toggle.tap()
    XCTAssertEqual(toggle.label, "播放")
    XCUIDevice.shared.orientation = .portrait
    let slider = app.sliders["Current position"].firstMatch
    let from = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
    from.press(forDuration: 0.1, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)))
    XCTAssertEqual(toggle.label, "播放")
    toggle.tap()
    let elapsed = app.staticTexts["elapsed"]
    let advanced = NSPredicate(format: "label >= %@ AND label < %@", "00:06", "00:16")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: advanced, object: elapsed)],
      timeout: 7), .completed)
    let saved = elapsed.label
    for marker in ["正在播放", "上次看到"] {
      if marker == "正在播放" {
        app.buttons["streamEpisodes"].tap()
      } else {
        app.buttons["closeStream"].tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 6))
        picker.tap()
      }
      let visible = NSPredicate(format: "exists == true AND hittable == true AND selected == true")
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: visible, object: target)], timeout: 5), .completed)
      let keyword = marker == "正在播放" ? "12" : "999"
      filter.tap()
      filter.typeText(keyword)
      let count = app.staticTexts["shortEpisodeCount"]
      let expectedCount = keyword == "12" ? "1 / 120" : "0 / 120"
      let filtered = NSPredicate(format: "label == %@", expectedCount)
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: filtered, object: count)],
        timeout: 5), .completed)
      let hide = app.buttons["hideEpisodeKeyboard"]
      XCTAssertTrue(hide.isHittable)
      hide.tap()
      XCTAssertTrue(hide.waitForNonExistence(timeout: 3))
      XCTAssertEqual(count.label, expectedCount)
      if keyword == "12" {
        XCTAssertTrue(app.buttons["shortEpisode-demo/part-12#12"].isHittable)
      }
      XCTAssertFalse(target.exists)
      app.buttons["clearShortEpisodeQuery"].tap()
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: visible, object: target)],
        timeout: 5), .completed)
      XCTAssertEqual(count.label, "120 / 120")
      print("Restored episode 96 after clearing", keyword, marker)
      XCTAssertTrue(target.label.contains(marker), target.label)
      if marker == "正在播放" {
        print("Playing chapter picker", target.label)
        XCTAssertTrue(target.label.contains(" / 00:24"), target.label)
        target.tap()
        XCTAssertTrue(filter.waitForNonExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(elapsed.label, saved)
        let progressing = NSPredicate(format: "label > %@", elapsed.label)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: progressing, object: elapsed)],
          timeout: 4), .completed)
        app.buttons["streamEpisodes"].tap()
        let restart = app.buttons["restartCurrentShort"]
        XCTAssertTrue(restart.waitForExistence(timeout: 5))
        restart.tap()
        XCTAssertTrue(filter.waitForNonExistence(timeout: 5))
        let restarted = NSPredicate(format: "label >= %@ AND label < %@", "00:01", "00:05")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: restarted, object: elapsed)],
          timeout: 5), .completed)
        expectSpeed(app, "1.5×")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: advanced, object: elapsed)],
          timeout: 7), .completed)
        continue
      }
      XCTAssertFalse(app.buttons["restartCurrentShort"].exists)
      let clock = try XCTUnwrap(target.label.range(of: "00:[0-9]{2}", options: .regularExpression))
      let resumeTime = String(target.label[clock])
      XCTAssertGreaterThanOrEqual(resumeTime, "00:06")
      target.tap()
      XCTAssertTrue(elapsed.waitForExistence(timeout: 10))
      XCTAssertEqual(current.label, "第 96 集")
      XCTAssertGreaterThanOrEqual(elapsed.label, resumeTime)
      expectSpeed(app, "1.5×")
      app.buttons["closeStream"].tap()
      XCTAssertTrue(picker.waitForExistence(timeout: 6))
    }
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testStopRefresh() throws {
    let app = try launchFixture()
    app.buttons["邮箱"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("mixed@example.test")
    login(app)
    let item = app.buttons["work-test/item"]
    XCTAssertTrue(item.waitForExistence(timeout: 6))
    let stop = app.buttons["stopCatalogRefresh"]
    for attempt in 0..<2 {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.48, dy: 0.51))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.48, dy: 0.91)))
      XCTAssertTrue(stop.waitForExistence(timeout: 6))
      XCTAssertTrue(item.exists)
      if attempt == 0 {
        stop.tap()
        XCTAssertTrue(app.buttons["channel-recommended"].isSelected)
        XCTAssertFalse(item.label.contains("BL 短剧"))
      } else {
        app.buttons["channel-extras"].tap()
        let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "普通短剧"), object: item)
        XCTAssertEqual(XCTWaiter.wait(for: [match], timeout: 6), .completed)
        XCTAssertTrue(app.buttons["channel-extras"].isSelected)
      }
      XCTAssertTrue(stop.waitForNonExistence(timeout: 3))
      XCTAssertFalse(app.staticTexts["catalogRefreshFailed"].exists)
      XCTAssertFalse(app.buttons["work-stale"].exists)
    }
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testDelayedSiteCatalog() throws { try delayedCatalog(switchChannel: false) }

  @MainActor
  func testChannelDuringRecheck() throws { try delayedCatalog(switchChannel: true) }

  @MainActor
  func testBackgroundDuringRecheck() throws { try delayedCatalog(switchChannel: false, background: true) }

  @MainActor
  private func delayedCatalog(switchChannel: Bool, background: Bool = false) throws {
    let app = try launchFixture()
    app.buttons["邮箱"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("mixed@example.test")
    app.secureTextFields["secret"].tap()
    app.secureTextFields["secret"].typeText("123456")
    app.buttons["login"].tap()
    declineFixturePasswordSave(app)
    let history = app.buttons["siteHistory"]
    XCTAssertTrue(history.waitForExistence(timeout: 8))
    history.tap()
    let hidden = app.buttons["siteResume-private"]
    let film = app.buttons["siteResume-ordinary"]
    XCTAssertTrue(app.staticTexts["当前片库暂无可续播的影片"].waitForExistence(timeout: 5))
    XCTAssertFalse(hidden.exists || film.exists)
    XCTAssertTrue(film.waitForExistence(timeout: 10))
    XCTAssertTrue(film.label.contains("#1"))
    XCTAssertFalse(hidden.exists)
    film.tap()
    app.buttons["采用并查看详情"].tap()
    XCTAssertTrue(app.staticTexts["该片目已下架或不可访问。"].waitForExistence(timeout: 5))
    app.buttons["refreshSiteHistory"].tap()
    let other = app.buttons["siteResume-other"]
    XCTAssertTrue(other.waitForExistence(timeout: 6))
    XCTAssertTrue(other.label.contains("#1"), other.label)
    XCTAssertFalse(film.exists || hidden.exists)
    let query = app.textFields["resumeQuery"]
    query.tap()
    query.typeText("#2")
    XCTAssertTrue(app.staticTexts["没有匹配的续播记录"].waitForExistence(timeout: 4))
    app.buttons["clearResumeQuery"].tap()
    XCTAssertTrue(other.waitForExistence(timeout: 4))
    app.buttons["closeSiteHistory"].tap()
    XCTAssertTrue(app.buttons["work-other"].waitForExistence(timeout: 6))
    XCTAssertFalse(app.buttons["work-ordinary"].exists || app.buttons["resume-ordinary"].exists)
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["work-other"].waitForExistence(timeout: 12))
    XCTAssertFalse(app.buttons["work-private"].exists)
    XCTAssertFalse(app.buttons["work-ordinary"].exists)
    if background {
      XCUIDevice.shared.press(.home)
      XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
      app.activate()
      XCTAssertTrue(app.buttons["work-other"].waitForExistence(timeout: 6))
      XCTAssertFalse(app.buttons["work-ordinary"].exists)
    }
    if switchChannel {
      app.buttons["channel-movie"].tap()
      XCTAssertTrue(app.buttons["work-different"].waitForExistence(timeout: 5))
      XCTAssertFalse(app.buttons["work-other"].exists || app.buttons["work-private"].exists)
      app.buttons["channel-recommended"].tap()
      XCTAssertTrue(app.buttons["work-other"].waitForExistence(timeout: 5))
    }
    XCTAssertTrue(app.buttons["work-private"].waitForExistence(timeout: 14))
    XCTAssertFalse(app.buttons["work-ordinary"].exists)
    history.tap()
    XCTAssertTrue(other.waitForExistence(timeout: 6))
    XCTAssertTrue(hidden.exists)
    XCTAssertFalse(film.exists)
    app.buttons["closeSiteHistory"].tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testScopeOnlyChange() throws { try checkMixedChannels(checkSite: true) }

  @MainActor
  func testPendingShortEpisode() throws {
    let app = try launchFixture(arguments: ["-emailOnlyFixture"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("mixed@example.test")
    login(app)
    app.buttons["channel-extras"].tap()
    let item = app.buttons["work-test/item"]
    let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "极夜之湖"), object: item)
    XCTAssertEqual(XCTWaiter.wait(for: [match], timeout: 6), .completed)
    item.tap()
    app.buttons["allShortEpisodes"].tap()
    app.buttons["shortEpisode-demo/episode#27"].tap()
    XCTAssertTrue(app.staticTexts["streamStatus"].waitForExistence(timeout: 4))
    app.buttons["minimizeStream"].tap()
    let bar = app.buttons["expandStream"]
    XCTAssertTrue(bar.waitForExistence(timeout: 3))
    print("Pending short", bar.label)
    XCTAssertTrue(bar.label.contains("第 27 集"))
    XCTAssertFalse(bar.label.contains("第 26 集"))
    app.buttons["miniPauseLoading"].tap()
    let toggle = app.buttons["miniToggle"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 12))
    XCTAssertEqual(toggle.label, "播放")
    XCTAssertTrue(bar.label.contains("第 27 集"))
    bar.tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 4))
    let paused = clock.label
    print("Paused short at", paused)
    XCTAssertEqual(paused, "00:11")
    sleep(2)
    XCTAssertEqual(clock.label, paused)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testMixedChannels() throws { try checkMixedChannels() }

  @MainActor
  private func checkMixedChannels(checkSite: Bool = false) throws {
    let app = try launchFixture()
    app.buttons["邮箱"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("mixed@example.test")
    login(app)
    let extras = app.buttons["channel-extras"]
    let item = app.buttons["work-test/item"]
    let query = app.textFields["onlineQuery"]
    func expectResult(_ label: String) {
      let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", label), object: item)
      XCTAssertEqual(XCTWaiter.wait(for: [match], timeout: 6), .completed)
      XCTAssertFalse(item.label.contains("BL 短剧"), item.label)
    }
    func checkShortsOnly() {
      XCTAssertFalse(app.buttons["work-stray-film"].exists)
      XCTAssertFalse(app.buttons["work-legacy-film"].exists)
    }
    XCTAssertTrue(app.buttons["channel-recommended"].isSelected)
    XCTAssertTrue(extras.isHittable)
    query.tap()
    query.typeText("river\n")
    expectResult("综合搜索结果")
    app.buttons["clearQuery"].tap()
    query.tap()
    query.typeText("ocean\n")
    let movie = app.buttons.matching(NSPredicate(format: "label CONTAINS '电影搜索结果'")).firstMatch
    XCTAssertTrue(movie.waitForExistence(timeout: 6))
    XCTAssertFalse(movie.label.contains("BL 短剧"))
    app.buttons["searchShorts"].tap()
    let expand = app.buttons["expandSearch"]
    XCTAssertTrue(expand.waitForExistence(timeout: 6))
    checkShortsOnly()
    XCTAssertFalse(movie.exists)
    expand.tap()
    XCTAssertTrue(movie.waitForExistence(timeout: 6))
    XCTAssertTrue(app.buttons["searchAll"].isSelected)
    XCTAssertEqual(query.value as? String, "ocean")
    XCTAssertFalse(expand.exists)
    app.buttons["clearQuery"].tap()
    query.tap()
    query.typeText("lake\n")
    expectResult("综合搜索结果")
    let all = app.buttons["searchAll"]
    let shorts = app.buttons["searchShorts"]
    XCTAssertTrue(all.isSelected)
    let library = app.buttons["searchLibrary"]
    library.tap()
    expectResult("仅影视搜索结果")
    XCTAssertTrue(library.isSelected)
    XCTAssertFalse(app.buttons["work-stray-short"].exists)
    app.buttons["clearQuery"].tap()
    app.buttons["recentSearches"].tap()
    let savedLibrary = app.buttons["lake · 仅影视"]
    XCTAssertTrue(savedLibrary.waitForExistence(timeout: 4))
    savedLibrary.tap()
    expectResult("仅影视搜索结果")
    XCTAssertTrue(library.isSelected)
    XCTAssertFalse(app.buttons["work-stray-short"].exists)
    shorts.tap()
    expectResult("短剧搜索结果")
    checkShortsOnly()
    XCTAssertTrue(shorts.isSelected)
    XCTAssertEqual(query.value as? String, "lake")
    app.buttons["clearQuery"].tap()
    XCTAssertTrue(app.buttons["channel-recommended"].isSelected)
    let recent = app.buttons["recentSearches"]
    recent.tap()
    let removeOne = app.buttons["删除单条记录"]
    XCTAssertTrue(removeOne.waitForExistence(timeout: 4))
    removeOne.tap()
    let river = app.buttons["river · 全部"]
    XCTAssertTrue(river.waitForExistence(timeout: 4))
    river.tap()
    XCTAssertTrue(river.waitForNonExistence(timeout: 3))
    XCTAssertFalse(app.buttons["clearQuery"].exists)
    recent.tap()
    XCTAssertTrue(app.buttons["ocean · 全部"].waitForExistence(timeout: 4))
    XCTAssertFalse(river.exists)
    let recentShorts = app.buttons["lake · 仅短剧"]
    let recentAll = app.buttons["lake · 全部"]
    XCTAssertTrue(recentShorts.waitForExistence(timeout: 4))
    XCTAssertFalse(recentAll.exists)
    recentShorts.tap()
    expectResult("短剧搜索结果")
    checkShortsOnly()
    XCTAssertTrue(shorts.isSelected)
    XCTAssertEqual(query.value as? String, "lake")
    app.buttons["clearQuery"].tap()
    extras.tap()
    XCTAssertTrue(extras.isSelected)
    expectResult("极夜之湖")
    checkShortsOnly()
    query.tap()
    query.typeText("lake\n")
    expectResult("短剧搜索结果")
    checkShortsOnly()
    XCTAssertTrue(shorts.isSelected)
    all.tap()
    expectResult("综合搜索结果")
    XCTAssertTrue(all.isSelected)
    XCTAssertEqual(query.value as? String, "lake")
    item.tap()
    app.buttons["stream"].tap()
    XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 10))
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 1 集")
    let progressed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= '00:02'"),
      object: app.staticTexts["elapsed"])
    XCTAssertEqual(XCTWaiter.wait(for: [progressed], timeout: 8), .completed)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(all.waitForExistence(timeout: 4))
    XCTAssertTrue(all.isSelected)
    XCTAssertEqual(query.value as? String, "lake")
    app.buttons["clearQuery"].tap()
    XCTAssertTrue(extras.isSelected)
    let shortCard = app.buttons["resume-demo/first"]
    XCTAssertTrue(shortCard.waitForExistence(timeout: 5))
    expectResult("极夜之湖")
    checkShortsOnly()
    func checkSiteHistory(restricted: Bool) {
      guard checkSite else { return }
      app.buttons["siteHistory"].tap()
      let film = app.buttons["siteResume-remote-film"]
      let local = app.buttons["siteResume-demo/first"]
      let remote = app.buttons["siteResume-remote-short"]
      XCTAssertTrue(film.waitForExistence(timeout: 6))
      XCTAssertEqual(local.exists, !restricted)
      XCTAssertEqual(remote.exists, !restricted)
      if restricted {
        let search = app.textFields["resumeQuery"]
        search.tap()
        search.typeText("Hidden")
        XCTAssertTrue(app.staticTexts["没有匹配的续播记录"].waitForExistence(timeout: 4))
        XCTAssertFalse(local.exists || remote.exists || film.exists)
        app.buttons["clearResumeQuery"].tap()
        XCTAssertTrue(film.waitForExistence(timeout: 4))
        XCTAssertTrue(film.label.contains("#1"), film.label)
      }
      app.buttons["closeSiteHistory"].tap()
      XCTAssertTrue(film.waitForNonExistence(timeout: 4))
    }
    checkSiteHistory(restricted: false)
    recent.tap()
    XCTAssertTrue(recentAll.waitForExistence(timeout: 4))
    XCTAssertFalse(recentShorts.exists)
    recentAll.tap()
    expectResult("综合搜索结果")
    XCTAssertTrue(all.isSelected)
    XCTAssertEqual(query.value as? String, "lake")
    app.buttons["clearQuery"].tap()
    XCTAssertTrue(extras.isSelected)
    query.tap()
    query.typeText("lake\n")
    expectResult("短剧搜索结果")
    checkShortsOnly()
    app.buttons["clearQuery"].tap()
    recent.tap()
    recentShorts.tap()
    expectResult("短剧搜索结果")
    checkShortsOnly()
    app.buttons["tab-profile"].tap()
    app.buttons["refreshMemberAccess"].tap()
    XCTAssertTrue(app.staticTexts["memberAccessNotice"].waitForExistence(timeout: 5))
    app.buttons["tab-home"].tap()
    XCTAssertTrue(app.buttons["channel-recommended"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["channel-recommended"].isSelected)
    XCTAssertFalse(shortCard.exists)
    XCTAssertFalse(app.buttons["quickResume-demo/first"].exists)
    XCTAssertFalse(app.buttons["allResume"].exists)
    XCTAssertFalse(extras.exists)
    XCTAssertFalse(app.buttons["clearQuery"].exists)
    XCTAssertFalse(shorts.exists)
    checkSiteHistory(restricted: true)
    recent.tap()
    let savedMovie = app.buttons["ocean · 全部"]
    XCTAssertTrue(savedMovie.waitForExistence(timeout: 4))
    XCTAssertFalse(recentShorts.exists)
    savedMovie.tap()
    XCTAssertEqual(query.value as? String, "ocean")
    let restored = app.buttons["work-public-ocean"]
    XCTAssertTrue(restored.waitForExistence(timeout: 6))
    XCTAssertTrue(restored.label.contains("普通搜索结果"))
    XCTAssertFalse(item.exists)
    XCTAssertFalse(restored.label.contains("BL 短剧"))
    XCTAssertFalse(shorts.exists)
    logoutFromCatalog(app)
    XCTAssertFalse((app.textFields["email"].value as? String ?? "").contains("mixed@example.test"))
    XCTAssertFalse(app.buttons["login"].isEnabled)
    app.buttons["通行码"].tap()
    login(app)
    XCTAssertFalse(recent.exists)
    XCTAssertFalse(extras.exists)
    XCTAssertFalse(item.label.contains("BL 短剧"))
    query.tap()
    query.typeText("lake\n")
    XCTAssertFalse(shorts.exists)
    XCTAssertFalse(all.exists)
    let plain = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "普通搜索结果"), object: item)
    XCTAssertEqual(XCTWaiter.wait(for: [plain], timeout: 6), .completed)
    XCTAssertFalse(item.label.contains("BL 短剧"))
    logoutFromCatalog(app)
  }

  @MainActor
  func testSlowShortCatalog() throws {
    let app = try launchFixture()
    app.buttons["邮箱"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("bl@example.test")
    app.secureTextFields["secret"].tap()
    app.secureTextFields["secret"].typeText("123456")
    app.buttons["login"].tap()
    declineFixturePasswordSave(app)
    openZone(app)
    unlockFixture(app)
    chooseZone(app)
    let retry = app.buttons["retryCatalog"]
    XCTAssertTrue(retry.waitForExistence(timeout: 8))
    XCTAssertTrue(app.buttons["lockLibrary"].exists)
    retry.tap()
    let waiting = app.staticTexts["catalogWaiting"]
    XCTAssertTrue(waiting.waitForExistence(timeout: 6))
    XCTAssertTrue(waiting.label.contains("正在加载短剧"), waiting.label)
    let reload = app.buttons["reloadCatalog"]
    XCTAssertFalse(reload.exists)
    XCTAssertTrue(reload.waitForExistence(timeout: 10))
    reload.tap()
    XCTAssertTrue(reload.waitForNonExistence(timeout: 3))
    let item = app.buttons["work-test/item"]
    XCTAssertTrue(item.waitForExistence(timeout: 32))
    XCTAssertTrue(item.label.contains("BL 短剧"))
    XCTAssertTrue(app.buttons["lockLibrary"].exists)
    XCTAssertFalse(waiting.exists)
    XCTAssertFalse(reload.exists)
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testParentLandscape() throws {
    let app = try launchFixture(arguments: ["-emailOnlyFixture"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("bl@example.test")
    login(app, protected: true)
    app.buttons["lockLibrary"].tap()
    openZone(app)
    let key: XCUIKeyboardKey
    switch ProcessInfo.processInfo.environment["WWP_PIN_KEY"] {
    case "return": key = .return
    case "enter": key = .enter
    case nil, "newline", "password-return": key = XCUIKeyboardKey(rawValue: "\n")
    default: XCTFail("Unknown WWP_PIN_KEY"); return
    }
    let field = app.secureTextFields["parentPIN"]
    XCTAssertTrue(field.waitForExistence(timeout: 6))
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in app.frame.width > app.frame.height }, object: app)
    XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 5), .completed)
    field.tap()
    field.typeText("593816")
    let confirm = app.buttons["confirmPIN"]
    XCTAssertTrue(confirm.wait(for: \.isHittable, toEqual: true, timeout: 4))
    if UIDevice.current.userInterfaceIdiom == .pad {
      field.typeKey(key, modifierFlags: [])
    } else { confirm.tap() }
    XCTAssertTrue(app.staticTexts["pinError"].waitForExistence(timeout: 5))
    let clear = app.buttons["clearParentPIN"]
    XCTAssertFalse(clear.exists)
    field.tap()
    field.typeText("593818")
    XCTAssertTrue(app.staticTexts["pinError"].waitForNonExistence(timeout: 3))
    XCTAssertTrue(confirm.isEnabled)
    clear.tap()
    XCTAssertFalse(confirm.isEnabled)
    field.typeText("593816")
    XCTAssertTrue(confirm.isEnabled)
    XCTAssertFalse(app.buttons["zone-bl"].exists)
    app.buttons["forgotPIN"].tap()
    let email = app.textFields["parentEmail"]
    XCTAssertTrue(email.waitForExistence(timeout: 4))
    email.tap()
    email.typeText("bl@example.test\n")
    let password = app.secureTextFields["parentPassword"]
    password.typeText("123456")
    if ProcessInfo.processInfo.environment["WWP_PIN_KEY"] == "password-return" {
      password.typeKey(.return, modifierFlags: [])
    } else {
      password.typeText("\n")
    }
    declineFixturePasswordSave(app)
    XCTAssertTrue(app.staticTexts["设置新 PIN"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.secureTextFields["editPIN"].isHittable)
    XCTAssertFalse(app.buttons["submitEditPIN"].isEnabled)
    XCTAssertFalse(app.buttons["zone-bl"].exists)
    let edit = app.secureTextFields["editPIN"]
    edit.tap()
    edit.typeText("401")
    clear.tap()
    XCTAssertFalse(app.buttons["submitEditPIN"].isEnabled)
    edit.typeText("401625")
    if UIDevice.current.userInterfaceIdiom == .pad {
      edit.typeKey(key, modifierFlags: [])
    } else { app.buttons["submitEditPIN"].tap() }
    XCTAssertTrue(app.staticTexts["再次输入新 PIN"].waitForExistence(timeout: 4))
    XCTAssertTrue(app.buttons["cancelPIN"].isHittable)
    app.buttons["cancelPIN"].tap()
    XCTAssertTrue(app.buttons["cancelZone"].isHittable)
    app.buttons["cancelZone"].tap()
    XCTAssertTrue(app.buttons["openZone"].waitForExistence(timeout: 6))
    XCTAssertFalse(app.buttons["zone-bl"].exists)
    logoutFromCatalog(app)
  }

  @MainActor
  func testParentCancelRecovery() throws {
    let app = try launchFixture(arguments: ["-emailOnlyFixture"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("bl@example.test")
    login(app, protected: true)
    app.buttons["lockLibrary"].tap()
    openZone(app)
    let submit = app.buttons["submitEditPIN"]
    for background in [false, true] {
      app.buttons["forgotPIN"].tap()
      let email = app.textFields["parentEmail"]
      email.tap()
      email.typeText("bl@example.test")
      let password = app.secureTextFields["parentPassword"]
      password.tap()
      password.typeText("123456")
      submit.tap()
      declineFixturePasswordSave(app)
      XCTAssertFalse(submit.isEnabled)
      if background {
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
      } else {
        app.buttons["cancelPIN"].tap()
      }
      XCTAssertTrue(app.secureTextFields["parentPIN"].waitForExistence(timeout: 7))
      let forgot = app.buttons["forgotPIN"]
      XCTAssertTrue(forgot.wait(for: \.isEnabled, toEqual: true, timeout: 5))
      XCTAssertTrue(forgot.wait(for: \.isHittable, toEqual: true, timeout: 5))
      forgot.tap()
      XCTAssertTrue(email.waitForExistence(timeout: 4))
      if background { sleep(9) }
      XCTAssertFalse(submit.isEnabled)
      XCTAssertFalse(app.secureTextFields["editPIN"].exists)
      XCTAssertFalse(app.buttons["work-test/item"].exists || app.buttons["zone-bl"].exists)
      app.buttons["cancelPIN"].tap()
    }
    unlockFixture(app)
    chooseZone(app)
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 8))
    logoutFromCatalog(app)
  }

  @MainActor
  func testParentRecovery() throws { try parentRecovery(interrupt: false) }

  @MainActor
  func testParentExpiry() throws { try parentRecovery(interrupt: true) }

  @MainActor
  private func parentRecovery(interrupt: Bool) throws {
    let app = try launchFixture(arguments: ["-emailOnlyFixture"])
    let item = app.buttons["work-test/item"]
    let error = app.staticTexts["editError"]
    func enter(_ code: String, editing: Bool = true) {
      let field = app.secureTextFields[editing ? "editPIN" : "parentPIN"]
      XCTAssertTrue(field.waitForExistence(timeout: 8))
      XCTAssertFalse(item.exists)
      field.tap()
      field.typeText(code)
      app.buttons[editing ? "submitEditPIN" : "confirmPIN"].tap()
    }
    func recover(_ email: String, _ password: String) {
      app.buttons["forgotPIN"].tap()
      let address = app.textFields["parentEmail"]
      address.tap()
      address.typeText(email)
      let secret = app.secureTextFields["parentPassword"]
      secret.tap()
      secret.typeText(password)
      app.buttons["submitEditPIN"].tap()
      declineFixturePasswordSave(app)
    }
    app.textFields["email"].tap()
    app.textFields["email"].typeText("bl@example.test")
    login(app, protected: true)
    app.buttons["lockLibrary"].tap()
    openZone(app)
    if interrupt {
      let password = app.secureTextFields["parentPassword"]
      let address = app.textFields["parentEmail"]
      let editing = app.secureTextFields["editPIN"]
      enum Interruption { case switcher, background, expiry }
      for interruption in [Interruption.switcher, .background, .expiry] {
        XCTAssertTrue(app.buttons["forgotPIN"].waitForExistence(timeout: 6))
        let start = ContinuousClock.now
        recover("bl@example.test", "123456")
        XCTAssertTrue(app.staticTexts["设置新 PIN"].waitForExistence(timeout: 6))
        let approved = ContinuousClock.now
        enter("401625")
        XCTAssertTrue(app.staticTexts["再次输入新 PIN"].waitForExistence(timeout: 4))
        if interruption != .expiry {
          if interruption == .switcher {
            returnFromSwitcher(app, privateContent: true)
          } else {
            XCUIDevice.shared.press(.home)
            sleep(2)
            app.activate()
          }
          XCTAssertTrue(app.secureTextFields["parentPIN"].waitForExistence(timeout: 8))
          XCTAssertFalse(editing.exists || address.exists || password.exists)
          XCTAssertFalse(item.exists || app.buttons["confirmPIN"].isEnabled)
          XCTAssertFalse(app.buttons["zone-bl"].exists || app.staticTexts["pinChanged"].exists)
          app.buttons["forgotPIN"].tap()
          XCTAssertTrue(password.waitForExistence(timeout: 4))
          XCTAssertFalse(app.buttons["submitEditPIN"].isEnabled)
          XCTAssertFalse((address.value as? String ?? "").contains("bl@"))
          app.buttons["cancelPIN"].tap()
        } else {
          XCTAssertTrue(error.waitForExistence(timeout: 95))
          XCTAssertTrue(error.label.contains("验证已过期"), error.label)
          XCTAssertGreaterThanOrEqual(start.duration(to: .now), .seconds(90))
          XCTAssertLessThan(approved.duration(to: .now), .seconds(95))
          XCTAssertTrue(address.exists && password.exists)
          XCTAssertFalse(editing.exists)
          XCTAssertFalse(app.buttons["submitEditPIN"].isEnabled)
          XCTAssertFalse(item.exists)
          app.buttons["cancelPIN"].tap()
        }
      }
      enter("401625", editing: false)
      XCTAssertTrue(app.staticTexts["pinError"].waitForExistence(timeout: 4))
      enter("593817", editing: false)
      chooseZone(app)
      XCTAssertTrue(item.waitForExistence(timeout: 8))
      logoutFromCatalog(app)
      return
    }
    XCTAssertTrue(app.buttons["changePIN"].waitForExistence(timeout: 5))
    app.buttons["changePIN"].tap()
    enter("503816")
    XCTAssertTrue(error.waitForExistence(timeout: 5))
    enter("593817")
    XCTAssertTrue(app.staticTexts["设置新 PIN"].waitForExistence(timeout: 5))
    enter("702961")
    enter("702962")
    XCTAssertTrue(error.waitForExistence(timeout: 5))
    app.buttons["cancelPIN"].tap()
    app.buttons["changePIN"].tap()
    enter("593817")
    XCTAssertTrue(app.staticTexts["设置新 PIN"].waitForExistence(timeout: 5))
    enter("702961")
    enter("702961")
    XCTAssertTrue(app.staticTexts["pinChanged"].waitForExistence(timeout: 5))
    enter("593817", editing: false)
    XCTAssertTrue(app.staticTexts["pinError"].waitForExistence(timeout: 5))
    recover("bl@example.test", "123456")
    XCTAssertTrue(error.waitForExistence(timeout: 6))
    XCTAssertTrue(error.label.contains("无法确认邮箱账号"), error.label)
    XCTAssertFalse(app.secureTextFields["editPIN"].exists || item.exists)
    XCTAssertFalse(app.buttons["submitEditPIN"].isEnabled)
    app.buttons["cancelPIN"].tap()
    recover("bl@example.test", "invalid-test")
    XCTAssertTrue(error.waitForExistence(timeout: 6))
    XCTAssertTrue(error.label.contains("密码不正确"), error.label)
    app.buttons["cancelPIN"].tap()
    recover("mixed@example.test", "123456")
    XCTAssertTrue(error.waitForExistence(timeout: 6))
    XCTAssertTrue(error.label.contains("设置家长锁时"), error.label)
    app.buttons["cancelPIN"].tap()
    recover("bl@example.test", "123456")
    let wait = app.staticTexts["recoveryWait"]
    let retry = app.buttons["submitEditPIN"]
    XCTAssertTrue(wait.waitForExistence(timeout: 4))
    XCTAssertFalse(retry.isEnabled)
    XCTAssertEqual(app.textFields["parentEmail"].value as? String, "bl@example.test")
    let password = app.secureTextFields["parentPassword"]
    password.tap()
    password.typeText("\n")
    XCTAssertTrue(wait.exists)
    XCTAssertFalse(retry.isEnabled)
    XCTAssertTrue(wait.waitForNonExistence(timeout: 12))
    XCTAssertTrue(retry.isEnabled)
    retry.tap()
    XCTAssertTrue(app.staticTexts["设置新 PIN"].waitForExistence(timeout: 6))
    enter("401625")
    enter("401625")
    XCTAssertTrue(app.staticTexts["pinChanged"].waitForExistence(timeout: 5))
    app.terminate()
    app.launch()
    openZone(app)
    enter("702961", editing: false)
    XCTAssertTrue(app.staticTexts["pinError"].waitForExistence(timeout: 5))
    enter("401625", editing: false)
    chooseZone(app)
    XCTAssertTrue(item.waitForExistence(timeout: 8))
    XCTAssertTrue(app.buttons["lockLibrary"].exists)
    logoutFromCatalog(app)
  }

  @MainActor
  func testParentCooldown() throws {
    let app = try launchFixture()
    let field = app.secureTextFields["parentPIN"]
    let item = app.buttons["work-test/item"]
    let error = app.staticTexts["pinError"]
    func reject(_ pin: String, _ text: String) {
      XCTAssertTrue(field.waitForExistence(timeout: 8))
      XCTAssertFalse(item.exists)
      field.tap()
      field.typeText(pin)
      app.buttons["confirmPIN"].tap()
      XCTAssertTrue(error.waitForExistence(timeout: 5))
      XCTAssertTrue(error.label.contains(text), error.label)
      XCTAssertFalse(item.exists)
    }
    app.buttons["邮箱"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("mixed@example.test")
    login(app, protected: true)
    app.buttons["lockLibrary"].tap()
    openZone(app)
    for _ in 0..<4 { reject("593816", "不正确") }
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
    app.buttons["邮箱"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("adult@example.test")
    app.secureTextFields["secret"].tap()
    app.secureTextFields["secret"].typeText("123456")
    app.buttons["login"].tap()
    declineFixturePasswordSave(app)
    openZone(app)
    let countdown = app.staticTexts["pinCountdown"]
    func remaining() throws -> Int {
      XCTAssertTrue(countdown.waitForExistence(timeout: 5))
      XCTAssertFalse(field.isEnabled || app.buttons["confirmPIN"].isEnabled || app.buttons["changePIN"].isEnabled)
      XCTAssertTrue(app.buttons["forgotPIN"].isEnabled && app.buttons["cancelZone"].isEnabled)
      XCTAssertFalse(item.exists)
      return try XCTUnwrap(Int(countdown.label.filter(\.isNumber)))
    }
    XCTAssertTrue(field.waitForExistence(timeout: 6))
    field.tap()
    if UIDevice.current.userInterfaceIdiom == .pad {
      field.typeText("59381")
      field.typeKey("\n", modifierFlags: [])
      XCTAssertFalse(error.exists || countdown.exists || app.buttons["confirmPIN"].isEnabled)
      field.tap()
      field.typeText("593816")
      field.typeKey("\n", modifierFlags: [])
    } else {
      field.typeText("593816")
      app.buttons["confirmPIN"].tap()
    }
    let initial = try remaining()
    XCTAssertTrue((26...30).contains(initial))
    app.typeKey(.return, modifierFlags: [])
    XCTAssertTrue(countdown.exists)
    XCTAssertFalse(app.buttons["zone-adult"].exists)
    sleep(2)
    let before = try remaining()
    XCTAssertLessThan(before, initial)
    app.terminate()
    app.launch()
    openZone(app)
    let restored = try remaining()
    XCTAssertLessThan(restored, before)
    app.buttons["forgotPIN"].tap()
    XCTAssertTrue(app.textFields["parentEmail"].waitForExistence(timeout: 5))
    app.buttons["cancelPIN"].tap()
    XCTAssertTrue(countdown.waitForExistence(timeout: 3))
    XCTAssertTrue(countdown.waitForNonExistence(timeout: TimeInterval(restored + 3)))
    XCTAssertTrue(field.isEnabled && app.buttons["changePIN"].isEnabled)
    print("PIN seconds initial, before restart, restored", initial, before, restored)
    if UIDevice.current.userInterfaceIdiom == .pad {
      field.tap()
      field.typeText("593817")
      field.typeKey("\n", modifierFlags: [])
    } else { unlockFixture(app) }
    chooseZone(app, "adult")
    XCTAssertTrue(item.waitForExistence(timeout: 8))
    app.buttons["lockLibrary"].tap()
    openZone(app)
    reject("593816", "不正确")
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testPrivateSearchSwitcher() throws {
    XCUIDevice.shared.orientation = .portrait
    let app = try launchFixture(arguments: ["-emailOnlyFixture"])
    checkEmailOnly(app)
    app.textFields["email"].tap()
    app.textFields["email"].typeText("mixed@example.test")
    login(app, protected: true)
    let field = app.secureTextFields["parentPIN"]
    let query = app.textFields["onlineQuery"]
    let recentRow = app.buttons.matching(identifier: "repeatSearch").firstMatch
    let deleteRow = app.buttons.matching(identifier: "forgetSearch").firstMatch
    XCTAssertTrue(query.waitForExistence(timeout: 6))
    query.tap()
    query.typeText("hidden\n")
    let hit = app.buttons["work-private-hit"]
    XCTAssertTrue(hit.waitForExistence(timeout: 8))
    app.buttons["clearQuery"].tap()
    XCTAssertTrue(app.buttons["recentSearches"].waitForExistence(timeout: 4))
    query.tap()
    query.typeText("hidden")
    XCTAssertTrue(hit.waitForExistence(timeout: 8))
    let leaked = app.descendants(matching: .any).matching(NSPredicate(
      format: "label MATCHES %@ OR value MATCHES %@", ".*(专区匹配|受限片名|专区导演).*", ".*(专区匹配|受限片名|专区导演).*")).firstMatch
    XCTAssertTrue(leaked.exists)
    returnFromSwitcher(app, privateContent: true)
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    XCTAssertFalse(leaked.exists || query.exists || hit.exists || app.buttons["recentSearches"].exists)
    XCTAssertFalse(app.buttons["zone-bl"].exists || app.buttons["zone-adult"].exists)
    app.buttons["cancelZone"].tap()
    XCTAssertTrue(app.buttons["openZone"].waitForExistence(timeout: 8))
    XCTAssertFalse(hit.exists || app.buttons["recentSearches"].exists || app.buttons["clearQuery"].exists)
    XCTAssertFalse(app.buttons["resume-demo/first"].exists || app.buttons["lockLibrary"].exists)
    XCTAssertNotEqual(query.value as? String, "hidden")
    let playing = app.buttons["tab-playing"]
    XCTAssertEqual(playing.value as? String, "当前没有播放中的影片")
    playing.tap()
    XCTAssertTrue(app.buttons["findMovie"].waitForExistence(timeout: 5))
    XCTAssertFalse(hit.exists || app.buttons["recentSearches"].exists || app.buttons["miniToggle"].exists)
    for tab in ["search", "discover", "home"] {
      app.buttons["tab-" + tab].tap()
      XCTAssertTrue(query.waitForExistence(timeout: 5))
      XCTAssertNotEqual(query.value as? String, "hidden")
      XCTAssertFalse(leaked.exists || recentRow.exists || deleteRow.exists)
      XCTAssertFalse(hit.exists || app.buttons["recentSearches"].exists || app.buttons["clearQuery"].exists)
    }
    // Repeat the private query against a public response containing only restricted items.
    app.buttons["tab-search"].tap()
    query.tap()
    query.typeText("hidden\n")
    XCTAssertTrue(app.staticTexts["没有找到影片"].waitForExistence(timeout: 8))
    XCTAssertFalse(hit.exists || app.buttons["work-adult-hit"].exists)
    XCTAssertFalse(leaked.exists)
    app.buttons["clearQuery"].tap()
    XCTAssertTrue(app.staticTexts["搜索影片"].waitForExistence(timeout: 4))
    XCTAssertFalse(recentRow.exists || deleteRow.exists || app.buttons["recentSearches"].exists)
    for tab in ["discover", "home"] {
      app.buttons["tab-" + tab].tap()
      XCTAssertTrue(query.waitForExistence(timeout: 5))
      XCTAssertFalse(leaked.exists || app.buttons["recentSearches"].exists || app.buttons["miniUndoRewind"].exists)
    }
    openZone(app)
    XCTAssertTrue(field.waitForExistence(timeout: 4))
    field.tap()
    field.typeText("593")
    let partial = try XCTUnwrap(field.value as? String)
    XCTAssertEqual(partial.count, 3)
    returnFromSwitcher(app, privateContent: true)
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertNotEqual(field.value as? String, partial)
    XCTAssertFalse(app.buttons["confirmPIN"].isEnabled)
    XCTAssertFalse(hit.exists || app.buttons["zone-bl"].exists)
    unlockFixture(app)
    chooseZone(app)
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 6))
    XCTAssertNotEqual(query.value as? String, "hidden")
    XCTAssertFalse(hit.exists || app.buttons["recentSearches"].exists || app.buttons["clearQuery"].exists)
    app.buttons["work-test/item"].tap()
    let menu = app.buttons["searchCredits"]
    XCTAssertTrue(menu.waitForExistence(timeout: 6))
    menu.tap()
    app.buttons["专区导演"].firstMatch.tap()
    XCTAssertTrue(hit.waitForExistence(timeout: 6))
    XCTAssertFalse(app.buttons["work-adult-hit"].exists)
    XCTAssertEqual(query.value as? String, "专区导演")
    app.buttons["lockCreditSearch"].tap()
    XCTAssertTrue(app.buttons["openZone"].waitForExistence(timeout: 6))
    app.buttons["tab-search"].tap()
    XCTAssertTrue(query.waitForExistence(timeout: 5))
    XCTAssertNotEqual(query.value as? String, "专区导演")
    XCTAssertFalse(leaked.exists || hit.exists || menu.exists || app.buttons["recentSearches"].exists)
    app.buttons["tab-home"].tap()
    openZone(app)
    XCTAssertTrue(field.waitForExistence(timeout: 4))
    app.buttons["cancelZone"].tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testParentGate() throws {
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    if tablet { XCUIDevice.shared.orientation = .portrait }
    let app = try launchFixture(arguments: ["-emailOnlyFixture"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("mixed@example.test")
    let secret = app.secureTextFields["secret"]
    secret.tap()
    secret.typeText("123456")
    app.buttons["login"].tap()
    declineFixturePasswordSave(app)
    let field = app.secureTextFields["parentPIN"]
    let item = app.buttons["work-test/item"]
    func enter(_ digits: String) {
      XCTAssertTrue(field.waitForExistence(timeout: 8))
      XCTAssertFalse(item.exists)
      XCTAssertFalse(app.textFields["onlineQuery"].exists)
      field.tap()
      field.typeText(digits)
      app.buttons["confirmPIN"].tap()
    }
    func checkMalformedGroups() {
      for key in ["blankGroup", "nullGroup", "invalidGroup", "scalarGroup", "blankPrivate"] {
        XCTAssertFalse(app.buttons["work-\(key)"].exists, key)
      }
    }
    let ordinary = app.buttons["work-ordinary"]
    XCTAssertTrue(app.buttons["channel-extras"].waitForExistence(timeout: 8))
    XCTAssertFalse(field.exists)
    if tablet {
      XCUIDevice.shared.orientation = .landscapeLeft
      XCTAssertGreaterThan(app.frame.width, app.frame.height)
    }
    app.buttons["channel-extras"].tap()
    XCTAssertTrue(ordinary.waitForExistence(timeout: 6))
    checkMalformedGroups()
    XCTAssertFalse(item.exists)
    XCTAssertFalse(app.buttons["work-privateAdult"].exists)
    let query = app.textFields["onlineQuery"]
    query.tap()
    query.typeText("lake\n")
    XCTAssertTrue(app.buttons["work-ordinarySearch"].waitForExistence(timeout: 6))
    checkMalformedGroups()
    XCTAssertFalse(item.exists || app.buttons["work-privateAdult"].exists)
    if tablet {
      XCUIDevice.shared.orientation = .portrait
      XCTAssertLessThan(app.frame.width, app.frame.height)
      XCTAssertTrue(app.buttons["work-ordinarySearch"].waitForExistence(timeout: 6))
      checkMalformedGroups()
      XCTAssertFalse(item.exists || app.buttons["work-privateAdult"].exists)
    }
    app.buttons["clearQuery"].tap()
    let history = app.buttons["recentSearches"]
    XCTAssertTrue(history.waitForExistence(timeout: 4))
    app.buttons["tab-search"].tap()
    XCTAssertTrue(query.waitForExistence(timeout: 5))
    query.tap()
    query.typeText("d")
    app.buttons["tab-home"].tap()
    openZone(app)
    XCTAssertFalse(app.buttons["tab-search"].exists)
    app.buttons["cancelZone"].tap()
    openZone(app)
    enter("593817")
    enter("593816")
    XCTAssertTrue(app.staticTexts["pinError"].waitForExistence(timeout: 3))
    enter("593817")
    enter("593817")
    // The unlocked picker itself reveals private memberships before a title is opened.
    XCTAssertTrue(app.buttons["zone-bl"].waitForExistence(timeout: 6))
    XCTAssertTrue(app.buttons["zone-adult"].exists)
    returnFromSwitcher(app, privateContent: true)
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["zone-bl"].exists || app.buttons["zone-adult"].exists)
    XCTAssertFalse(app.buttons["confirmPIN"].isEnabled)
    for name in ["BL 短剧", "成人专区"] {
      let visible = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", name, name)
      XCTAssertFalse(app.descendants(matching: .any).matching(visible).firstMatch.exists)
    }
    enter("593817")
    chooseZone(app)
    XCTAssertTrue(item.waitForExistence(timeout: 8))
    checkMalformedGroups()
    XCTAssertFalse(history.exists)
    query.tap()
    query.typeText("nothing\n")
    XCTAssertTrue(app.staticTexts["没有找到影片"].waitForExistence(timeout: 6))
    XCTAssertFalse(ordinary.exists || app.buttons["expandSearch"].exists)
    app.buttons["clearQuery"].tap()
    XCTAssertTrue(item.waitForExistence(timeout: 6))
    query.tap()
    query.typeText("hidden\n")
    XCTAssertTrue(app.buttons["work-private-hit"].waitForExistence(timeout: 6))
    XCTAssertFalse(ordinary.exists || app.buttons["searchLibrary"].exists || app.buttons["searchAll"].exists)
    app.buttons["clearQuery"].tap()
    XCTAssertTrue(history.waitForExistence(timeout: 4))
    XCTAssertFalse(app.buttons["tab-playing"].exists)
    app.buttons["lockLibrary"].tap()
    app.buttons["tab-search"].tap()
    XCTAssertTrue(query.waitForExistence(timeout: 5))
    XCTAssertNotEqual(query.value as? String, "d")
    XCTAssertFalse(item.exists)
    app.buttons["tab-home"].tap()
    openZone(app)
    enter("593816")
    XCTAssertTrue(app.staticTexts["pinError"].waitForExistence(timeout: 3))
    enter("593817")
    chooseZone(app)
    XCTAssertTrue(item.waitForExistence(timeout: 8))
    XCTAssertFalse(history.exists)
    XCTAssertFalse(ordinary.exists)
    XCTAssertFalse(app.buttons["work-privateAdult"].exists)
    item.tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 6))
    app.buttons["stream"].tap()
    XCTAssertTrue(app.staticTexts["currentShortEpisode"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["elapsed"].exists)
    func assertPrivateControls(_ mode: String) {
      XCTAssertTrue(app.buttons["exitPrivatePlayback"].exists, mode)
      XCTAssertTrue(app.buttons["lockPlayback"].exists, mode)
      XCTAssertTrue(app.buttons["videoFit"].exists, mode)
      XCTAssertFalse(app.buttons["pictureInPicture"].exists, mode)
      XCTAssertFalse(app.buttons["minimizeStream"].exists, mode)
      XCTAssertFalse(app.buttons["tab-playing"].exists, mode)
      XCTAssertFalse(app.descendants(matching: .any)["videoRoutePicker"].exists, mode)
    }
    assertPrivateControls("fullscreen")
    if tablet {
      let rotate = app.buttons["rotateVideo"]
      rotate.tap()
      XCTAssertTrue(rotate.wait(for: \.label, toEqual: "切到竖屏", timeout: 3))
      assertPrivateControls("rotated")
      let screen = app.buttons["videoFullscreen"]
      screen.tap()
      XCTAssertTrue(screen.wait(for: \.label, toEqual: "进入全屏", timeout: 3))
      XCTAssertTrue(rotate.waitForNonExistence(timeout: 3))
      assertPrivateControls("windowed")
    }
    sleep(4)
    if ProcessInfo.processInfo.environment["WWP_LOCK_FROM_PLAYER"] == "1" {
      let exit = app.buttons["exitPrivatePlayback"]
      if !exit.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap() }
      XCTAssertTrue(exit.waitForExistence(timeout: 3))
      exit.tap()
      XCTAssertTrue(app.buttons["openZone"].waitForExistence(timeout: 8))
      XCTAssertFalse(item.exists || app.buttons["resume-demo/first"].exists)
      openZone(app)
    } else {
      XCUIDevice.shared.press(.home)
      sleep(2)
      app.activate()
    }
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    XCTAssertFalse(app.staticTexts["currentShortEpisode"].exists)
    XCTAssertFalse(app.buttons["stream"].exists)
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["openZone"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["resume-demo/first"].exists)
    openZone(app)
    enter("593817")
    chooseZone(app, "adult")
    XCTAssertTrue(app.buttons["work-privateAdult"].waitForExistence(timeout: 8))
    XCTAssertFalse(item.exists || ordinary.exists)
    let saved = app.buttons["resume-demo/first"]
    XCTAssertFalse(saved.waitForExistence(timeout: 2))
    app.buttons["lockLibrary"].tap()
    XCTAssertTrue(app.buttons["openZone"].waitForExistence(timeout: 6))
    XCTAssertFalse(app.buttons["work-privateAdult"].exists || saved.exists)
    openZone(app)
    enter("593817")
    chooseZone(app)
    XCTAssertTrue(app.buttons["work-other"].waitForExistence(timeout: 6))
    XCTAssertTrue(saved.waitForExistence(timeout: 6))
    XCTAssertFalse(item.exists || app.buttons["work-privateAdult"].exists)
    let all = app.buttons["allResume"]
    let row = app.buttons["history-demo/first"]
    let quick = app.buttons["quickResume-demo/first"]
    XCTAssertTrue(all.waitForExistence(timeout: 4))
    all.tap()
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    returnFromSwitcher(app, privateContent: true)
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    XCTAssertFalse(row.exists || saved.exists || quick.exists || all.exists)
    app.buttons["cancelZone"].tap()
    XCTAssertTrue(app.buttons["openZone"].waitForExistence(timeout: 6))
    XCTAssertFalse(row.exists || saved.exists || quick.exists || all.exists)
    openZone(app)
    enter("593817")
    chooseZone(app)
    XCTAssertTrue(saved.waitForExistence(timeout: 8))
    all.tap()
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(saved.waitForExistence(timeout: 5))
    logoutFromCatalog(app)
  }

  @MainActor
  func testBLShorts() throws {
    let app = try launchFixture()
    app.buttons["邮箱"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("bl@example.test")
    login(app, protected: true)
    XCTAssertTrue(app.buttons["lockLibrary"].exists)
    XCTAssertTrue(app.buttons["work-test/item"].label.contains("BL 短剧"))
    func verifyMembershipChange(_ resume: XCUIElement) {
      let historyLabel = resume.label
      app.terminate()
      app.launch()
      XCTAssertTrue(app.buttons["work-ordinary"].waitForExistence(timeout: 10))
      XCTAssertFalse(app.buttons["channel-extras"].exists)
      XCTAssertFalse(resume.exists)
      XCTAssertFalse(app.buttons["resume-demo/first"].exists)
      app.terminate()
      app.launch()
      openZone(app)
      unlockFixture(app)
      chooseZone(app)
      XCTAssertTrue(resume.waitForExistence(timeout: 10))
      XCTAssertTrue(app.buttons["lockLibrary"].exists)
      XCTAssertEqual(resume.label, historyLabel)
      XCTAssertFalse(app.buttons["login"].exists)
    }
    let query = app.textFields["onlineQuery"]
    query.tap()
    query.typeText("lake\n")
    let item = app.buttons["work-test/item"]
    XCTAssertTrue(item.waitForExistence(timeout: 6))
    item.tap()
    let play = app.buttons["stream"]
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    let picker = app.buttons["allShortEpisodes"]
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    XCTAssertTrue(picker.label.contains("4 集"), picker.label)
    XCTAssertFalse(app.buttons["versions"].exists)
    XCTAssertFalse(app.buttons["previousShort"].isEnabled)
    XCTAssertTrue(app.buttons["nextShort"].label.contains("第 26 集"))
    play.tap()
    let firstEpisode = app.staticTexts["currentShortEpisode"]
    XCTAssertTrue(firstEpisode.waitForExistence(timeout: 10))
    XCTAssertEqual(firstEpisode.label, "第 1 集")
    XCTAssertFalse(app.buttons["streamPrevious"].exists)
    sleep(3)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    app.buttons["clearQuery"].tap()
    let firstCard = app.buttons["resume-demo/first"]
    XCTAssertTrue(firstCard.waitForExistence(timeout: 5))
    verifyMembershipChange(firstCard)
    query.tap()
    query.typeText("lake\n")
    XCTAssertTrue(item.waitForExistence(timeout: 6))
    item.tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    picker.tap()
    let filter = app.textFields["shortEpisodeQuery"]
    XCTAssertTrue(filter.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["shortEpisode-demo/first#1"].exists)
    XCTAssertFalse(app.buttons["shortEpisode-demo/episode#28"].exists)
    filter.tap()
    filter.typeText("27")
    let target = app.buttons["shortEpisode-demo/episode#27"]
    XCTAssertTrue(target.label.contains("湖心"), target.label)
    XCTAssertFalse(app.buttons["shortEpisode-demo/episode#26"].exists)
    target.tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["captureFrame"].exists)
    sleep(3)
    XCTAssertTrue(elapsed.label >= "00:12" && elapsed.label < "00:20", elapsed.label)
    for (key, number, video) in [("episode", 26, "第二段"), ("first", 1, "第一段"), ("episode", 27, "第二段")] {
      let menu = app.buttons["streamEpisodes"]
      XCTAssertGreaterThanOrEqual(menu.frame.width, 43.9)
      XCTAssertGreaterThanOrEqual(menu.frame.height, 43.9)
      menu.tap()
      let active = app.buttons[number == 27 ? "shortEpisode-demo/first#1" : "shortEpisode-demo/episode#27"]
      XCTAssertTrue(active.waitForExistence(timeout: 5))
      XCTAssertTrue(active.isSelected && active.isHittable, active.label)
      XCTAssertTrue(active.label.contains("正在播放"), active.label)
      let row = app.buttons["shortEpisode-demo/\(key)#\(number)"]
      XCTAssertTrue(row.waitForExistence(timeout: 5))
      row.tap()
      XCTAssertTrue(row.waitForNonExistence(timeout: 5))
      let positioned = NSPredicate(format: "value == %@ AND label >= %@ AND label < %@", video,
        number == 27 ? "00:12" : "00:01", number == 27 ? "00:19" : "00:07")
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: positioned, object: elapsed)],
        timeout: 12), .completed)
      XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 \(number) 集")
      if number == 26 {
        app.buttons["streamNext"].tap()
        let advanced = NSPredicate(format: "value == %@ AND label >= %@ AND label < %@", "第二段", "00:11", "00:18")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: advanced, object: elapsed)],
          timeout: 6), .completed)
        XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 27 集")
        app.buttons["streamPrevious"].tap()
        let earlier = NSPredicate(format: "value == %@ AND label < %@", "第二段", "00:05")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: earlier, object: elapsed)],
          timeout: 6), .completed)
        XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 26 集")
        app.buttons["streamNext"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: advanced, object: elapsed)],
          timeout: 6), .completed)
      }
    }
    let progressed = NSPredicate(format: "label >= %@ AND label < %@", "00:16", "00:20")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: progressed, object: elapsed)],
      timeout: 8), .completed)
    let saved = try XCTUnwrap(Int(elapsed.label.suffix(2)))
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    XCTAssertTrue(play.label.hasPrefix("继续观看 · 00:0"), play.label)
    XCTAssertTrue(app.buttons["previousShort"].label.contains("第 26 集"))
    XCTAssertTrue(app.buttons["nextShort"].label.contains("第 29 集"))
    app.navigationBars.buttons.firstMatch.tap()
    app.buttons["clearQuery"].tap()
    let resume = app.buttons["resume-demo/episode"]
    XCTAssertTrue(resume.waitForExistence(timeout: 6))
    XCTAssertTrue(resume.label.contains("第 27 集 · 湖心"), resume.label)
    verifyMembershipChange(resume)
    resume.tap()
    let last = app.staticTexts["lastShortEpisode"]
    XCTAssertTrue(last.waitForExistence(timeout: 6))
    XCTAssertEqual(last.label, "上次看到 · 第 27 集 · 湖心")
    XCTAssertTrue(app.buttons["previousShort"].label.contains("第 26 集"))
    XCTAssertTrue(app.buttons["nextShort"].label.contains("第 29 集"))
    let relative = try XCTUnwrap(Int(play.label.suffix(2)))
    XCTAssertEqual(Double(relative), Double(saved) - 11.5, accuracy: 1.5)
    let display = String(format: "00:%02d", relative)
    XCTAssertEqual(app.staticTexts["savedPlaybackTime"].label, "本集已看 " + display + " / 00:11")
    picker.tap()
    XCTAssertTrue(target.waitForExistence(timeout: 5))
    XCTAssertTrue(target.isSelected && target.isHittable, target.label)
    XCTAssertTrue(target.label.contains("上次看到"), target.label)
    XCTAssertTrue(target.label.contains(display), target.label)
    XCTAssertFalse(app.buttons["shortEpisode-demo/episode#26"].isSelected)
    target.tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 10))
    sleep(2)
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 27 集")
    let resumed = try XCTUnwrap(Int(elapsed.label.suffix(2)))
    XCTAssertGreaterThanOrEqual(resumed, saved)
    XCTAssertLessThanOrEqual(resumed, saved + 5)
    print("Short drama resume: saved=\(saved), playing=\(resumed)")
    app.buttons["streamNext"].tap()
    let finalPart = NSPredicate(format: "value == %@ AND label < %@", "尾声", "00:06")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: finalPart, object: elapsed)],
      timeout: 12), .completed)
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 29 集")
    XCTAssertFalse(app.buttons["streamNext"].exists)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["nextShort"].isEnabled)
    let previous = app.buttons["previousShort"]
    XCTAssertTrue(previous.label.contains("第 27 集"))
    previous.tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["currentShortEpisode"].waitForExistence(timeout: 5))
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 27 集")
    let later = NSPredicate(format: "label >= %@ AND label < %@", "00:16", "00:20")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: later, object: elapsed)],
      timeout: 9), .completed)
    app.buttons["closeStream"].tap()
    let replay = app.buttons["replayShort"]
    XCTAssertTrue(replay.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["restartStream"].exists)
    replay.tap()
    let beginning = NSPredicate(format: "value == %@ AND label >= %@ AND label < %@", "第二段", "00:11", "00:15")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: beginning, object: elapsed)],
      timeout: 10), .completed)
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 27 集")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    app.buttons["automaticNext"].tap()
    picker.tap()
    let firstPart = app.buttons["shortEpisode-demo/first#1"]
    XCTAssertTrue(firstPart.waitForExistence(timeout: 5))
    firstPart.tap()
    let firstPlaying = NSPredicate(format: "value == %@", "第一段")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: firstPlaying, object: elapsed)],
      timeout: 10), .completed)
    chooseSpeed(app, "1.5×")
    let autoPlaying = NSPredicate(format: "value == %@ AND label >= %@ AND label < %@", "第二段", "00:01", "00:08")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: autoPlaying, object: elapsed)],
      timeout: 35), .completed)
    XCTAssertEqual(app.staticTexts["currentShortEpisode"].label, "第 26 集")
    expectSpeed(app, "1.5×")
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    app.buttons["通行码"].tap()
    let code = app.secureTextFields["secret"]
    code.tap()
    code.typeText("123456")
    app.buttons["login"].tap()
    XCTAssertTrue(app.buttons["work-ordinary"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["work-test/item"].exists)
    XCTAssertFalse(app.buttons["openZone"].exists)
    XCTAssertFalse(app.buttons["channel-extras"].exists)
    XCTAssertFalse(resume.exists || firstCard.exists)
    logoutFromCatalog(app)
  }

  @MainActor
  func testRenewedLogin() throws {
    let app = try launchFixture(arguments: ["-emailOnlyFixture"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    let work = app.buttons["work-test/item"]
    XCTAssertTrue(work.waitForExistence(timeout: 8))
    app.buttons["tab-profile"].tap()
    app.buttons["refreshMemberAccess"].tap()
    XCTAssertTrue(app.staticTexts["memberAccessNotice"].waitForExistence(timeout: 5))
    app.terminate()
    // The original 15-second cookie has expired. Only the refreshed one should work.
    sleep(16)
    app.launch()
    XCTAssertTrue(work.waitForExistence(timeout: 8))
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testCancelRestore() throws {
    let app = try launchFixture()
    login(app)
    let work = app.buttons["work-test/item"]
    XCTAssertTrue(work.waitForExistence(timeout: 8))
    app.terminate()
    app.launch()
    let cancel = app.buttons["cancelRestore"]
    XCTAssertTrue(cancel.waitForExistence(timeout: 5))
    XCTAssertFalse(app.secureTextFields["secret"].exists)
    XCTAssertFalse(app.textFields["email"].exists)
    XCTAssertFalse(app.buttons["login"].exists)
    let initialButton = cancel.frame
    let waiting = app.staticTexts["restoreWaiting"]
    XCTAssertTrue(waiting.waitForExistence(timeout: 8))
    let first = waiting.label
    sleep(2)
    XCTAssertNotEqual(waiting.label, first)
    XCTAssertEqual(cancel.frame.midY, initialButton.midY, accuracy: 1)
    XCTAssertGreaterThanOrEqual(cancel.frame.height, 44)
    print("Restore wait", first, waiting.label)
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.lifetime = .keepAlways
    add(shot)
    cancel.tap()
    let retry = app.buttons["retryRestore"]
    XCTAssertTrue(retry.waitForExistence(timeout: 3))
    XCTAssertFalse(work.exists)
    let secret = app.secureTextFields["secret"]
    XCTAssertTrue(secret.exists)
    XCTAssertTrue(app.staticTexts["restoreHint"].exists)
    XCTAssertLessThan(retry.frame.maxY, secret.frame.minY)
    XCTAssertGreaterThanOrEqual(retry.frame.height, 44)
    XCTAssertTrue(retry.isHittable)
    retry.tap()
    XCTAssertTrue(cancel.waitForExistence(timeout: 2))
    XCTAssertFalse(waiting.exists)
    XCTAssertTrue(work.waitForExistence(timeout: 8))
    logoutFromCatalog(app)
  }

  @MainActor
  func testExpiredEmailRelogin() throws {
    let app = try launchEmailViewer()
    app.terminate()
    sleep(11)
    app.launch()
    let expired = app.staticTexts["上次登录已失效，请重新登录。"]
    XCTAssertTrue(expired.waitForExistence(timeout: 6))
    let email = app.textFields["email"]
    email.tap()
    email.typeText("viewer@example.test")
    XCTAssertTrue(expired.waitForNonExistence(timeout: 2))
    try submitVisiblePassword(app)
  }

  @MainActor
  func testSigningExpiry() throws {
    let hours = Int(ProcessInfo.processInfo.environment["WWP_EXPIRY_HOURS"] ?? "") ?? 71
    let deadline = Date.now.addingTimeInterval(Double(hours) * 3600)
    let app = try launchFixture(arguments: ["-emailOnlyFixture", "-fixtureSigningExpiry", String(deadline.timeIntervalSince1970)])
    func checkWarning() {
      let warning = app.staticTexts["signingWarning"]
      if hours > 72 {
        XCTAssertFalse(warning.exists)
      } else {
        XCTAssertTrue(warning.exists)
        XCTAssertTrue(warning.label.contains(hours > 0 ? "即将到期" : "已到期"), warning.label)
      }
    }
    app.buttons["playbackHelp"].tap()
    let expiry = app.staticTexts["signingExpiry"]
    for _ in 0..<10 {
      if expiry.exists && expiry.isHittable { break }
      app.swipeUp()
    }
    XCTAssertTrue(expiry.isHittable)
    let expected = deadline.formatted(date: .numeric, time: .shortened)
    XCTAssertTrue(expiry.label.contains(expected), expiry.label)
    checkWarning()
    XCTAssertTrue(app.staticTexts["appVersion"].exists)
    app.buttons["closePlaybackHelp"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    app.buttons["tab-profile"].tap()
    XCTAssertTrue(expiry.waitForExistence(timeout: 4))
    XCTAssertTrue(expiry.label.contains(expected), expiry.label)
    checkWarning()
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "Signing date"
    shot.lifetime = .keepAlways
    add(shot)
    app.buttons["profileLogout"].tap()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testLargeSwipeHelp() throws {
    let app = try launchFixture(arguments: ["-emailOnlyFixture", "-UIPreferredContentSizeCategoryName",
                                            "UICTContentSizeCategoryAccessibilityXXXL"])
    app.buttons["playbackHelp"].tap()
    let menu = app.buttons["swipeLimitMinutes"]
    let example = app.staticTexts["swipeMovieExample"]
    for _ in 0..<6 {
      if menu.exists && menu.isHittable && example.exists { break }
      app.swipeUp(velocity: .slow)
    }
    XCTAssertTrue(menu.isHittable)
    XCTAssertFalse(app.staticTexts["swipeExample"].exists)
    for (minutes, half) in [(10, "3 分钟 37 秒"), (20, "6 分钟 28 秒"), (36, "11 分钟 1 秒")] {
      selectSwipeLimit(minutes, in: app)
      XCTAssertTrue(example.waitForExistence(timeout: 3))
      print("Help preview", example.label)
      XCTAssertTrue(example.label.contains(half), example.label)
      XCTAssertTrue(example.label.hasSuffix("约跳 \(minutes) 分钟。"))
    }
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Swipe help"
    shot.lifetime = .keepAlways
    add(shot)
    app.buttons["closePlaybackHelp"].tap()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 4))
  }

  @MainActor
  func testLargeEmailLogin() throws {
    let app = try launchFixture(arguments: ["-emailOnlyFixture", "-UIPreferredContentSizeCategoryName",
                                            "UICTContentSizeCategoryAccessibilityXXXL"])
    let email = app.textFields["email"]
    email.tap()
    email.typeText("viewer@example.test")
    try submitVisiblePassword(app)
  }

  @MainActor
  private func submitVisiblePassword(_ app: XCUIApplication) throws {
    let password = app.secureTextFields["secret"]
    password.tap()
    password.typeText("123456")
    let submit = app.buttons["login"]
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "Login layout"
    shot.lifetime = .keepAlways
    add(shot)
    XCTAssertTrue(submit.isEnabled)
    XCTAssertTrue(submit.isHittable)
    if app.keyboards.firstMatch.exists {
      XCTAssertLessThanOrEqual(submit.frame.maxY, app.keyboards.firstMatch.frame.minY)
    }
    submit.tap()
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 6))
    declineFixturePasswordSave(app)
    logoutFromCatalog(app)
  }

  @MainActor
  func testLocalLoginExpiry() throws {
    continueAfterFailure = false
    let app = try launchFixture()
    login(app)
    app.terminate()
    sleep(11)
    let expired = app.staticTexts["上次登录已失效，请重新登录。"]
    for first in [true, false] {
      app.launch()
      XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
      XCTAssertFalse(app.buttons["retryRestore"].exists || app.buttons["work-test/item"].exists)
      if first { XCTAssertTrue(expired.waitForExistence(timeout: 3)) }
      else { XCTAssertFalse(expired.exists) }
      app.terminate()
    }
  }

  @MainActor
  func testLockedLoginRetry() throws {
    continueAfterFailure = false
    let app = try launchFixture()
    login(app)
    app.terminate()
    app.launchArguments.append("-simulateLockedLogin")
    app.launch()
    let retry = app.buttons["retryRestore"]
    XCTAssertTrue(retry.waitForExistence(timeout: 6))
    XCTAssertTrue(app.staticTexts["restoreHint"].label.contains("钥匙串"))
    let work = app.buttons["work-test/item"]
    XCTAssertFalse(work.exists)
    retry.tap()
    XCTAssertTrue(work.waitForExistence(timeout: 8))
    logoutFromCatalog(app)
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
    XCTAssertFalse(retry.exists || work.exists)
  }

  @MainActor
  func testRestoreDraft() throws {
    let app = try launchFixture(arguments: ["-emailOnlyFixture"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    app.terminate()
    app.launch()
    let retry = app.buttons["retryRestore"]
    let email = app.textFields["email"]
    let secret = app.secureTextFields["secret"]
    let manual = app.buttons["login"]
    XCTAssertTrue(retry.waitForExistence(timeout: 8))
    email.tap()
    email.typeText("draft@example.test")
    secret.tap()
    secret.typeText("fixture-only")
    XCTAssertTrue(manual.isEnabled)
    retry.tap()
    XCTAssertTrue(app.staticTexts["loginCooldown"].waitForExistence(timeout: 5))
    XCTAssertTrue(retry.wait(for: \.isHittable, toEqual: true, timeout: 8))
    XCTAssertFalse(app.sheets["保存密码？"].exists || app.alerts["保存密码？"].exists)
    XCTAssertEqual(email.value as? String, "draft@example.test")
    XCTAssertTrue(manual.isEnabled)
    retry.tap()
    let cancel = app.buttons["cancelRestore"]
    XCTAssertTrue(cancel.waitForExistence(timeout: 5))
    cancel.tap()
    XCTAssertTrue(retry.wait(for: \.isHittable, toEqual: true, timeout: 5))
    XCTAssertFalse(app.sheets["保存密码？"].exists || app.alerts["保存密码？"].exists)
    XCTAssertEqual(email.value as? String, "draft@example.test")
    XCTAssertTrue(manual.isEnabled)
    retry.tap()
    XCTAssertTrue(app.buttons["work-test/item"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.sheets["保存密码？"].exists || app.alerts["保存密码？"].exists)
    logoutFromCatalog(app)
    XCTAssertFalse(retry.exists)
    XCTAssertFalse(manual.isEnabled)
    XCTAssertNotEqual(email.value as? String, "draft@example.test")
    email.tap()
    email.typeText("another@example.test")
    XCTAssertFalse(manual.isEnabled)
  }

  @MainActor
  func testRestoreCooldown() throws {
    let app = try launchFixture(arguments: ["-emailOnlyFixture"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    let work = app.buttons["work-test/item"]
    XCTAssertTrue(work.waitForExistence(timeout: 8))
    app.terminate()
    app.launch()
    let countdown = app.staticTexts["loginCooldown"]
    let retry = app.buttons["retryRestore"]
    for status in [429, 503] {
      XCTAssertTrue(countdown.waitForExistence(timeout: 6))
      XCTAssertTrue(app.staticTexts["restoreHint"].exists)
      XCTAssertLessThan(countdown.frame.maxY, app.secureTextFields["secret"].frame.minY)
      if UIDevice.current.userInterfaceIdiom == .phone && status == 429 {
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertEqual(app.staticTexts.matching(identifier: "loginCooldown").count, 1)
        XCTAssertTrue(app.frame.contains(countdown.frame))
        XCTAssertTrue(countdown.label.contains("重试恢复登录"))
        XCTAssertFalse(retry.exists || app.buttons["login"].exists)
      }
      print("Restore cooldown", status, countdown.label)
      XCTAssertFalse(retry.exists)
      XCTAssertFalse(app.buttons["login"].exists)
      XCTAssertFalse(work.exists)
      let before = try XCTUnwrap(Int(countdown.label.prefix(while: { $0.isNumber })))
      app.terminate()
      app.launch()
      XCTAssertTrue(countdown.waitForExistence(timeout: 5))
      let remaining = try XCTUnwrap(Int(countdown.label.prefix(while: { $0.isNumber })))
      print("Cooldown after relaunch", status, remaining)
      XCTAssertLessThan(remaining, before)
      XCTAssertFalse(retry.exists)
      XCTAssertFalse(app.buttons["login"].exists)
      XCTAssertTrue(retry.waitForExistence(timeout: 14))
      retry.tap()
    }
    XCTAssertTrue(work.waitForExistence(timeout: 8))
    logoutFromCatalog(app)
  }

  @MainActor
  func testRestoreExpiry() throws {
    continueAfterFailure = false
    let app = try launchFixture(arguments: ["-emailOnlyFixture"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    login(app)
    let work = app.buttons["work-test/item"]
    XCTAssertTrue(work.waitForExistence(timeout: 8))
    for failure in ["503", "disconnect"] {
      app.terminate()
      app.launch()
      XCTAssertTrue(work.waitForExistence(timeout: 8))
      XCTAssertFalse(app.buttons["retryRestore"].exists)
      print("Restored without credentials after", failure)
    }
    app.terminate()
    app.launch()
    let retry = app.buttons["retryRestore"]
    XCTAssertTrue(retry.waitForExistence(timeout: 8))
    XCTAssertFalse(work.exists)
    retry.tap()
    XCTAssertTrue(work.waitForExistence(timeout: 8))
    for status in [408, 504] {
      app.terminate()
      app.launch()
      XCTAssertTrue(work.waitForExistence(timeout: 8), "HTTP \(status)")
      XCTAssertFalse(retry.exists)
    }
    app.terminate()
    app.launch()
    XCTAssertTrue(retry.waitForExistence(timeout: 6))
    XCTAssertFalse(work.exists)
    XCTAssertFalse(app.staticTexts["影片地址暂不可用，请稍后重试。"].exists)
    retry.tap()
    XCTAssertTrue(work.waitForExistence(timeout: 8))
    app.terminate()
    app.launch()
    XCTAssertTrue(app.staticTexts["loginCooldown"].waitForExistence(timeout: 4))
    XCTAssertFalse(retry.exists || app.buttons["login"].exists)
    XCTAssertTrue(retry.waitForExistence(timeout: 9))
    retry.tap()
    XCTAssertTrue(work.waitForExistence(timeout: 8))
    for _ in 0..<2 {
      app.terminate()
      app.launch()
      XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
      XCTAssertFalse(work.waitForExistence(timeout: 2))
      XCTAssertFalse(retry.exists)
    }
  }

  @MainActor
  func testSyncedRemoval() throws { try verifyRemovalConflict(keepRemote: false) }

  @MainActor
  func testKeepRemoteRemoval() throws { try verifyRemovalConflict(keepRemote: true) }

  @MainActor
  private func verifyRemovalConflict(keepRemote: Bool) throws {
    let app = try launchFixture()
    login(app)
    app.buttons["enableProgress"].tap()
    app.buttons["开启并同步"].tap()
    let card = app.buttons["resume-demo/episode"]
    XCTAssertTrue(card.waitForExistence(timeout: 6))
    XCTAssertTrue(card.label.contains("00:05"), card.label)
    let fromRecent = ProcessInfo.processInfo.environment["WWP_REMOVE_FROM_RECENT"] == "1"
    if fromRecent { app.buttons["tab-playing"].tap() }
    app.buttons["remove-demo/episode"].tap()
    if fromRecent {
      let scope = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "同步到站点"))
      XCTAssertTrue(scope.firstMatch.waitForExistence(timeout: 4))
    }
    app.alerts.buttons["清除"].tap()
    if ProcessInfo.processInfo.environment["WWP_RECENT_SYNC_RETRY"] == "1" {
      let retry = app.buttons["retryRecentSync"]
      XCTAssertTrue(retry.waitForExistence(timeout: 6))
      XCTAssertFalse(app.buttons["findMovie"].exists)
      XCTAssertFalse(app.buttons["history-demo/episode"].exists)
      retry.tap()
      XCTAssertTrue(retry.waitForNonExistence(timeout: 4))
    }
    let decision = app.buttons[keepRemote ? "冲突项使用站点" : "冲突项保留本机"]
    func verifyResult() {
      if keepRemote {
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.label.contains("00:09"), card.label)
      } else {
        XCTAssertFalse(card.exists)
      }
    }
    XCTAssertTrue(decision.waitForExistence(timeout: 6))
    XCTAssertFalse(card.exists)
    app.terminate()
    app.launch()
    XCTAssertTrue(decision.waitForExistence(timeout: 12))
    XCTAssertFalse(card.exists)
    if fromRecent {
      app.buttons["tab-playing"].tap()
      XCTAssertTrue(decision.wait(for: \.isHittable, toEqual: true, timeout: 5))
      XCTAssertFalse(app.buttons["findMovie"].exists)
    }
    decision.tap()
    XCTAssertTrue(decision.waitForNonExistence(timeout: 6))
    if fromRecent {
      if keepRemote {
        let row = app.buttons["history-demo/episode"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("00:09"), row.label)
      } else {
        XCTAssertTrue(app.buttons["findMovie"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["syncRecent"].exists)
      }
      app.buttons["tab-home"].tap()
    }
    verifyResult()
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["refreshProgress"].waitForExistence(timeout: 12))
    XCTAssertFalse(decision.exists)
    verifyResult()
    app.buttons["关闭进度同步"].tap()
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["enableProgress"].waitForExistence(timeout: 12))
    XCTAssertFalse(app.buttons["refreshProgress"].exists)
    verifyResult()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testProgressRemoval() throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO", "-doubleTapSeconds", "30"])
    let work = app.buttons["work-test/item"]
    let play = app.buttons["stream"]
    let resume = app.buttons["resume-demo/episode"]
    func signIn(_ code: String) {
      if !app.secureTextFields["secret"].exists { app.buttons["通行码"].tap() }
      let secret = app.secureTextFields["secret"]
      secret.tap()
      secret.typeText(code)
      app.buttons["login"].tap()
      XCTAssertTrue(work.waitForExistence(timeout: 8))
      declineFixturePasswordSave(app)
    }
    func signOut() {
      logoutFromCatalog(app)
      XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
    }
    func restartWithoutProgress() {
      app.terminate()
      app.launch()
      XCTAssertTrue(work.waitForExistence(timeout: 10))
      XCTAssertFalse(resume.exists)
      work.tap()
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      XCTAssertEqual(play.label, "立即播放")
      XCTAssertFalse(app.buttons["restartStream"].exists)
    }
    signIn("123456")
    work.tap()
    play.tap()
    XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 12))
    sleep(3)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    XCTAssertTrue(play.label.contains("继续观看"))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(resume.waitForExistence(timeout: 4))
    signOut()
    signIn("654321")
    XCTAssertFalse(resume.exists)
    work.tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    XCTAssertEqual(play.label, "立即播放")
    app.navigationBars.buttons.firstMatch.tap()
    signOut()
    signIn("123456")
    XCTAssertTrue(resume.waitForExistence(timeout: 4))
    app.buttons["remove-demo/episode"].tap()
    app.alerts.buttons["清除"].tap()
    restartWithoutProgress()
    play.tap()
    XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 12))
    sleep(3)
    app.typeKey(.rightArrow, modifierFlags: .command)
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    restartWithoutProgress()
    app.navigationBars.buttons.firstMatch.tap()
    signOut()
  }

  @MainActor
  func testProgressCadence() throws { try verifyResume(background: false) }

  @MainActor
  func testBackgroundResume() throws { try verifyResume(background: true) }

  @MainActor
  private func verifyResume(background: Bool) throws {
    let app = try launchFixture(arguments: ["-autoHidePlayback", "NO"])
    login(app)
    let work = app.buttons["work-test/item"]
    work.tap()
    let play = app.buttons["stream"]
    play.tap()
    let clock = app.staticTexts["elapsed"]
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    sleep(12)
    let last = try XCTUnwrap(Int(clock.label.suffix(2)))
    XCTAssertGreaterThanOrEqual(last, 11)
    var saved: String?
    if background {
      XCUIDevice.shared.press(.home)
      XCTAssertTrue(app.wait(for: .runningBackground, timeout: 3) || app.state == .runningBackgroundSuspended)
    } else {
      app.buttons["closeStream"].tap()
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      saved = play.label
    }
    app.terminate()
    app.launch()
    XCTAssertTrue(work.waitForExistence(timeout: 10))
    work.tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    let restored = play.label
    print(background ? "Progress after Home" : "Progress after close", last, restored)
    XCTAssertTrue(restored.contains("继续观看"))
    let seconds = try XCTUnwrap(Int(restored.suffix(2)))
    XCTAssertGreaterThanOrEqual(seconds, last)
    XCTAssertLessThanOrEqual(seconds, last + 3)
    if let saved { XCTAssertEqual(restored, saved) }
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testSettingsResume() throws {
    let external = ProcessInfo.processInfo.environment["WWP_UPGRADE_RESUME"] == "1"
    let hasExample = !external || (Int(ProcessInfo.processInfo.environment["WWP_BEFORE_BUILD"] ?? "") ?? 0) >= 306
    let app = try launchFixture(arguments: ["-autoHidePlayback", "YES"], external: external)
    func restart() throws {
      app.terminate()
      if external {
        let port = try XCTUnwrap(ProcessInfo.processInfo.environment["WWP_FIXTURE_PORT"])
        print("WWP relaunch simulator build \(port)")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
      } else {
        app.launch()
      }
    }
    login(app)
    let work = app.buttons["work-test/item"]
    let play = app.buttons["stream"]
    let elapsed = app.staticTexts["elapsed"]
    let close = app.buttons["closeStream"]
    let pause = app.buttons["Play/Pause"].firstMatch
    func seconds() throws -> Int {
      try elapsed.label.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
    }
    work.tap()
    play.tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    let before = try seconds()
    chooseLimit(20, in: app, expectedMinutes: hasExample ? 20 : nil)
    let returned = try seconds()
    print("Settings panel dismissed", returned, pause.label)
    sleep(6)
    if !close.exists {
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
    }
    XCTAssertTrue(close.waitForExistence(timeout: 3))
    let advanced = try seconds()
    print("Settings clocks", before, returned, advanced, pause.label)
    XCTAssertGreaterThanOrEqual(advanced - returned, 5)
    close.tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    let saved = play.label
    print("Settings saved", saved)
    let position = try XCTUnwrap(Int(saved.suffix(2)))
    XCTAssertTrue((advanced...advanced + 3).contains(position))
    try restart()
    XCTAssertTrue(work.waitForExistence(timeout: 10))
    work.tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    XCTAssertEqual(play.label, saved)
    play.tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    pause.tap()
    XCTAssertTrue(pause.wait(for: \.label, toEqual: "播放", timeout: 3))
    let replay = try seconds()
    print("Settings replay", replay)
    XCTAssertTrue((position...position + 4).contains(replay))
    try assertPausedFrame(app, at: elapsed.label)
    chooseLimit(36, in: app, expectedMinutes: hasExample ? 36 : nil)
    close.tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    let secondSave = play.label
    try restart()
    XCTAssertTrue(work.waitForExistence(timeout: 10))
    work.tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    XCTAssertEqual(play.label, secondSave)
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testOffPageResume() throws {
    continueAfterFailure = false
    let app = try launchFixture()
    app.buttons["邮箱"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("mixed@example.test")
    login(app)
    let work = app.buttons["work-test/item"]
    let play = app.buttons["stream"]
    let card = app.buttons["resume-demo/episode"]
    work.tap()
    for pass in 1...2 {
      XCTAssertTrue(play.waitForExistence(timeout: 6))
      play.tap()
      XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 10))
      sleep(3)
      app.buttons["closeStream"].tap()
      XCTAssertTrue(play.waitForExistence(timeout: 6))
      let saved = play.label
      XCTAssertTrue(saved.contains("继续观看"), saved)
      app.terminate()
      app.launch()
      XCTAssertTrue(app.buttons["work-other"].waitForExistence(timeout: 10))
      XCTAssertFalse(work.exists)
      if pass == 1 {
        XCTAssertTrue(card.waitForExistence(timeout: 6))
        card.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 6))
        XCTAssertEqual(play.label, saved)
      } else {
        XCTAssertFalse(card.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["allResume"].exists)
        XCTAssertFalse(app.buttons["zone-bl"].exists)
      }
    }
    logoutFromCatalog(app)
  }

  @MainActor
  func testImmediateResume() throws {
    let app = try launchFixture()
    login(app)
    let work = app.buttons["work-test/item"]
    let play = app.buttons["stream"]
    var previous = 0
    work.tap()
    for _ in 0..<2 {
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      play.tap()
      XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 12))
      sleep(3)
      app.buttons["closeStream"].tap()
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      let saved = play.label
      let seconds = try XCTUnwrap(Int(saved.suffix(2)))
      XCTAssertGreaterThan(seconds, previous)
      previous = seconds
      app.terminate()
      app.launch()
      XCTAssertTrue(work.waitForExistence(timeout: 10))
      work.tap()
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      print("Immediate restart", saved, play.label)
      XCTAssertEqual(play.label, saved)
    }
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testParentUpgrade() async throws {
    guard ProcessInfo.processInfo.environment["WWP_UPGRADE_RESUME"] == "1" else {
      throw XCTSkip("Run test-upgrade-resume.py --parent-lock")
    }
    let emailOnly = ProcessInfo.processInfo.environment["WWP_PARENT_EMAIL"] == "1"
    let app = try launchFixture(arguments: emailOnly ? ["-emailOnlyFixture"] : [], external: true)
    func signIn(protected: Bool) {
      if !emailOnly { app.buttons["邮箱"].tap() }
      app.textFields["email"].tap()
      app.textFields["email"].typeText("bl@example.test")
      login(app, protected: protected)
    }
    let existingPIN = (Int(ProcessInfo.processInfo.environment["WWP_BEFORE_BUILD"] ?? "") ?? 0) >= 350
    signIn(protected: existingPIN)
    let item = app.buttons["work-test/item"]
    let play = app.buttons["stream"]
    let elapsed = app.staticTexts["elapsed"]
    let card = app.buttons["resume-demo/first"]
    item.tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    play.tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 10))
    try await Task.sleep(for: .seconds(9))
    if !app.buttons["closeStream"].exists {
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
    }
    XCTAssertTrue(elapsed.waitForExistence(timeout: 3))
    print("Before closing", elapsed.label)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    let saved = play.label
    print("Before upgrade detail", saved)
    // The first BL chapter starts three seconds into the file.
    let relative = try XCTUnwrap(Int(saved.suffix(2)))
    XCTAssertGreaterThanOrEqual(relative, 4)
    let position = relative + 3
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(card.waitForExistence(timeout: 6))
    let label = card.label
    let cooldown = ProcessInfo.processInfo.environment["WWP_PARENT_COOLDOWN"] == "1"
    let countdown = app.staticTexts["pinCountdown"]
    var started = 0.0
    func checkLock() throws -> Int {
      XCTAssertTrue(countdown.waitForExistence(timeout: 5))
      XCTAssertFalse(app.secureTextFields["parentPIN"].isEnabled || app.buttons["confirmPIN"].isEnabled)
      XCTAssertFalse(app.buttons["changePIN"].isEnabled || item.exists || card.exists || app.buttons["zone-bl"].exists)
      XCTAssertTrue(app.buttons["forgotPIN"].isEnabled)
      return try XCTUnwrap(Int(countdown.label.filter(\.isNumber)))
    }
    if cooldown {
      app.buttons["lockLibrary"].tap()
      openZone(app)
      let pin = app.secureTextFields["parentPIN"]
      XCTAssertTrue(pin.waitForExistence(timeout: 6))
      for attempt in 1...5 {
        pin.tap()
        pin.typeText("593816")
        app.buttons["confirmPIN"].tap()
        if attempt < 5 { XCTAssertTrue(app.staticTexts["pinError"].waitForExistence(timeout: 4)) }
      }
      started = ProcessInfo.processInfo.systemUptime
      let initial = try checkLock()
      XCTAssertTrue((26...30).contains(initial))
      print("PIN delay before upgrade", initial)
    }
    print("Saved before upgrade", saved)
    app.terminate()
    let port = try XCTUnwrap(ProcessInfo.processInfo.environment["WWP_FIXTURE_PORT"])
    print("WWP install current simulator build \(port)")
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
    if ProcessInfo.processInfo.environment["WWP_UPGRADE_503"] == "1" {
      let retry = app.buttons["retryRestore"]
      XCTAssertTrue(app.staticTexts["loginCooldown"].waitForExistence(timeout: 8))
      XCTAssertFalse(item.exists || card.exists || app.buttons["openZone"].exists || retry.exists)
      XCTAssertTrue(retry.waitForExistence(timeout: 12))
      XCTAssertFalse(item.exists || card.exists || app.buttons["zone-bl"].exists)
      XCTAssertFalse(app.buttons["login"].isEnabled)
      XCTAssertFalse(app.buttons["通行码"].exists)
      retry.tap()
    }
    let ordinary = app.buttons["work-home"]
    XCTAssertTrue(ordinary.waitForExistence(timeout: 10))
    XCTAssertFalse(item.exists || card.exists || app.secureTextFields["parentPIN"].exists)
    XCTAssertFalse(app.buttons["zone-bl"].exists || app.buttons["zone-adult"].exists)
    XCTAssertFalse(app.staticTexts["BL 短剧"].exists)
    if (Int(ProcessInfo.processInfo.environment["WWP_AFTER_BUILD"] ?? "") ?? 0) >= 432 {
      app.buttons["tab-playing"].tap()
      XCTAssertTrue(app.buttons["findMovie"].waitForExistence(timeout: 5))
      XCTAssertFalse(app.buttons["history-demo/first"].exists || app.buttons["quickResume-demo/first"].exists)
      XCTAssertFalse(app.buttons["expandStream"].exists)
      app.buttons["tab-home"].tap()
      XCTAssertTrue(ordinary.waitForExistence(timeout: 5))
    }
    print("Restored public library without private cards")
    openZone(app)
    if existingPIN {
      let pin = app.secureTextFields["parentPIN"]
      XCTAssertTrue(pin.waitForExistence(timeout: 6))
      XCTAssertFalse(app.buttons["verifySetup"].exists)
      XCTAssertNotEqual(app.buttons["confirmPIN"].label, "下一步")
      if cooldown {
        let remaining = try checkLock()
        let spent = ProcessInfo.processInfo.systemUptime - started
        print("PIN delay after upgrade", remaining, "elapsed", spent)
        XCTAssertEqual(Double(remaining) + spent, 30, accuracy: 3)
        XCTAssertTrue(countdown.waitForNonExistence(timeout: Double(remaining + 4)))
        XCTAssertTrue(pin.isEnabled)
      } else {
        pin.tap()
        pin.typeText("593816")
        app.buttons["confirmPIN"].tap()
        XCTAssertTrue(app.staticTexts["pinError"].waitForExistence(timeout: 4))
      }
      XCTAssertFalse(item.exists || card.exists || app.buttons["zone-bl"].exists)
      unlockFixture(app)
      XCTAssertTrue(app.buttons["zone-bl"].waitForExistence(timeout: 6))
      let marker = try XCTUnwrap(URL(string: "http://127.0.0.1:" + port + "/test/pin-verified"))
      let (_, response) = try await URLSession.shared.data(from: marker)
      XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
      chooseZone(app)
    } else if (Int(ProcessInfo.processInfo.environment["WWP_AFTER_BUILD"] ?? "") ?? 0) >= 343 {
      XCTAssertTrue(app.buttons["verifySetup"].waitForExistence(timeout: 8))
      XCTAssertFalse(item.exists || card.exists || app.secureTextFields["parentPIN"].exists)
      app.buttons["verifySetup"].tap()
      func verify(_ email: String, _ password: String) {
        let address = app.textFields["parentEmail"]
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        address.tap()
        address.typeText(email)
        let secret = app.secureTextFields["parentPassword"]
        secret.tap()
        secret.typeText(password)
        app.buttons["submitEditPIN"].tap()
        declineFixturePasswordSave(app)
      }
      for (email, password) in [("bl@example.test", "invalid-test"), ("mixed@example.test", "123456")] {
        verify(email, password)
        XCTAssertTrue(app.staticTexts["editError"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.secureTextFields["parentPIN"].exists || item.exists || card.exists)
        app.buttons["cancelPIN"].tap()
        app.buttons["verifySetup"].tap()
      }
      verify("bl@example.test", "123456")
      unlockFixture(app)
      chooseZone(app)
    } else {
      XCTAssertTrue(app.staticTexts["请家长退出并重新登录，设置本机的 6 位 PIN。"].waitForExistence(timeout: 10))
      XCTAssertFalse(item.exists || card.exists || app.secureTextFields["parentPIN"].exists)
      XCTAssertFalse(app.buttons["siteHistory"].exists || app.buttons["openShelf"].exists)
      logoutFromCatalog(app)
      XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
      signIn(protected: true)
    }
    XCTAssertTrue(card.waitForExistence(timeout: 6))
    XCTAssertEqual(card.label, label)
    if (Int(ProcessInfo.processInfo.environment["WWP_AFTER_BUILD"] ?? "") ?? 0) >= 345 {
      XCTAssertTrue(app.buttons["work-other"].exists)
      XCTAssertFalse(item.exists)
      card.tap()
    } else {
      item.tap()
    }
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    XCTAssertEqual(play.label, saved)
    play.tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 10))
    try await Task.sleep(for: .seconds(2))
    XCTAssertTrue(app.buttons["lockPlayback"].exists)
    XCTAssertFalse(app.buttons["captureFrame"].exists)
    let resumed = try XCTUnwrap(Int(elapsed.label.suffix(2)))
    print("Playing after upgrade", resumed)
    XCTAssertGreaterThan(resumed, position)
    XCTAssertLessThanOrEqual(resumed, position + 5)
    if (Int(ProcessInfo.processInfo.environment["WWP_AFTER_BUILD"] ?? "") ?? 0) >= 391 {
      let exit = app.buttons["exitPrivatePlayback"]
      XCTAssertTrue(exit.waitForExistence(timeout: 3))
      exit.tap()
      XCTAssertTrue(app.buttons["openZone"].waitForExistence(timeout: 8))
      XCTAssertFalse(elapsed.exists || play.exists || item.exists || card.exists)
      XCTAssertFalse(app.buttons["quickResume-demo/first"].exists || app.buttons["zone-bl"].exists)
      XCTAssertFalse(app.buttons["copyPlaybackReference"].exists || app.buttons["copyPreviousReference"].exists)
      openZone(app)
      XCTAssertTrue(app.secureTextFields["parentPIN"].waitForExistence(timeout: 5))
      XCTAssertFalse(item.exists || card.exists || app.buttons["zone-bl"].exists)
      app.buttons["cancelZone"].tap()
      XCTAssertTrue(app.buttons["openZone"].waitForExistence(timeout: 6))
      XCTAssertFalse(item.exists || card.exists || app.buttons["quickResume-demo/first"].exists)
      print("Upgraded playback locked and required PIN again")
    } else {
      app.buttons["closeStream"].tap()
      XCTAssertTrue(play.waitForExistence(timeout: 6))
      app.navigationBars.buttons.firstMatch.tap()
    }
    logoutFromCatalog(app)
    if (Int(ProcessInfo.processInfo.environment["WWP_AFTER_BUILD"] ?? "") ?? 0) >= 457 {
      checkEmailOnly(app)
    }
  }

  @MainActor
  func testUpgradeResume() throws {
    guard ProcessInfo.processInfo.environment["WWP_UPGRADE_RESUME"] == "1" else {
      throw XCTSkip("Run test-upgrade-resume.py with two simulator builds")
    }
    continueAfterFailure = false
    let emailOnly = ProcessInfo.processInfo.environment["WWP_RESUME_EMAIL"] == "1"
    let app = try launchFixture(arguments: emailOnly ? ["-emailOnlyFixture"] : [], external: true)
    func verifyRunningBuild(_ variable: String) throws {
      let expected = try XCTUnwrap(ProcessInfo.processInfo.environment[variable])
      app.buttons["playbackHelp"].tap()
      let version = app.staticTexts["appVersion"]
      for _ in 0..<8 {
        if version.waitForExistence(timeout: 1) { break }
        let top = app.buttons["closePlaybackHelp"].frame.midY
        let start = app.coordinate(withNormalizedOffset: .zero)
          .withOffset(CGVector(dx: app.frame.midX, dy: top + 380))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -300)))
      }
      XCTAssertTrue(version.waitForExistence(timeout: 3))
      print("Running version", version.label)
      XCTAssertTrue(version.label.hasSuffix("(\(expected))"), version.label)
      app.buttons["closePlaybackHelp"].tap()
    }
    let oldBuild = Int(ProcessInfo.processInfo.environment["WWP_BEFORE_BUILD"] ?? "") ?? 0
    let newBuild = Int(ProcessInfo.processInfo.environment["WWP_AFTER_BUILD"] ?? "") ?? 0
    let customLimit = oldBuild >= 301 && ProcessInfo.processInfo.environment["WWP_UPGRADE_SWIPE"] == "1"
    let expectedMinutes = customLimit ? 20 : 36
    try verifyRunningBuild("WWP_BEFORE_BUILD")
    let duringPlayback = customLimit && ProcessInfo.processInfo.environment["WWP_SETTINGS_BEFORE_UPGRADE"] == "1"
    if customLimit && !duringPlayback {
      app.buttons["playbackHelp"].tap()
      selectSwipeLimit(expectedMinutes, in: app)
      app.buttons["closePlaybackHelp"].tap()
    }
    if newBuild >= 457 {
      if !emailOnly { app.buttons["邮箱"].tap() }
      app.textFields["email"].tap()
      app.textFields["email"].typeText("viewer@example.test")
    }
    login(app)
    let work = app.buttons["work-test/item"]
    work.tap()
    let play = app.buttons["stream"]
    play.tap()
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    if duringPlayback {
      print("Settings old before", elapsed.label)
      chooseLimit(expectedMinutes, in: app)
      print("Settings old returned", elapsed.label, app.buttons["Play/Pause"].firstMatch.label)
    }
    sleep(7)
    let exitPlayback = app.buttons["closeStream"]
    if !exitPlayback.exists {
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
    }
    XCTAssertTrue(exitPlayback.waitForExistence(timeout: 3))
    print("Position before closing old player", elapsed.label)
    exitPlayback.tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    let resume = play.label
    XCTAssertTrue(resume.contains("继续观看"), resume)
    let position = try XCTUnwrap(Int(resume.suffix(2)))
    XCTAssertGreaterThanOrEqual(position, 4)
    print("Saved before upgrade", resume)
    if ProcessInfo.processInfo.environment["WWP_UPGRADE_BACKGROUND"] == "1" {
      XCUIDevice.shared.press(.home)
      XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5) ||
                    app.state == .runningBackgroundSuspended)
      print("Backgrounded previous build")
      if let wait = UInt32(ProcessInfo.processInfo.environment["WWP_BACKGROUND_SECONDS"] ?? ""), wait > 0 {
        print("Waiting in background", wait)
        sleep(wait)
      }
    }
    app.terminate()
    let port = try XCTUnwrap(ProcessInfo.processInfo.environment["WWP_FIXTURE_PORT"])
    print("WWP install current simulator build \(port)")
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
    if ProcessInfo.processInfo.environment["WWP_UPGRADE_503"] == "1" {
      let cooldown = app.staticTexts["loginCooldown"]
      let retry = app.buttons["retryRestore"]
      XCTAssertTrue(cooldown.waitForExistence(timeout: 8))
      XCTAssertFalse(app.buttons["login"].exists || retry.exists || work.exists)
      XCTAssertTrue(retry.waitForExistence(timeout: 12))
      // Manual login remains available after cooldown but needs fresh credentials.
      if newBuild >= 457 {
        XCTAssertTrue(app.textFields["email"].exists)
        XCTAssertFalse(app.buttons["通行码"].exists || app.buttons["connectionSettings"].exists)
      }
      XCTAssertFalse(work.exists)
      XCTAssertFalse(app.buttons["login"].isEnabled)
      XCTAssertTrue(retry.isEnabled)
      retry.tap()
    }
    XCTAssertTrue(work.waitForExistence(timeout: 10))
    if newBuild >= 432 {
      app.buttons["tab-playing"].tap()
      let recent = app.buttons["history-demo/episode"]
      XCTAssertTrue(recent.waitForExistence(timeout: 5))
      XCTAssertTrue(recent.label.contains(String(resume.suffix(5))), recent.label)
      XCTAssertTrue(app.buttons["quickResume-demo/episode"].exists)
      XCTAssertFalse(app.buttons["expandStream"].exists)
      print("Upgraded recent position", recent.label)
      app.buttons["tab-home"].tap()
      XCTAssertTrue(work.waitForExistence(timeout: 5))
    }
    work.tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    XCTAssertEqual(play.label, resume)
    play.tap()
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    sleep(2)
    print("Playing after upgrade", elapsed.label)
    XCTAssertGreaterThan(try XCTUnwrap(Int(elapsed.label.suffix(2))), position)
    let supportsLimit = newBuild >= 301
    var pausedPosition: String?
    if ProcessInfo.processInfo.environment["WWP_UPGRADE_JUMP"] == "1" {
      let before = elapsed.label
      let hidden = ProcessInfo.processInfo.environment["WWP_UPGRADE_HIDDEN"] == "1"
      let close = app.buttons["closeStream"]
      if hidden {
        XCTAssertTrue(close.waitForNonExistence(timeout: 8))
        XCTAssertFalse(app.buttons["playbackSpeed"].exists)
      }
      if ProcessInfo.processInfo.environment["WWP_UPGRADE_TOUCH"] != "1" {
        app.typeKey(.rightArrow, modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["tapNotice"].label.hasPrefix("快进"))
      }
      let pause = app.buttons["Play/Pause"].firstMatch
      if hidden {
        XCTAssertFalse(close.exists)
        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        center.doubleTap()
        checkNotice(app, "已暂停")
        XCTAssertFalse(close.exists)
        if ProcessInfo.processInfo.environment["WWP_UPGRADE_SWIPE"] == "1" {
          let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.4))
          let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.4))
          left.press(forDuration: 0.08, thenDragTo: right)
          let feedback = app.staticTexts["swipeFeedback"]
          XCTAssertTrue(feedback.label.contains("\(expectedMinutes) 分钟"), feedback.label)
          XCTAssertFalse(close.exists)
          print("Hidden upgrade swipe", feedback.label)
        }
        center.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        print("Hidden jump, pause and reveal verified")
      } else {
        pause.tap()
      }
      sleep(2)
      XCTAssertEqual(pause.label, "播放")
      let clock = try XCTUnwrap(app.sliders["Current position"].firstMatch.value as? String)
      XCTAssertGreaterThan(clock, before)
      XCTAssertEqual(elapsed.label, clock)
      if ProcessInfo.processInfo.environment["WWP_UPGRADE_SWIPE"] == "1" {
        XCTAssertTrue(clock.hasPrefix("\(expectedMinutes):"), clock)
        if supportsLimit {
          try assertPausedFrame(app, at: clock)
          if newBuild >= 306 {
            app.buttons["timeJump"].tap()
            app.buttons["timePlaybackHelp"].tap()
            let example = app.staticTexts["swipeExample"]
            XCTAssertTrue(example.waitForExistence(timeout: 3))
            print("Upgrade swipe example", example.label)
            XCTAssertTrue(example.label.hasSuffix("约跳 \(expectedMinutes) 分钟。"))
            app.buttons["closePlaybackHelp"].tap()
            app.buttons["cancelTime"].tap()
            XCTAssertTrue(elapsed.waitForExistence(timeout: 3))
          }
          chooseLimit(10, in: app, expectedMinutes: newBuild >= 306 ? 10 : nil)
        }
      }
      pausedPosition = clock
      print("Paused after upgrade jump", before, clock)
    }
    if newBuild >= 446 && pausedPosition == nil {
      let minimize = app.buttons["minimizeStream"]
      if !minimize.isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap() }
      XCTAssertTrue(minimize.waitForExistence(timeout: 4))
      minimize.tap()
      let toggle = app.buttons["miniToggle"]
      XCTAssertTrue(toggle.waitForExistence(timeout: 4))
      toggle.tap()
      XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 4))
      app.buttons["tab-profile"].tap()
      let bar = app.buttons["expandStream"]
      let saved = try XCTUnwrap(bar.label.split(separator: "、").last.map(String.init))
      XCTAssertFalse((bar.value as? String ?? "").isEmpty)
      app.buttons["tab-playing"].tap()
      XCTAssertTrue(elapsed.waitForExistence(timeout: 5))
      XCTAssertEqual(elapsed.label, saved)
      XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "播放")
      pausedPosition = saved
      print("Upgraded dock paused", saved)
    }
    app.buttons["closeStream"].tap()
    if newBuild >= 446 && ProcessInfo.processInfo.environment["WWP_UPGRADE_JUMP"] != "1" {
      XCTAssertTrue(app.buttons["profileHistory"].waitForExistence(timeout: 5))
      app.buttons["tab-home"].tap()
    }
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    let updated = play.label
    if let pausedPosition { XCTAssertTrue(updated.hasSuffix(pausedPosition), updated) }
    XCTAssertNotEqual(updated, resume)
    print("Saved after upgrade", updated)
    app.terminate()
    print("WWP relaunch simulator build \(port)")
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
    XCTAssertTrue(work.waitForExistence(timeout: 10))
    work.tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    print("Restored after immediate termination", play.label)
    XCTAssertEqual(play.label, updated)
    if ProcessInfo.processInfo.environment["WWP_UPGRADE_SWIPE"] == "1" {
      func seconds(_ label: String) throws -> Int {
        try label.split(separator: ":").reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
      }
      let saved = try seconds(XCTUnwrap(pausedPosition))
      play.tap()
      XCTAssertTrue(elapsed.waitForExistence(timeout: 15))
      let first = try seconds(elapsed.label)
      XCTAssertTrue((saved...saved + 4).contains(first))
      sleep(2)
      let advanced = try seconds(elapsed.label)
      print("Actual replay after relaunch", saved, first, advanced)
      XCTAssertTrue((1...4).contains(advanced - first))
      var rewindPosition: String?
      if supportsLimit {
        let pause = app.buttons["Play/Pause"].firstMatch
        pause.tap()
        XCTAssertEqual(pause.label, "播放")
        try assertPausedFrame(app, at: elapsed.label)
        let origin = try seconds(elapsed.label)
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.4))
        right.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.4)))
        let feedback = app.staticTexts["swipeFeedback"].label
        let landed = try seconds(elapsed.label)
        rewindPosition = elapsed.label
        print("Restored swipe limit", feedback, origin, landed)
        XCTAssertEqual(feedback, "后退 10 分钟")
        XCTAssertEqual(origin - landed, 600)
        XCTAssertEqual(pause.label, "播放")
        XCTAssertTrue(app.staticTexts["swipeFeedback"].waitForNonExistence(timeout: 4))
        try assertPausedFrame(app, at: elapsed.label)
        chooseLimit(36, in: app, expectedMinutes: newBuild >= 306 ? 36 : nil)
      }
      app.buttons["closeStream"].tap()
      XCTAssertTrue(play.waitForExistence(timeout: 6))
      if ProcessInfo.processInfo.environment["WWP_REPLAY_REWIND"] == "1" {
        let expected = try XCTUnwrap(rewindPosition)
        XCTAssertTrue(play.label.hasSuffix(expected), play.label)
        app.terminate()
        print("WWP relaunch simulator build \(port)")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        XCTAssertTrue(work.waitForExistence(timeout: 10))
        work.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 6))
        XCTAssertTrue(play.label.hasSuffix(expected), play.label)
        play.tap()
        XCTAssertTrue(elapsed.waitForExistence(timeout: 15))
        let target = try seconds(expected)
        let replay = try seconds(elapsed.label)
        XCTAssertTrue((target...target + 4).contains(replay))
        sleep(2)
        let running = try seconds(elapsed.label)
        print("Rewind replay after relaunch", target, replay, running)
        XCTAssertTrue((1...4).contains(running - replay))
        app.buttons["closeStream"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 6))
      }
    }
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    app.terminate()
    print("WWP relaunch simulator build \(port)")
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
    XCTAssertFalse(work.exists)
    try verifyRunningBuild("WWP_AFTER_BUILD")
  }

  @MainActor
  func testEmailUpgrade() throws { try loginUpgrade(email: true) }

  @MainActor
  func testPasscodeUpgrade() throws { try loginUpgrade(email: false) }

  @MainActor
  private func loginUpgrade(email: Bool) throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["WWP_UPGRADE_RESUME"] == "1")
    let app = try launchFixture(external: true)
    if email {
      app.buttons["邮箱"].tap()
      app.textFields["email"].tap()
      app.textFields["email"].typeText("viewer@example.test")
    }
    login(app)
    if ProcessInfo.processInfo.environment["WWP_TERMINATE_AFTER_LOGIN"] == "1" {
      print("Terminating from catalog without background transition")
    } else {
      XCTAssertTrue(app.buttons["work-test/item"].wait(for: \.isHittable, toEqual: true, timeout: 5))
      XCUIDevice.shared.press(.home)
      XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5) || app.state == .runningBackgroundSuspended)
    }
    let port = try XCTUnwrap(ProcessInfo.processInfo.environment["WWP_FIXTURE_PORT"])
    let work = app.buttons["work-test/item"]
    app.terminate()
    print("WWP install current simulator build \(port)")
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
    if email {
      XCTAssertTrue(work.waitForExistence(timeout: 10))
      logoutFromCatalog(app)
    } else {
      XCTAssertTrue(app.staticTexts["请使用邮箱和密码重新登录。"].waitForExistence(timeout: 10))
      XCTAssertFalse(work.exists || app.buttons["tab-home"].exists)
    }
    checkEmailOnly(app)
    app.terminate()
    print("WWP relaunch simulator build \(port)")
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
    checkEmailOnly(app)
    XCTAssertFalse(work.exists || app.staticTexts["请使用邮箱和密码重新登录。"].exists)
    XCTAssertFalse(app.staticTexts["上次登录已失效，请重新登录。"].exists)
    if !email {
      app.textFields["email"].tap()
      app.textFields["email"].typeText("viewer@example.test")
      login(app)
      app.terminate()
      print("WWP relaunch simulator build \(port)")
      XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
      XCTAssertTrue(work.waitForExistence(timeout: 10))
      XCTAssertFalse(app.buttons["login"].exists)
      logoutFromCatalog(app)
      checkEmailOnly(app)
    }
  }

  @MainActor
  func testEmailIdentityChange() throws {
    let app = try launchFixture(arguments: ["-emailOnlyFixture"])
    let email = app.textFields["email"]
    email.tap()
    email.typeText("viewer@example.test")
    let secret = app.secureTextFields["secret"]
    secret.tap()
    secret.typeText("123456")
    let loginButton = app.buttons["login"]
    loginButton.tap()
    XCTAssertTrue(app.staticTexts["无法确认邮箱账号，请重新登录。"].waitForExistence(timeout: 6))
    let work = app.buttons["work-test/item"]
    XCTAssertFalse(work.exists)
    XCTAssertEqual(email.value as? String, "viewer@example.test")
    XCTAssertTrue(loginButton.isEnabled)
    loginButton.tap()
    XCTAssertTrue(work.waitForExistence(timeout: 8))
    declineFixturePasswordSave(app)
    app.buttons["tab-profile"].tap()
    app.buttons["refreshMemberAccess"].tap()
    XCTAssertTrue(app.staticTexts["请使用邮箱和密码重新登录。"].waitForExistence(timeout: 6))
    XCTAssertFalse(work.exists)
    app.terminate()
    app.launch()
    XCTAssertTrue(loginButton.waitForExistence(timeout: 6))
    checkEmailOnly(app)
    XCTAssertFalse(work.exists)
  }

  @MainActor
  func testDurableEmailLogin() throws {
    let app = try launchFixture(arguments: ["-emailOnlyFixture", "-simulateMissingContainer"])
    app.textFields["email"].tap()
    app.textFields["email"].typeText("viewer@example.test")
    app.secureTextFields["secret"].tap()
    app.secureTextFields["secret"].typeText("123456")
    app.buttons["login"].tap()
    let work = app.buttons["work-test/item"]
    XCTAssertTrue(work.waitForExistence(timeout: 8))
    app.terminate()
    app.launch()
    XCTAssertTrue(work.waitForExistence(timeout: 10))
    logoutFromCatalog(app)
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
    checkEmailOnly(app)
    XCTAssertFalse(work.exists || app.staticTexts["上次登录已失效，请重新登录。"].exists)
    // Simulate terminating before the old preference deletion reaches disk.
    let port = try XCTUnwrap(ProcessInfo.processInfo.environment["WWP_FIXTURE_PORT"])
    app.terminate()
    app.launchArguments += ["-fixture.login." + port, "云端站"]
    app.launch()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 6))
    checkEmailOnly(app)
    XCTAssertFalse(app.staticTexts["上次登录已失效，请重新登录。"].waitForExistence(timeout: 2))
    XCTAssertFalse(work.exists || app.buttons["retryRestore"].exists)
  }

  @MainActor
  func testPersistentLogin() throws {
    let app = try launchFixture()
    login(app)
    let work = app.buttons["work-test/item"]
    XCTAssertTrue(work.waitForExistence(timeout: 8))
    app.terminate()
    if let expected = ProcessInfo.processInfo.environment["WWP_UPGRADE_VERSION"] {
      print("WWP ready for simulator upgrade")
      sleep(10)
      app.launch()
      XCTAssertTrue(work.waitForExistence(timeout: 10))
      logoutFromCatalog(app)
      XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
      app.buttons["playbackHelp"].tap()
      let version = app.staticTexts["appVersion"]
      if !version.waitForExistence(timeout: 2) { app.swipeUp() }
      XCTAssertTrue(version.waitForExistence(timeout: 3))
      print("Installed after upgrade", version.label)
      XCTAssertTrue(version.label.contains(expected))
      app.terminate()
    } else {
      app.launch()
      XCTAssertTrue(work.waitForExistence(timeout: 10))
      logoutFromCatalog(app)
      XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
      app.terminate()
    }
    app.launch()
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
    XCTAssertFalse(work.waitForExistence(timeout: 2))
  }

  @MainActor
  func testPausedMovieRelaunch() throws { try movieRelaunch(swipe: false) }

  @MainActor
  func testSwipeMovieRelaunch() throws { try movieRelaunch(swipe: true) }

  @MainActor
  private func movieRelaunch(swipe: Bool) throws {
    let app = try launchFixture()
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    play.tap()
    let clock = app.staticTexts["elapsed"]
    let toggle = app.buttons["Play/Pause"].firstMatch
    let close = app.buttons["closeStream"]
    let quick = app.buttons["quickResume-demo/episode"]
    func seconds(_ text: String) throws -> Int {
      let parts = text.split(separator: ":")
      XCTAssertTrue((2...3).contains(parts.count))
      return try parts.reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
    }
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    XCTAssertFalse(app.buttons["exitPrivatePlayback"].exists)
    sleep(4)
    toggle.tap()
    XCTAssertEqual(toggle.label, "播放")
    sleep(1)
    let paused = clock.label
    XCTAssertGreaterThan(try seconds(paused), 2)
    if swipe {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.4))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.4)))
    }
    let saved = clock.label
    close.tap()
    if swipe {
      XCTAssertEqual(try seconds(saved) - seconds(paused), 36 * 60, accuracy: 1)
    } else {
      XCTAssertEqual(saved, paused)
    }
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    XCTAssertTrue(play.label.contains(saved), play.label)
    app.terminate()
    app.launch()
    XCTAssertTrue(quick.waitForExistence(timeout: 12))
    XCTAssertTrue(quick.label.contains(saved), quick.label)
    quick.tap()
    XCTAssertTrue(clock.waitForExistence(timeout: 12))
    let resumed = try seconds(clock.label)
    let target = try seconds(saved)
    XCTAssertTrue((target...target + 3).contains(resumed))
    sleep(2)
    let advanced = try seconds(clock.label)
    XCTAssertGreaterThan(advanced, resumed)
    print("Movie relaunch", paused, saved, resumed, advanced)
    close.tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  private func returnFromSwitcher(_ app: XCUIApplication, privateContent: Bool = false) {
    let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.999))
    let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48))
    bottom.press(forDuration: 0.05, thenDragTo: middle, withVelocity: .fast, thenHoldForDuration: 1)
    sleep(2)
    let screen = XCUIScreen.main.screenshot()
    let shot = XCTAttachment(screenshot: screen)
    shot.name = "Private app switcher"
    shot.lifetime = .keepAlways
    add(shot)
    print("Switcher app state", app.state.rawValue)
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    let landscape = tablet && screen.image.size.width > screen.image.size.height
    let point = landscape ? CGVector(dx: 0.825, dy: 0.235)
      : tablet ? CGVector(dx: 0.76, dy: 0.26) : CGVector(dx: 0.89, dy: 0.50)
    // Exclude rounded corners and the SpringBoard icon at the bottom.
    if privateContent {
      let bounds = CGRect(origin: .zero, size: screen.image.size)
      // The phone's rightmost card is partially off screen. Sample its
      // visible interior without including the previous app or the icon.
      let region: CGRect
      if !tablet {
        region = CGRect(x: 0.82, y: 0.19, width: 0.15, height: 0.60)
      } else {
        region = landscape ? CGRect(x: 0.705, y: 0.12, width: 0.24, height: 0.22)
          : CGRect(x: 0.63, y: 0.12, width: 0.26, height: 0.25)
      }
      let interior = region.applying(CGAffineTransform(scaleX: bounds.width, y: bounds.height))
      guard let context = CGContext(data: nil, width: 160, height: 220, bitsPerComponent: 8,
        bytesPerRow: 160, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
        let pixels = context.data else { return XCTFail("Cannot inspect switcher preview") }
      defer { withExtendedLifetime(context) {} }
      // A failed draw must not pass as a black preview.
      context.setFillColor(gray: 1, alpha: 1)
      context.fill(CGRect(x: 0, y: 0, width: 160, height: 220))
      context.scaleBy(x: 160 / interior.width, y: 220 / interior.height)
      context.translateBy(x: -interior.minX, y: -interior.minY)
      UIGraphicsPushContext(context)
      screen.image.draw(in: bounds)
      UIGraphicsPopContext()
      let brightest = UnsafeBufferPointer(start: pixels.assumingMemoryBound(to: UInt8.self), count: 160 * 220).max() ?? 255
      print("Private preview peak luminance", brightest)
      XCTAssertLessThanOrEqual(brightest, 8, "Private preview should be covered")
      for marker in ["隐私校验片名", "隐私校验集名", "demo/first", "专区匹配", "受限片名", "专区导演"] {
        let exposed = springboard.descendants(matching: .any).matching(NSPredicate(
          format: "label CONTAINS %@ OR value CONTAINS %@", marker, marker
        )).firstMatch
        XCTAssertFalse(exposed.exists, "Private metadata in the app switcher")
      }
    }
    // Keep the same landscape coordinate space as the opening gesture.
    // SpringBoard still reports portrait bounds after rotating the player.
    let surface = landscape ? app : springboard
    surface.coordinate(withNormalizedOffset: point).tap()
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
  }

  @MainActor
  func testInitialPINExpiry() throws {
    let app = try launchFixture()
    app.buttons["邮箱"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("bl@example.test")
    let secret = app.secureTextFields["secret"]
    secret.tap()
    secret.typeText("123456")
    let start = ContinuousClock.now
    app.buttons["login"].tap()
    declineFixturePasswordSave(app)
    openZone(app)
    let pin = app.secureTextFields["parentPIN"]
    let confirm = app.buttons["confirmPIN"]
    XCTAssertTrue(pin.waitForExistence(timeout: 8))
    pin.tap()
    pin.typeText("593817")
    confirm.tap()
    XCTAssertEqual(confirm.label, "确认设置")
    pin.tap()
    pin.typeText("593")
    XCTAssertFalse(confirm.isEnabled)
    let verify = app.buttons["verifySetup"]
    XCTAssertTrue(verify.waitForExistence(timeout: 125))
    print("Initial setup expired", start.duration(to: .now))
    XCTAssertGreaterThanOrEqual(start.duration(to: .now), .seconds(120))
    XCTAssertTrue(app.staticTexts["pinError"].label.contains("已过期"))
    XCTAssertFalse(pin.exists || confirm.exists || app.buttons["zone-bl"].exists)
    app.buttons["cancelZone"].tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testSetupSwitcher() throws { try setupSwitcher(duringLogin: false) }

  @MainActor
  func testLoginSetupSwitcher() throws { try setupSwitcher(duringLogin: true) }

  @MainActor
  private func setupSwitcher(duringLogin: Bool) throws {
    let app = try launchFixture()
    app.buttons["邮箱"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("bl@example.test")
    let secret = app.secureTextFields["secret"]
    secret.tap()
    secret.typeText("123456")
    app.buttons["login"].tap()
    if duringLogin {
      XCTAssertTrue(app.buttons["cancelLogin"].waitForExistence(timeout: 4))
      returnFromSwitcher(app)
      XCTAssertTrue(app.buttons["cancelLogin"].exists)
      XCTAssertTrue(app.buttons["cancelLogin"].waitForNonExistence(timeout: 12))
    }
    declineFixturePasswordSave(app)
    openZone(app)
    let pin = app.secureTextFields["parentPIN"]
    if !duringLogin {
      XCTAssertTrue(pin.waitForExistence(timeout: 8))
      XCTAssertEqual(app.buttons["confirmPIN"].label, "下一步")
      returnFromSwitcher(app)
    }
    XCTAssertTrue(app.buttons["verifySetup"].waitForExistence(timeout: 5))
    XCTAssertFalse(pin.exists || app.buttons["zone-bl"].exists)
    app.buttons["cancelZone"].tap()
    openZone(app)
    XCTAssertTrue(app.buttons["verifySetup"].waitForExistence(timeout: 5))
    XCTAssertFalse(pin.exists)
    app.buttons["cancelZone"].tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testPrivateQuickResume() throws { try privateQuickResume(backgroundLocked: false) }

  @MainActor
  func testPrivateCapture() throws {
    try privateQuickResume(backgroundLocked: true, capture: true)
  }

  @MainActor
  func testPrivateControlCenter() throws {
    try privateQuickResume(backgroundLocked: true, controlCenter: true)
  }

  @MainActor
  func testPrivateLockedBackground() throws { try privateQuickResume(backgroundLocked: true) }

  @MainActor
  func testPrivateSwitcher() throws { try privateQuickResume(backgroundLocked: true, switcher: true) }

  @MainActor
  func testPrivateLandscapeSwitcher() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    try privateQuickResume(backgroundLocked: true, switcher: true, rotate: true)
  }

  @MainActor
  func testPrivateRotatedTimerSwitcher() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
    XCUIDevice.shared.orientation = .portrait
    try privateQuickResume(backgroundLocked: true, switcher: true, rotatedTimer: true)
  }

  @MainActor
  private func privateQuickResume(backgroundLocked: Bool, switcher: Bool = false, rotate: Bool = false, rotatedTimer: Bool = false, controlCenter: Bool = false, capture: Bool = false) throws {
    continueAfterFailure = false
    let app = try shortCatalog(sync: false, returning: false, arguments: ["-emailOnlyFixture"] + (capture ? ["-simulatePrivateCapture"] : []))
    let title = app.buttons["work-test/item"]
    title.tap()
    let play = app.buttons["stream"]
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    play.tap()
    let clock = app.staticTexts["elapsed"]
    let toggle = app.buttons["Play/Pause"].firstMatch
    let lock = app.buttons["exitPrivatePlayback"]
    let quick = app.buttons["quickResume-demo/first"]
    let reference = app.buttons["copyPlaybackReference"]
    func seconds() throws -> Int {
      let fields = clock.label.split(separator: ":")
      XCTAssertTrue((2...3).contains(fields.count))
      return try fields.reduce(0) { $0 * 60 + (try XCTUnwrap(Int($1))) }
    }
    func reveal() {
      if !lock.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap() }
      XCTAssertTrue(lock.waitForExistence(timeout: 3))
    }
    let privateMetadata = app.descendants(matching: .any).matching(NSPredicate(
      format: "label CONTAINS %@ OR value CONTAINS %@", "隐私校验片名", "隐私校验片名"
    )).firstMatch
    let privateEpisode = app.descendants(matching: .any).matching(NSPredicate(
      format: "label CONTAINS %@ OR value CONTAINS %@", "隐私校验集名", "隐私校验集名"
    )).firstMatch
    func checkNoPrivatePlayback() {
      XCTAssertFalse(privateEpisode.exists)
      XCTAssertFalse(privateMetadata.exists)
      for id in ["expandStream", "miniToggle", "miniClose", "miniRewind", "miniUndoRewind", "miniRetry", "miniReconnect", "miniPauseLoading", "minimizeStream"] {
        XCTAssertFalse(app.buttons[id].exists, id)
      }
    }
    func checkPrivateControls() {
      XCTAssertFalse(app.buttons["minimizeStream"].exists)
      XCTAssertTrue(app.buttons["lockPlayback"].exists)
      for id in ["captureFrame", "shareFrame", "pictureInPicture", "videoRoutePicker"] {
        XCTAssertFalse(app.buttons[id].exists, id)
      }
    }
    func checkLocked() {
      XCTAssertTrue(app.buttons["openZone"].waitForExistence(timeout: 8))
      XCTAssertFalse(title.exists || quick.exists || app.buttons["resume-demo/first"].exists)
      XCTAssertFalse(clock.exists || reference.exists || app.buttons["copyPreviousReference"].exists)
      checkNoPrivatePlayback()
      let playing = app.buttons["tab-playing"]
      XCTAssertEqual(playing.value as? String, "当前没有播放中的影片")
      playing.tap()
      XCTAssertTrue(app.buttons["findMovie"].waitForExistence(timeout: 4))
      checkNoPrivatePlayback()
      XCTAssertFalse(title.exists || quick.exists || app.buttons["resume-demo/first"].exists)
      XCTAssertFalse(clock.exists || reference.exists || app.buttons["copyPreviousReference"].exists)
      app.buttons["tab-home"].tap()
      XCTAssertTrue(app.buttons["openZone"].waitForExistence(timeout: 4))
    }
    XCTAssertTrue(clock.waitForExistence(timeout: 14))
    checkPrivateControls()
    XCTAssertTrue(reference.exists)
    sleep(4)
    reveal()
    toggle.tap()
    XCTAssertEqual(toggle.label, "播放")
    // The shelf shows episode time, while the scrubber uses the file offset.
    sleep(1)
    let saved = try seconds()
    let episodeTime = String(app.staticTexts["shortElapsed"].label.prefix(5))
    print("Paused file and episode", saved, episodeTime)
    XCTAssertGreaterThanOrEqual(saved, 3)
    XCTAssertEqual(episodeTime, String(format: "00:%02d", saved - 3))
    lock.tap()
    checkLocked()
    openZone(app)
    unlockFixture(app)
    chooseZone(app)
    XCTAssertTrue(quick.waitForExistence(timeout: 8))
    XCTAssertTrue(privateMetadata.exists)
    XCTAssertTrue(privateEpisode.exists)
    XCTAssertTrue(quick.label.contains(episodeTime), quick.label)
    quick.tap()
    XCTAssertTrue(clock.waitForExistence(timeout: 10))
    let restored = try seconds()
    print("Restored offset", restored)
    XCTAssertTrue((saved...saved + 3).contains(restored))
    XCTAssertFalse(reference.exists || app.buttons["captureFrame"].exists)
    sleep(2)
    reveal()
    let advanced = try seconds()
    XCTAssertGreaterThan(advanced, restored)
    print("Private resume seconds", saved, restored, advanced)
    checkPrivateControls()
    if backgroundLocked {
      if rotate {
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        reveal()
        XCTAssertTrue(clock.exists)
      }
      let unlock = app.buttons["unlockPlayback"]
      if rotatedTimer {
        let turn = app.buttons["rotateVideo"]
        turn.tap()
        XCTAssertTrue(turn.wait(for: \.label, toEqual: "切到竖屏", timeout: 3))
        XCTAssertGreaterThan(app.frame.height, app.frame.width)
        app.buttons["timeJump"].tap()
        app.buttons["sleepTimer"].tap()
        XCTAssertTrue(app.buttons["15 分钟"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["jumpPosition"].exists)
        returnFromSwitcher(app, privateContent: true)
        XCTAssertTrue(app.buttons["sleepTimer"].waitForNonExistence(timeout: 4))
        XCTAssertFalse(app.buttons["15 分钟"].exists || app.staticTexts["jumpPosition"].exists)
      } else {
        app.buttons["lockPlayback"].tap()
      }
      if capture {
        let notice = app.staticTexts["privateCaptureNotice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 6))
        XCTAssertFalse(clock.exists || app.secureTextFields["parentPIN"].exists)
        checkNoPrivatePlayback()
        if UIDevice.current.userInterfaceIdiom == .phone {
          app.buttons["cancelZone"].tap()
          checkLocked()
          openZone(app)
          XCTAssertTrue(notice.waitForExistence(timeout: 4))
          XCTAssertFalse(app.secureTextFields["parentPIN"].exists)
        }
        app.buttons["endTestCapture"].tap()
      } else if !rotatedTimer {
        XCTAssertTrue(unlock.waitForExistence(timeout: 3))
        XCTAssertFalse(lock.exists)
        if controlCenter {
          let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
          let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.001))
          top.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.72)))
          sleep(2)
          let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
          shot.name = "Private Control Center"
          shot.lifetime = .keepAlways
          add(shot)
          // Simulator Control Center can be empty. This checks the visible
          // accessibility tree and re-lock, not a physical media tile.
          let root = system.descendants(matching: .any)["cc-root-folder-view"].firstMatch
          XCTAssertTrue(root.waitForExistence(timeout: 3))
          XCTAssertGreaterThan(root.frame.width, 0)
          for marker in ["隐私校验片名", "隐私校验集名", "demo/first"] {
            XCTAssertFalse(system.descendants(matching: .any).matching(NSPredicate(
              format: "label CONTAINS %@ OR value CONTAINS %@", marker, marker
            )).firstMatch.exists)
          }
          system.swipeUp()
        } else if switcher {
          returnFromSwitcher(app, privateContent: true)
        } else {
          XCUIDevice.shared.press(.home)
          XCTAssertTrue(app.wait(for: .runningBackground, timeout: 4) || app.state == .runningBackgroundSuspended)
          app.activate()
        }
      }
      XCTAssertTrue(app.secureTextFields["parentPIN"].waitForExistence(timeout: 8))
      XCTAssertFalse(unlock.exists || lock.exists || clock.exists || quick.exists || title.exists)
      XCTAssertFalse(app.buttons["zone-bl"].exists || app.buttons["resumeAudio"].exists)
      checkNoPrivatePlayback()
      app.buttons["cancelZone"].tap()
    } else {
      lock.tap()
    }
    checkLocked()
    // Profile history is a separate navigation stack from the center tab.
    app.buttons["tab-profile"].tap()
    let history = app.buttons["profileHistory"]
    XCTAssertTrue(history.waitForExistence(timeout: 4))
    checkNoPrivatePlayback()
    history.tap()
    XCTAssertTrue(app.staticTexts["暂无观看进度"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["history-demo/first"].exists)
    XCTAssertFalse(app.buttons["forget-demo/first"].exists)
    XCTAssertFalse(app.buttons["copyPreviousReference"].exists)
    checkNoPrivatePlayback()
    app.navigationBars.buttons.firstMatch.tap()
    app.buttons["tab-home"].tap()
    XCTAssertTrue(app.buttons["openZone"].waitForExistence(timeout: 4))
    logoutFromCatalog(app)
  }

  @MainActor
  func testPrivateRecoveryReference() throws {
    let app = try shortCatalog(sync: false, returning: false)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    let previous = app.buttons["copyPreviousReference"]
    let copy = app.buttons["copyPlaybackReference"]
    for first in [true, false] {
      XCTAssertTrue(play.waitForExistence(timeout: 6))
      play.tap()
      XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 14))
      XCTAssertTrue(app.buttons["lockPlayback"].exists)
      XCTAssertFalse(app.buttons["captureFrame"].exists)
      if first {
        XCTAssertTrue(copy.isHittable)
        copy.tap()
        let lines = try XCTUnwrap(copy.value as? String).components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].hasSuffix(" · 2"))
        XCTAssertEqual(lines[1], "#1 start network via=grant urlError=-1005")
        XCTAssertFalse(lines.joined().contains("://"))
      } else {
        XCTAssertFalse(copy.exists)
      }
      app.buttons["closeStream"].tap()
      XCTAssertTrue(play.waitForExistence(timeout: 6))
      XCTAssertFalse(previous.exists)
    }
    XCTAssertTrue(app.buttons["lockDetail"].waitForExistence(timeout: 5))
    app.buttons["lockDetail"].tap()
    XCTAssertTrue(app.buttons["openZone"].waitForExistence(timeout: 6))
    XCTAssertFalse(previous.exists || copy.exists)
    logoutFromCatalog(app)
  }

  @MainActor
  func testPrivateBackgroundGrant() throws { try privateBackground(media: false) }

  @MainActor
  func testPrivateBackgroundMedia() throws { try privateBackground(media: true) }

  @MainActor
  func testPrivateExitGrant() throws { try privateBackground(media: false, exit: true) }

  @MainActor
  func testPrivateBackgroundFailure() throws { try privateBackground(media: false, failure: true) }

  @MainActor
  func testPrivateExitFailure() throws { try privateBackground(media: false, exit: true, failure: true) }

  @MainActor
  func testPrivateExitMedia() throws { try privateBackground(media: true, exit: true) }

  @MainActor
  private func privateBackground(media: Bool, exit: Bool = false, failure: Bool = false) throws {
    func mediaStatus() throws -> [String: Int] {
      let port = try XCTUnwrap(ProcessInfo.processInfo.environment["WWP_FIXTURE_PORT"])
      let data = try Data(contentsOf: URL(string: "http://127.0.0.1:" + port + "/test/private-media")!)
      return try JSONDecoder().decode([String: Int].self, from: data)
    }
    continueAfterFailure = false
    let app = try launchFixture()
    app.buttons["邮箱"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("bl@example.test")
    login(app, protected: true)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    XCTAssertTrue(play.waitForExistence(timeout: 8))
    let title = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "极夜之湖", "极夜之湖")).firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 4))
    play.tap()
    XCTAssertTrue(app.staticTexts[media ? "streamWaiting" : "streamStatus"].waitForExistence(timeout: 8))
    if media {
      XCTAssertGreaterThan(try XCTUnwrap(mediaStatus()["pendingMedia"]), 0)
    } else { sleep(1) }
    XCTAssertTrue(app.buttons["exitPrivatePlayback"].waitForExistence(timeout: 3))
    for id in ["minimizeStream", "expandStream", "miniRenewAddress", "miniPauseLoading"] {
      XCTAssertFalse(app.buttons[id].exists, id)
    }
    if failure {
      XCTAssertTrue(app.buttons["retryStream"].waitForExistence(timeout: 10))
      XCTAssertFalse(app.buttons["minimizeStream"].exists)
      XCTAssertFalse(app.buttons["miniRetry"].exists)
      XCTAssertTrue(app.buttons["copyPlaybackReference"].exists)
    }
    if exit {
      let lock = app.buttons["exitPrivatePlayback"]
      XCTAssertTrue(lock.waitForExistence(timeout: 3))
      lock.tap()
      XCTAssertTrue(app.buttons["openZone"].waitForExistence(timeout: 6))
      XCTAssertFalse(app.buttons["retryStream"].exists || app.buttons["work-test/item"].exists)
      openZone(app)
    } else {
      XCUIDevice.shared.press(.home)
      XCTAssertTrue(app.wait(for: .runningBackground, timeout: 4) || app.state == .runningBackgroundSuspended)
      sleep(2)
      app.activate()
    }
    let pin = app.secureTextFields["parentPIN"]
    XCTAssertTrue(pin.waitForExistence(timeout: 8))
    XCTAssertFalse(app.staticTexts["elapsed"].waitForExistence(timeout: 3))
    XCTAssertFalse(play.exists || app.buttons["work-test/item"].exists)
    func checkLocked() {
      XCTAssertFalse(title.exists)
      XCTAssertFalse(app.sliders["Current position"].firstMatch.exists)
      for id in ["expandStream", "miniToggle", "miniRetry", "miniReconnect", "miniRenewAddress",
                 "miniPauseLoading", "zone-adult", "quickResume-demo/first"] {
        XCTAssertFalse(app.buttons[id].exists, id)
      }

      for id in ["retryStream", "retryBeforeJump", "returnToDetail", "copyPlaybackReference",
                 "copyPreviousReference", "resumeAudio", "exitPrivatePlayback", "zone-bl"] {
        XCTAssertFalse(app.buttons[id].exists, id)
      }
      XCTAssertFalse(app.staticTexts["streamStatus"].exists || app.staticTexts["streamWaiting"].exists)
    }
    checkLocked()
    XCTAssertTrue(pin.exists)
    if media {
      let status = try mediaStatus()
      XCTAssertEqual(status["pendingMedia"], 0)
      XCTAssertFalse(app.buttons["resumeAudio"].exists || app.buttons["retryStream"].exists)
      print("Private requests after relock", status)
    }
    app.buttons["cancelZone"].tap()
    XCTAssertTrue(app.buttons["openZone"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["resume-demo/first"].exists)
    checkLocked()
    if media {
      let playing = app.buttons["tab-playing"]
      XCTAssertTrue(playing.waitForExistence(timeout: 4))
      XCTAssertEqual(playing.value as? String, "当前没有播放中的影片")
      playing.tap()
      XCTAssertTrue(app.buttons["findMovie"].waitForExistence(timeout: 4))
      checkLocked()
      XCTAssertEqual(try mediaStatus()["pendingMedia"], 0)
      app.buttons["tab-home"].tap()
    }
    logoutFromCatalog(app)
  }

  @MainActor
  func testBackgroundGrant() throws { try backgroundGrant(interrupt: false) }

  @MainActor
  func testBackgroundInterruptedGrant() throws { try backgroundGrant(interrupt: true) }

  @MainActor
  private func backgroundGrant(interrupt: Bool) throws {
    func checkGrant(_ attempts: Int) throws {
      let port = try XCTUnwrap(ProcessInfo.processInfo.environment["WWP_FIXTURE_PORT"])
      let url = URL(string: "http://127.0.0.1:" + port + "/test/background-grant")!
      let state = try JSONDecoder().decode([String: Int].self, from: Data(contentsOf: url))
      XCTAssertEqual(state["interrupted"], 1)
      XCTAssertEqual(state["attempts"], attempts)
      print("Grant attempts", state)
    }
    let app = try launchFixture()
    login(app)
    app.buttons["work-test/item"].tap()
    app.buttons["stream"].tap()
    let reading = app.staticTexts["streamStatus"]
    func expectRate() {
      let match = NSPredicate(format: "label MATCHES %@", #"^设备 ↓ [0-9]+[.,][0-9] [KM]B/s$"#)
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: match, object: reading)], timeout: 5), .completed)
      print("Grant transfer", reading.label)
    }
    expectRate()
    XCUIDevice.shared.press(.home)
    XCTAssertTrue(app.wait(for: .runningBackground, timeout: 4) || app.state == .runningBackgroundSuspended)
    if interrupt { try checkGrant(1) }
    sleep(4)
    if interrupt { try checkGrant(1) }
    app.activate()
    if interrupt { expectRate() }
    let resume = app.buttons["resumeAudio"]
    XCTAssertTrue(resume.waitForExistence(timeout: 10))
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 4))
    sleep(2)
    XCTAssertEqual(elapsed.label, "00:00")
    if interrupt { try checkGrant(2) }
    resume.tap()
    let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label MATCHES %@", "00:0[2-9]"), object: elapsed)
    XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 8), .completed)
    XCTAssertFalse(resume.exists)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
  }

  @MainActor
  func testSlowGrant() throws { try slowGrant(large: false) }

  @MainActor
  func testLargeSlowGrant() throws { try slowGrant(large: true) }

  @MainActor
  func testMiniSlowGrant() throws {
    try slowGrant(large: ProcessInfo.processInfo.environment["WWP_LARGE_MINI_RATE"] == "1", mini: true)
  }

  @MainActor
  private func slowGrant(large: Bool, mini: Bool = false) throws {
    if large { XCUIDevice.shared.orientation = .portrait }
    defer { if large { XCUIDevice.shared.orientation = .portrait } }
    let app = try launchFixture(arguments: ["-emailOnlyFixture"] + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : []))
    let position = app.sliders["Current position"].firstMatch
    func time() -> String { position.value as? String ?? "" }
    app.textFields["email"].tap()
    app.textFields["email"].typeText("slow@example.test")
    login(app)
    let work = app.buttons["work-test/item"]
    if large && work.frame.midY >= app.buttons["tab-search"].frame.minY { app.swipeUp() }
    work.tap()
    let play = app.buttons["stream"]
    let waiting = app.staticTexts["streamStatus"]
    func checkRate() {
      let rate = NSPredicate(format: "label MATCHES %@", #"设备 ↓ [0-9]+[.,][0-9] [KM]B/s"#)
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: rate, object: waiting)], timeout: 3), .completed)
      XCTAssertEqual(app.staticTexts.matching(identifier: "streamStatus").count, 1)
      XCTAssertTrue(app.frame.contains(waiting.frame))
      print("Grant rate", waiting.label, waiting.frame)
    }
    for attempt in 0..<2 {
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      XCTAssertEqual(play.label, "立即播放")
      play.tap()
      XCTAssertTrue(waiting.waitForExistence(timeout: 10))
      checkRate()
      XCTAssertTrue(app.buttons["closeStream"].isHittable)
      if mini && attempt == 0 {
        app.buttons["minimizeStream"].tap()
        let close = app.buttons["miniClose"]
        XCTAssertTrue(close.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["miniRenewAddress"].exists)
        XCTAssertFalse(try XCTUnwrap(app.buttons["tab-playing"].value as? String).contains("可重新获取地址"))
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 3))
        continue
      }
      if attempt == 1 {
        XCTAssertTrue(waiting.waitForNonExistence(timeout: 26))
        XCTAssertTrue(position.waitForExistence(timeout: 8))
        sleep(2)
        XCTAssertTrue(time() > "00:01")
      }
      app.buttons["closeStream"].tap()
    }
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    XCTAssertTrue(play.label.contains("继续观看"))
    let saved = String(play.label.suffix(5))
    play.tap()
    let renew = app.buttons[mini ? "miniRenewAddress" : "renewAddress"]
    XCTAssertTrue(waiting.waitForExistence(timeout: 7))
    if mini {
      app.buttons["minimizeStream"].tap()
      XCTAssertTrue(app.buttons["expandStream"].waitForExistence(timeout: 3))
      app.buttons["tab-profile"].tap()
      XCTAssertTrue(app.buttons["miniPauseLoading"].isHittable)
    }
    if large && !mini { XCUIDevice.shared.orientation = .landscapeLeft }
    XCTAssertFalse(renew.exists)
    XCTAssertTrue(renew.waitForExistence(timeout: 10))
    if mini {
      XCTAssertEqual(renew.label, "重新获取地址")
      XCTAssertTrue(try XCTUnwrap(app.buttons["tab-playing"].value as? String).hasSuffix("，可重新获取地址"))
      let expand = app.buttons["expandStream"]
      let pause = app.buttons["miniPauseLoading"]
      pause.tap()
      XCTAssertTrue(pause.wait(for: \.label, toEqual: "撤销等待期间的暂停", timeout: 3))
      XCTAssertTrue(expand.label.contains("已暂停") && expand.label.contains("B/s"), expand.label)
      XCTAssertLessThanOrEqual(expand.frame.maxX, renew.frame.minX)
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = "Paused speed"
      shot.lifetime = .keepAlways
      add(shot)
      pause.tap()
      XCTAssertTrue(pause.wait(for: \.label, toEqual: "暂停", timeout: 3))
    } else {
      checkRate()
      XCTAssertTrue(renew.label.contains(saved), renew.label)
    }
    if large && !mini {
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = "Transfer layout"
      shot.lifetime = .keepAlways
      add(shot)
      print("Transfer layout", app.frame, waiting.label, waiting.frame, renew.frame)
      XCTAssertTrue(app.frame.width > app.frame.height)
      XCTAssertGreaterThan(waiting.frame.width, 200)
      XCTAssertTrue(waiting.label.hasSuffix("B/s"))
      XCTAssertTrue(app.frame.contains(renew.frame))
      XCTAssertFalse(renew.frame.intersects(waiting.frame))
    }
    renew.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    XCTAssertTrue(renew.waitForNonExistence(timeout: 3))
    if mini {
      XCTAssertTrue(app.buttons["miniToggle"].waitForExistence(timeout: 10))
      XCTAssertFalse(try XCTUnwrap(app.buttons["tab-playing"].value as? String).contains("可重新获取地址"))
      app.buttons["tab-playing"].tap()
    }
    XCTAssertTrue(position.waitForExistence(timeout: 10))
    XCTAssertGreaterThanOrEqual(time(), saved)
    sleep(2)
    XCTAssertGreaterThan(time(), saved)
    if large {
      if mini { XCTAssertGreaterThan(app.frame.height, app.frame.width) }
      else { XCTAssertGreaterThan(app.frame.width, app.frame.height) }
    }
    let copy = app.buttons["copyPlaybackReference"]
    XCTAssertTrue(copy.waitForExistence(timeout: 4))
    copy.tap()
    let report = try XCTUnwrap(copy.value as? String).components(separatedBy: "\n")
    XCTAssertEqual(report.count, 2)
    XCTAssertNotNil(report.last?.range(of: "^#1 start manualReconnect @" + saved + " via=grant age=([89]|[1-9][0-9]+)s$", options: .regularExpression))
    app.buttons["closeStream"].tap()
    if mini {
      XCTAssertTrue(app.buttons["profileHistory"].waitForExistence(timeout: 5))
      app.buttons["tab-home"].tap()
    }
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testStartupReconnect() throws { try checkStartupReconnect(resume: false) }

  @MainActor
  func testResumeReconnect() throws { try checkStartupReconnect(resume: true) }

  @MainActor
  func testDisconnectDuringReconnect() throws { try checkStartupReconnect(resume: true, disconnect: true) }

  @MainActor
  private func checkStartupReconnect(resume: Bool, disconnect: Bool = false) throws {
    let triggers = resume ? ["-simulateAudioInterruption", "-simulateBusyAudio"] : ["-simulateAudioDisconnect"]
    let app = try launchFixture(arguments: disconnect ? ["-disconnectDuringReconnect"] : triggers)
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    var saved = 0
    if resume {
      play.tap()
      XCTAssertTrue(app.buttons["timeJump"].waitForExistence(timeout: 8))
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.44))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.44)))
      XCTAssertTrue(app.staticTexts["swipeTimeline"].waitForExistence(timeout: 2))
      app.buttons["closeStream"].tap()
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      XCTAssertTrue(play.label.contains("继续观看"))
      saved = try XCTUnwrap(Int(play.label.suffix(2)))
      XCTAssertGreaterThanOrEqual(saved, 8)
    }
    play.tap()
    let button = app.buttons["reconnectStream"]
    XCTAssertTrue(app.staticTexts["streamWaiting"].waitForExistence(timeout: 6))
    XCTAssertFalse(button.exists)
    XCTAssertTrue(button.waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["timeJump"].exists)
    if resume {
      XCTAssertTrue(app.staticTexts["streamWaiting"].label.hasSuffix("B/s"))
    }
    button.tap()
    XCTAssertTrue(button.waitForNonExistence(timeout: 3))
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(elapsed.waitForExistence(timeout: 12))
    sleep(2)
    let current = try XCTUnwrap(Int(elapsed.label.suffix(2)))
    print("Saved and recovered", saved, current)
    if disconnect {
      XCTAssertEqual(current, saved)
      XCTAssertEqual(app.buttons["Play/Pause"].firstMatch.label, "播放")
    } else {
      XCTAssertTrue((saved + 1...saved + 5).contains(current))
    }
    if resume && !disconnect {
      app.buttons["lockPlayback"].tap()
    } else if !disconnect {
      app.buttons["timeJump"].tap()
      app.buttons["cancelTime"].tap()
    }
    let continueAudio = app.buttons["resumeAudio"]
    XCTAssertTrue(continueAudio.waitForExistence(timeout: 4))
    XCTAssertTrue(continueAudio.label.contains(resume && !disconnect ? "播放已中断" : "音频设备已断开"))
    sleep(1)
    let paused = elapsed.label
    sleep(3)
    XCTAssertEqual(elapsed.label, paused)
    if !resume {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.44))
      start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.47, dy: 0.44)))
      let undo = app.buttons["undoPlaybackSwipe"]
      XCTAssertTrue(undo.waitForExistence(timeout: 2))
      let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label > %@", paused), object: elapsed)
      XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 2), .completed)
      let stopped = elapsed.label
      sleep(1)
      XCTAssertEqual(elapsed.label, stopped)
      XCTAssertTrue(continueAudio.exists)
      undo.tap()
      let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", paused), object: elapsed)
      XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 2), .completed)
      XCTAssertTrue(continueAudio.exists)
    }
    continueAudio.tap()
    if resume && !disconnect {
      sleep(2)
      XCTAssertTrue(continueAudio.label.contains("重试"))
      XCTAssertEqual(elapsed.label, paused)
      continueAudio.tap()
    }
    XCTAssertTrue(continueAudio.waitForNonExistence(timeout: 3))
    sleep(2)
    XCTAssertGreaterThan(elapsed.label, paused)
    print("Audio pause and resume", paused, elapsed.label)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["stream"].label.contains("继续观看"))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testSlowStart() throws {
    let app = try launchFixture()
    app.buttons["邮箱"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("slow@example.test")
    login(app)
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    let waiting = app.staticTexts["streamWaiting"]
    let elapsed = app.staticTexts["elapsed"]
    for attempt in 0..<2 {
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      XCTAssertEqual(play.label, "立即播放")
      play.tap()
      let numeric = NSPredicate(format: "identifier == %@ AND label MATCHES %@", "streamWaiting",
        #"^(设备|影片) ↓ [0-9]+[.,][0-9] [KM]B/s$"#)
      let reading = app.staticTexts.matching(numeric).firstMatch
      XCTAssertTrue(reading.waitForExistence(timeout: 6))
      print("Loading transfer", reading.label)
      let rateFrame = reading.frame
      XCTAssertEqual(rateFrame.midX, app.frame.midX, accuracy: 2)
      XCTAssertFalse(app.staticTexts["连接影片"].exists)
      XCTAssertFalse(app.staticTexts["缓存中"].exists)
      if attempt == 0 {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Film reel"
        shot.lifetime = .keepAlways
        add(shot)
      }
      #if os(iOS)
      if attempt == 0 {
        for (x, label) in [(0.25, "亮度"), (0.75, "音量")] {
          let start = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.38))
          start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.62)))
          XCTAssertTrue(app.staticTexts["swipeFeedback"].label.contains(label))
          XCTAssertTrue(waiting.exists)
          print("Transfer bounds", label, waiting.label, rateFrame.width, waiting.frame.width)
          XCTAssertEqual(waiting.frame.width, rateFrame.width, accuracy: 1)
          XCTAssertFalse(app.buttons["timeJump"].exists)
        }
      }
      #endif
      if attempt == 1 {
        XCTAssertTrue(waiting.waitForNonExistence(timeout: 10))
        XCTAssertTrue(elapsed.waitForExistence(timeout: 5))
        sleep(2)
        XCTAssertTrue(elapsed.label > "00:01")
        #if os(iOS)
        let before = try XCTUnwrap(Int(elapsed.label.suffix(2)))
        let started = ProcessInfo.processInfo.systemUptime
        app.buttons["lockPlayback"].tap()
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.44))
        left.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.44)))
        app.buttons["unlockPlayback"].tap()
        XCTAssertTrue(elapsed.waitForExistence(timeout: 3))
        sleep(1)
        let after = try XCTUnwrap(Int(elapsed.label.suffix(2)))
        let wall = ProcessInfo.processInfo.systemUptime - started
        print("Locked playback", before, after, wall)
        XCTAssertGreaterThan(after, before)
        XCTAssertLessThanOrEqual(Double(after - before), wall + 2)
        #endif
      }
      app.buttons["closeStream"].tap()
      XCTAssertTrue(waiting.waitForNonExistence(timeout: 5))
    }
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    XCTAssertTrue(play.label.contains("继续观看"))
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testLongPlayback() throws {
    guard ProcessInfo.processInfo.environment["WWP_HOUR"] == "1" else { throw XCTSkip("Use the hour fixture") }
    let app = try launchFixture()
    app.buttons["邮箱"].tap()
    app.textFields["email"].tap()
    app.textFields["email"].typeText("long@example.test")
    login(app)
    if ProcessInfo.processInfo.environment["WWP_REFRESH"] == "1" {
      app.buttons["work-test/item"].tap()
      let refresh = app.buttons["refreshAccess"]
      XCTAssertTrue(refresh.waitForExistence(timeout: 6))
      for notice in ["刷新失败，请稍后重试。", "尚未获得观看权限。"] {
        refresh.tap()
        XCTAssertTrue(app.staticTexts[notice].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["stream"].exists)
      }
      refresh.tap()
      XCTAssertTrue(app.buttons["stream"].waitForExistence(timeout: 5))
      app.navigationBars.buttons.firstMatch.tap()
    }
    app.buttons["enableProgress"].tap()
    app.buttons["开启并同步"].tap()
    XCTAssertTrue(app.buttons["refreshProgress"].waitForExistence(timeout: 6))
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    let elapsed = app.staticTexts["elapsed"]
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    XCTAssertTrue(play.label.contains("59:58"), play.label)
    for attempt in 0..<2 {
      if !play.isHittable { app.swipeUp() }
      let savedTime = String(play.label.suffix(7))
      play.tap()
      if attempt == 1 && ProcessInfo.processInfo.environment["WWP_RETRY_PLAYER"] == "1" {
        let slowMode = ProcessInfo.processInfo.environment["WWP_SLOW_RESUME"]
        if slowMode != nil {
          let waiting = app.staticTexts["streamWaiting"]
          XCTAssertTrue(waiting.waitForExistence(timeout: 6))
          XCTAssertTrue(waiting.label.hasSuffix("B/s"))
          XCTAssertTrue(app.buttons["reconnectStream"].waitForExistence(timeout: 10))
          XCTAssertTrue(app.buttons["closeStream"].isHittable)
        }
        let retry = app.buttons["retryStream"]
        XCTAssertTrue(retry.waitForExistence(timeout: slowMode == "seek" ? 30 : 22))
        if slowMode == "seek" {
          let status = app.staticTexts["streamStatus"]
          XCTAssertTrue(status.waitForExistence(timeout: 3))
          XCTAssertEqual(status.label, "定位播放进度超时，播放服务暂不可用，请稍后重试。")
        }
        XCTAssertTrue(retry.label.contains(savedTime), retry.label)
        XCTAssertTrue(app.buttons["returnToDetail"].exists)
        retry.tap()
        XCTAssertTrue(retry.waitForNonExistence(timeout: 5))
      }
      let crossed = NSPredicate(format: "label BEGINSWITH %@", "1:00:")
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: crossed, object: elapsed)],
        timeout: 15), .completed, elapsed.exists ? elapsed.label : app.debugDescription)
      if attempt == 0 {
        let jump = ProcessInfo.processInfo.environment["WWP_TIME_JUMP"] == "1"
        if jump {
          app.buttons["timeJump"].tap()
          let input = app.textFields["timeInput"]
          XCTAssertTrue(input.waitForExistence(timeout: 5))
          input.tap()
          input.typeText("1:00:10")
          app.buttons["submitTime"].tap()
          XCTAssertTrue(input.waitForNonExistence(timeout: 4))
          let landed = NSPredicate(format: "label BEGINSWITH %@", "1:00:1")
          XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: landed, object: elapsed)],
            timeout: 5), .completed)
        }
        sleep(2)
        app.buttons["closeStream"].tap()
        XCTAssertTrue(elapsed.waitForNonExistence(timeout: 6))
        XCTAssertTrue(play.label.contains(jump ? "1:00:1" : "1:00:"), play.label)
      }
    }
    XCTAssertTrue(elapsed.waitForNonExistence(timeout: 35))
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    XCTAssertEqual(play.label, "立即播放")
    app.navigationBars.buttons.firstMatch.tap()
    logoutFromCatalog(app)
    XCTAssertTrue(app.secureTextFields["secret"].waitForExistence(timeout: 6))
  }

  @MainActor
  func testPlaybackAccess() throws {
    let app = try launchFixture()
    app.buttons["邮箱"].tap()
    let email = app.textFields["email"]
    email.tap()
    email.typeText("viewer@example.test")
    login(app)
    let film = app.buttons["work-test/item"]
    film.tap()
    let play = app.buttons["stream"]
    func requestPlayback() {
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      if !play.isHittable { app.swipeUp() }
      play.tap()
    }
    for (index, message) in ["当前账号没有这部影片的观看权限。", "该片目已下架或不可访问。",
      "影片地址暂不可用，请稍后重试。", "影片地址暂不可用，请稍后重试。",
      "播放服务暂不可用，请稍后重试。", "请求过于频繁，请稍后重试。"].enumerated() {
      if ProcessInfo.processInfo.environment["WWP_EXPIRE_ONLY"] == "1" { break }
      requestPlayback()
      XCTAssertTrue(app.staticTexts[message].waitForExistence(timeout: 6))
      XCTAssertFalse(app.staticTexts["elapsed"].exists)
      XCTAssertEqual(app.buttons["retryStream"].exists, [2, 3, 4].contains(index))
      if index == 5 {
        let cooldown = app.staticTexts["playbackCooldown"]
        XCTAssertTrue(cooldown.exists)
        XCTAssertTrue(app.buttons["retryStream"].waitForExistence(timeout: 13))
        XCTAssertFalse(cooldown.exists)
        app.buttons["retryStream"].tap()
        break
      }
      app.buttons["returnToDetail"].tap()
      XCTAssertTrue(app.buttons["returnToDetail"].waitForNonExistence(timeout: 5))
      if index == 0 {
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(film.waitForExistence(timeout: 5))
        film.tap()
      }
    }
    if ProcessInfo.processInfo.environment["WWP_EXPIRE_ONLY"] == "1" { requestPlayback() }
    XCTAssertTrue(app.staticTexts["登录已过期，请重新登录。"].waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(app.secureTextFields["secret"].waitForExistence(timeout: 5))
    XCTAssertEqual(email.value as? String, "viewer@example.test")
    XCTAssertFalse(app.buttons["login"].isEnabled)
    app.buttons["通行码"].tap()
    app.buttons["邮箱"].tap()
    XCTAssertFalse((email.value as? String ?? "").contains("viewer@example.test"))
    XCTAssertFalse(play.exists)
    XCTAssertFalse(app.buttons["returnToDetail"].exists)
  }

  @MainActor
  func testCatalog() throws {
    let app = try launchFixture()
    let secret = app.secureTextFields["secret"]
    login(app)
    app.buttons["加载更多"].tap()
    XCTAssertTrue(app.buttons["work-second"].waitForExistence(timeout: 4))
    app.buttons["work-test/item"].tap()
    XCTAssertTrue(app.staticTexts["冬夜的湖面"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["当前账号仅可浏览"].exists)
    XCTAssertFalse(app.buttons["stream"].exists)
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(app.buttons["work-second"].waitForExistence(timeout: 5))
    let search = app.textFields["onlineQuery"]
    search.tap()
    search.typeText("a+b")
    XCTAssertTrue(
      app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "搜索命中")).firstMatch
        .waitForExistence(timeout: 5))
    app.buttons["clearQuery"].tap()
    search.tap()
    search.typeText("expired")
    XCTAssertTrue(app.staticTexts["登录已过期，请重新登录。"].waitForExistence(timeout: 6))
    app.buttons["邮箱"].tap()
    let email = app.textFields["email"]
    email.tap()
    email.typeText("viewer@example.test")
    login(app)
    let sync = ProcessInfo.processInfo.environment["WWP_SYNC_CHECK"] == "1"
    if sync {
      app.buttons["enableProgress"].tap()
      app.buttons["开启并同步"].tap()
      XCTAssertTrue(app.buttons["refreshProgress"].waitForExistence(timeout: 5))
    }
    app.buttons["work-test/item"].tap()
    let play = app.buttons["stream"]
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    let nextResume = ProcessInfo.processInfo.environment["WWP_NEXT_RESUME"] == "1"
    let automatic = ProcessInfo.processInfo.environment["WWP_AUTO_NEXT"] == "1"
    let toggle = app.buttons["automaticNext"]
    XCTAssertEqual(toggle.value as? String, "已关闭")
    if automatic {
      if !toggle.isHittable { app.swipeUp() }
      toggle.tap()
      XCTAssertEqual(toggle.value as? String, "已开启")
    }
    XCTAssertEqual(play.label, nextResume ? "继续观看 · 00:02" : "立即播放")
    for button in ["国内", "国际", "openCreditUsage"] {
      XCTAssertFalse(app.buttons[button].exists)
    }
    XCTAssertFalse(app.staticTexts["quoteBalance"].exists)
    func start() {
      if !play.isHittable { app.swipeUp() }
      play.tap()
      XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 12))
    }
    start()
    let inPlayer = app.buttons["streamAutoplay"]
    XCTAssertEqual(inPlayer.value as? String, automatic ? "已开启" : "已关闭")
    inPlayer.tap()
    XCTAssertEqual(inPlayer.value as? String, automatic ? "已关闭" : "已开启")
    let elapsed = app.staticTexts["elapsed"]
    let advanced = NSPredicate(format: "label != %@", "00:00")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: advanced, object: elapsed)], timeout: 6), .completed)
    sleep(2)
    app.buttons["closeStream"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 6))
    XCTAssertTrue(play.label.contains("继续观看"))
    XCTAssertTrue(app.buttons["restartStream"].exists)
    XCTAssertEqual(toggle.value as? String, automatic ? "已关闭" : "已开启")
    start()
    inPlayer.tap()
    XCTAssertEqual(inPlayer.value as? String, automatic ? "已开启" : "已关闭")
    let longSeries = ProcessInfo.processInfo.environment["WWP_LONG_SERIES"] == "1"
    let pick = ProcessInfo.processInfo.environment["WWP_PICK_EPISODE"] == "1"
    let skip = ProcessInfo.processInfo.environment["WWP_SKIP_NEXT"] == "1"
    if skip {
      XCTAssertFalse(automatic)
      if pick {
        app.buttons["streamEpisodes"].tap()
        app.buttons["episode-demo/episode"].tap()
        XCTAssertTrue(elapsed.waitForExistence(timeout: 5))
        app.buttons["streamEpisodes"].tap()
        let query = app.textFields["episodeQuery"]
        query.tap()
        if longSeries {
          query.typeText("#999")
          XCTAssertEqual(app.staticTexts["episodeCount"].label, "0 / 83 项")
          app.buttons["locateEpisode"].tap()
          XCTAssertTrue(app.buttons["episode-demo/episode"].isHittable)
          query.tap()
        }
        query.typeText(longSeries ? "#83" : "#3")
        XCTAssertFalse(app.buttons["episode-demo/bonus"].exists)
        app.buttons["episode-demo/next"].tap()
      } else { app.buttons["streamNext"].tap() }
    }
    if automatic || skip {
      let second = NSPredicate(format: "value CONTAINS %@", "第二集")
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: second, object: elapsed)],
                                    timeout: 40), .completed)
      XCTAssertFalse(inPlayer.exists)
      XCTAssertFalse(app.buttons["streamNext"].exists)
      XCTAssertTrue(elapsed.waitForNonExistence(timeout: 35))
    } else {
      XCTAssertTrue(app.buttons["reviewNext"].waitForExistence(timeout: 40))
      XCTAssertEqual(play.label, "立即播放")
      XCTAssertFalse(app.buttons["restartStream"].exists)
      XCTAssertTrue(app.buttons["reviewNext"].label.contains("播放下一集"))
      if nextResume { XCTAssertTrue(app.buttons["reviewNext"].label.contains("00:13")) }
      app.buttons["reviewNext"].tap()
      XCTAssertTrue(elapsed.waitForExistence(timeout: 10))
      if nextResume { XCTAssertTrue(["00:13", "00:14", "00:15", "00:16"].contains(elapsed.label), elapsed.label) }
      XCTAssertTrue(elapsed.waitForNonExistence(timeout: 35))
    }
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["reviewNext"].exists)
    XCTAssertTrue(app.buttons["versions"].label.contains("第二集"))
    XCTAssertEqual(play.label, "立即播放")
    if skip {
      if longSeries {
        app.buttons["versions"].tap()
        let query = app.textFields["episodeQuery"]
        query.tap()
        query.typeText("#1")
        app.buttons["locateEpisode"].tap()
        XCTAssertTrue(app.buttons["episode-demo/next"].isHittable)
        query.tap()
        query.typeText("#1")
        app.buttons["episode-demo/episode"].tap()
      } else {
        if pick { app.buttons["previousVersion"].tap() }
        app.buttons["previousVersion"].tap()
      }
      XCTAssertTrue(play.label.contains("继续观看"))
      XCTAssertEqual(toggle.value as? String, "已关闭")
    }
    app.navigationBars.buttons.firstMatch.tap()
    if sync {
      XCTAssertTrue(app.buttons["refreshProgress"].waitForExistence(timeout: 5))
      app.buttons["关闭进度同步"].tap()
      XCTAssertTrue(app.buttons["enableProgress"].waitForExistence(timeout: 5))
    }
    logoutFromCatalog(app)
    XCTAssertTrue(secret.waitForExistence(timeout: 5))
  }
}
