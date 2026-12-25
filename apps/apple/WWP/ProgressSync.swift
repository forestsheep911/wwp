#if !os(tvOS)
import SwiftUI

struct ProgressSnapshot: Codable {
  let revision: String
  let entries: [OnlineResume]
  var extraAssetKeys: [String]? = nil

  enum Preference { case local, remote }
  struct Merge {
    let entries: [OnlineResume]
    let conflicts: [String]
  }

  func merge(base: [OnlineResume], local: [OnlineResume], prefer: Preference?, selections: [String: Preference] = [:]) -> Merge {
    let before = Dictionary(base.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let here = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let there = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    // The old route is still serialized for server compatibility. Only
    // differences in the source or position should require user input.
    func same(_ a: OnlineResume?, _ b: OnlineResume?) -> Bool {
      a?.assetKey == b?.assetKey && a?.seconds == b?.seconds && a?.duration == b?.duration
    }
    var changes = Set<String>()
    var conflicts: [String] = []
    for id in Set(before.keys).union(here.keys) where !same(here[id], before[id]) && !same(here[id], there[id]) {
      if !same(there[id], before[id]) {
        conflicts.append(id)
        if (selections[id] ?? prefer) != .local { continue }
      }
      changes.insert(id)
    }
    // Preserve the server's ordering for untouched items, including new episodes from other devices.
    let merged = local.filter { changes.contains($0.id) } + entries.filter { !changes.contains($0.id) }
    return Merge(entries: Array(merged.prefix(50)), conflicts: conflicts.sorted())
  }
}

struct ProgressConflict {
  let token = UUID()
  var selections: [String: ProgressSnapshot.Preference] = [:]
  let remote: ProgressSnapshot
  let local: [OnlineResume]
  let ids: [String]
}

enum SiteResumeError: LocalizedError {
  case unsupported, changed
  var errorDescription: String? {
    switch self {
    case .unsupported: "该站点暂不支持进度同步。"
    case .changed: "进度已变化，请刷新记录后重新选择。"
    }
  }
}

private extension OnlineResume {
  @MainActor
  func comparison(local account: Account, fromSite: Bool = false) -> String {
    let local = account.displayProgress(self, fromSite: fromSite)
    var parts: [String] = []
    if let label = local.episode ?? episode, !label.isEmpty, label != name {
      parts.append(label)
    }
    if local.duration < duration {
      parts.append("本集 " + History.clock(local.seconds))
    }
    parts.append("整段 " + History.clock(seconds) + " / " + History.clock(duration))
    return parts.joined(separator: " · ")
  }
}

struct SiteResumeChoice {
  let entry: OnlineResume
  let local: OnlineResume?
}

private struct SiteHistory: View {
  @ObservedObject var account: Account
  let source: Service
  let accessID: UUID
  let open: (OnlineResume, Work) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var snapshot: ProgressSnapshot?
  @State private var query = ""
  @State private var choice: SiteResumeChoice?
  @State private var adopting: SiteResumeChoice?
  #if os(iOS)
  @State private var canRetryAdoption = false
  @State private var retryDeadline: ContinuousClock.Instant?
  #endif
  @State private var request = 0
  @State private var loading = true
  @State private var failure: String?

  var body: some View {
    // Catalog classifications can arrive after this sheet opens. Filter again on account changes.
    let entries = snapshot.map { account.visibleHistory($0.entries, extras: $0.extraAssetKeys ?? []) } ?? []
    VStack(spacing: 18) {
      HStack {
        Label("站点续播", systemImage: "icloud").font(.title2.bold())
        Spacer()
        #if os(iOS)
        if !loading && failure == nil {
          Button {
            loading = true
            adopting = nil
            request += 1
          } label: {
            Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
          }.accessibilityLabel("刷新站点进度").accessibilityIdentifier("refreshSiteHistory")
        }
        #endif
        Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
          .accessibilityIdentifier("closeSiteHistory")
      }
      if loading {
        Spacer()
        ProgressView(adopting == nil ? "读取站点进度…" : "核对片源和进度…")
        Spacer()
      } else if let failure {
        Spacer()
        Text(failure).multilineTextAlignment(.center)
        #if os(iOS)
        if canRetryAdoption, let selected = adopting, entries.contains(selected.entry) {
          #if DEBUG && targetEnvironment(simulator)
          if source.origin.host == "127.0.0.1", ProcessInfo.processInfo.arguments.contains("-refreshDuringAdoption") {
            Button("刷新测试权限") { Task { _ = await account.refreshAccess(from: source) } }
              .accessibilityIdentifier("refreshAdoptionAccess")
          }
          #endif
          Text(selected.entry.name).font(.headline)
          Text(selected.entry.comparison(local: account, fromSite: true)).font(.subheadline).monospacedDigit()
          CatalogRetry(deadline: retryDeadline) { request += 1 }
            .buttonStyle(.borderedProminent).accessibilityIdentifier("retrySiteAdoption")
          Button(query.isEmpty ? "返回记录" : "返回搜索结果") {
            adopting = nil
            self.failure = nil
          }.accessibilityIdentifier("returnSiteResults")
        } else if let retryDeadline {
          CatalogRetry(deadline: retryDeadline) { adopting = nil; request += 1 }
            .buttonStyle(.borderedProminent).accessibilityIdentifier("retrySiteHistory")
        } else {
          refreshButton
        }
        #else
        refreshButton
        #endif
        Spacer()
      } else if entries.isEmpty {
        ContentUnavailableView("当前片库暂无可续播的影片", systemImage: "film")
      } else {
        let terms = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let matches = entries.indices.filter { index in
          let entry = entries[index]
          let label = title(entry) + " " + position(entry)
          return terms.allSatisfy {
            $0.hasPrefix("#") ? $0 == "#\(index + 1)" : label.localizedCaseInsensitiveContains($0)
          }
        }
        HStack {
          TextField("搜索片名、集名或 #序号", text: $query)
            .textFieldStyle(.roundedBorder).accessibilityIdentifier("resumeQuery")
          if !query.isEmpty {
            Button("清空") { query = "" }.accessibilityIdentifier("clearResumeQuery")
          }
          Text("\(matches.count) / \(entries.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        ScrollView {
          LazyVStack(spacing: 12) {
            if matches.isEmpty {
              Text("没有匹配的续播记录").foregroundStyle(.secondary)
            }
            ForEach(matches, id: \.self) { index in
              let entry = entries[index]
              let progress = account.displayProgress(entry, fromSite: true)
              Button {
                choice = SiteResumeChoice(entry: entry, local: account.recent.first { $0.id == entry.id })
              } label: {
                VStack(alignment: .leading, spacing: 10) {
                  HStack {
                    Text("#\(index + 1)  \(title(entry))").font(.headline).lineLimit(2)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                  }
                  Text(position(entry)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                  ProgressView(value: progress.seconds / progress.duration).tint(.mint).accessibilityHidden(true)
                }.padding(16).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                  .contentShape(Rectangle())
              }.buttonStyle(.plain).accessibilityIdentifier("siteResume-" + entry.id)
            }
          }
        }.id(query).scrollDismissesKeyboard(.interactively)
      }
    }.padding(20)
    #if os(macOS)
      .frame(width: 480, height: 480)
    #endif
    .onChange(of: entries) {
      if let choice, !entries.contains(choice.entry) { self.choice = nil }
    }
    .alert("采用站点进度？", isPresented: Binding(get: { choice != nil },
      set: { if !$0 { choice = nil } }), presenting: choice) { selected in
      Button("取消", role: .cancel) {}
      Button("采用并查看详情") { adopting = selected; request += 1 }
    } message: { selected in
      let here = selected.local?.comparison(local: account) ?? "暂无记录"
      Text("\(selected.entry.name)\n站点  \(selected.entry.comparison(local: account, fromSite: true))\n本机  \(here)\n仅更新本机这条记录。")
    }
    .task(id: request) {
      guard !Task.isCancelled, account.lockID == accessID else { return }
      loading = true
      failure = nil
      do {
        if let adopting {
          guard entries.contains(adopting.entry) else { throw SiteResumeError.changed }
          let film = try await account.adopt(adopting, from: source)
          #if os(iOS) && DEBUG && targetEnvironment(simulator)
          // Reproduce termination after saving but before detail can enrich the record.
          if ProcessInfo.processInfo.arguments.contains("-stopBeforeAdoptedDetail") {
            dismiss()
            return
          }
          #endif
          open(adopting.entry, film)
          dismiss()
          return
        }
        snapshot = try await account.siteProgress(from: source)
      } catch {
        guard !Task.isCancelled, source === account.service else { return }
        if error as? ServiceError == .expired { account.expireSession() }
        else {
          #if os(iOS)
          let hold = error as? Service.CatalogHold
          retryDeadline = hold?.until
          canRetryAdoption = adopting != nil && (hold != nil || error is URLError || error as? ServiceError == .unavailable)
          #endif
          failure = error.localizedDescription
        }
      }
      loading = false
    }
  }

  private var refreshButton: some View {
    Button("刷新记录") { query = ""; adopting = nil; request += 1 }
      .buttonStyle(.borderedProminent).accessibilityIdentifier("refreshSiteHistory")
  }

  private func title(_ entry: OnlineResume) -> String {
    let episode = account.displayProgress(entry, fromSite: true).episode
    return [entry.name, episode == entry.name ? nil : episode].compactMap { $0 }.joined(separator: " · ")
  }

  private func position(_ entry: OnlineResume) -> String {
    let file = "\(History.clock(entry.seconds)) / \(History.clock(entry.duration))"
    let progress = account.displayProgress(entry, fromSite: true)
    guard progress.duration < entry.duration else { return file }
    return "本集 \(History.clock(progress.seconds)) / \(History.clock(progress.duration))\n整段 " + file
  }
}

struct ConflictChoices: View {
  @ObservedObject var account: Account
  let conflict: ProgressConflict
  private var selections: [String: ProgressSnapshot.Preference] { conflict.selections }

  @State private var expanded = false

  var body: some View {
    if conflict.ids.count > 1 {
      Button {
        expanded.toggle()
      } label: {
        HStack {
          Text(expanded ? "收起进度冲突" : "处理进度冲突")
          Spacer()
          Text("已选 \(selections.count)/\(conflict.ids.count)").monospacedDigit()
          Image(systemName: expanded ? "chevron.up" : "chevron.down")
        }.frame(minHeight: 44).contentShape(Rectangle())
      }.accessibilityIdentifier("toggleProgressChoices")
    }
    if conflict.ids.count == 1 || expanded { rows }
  }

  @ViewBuilder private var rows: some View {
    ForEach(conflict.ids, id: \.self) { id in
      let here = conflict.local.first { $0.id == id }
      let there = conflict.remote.entries.first { $0.id == id }
      if let entry = here ?? there {
        VStack(alignment: .leading, spacing: 6) {
          let pair = [here, there].compactMap { $0 }
          if account.visibleHistory(pair, extras: conflict.remote.extraAssetKeys ?? []).count == pair.count {
            Text(entry.name).bold()
            Text("本机  " + (here?.comparison(local: account) ?? "已移除"))
            Text("站点  " + (there?.comparison(local: account, fromSite: true) ?? "已移除"))
          } else {
            Text("此记录的详情已隐藏").bold().accessibilityIdentifier("restrictedConflict")
          }
          if conflict.ids.count > 1 {
            HStack {
              option("保留本机", .local, id, "local")
              option("使用站点", .remote, id, "site")
            }
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    if conflict.ids.count > 1 {
      Button("应用选择（\(selections.count)/\(conflict.ids.count)）") {
        let choices = selections
        Task { await account.syncProgress(selections: choices, token: conflict.token) }
      }.buttonStyle(.borderedProminent).disabled(selections.count != conflict.ids.count)
        .accessibilityIdentifier("applyProgressChoices")
    } else {
      HStack {
        Button("冲突项保留本机") { Task { await account.syncProgress(prefer: .local, token: conflict.token) } }
        Button("冲突项使用站点") { Task { await account.syncProgress(prefer: .remote, token: conflict.token) } }
      }
    }
  }

  private func option(_ title: String, _ side: ProgressSnapshot.Preference, _ id: String, _ key: String) -> some View {
    let selected = selections[id] == side
    return Button { account.selectProgress(side, for: id, token: conflict.token) } label: {
      Label(title, systemImage: selected ? "checkmark.circle.fill" : "circle")
        .frame(maxWidth: .infinity, minHeight: 44)
    }.accessibilityIdentifier("progressChoice-" + key + "-" + id)
      .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

#if os(iOS)
private struct ProgressActionStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.foregroundStyle(.tint)
      .frame(minHeight: 44).contentShape(Rectangle())
      .opacity(configuration.isPressed ? 0.5 : 1)
  }
}
#endif

struct ProgressControls: View {
  @ObservedObject var account: Account
  let open: (OnlineResume, Work) -> Void
  private struct HistoryPresentation: Identifiable { let id: UUID }
  @State private var history: HistoryPresentation?
  @State private var resolved: (OnlineResume, Work, UUID)?
  @State private var confirming = false

  private var status: some View {
    Text(account.syncEnabled ? "已开启进度同步" : "进度仅保存在本机")
      .foregroundStyle(.secondary)
  }

  private var siteButton: some View {
    Button("站点续播") { history = HistoryPresentation(id: account.lockID) }
      .accessibilityIdentifier("siteHistory").disabled(account.syncBusy || account.busy)
  }

  @ViewBuilder private var syncActions: some View {
    if account.syncBusy {
      ProgressView().controlSize(.small)
    } else if account.syncEnabled {
      Button("立即同步") { Task { await account.syncProgress() } }
        .accessibilityIdentifier("refreshProgress")
      Button("关闭") { account.disableSync() }.accessibilityLabel("关闭进度同步")
    } else {
      Button("开启同步") { confirming = true }.accessibilityIdentifier("enableProgress")
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ViewThatFits(in: .horizontal) {
        HStack {
          siteButton.fixedSize()
          status.fixedSize()
          Spacer(minLength: 8)
          syncActions.fixedSize()
        }
        VStack(alignment: .leading, spacing: 4) {
          status.fixedSize(horizontal: false, vertical: true)
          ViewThatFits(in: .horizontal) {
            HStack {
              siteButton.fixedSize()
              Spacer(minLength: 8)
              syncActions.fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
              siteButton
              syncActions
            }
          }
        }
      }
      #if os(iOS)
      .buttonStyle(ProgressActionStyle())
      #endif
      if let message = account.syncMessage {
        Text(message).foregroundStyle(.orange)
      }
      if let conflict = account.syncConflict {
        ConflictChoices(account: account, conflict: conflict)
          .id(conflict.token).disabled(account.syncBusy)
      }
    }
    .font(.callout).padding(.horizontal).padding(.vertical, 6)
    .sheet(item: $history, onDismiss: {
      if let resolved, resolved.2 == account.lockID, account.permits(resolved.1) { open(resolved.0, resolved.1) }
      resolved = nil
    }) { presentation in
      SiteHistory(account: account, source: account.service, accessID: presentation.id) {
        resolved = ($0, $1, presentation.id)
      }
    }
    .alert("同步观看进度？", isPresented: $confirming) {
      Button("取消", role: .cancel) {}
      Button("开启并同步") { Task { await account.syncProgress(enable: true) } }
    } message: {
      Text("将当前账号最近 50 条在线记录与当前站点合并，包括片名、剧集、片源标识和观看时间。登录和退出播放时同步，清除记录也会同步。关闭后站点保留已有记录。")
    }
  }


}
#endif
