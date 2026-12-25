import Foundation

// Run against the loopback fixture with an isolated account.
@main
struct MacDeviceChecks {
  @MainActor static func main() async throws {
    let account = Account(store: UserDefaults(suiteName: "WWPChecks." + UUID().uuidString)!)
    guard account.service.origin.host == "127.0.0.1" else { exit(2) }
    let email = "viewer@example.test"
    let env = ProcessInfo.processInfo.environment
    let password = env["WWP_FIXTURE_PASSWORD"] ?? "fixture-only"
    await account.login(email: email, secret: password)
    guard account.viewer == nil, let limit = account.deviceLimit,
          limit.remaining == 1, limit.devices.count == 3 else { exit(1) }
    let suffix = env["WWP_REPLACE_SUFFIX"] ?? "old001"
    guard let choice = limit.devices.first(where: { $0.suffix == suffix }) else { exit(1) }
    await account.login(email: email, secret: password, replacement: choice.replaceDevice)
    guard let viewer = account.viewer else { exit(1) }
    let list: LoginDevices.Response = try await account.service.request("auth/devices")
    if env["WWP_REPLACE_SUFFIX"] != nil {
      guard list.devices.filter({ $0.activeCount > 0 }).count == 3,
            list.devices.contains(where: { $0.current && $0.device.hasPrefix("macOS App · ") }),
            list.devices.contains(where: { $0.id.hasPrefix(suffix) && $0.activeCount == 0 }) else { exit(1) }
      FileHandle.standardOutput.write(Data("ready".utf8))
      guard readLine() == "check" else { exit(1) }
      do { _ = try await account.service.check(); exit(1) }
      catch ServiceError.expired { guard account.service.sessionEndMessage?.contains("移除") == true else { exit(1) }; return }
    }
    guard let other = list.devices.first(where: { !$0.current && $0.activeCount > 0 }) else { exit(1) }
    let result: LoginDevices.Revocation = try await account.service.request(
      "auth/devices/" + other.id, csrf: viewer.csrfToken, deleting: true)
    let updated: LoginDevices.Response = try await account.service.request("auth/devices")
    guard !result.selfRevoked, updated.devices.contains(where: { $0.id == other.id && $0.activeCount == 0 }) else { exit(1) }
    await account.logout()
    guard account.viewer == nil else { exit(1) }
    print("PASS macOS account replacement, removal and logout")
  }
}
