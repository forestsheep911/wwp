import AppKit
import SwiftUI
import ApplicationServices

// Operate only the fixture process’s own SwiftUI windows.
@main
struct MacDeviceUIChecks: App {
  @StateObject private var account = Account(store: UserDefaults(suiteName: "WWPChecks." + UUID().uuidString)!)
  var body: some Scene {
    Window("WWP Checks", id: "check") {
      OnlineLibrary(account: account).frame(width: 1024, height: 700)
        .task { await check() }
    }
  }

  @MainActor func check() async {
    guard account.service.origin.host == "127.0.0.1" else { exit(2) }
    let app = AXUIElementCreateApplication(getpid())
    func attr(_ element: AXUIElement, _ name: String) -> AnyObject? {
      var value: CFTypeRef?
      AXUIElementCopyAttributeValue(element, name as CFString, &value)
      return value
    }
    func find(_ element: AXUIElement, _ name: String, _ depth: Int = 0) -> AXUIElement? {
      guard depth < 28 else { return nil }
      let names = ["AXIdentifier", "AXTitle", "AXDescription"].compactMap { attr(element, $0) as? String }
      if names.contains(name) { return element }
      if attr(element, "AXRole") as? String == "AXStaticText", attr(element, "AXValue") as? String == name { return element }
      for node in attr(element, depth == 0 ? "AXWindows" : "AXChildren") as? [AXUIElement] ?? [] {
        if let item = find(node, name, depth + 1) { return item }
      }
      return nil
    }
    func perform(_ name: String, inspect: Bool = false, disabled: Bool = false) async {
      for _ in 0..<30 {
        try? await Task.sleep(for: .milliseconds(200))
        guard let item = find(app, name) else { continue }
        if inspect { return }
        if disabled {
          if attr(item, "AXEnabled") as? Bool == false { return }
          continue
        }
        if attr(item, "AXEnabled") as? Bool == false { continue }
        if AXUIElementPerformAction(item, "AXPress" as CFString) == .success { return }
      }
      print("Failed macOS UI check", name)
      exit(1)
    }
    try? await Task.sleep(for: .seconds(1))
    func inputs(_ view: NSView) -> [NSTextField] {
      if let field = view as? NSTextField, field.isEditable { return [field] }
      return view.subviews.flatMap(inputs)
    }
    guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else { exit(1) }
    let fields = inputs(window.contentView!)
    guard fields.count == 2, let password = fields.first(where: { $0 is NSSecureTextField }) else { exit(1) }
    func enter(_ field: NSTextField) async {
      guard window.makeFirstResponder(field), let editor = field.currentEditor() as? NSTextView else { exit(1) }
      editor.selectAll(nil)
      editor.insertText(field === password ? "fixture-only" : "viewer@example.test", replacementRange: editor.selectedRange())
      try? await Task.sleep(for: .milliseconds(150))
    }
    for field in fields { await enter(field) }
    window.makeFirstResponder(nil)
    await perform("login")
    await perform("replaceLogin", disabled: true)
    await perform("choice-old000")
    await perform("取消登录")
    await perform("login", disabled: true)
    guard account.viewer == nil, account.deviceLimit == nil else { exit(1) }
    await enter(password)
    window.makeFirstResponder(nil)
    await perform("login")
    await perform("replaceLogin", disabled: true)
    await perform("choice-old001")
    await perform("replaceLogin")
    await perform("loginDevices")
    let other = "revokeDevice-" + String(repeating: "b", count: 64)
    await perform(other)
    await perform("取消")
    await perform(other)
    await perform("确认退出")
    await perform("已退出或失效", inspect: true)
    await perform("closeDevices")
    await perform("logout")
    try? await Task.sleep(for: .seconds(1))
    guard account.viewer == nil else { exit(1) }
    print("PASS macOS device selection, cancellation, replacement, removal and logout")
    exit(0)
  }
}
