#if !os(tvOS)
  import SwiftUI

  extension Viewer {
    var canUseShelf: Bool { role == "admin" || (role == "member" && member?.id.isEmpty == false) }
  }

  enum WatchMark: String, CaseIterable {
    case wantToWatch, watching, watched

    var title: String {
      switch self {
      case .wantToWatch: "想看"
      case .watching: "在看"
      case .watched: "看过"
      }
    }
  }

  struct ShelfSnapshot: Decodable {
    struct Entry: Decodable, Identifiable {
      let assetKey: String
      let result: Work
      let wantToWatchAt, favoriteAt, watchedAt, watchingAt: String?
      var id: String { assetKey }
      var mark: WatchMark {
        if watchedAt != nil { return .watched }
        if watchingAt != nil { return .watching }
        return .wantToWatch
      }
      var date: String { watchedAt ?? watchingAt ?? wantToWatchAt ?? favoriteAt ?? "" }
    }
    let entries: [Entry]
    let revision: String
  }

  extension Service {
    func collection() async throws -> ShelfSnapshot {
      try await request("member/collection")
    }

    func updateCollection(
      _ work: Work, mark: WatchMark, active: Bool, revision: String, csrf: String
    ) async throws -> ShelfSnapshot {
      struct Change: Encodable {
        let assetKey, mark, revision: String
        let active: Bool
      }
      let change = Change(
        assetKey: work.assetKey, mark: mark.rawValue, revision: revision, active: active)
      return try await request(
        "member/collection/mark", csrf: csrf, encodedBody: JSONEncoder().encode(change))
    }
  }

  extension Account {
    func permitsShelfEntry(_ entry: ShelfSnapshot.Entry) -> Bool {
      entry.assetKey == entry.result.assetKey && entry.result.metadata != nil && permits(entry.result)
    }

    func shelfMark(for work: Work) -> WatchMark? {
      guard permits(work), let entry = shelf?.entries.first(where: { $0.assetKey == work.assetKey }),
            permitsShelfEntry(entry) else { return nil }
      return entry.mark
    }

    func syncShelf(change: (Work, WatchMark)? = nil) async {
      guard let viewer, viewer.canUseShelf, !shelfBusy else { return }
      if let (work, _) = change, !permits(work) { return }
      let current = service
      shelfBusy = true
      shelfMessage = nil
      defer { if service === current { shelfBusy = false } }
      do {
        let snapshot: ShelfSnapshot
        if let (work, mark) = change, let shelf {
          if let entry = shelf.entries.first(where: { $0.assetKey == work.assetKey }),
             !permitsShelfEntry(entry) {
            shelfMessage = "片单信息不一致，请刷新后再试。"
            return
          }
          let previous = shelfMark(for: work)
          do {
            snapshot = try await current.updateCollection(
              work, mark: mark, active: previous != mark,
              revision: shelf.revision, csrf: viewer.csrfToken)
          } catch ServiceError.conflict {
            snapshot = try await current.collection()
            guard service === current else { return }
            shelfMessage = ServiceError.conflict.localizedDescription
          }
        } else {
          snapshot = try await current.collection()
        }
        guard service === current, !Task.isCancelled else { return }
        reconcileShelf(snapshot)
        shelf = snapshot
      } catch {
        guard service === current, !Task.isCancelled else { return }
        if error as? ServiceError == .expired {
          expireSession()
        } else {
          shelfMessage = error.localizedDescription
        }
      }
    }
  }

  #if os(iOS)
  struct CatalogShelfMenu: ViewModifier {
    @ObservedObject var account: Account
    let service: Service
    let work: Work
    var featured = false
    @State private var message: String?

    private var mark: WatchMark? {
      account.shelfMark(for: work)
    }

    private func apply(_ choice: WatchMark, replacing expected: WatchMark?) async {
      guard account.service === service, !account.requiresParentPIN,
            account.permits(work), !account.shelfBusy else { return }
      if account.shelf == nil { await account.syncShelf() }
      guard account.service === service, !account.requiresParentPIN,
            account.permits(work), !account.shelfBusy else { return }
      guard account.shelf != nil else {
        message = account.shelfMessage ?? "片单暂时无法加载，请稍后重试。"
        return
      }
      // Never toggle an unseen mark or silently replace a newly discovered one.
      guard mark == expected else {
        message = mark.map { "当前已标记为“" + $0.title + "”，长按海报可以修改。" }
          ?? "片单已更新，请重新选择。"
        return
      }
      await account.syncShelf(change: (work, choice))
      if account.service === service && account.permits(work) { message = account.shelfMessage }
    }

    @ViewBuilder func body(content: Content) -> some View {
      if account.viewer?.canUseShelf == true && !account.requiresParentPIN {
        let selected = mark
        content
          .overlay(alignment: featured ? .topTrailing : .topLeading) {
            if let selected {
              Text(selected.title).font(.caption.bold()).foregroundStyle(.mint)
                .padding(.horizontal, 7).padding(.vertical, 4)
                .background(.black.opacity(0.85), in: Capsule()).padding(8)
                .allowsHitTesting(false).accessibilityHidden(true)
            }
          }
          .accessibilityValue(selected?.title ?? "")
          .contextMenu {
            ForEach(WatchMark.allCases, id: \.self) { choice in
              if choice != .watching || work.episodic || selected == .watching {
                Button {
                  Task { await apply(choice, replacing: selected) }
                } label: {
                  Label(selected == choice ? "取消" + choice.title : choice.title,
                        systemImage: selected == choice ? "minus.circle" :
                          choice == .wantToWatch ? "bookmark" : choice == .watching ? "play.circle" : "checkmark.circle")
                }
                .disabled(account.shelfBusy)
                .accessibilityIdentifier("quickMark-" + choice.rawValue)
              }
            }
          }
          .alert("在线片单", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("知道了") { message = nil }
          } message: { Text(message ?? "") }
      } else { content }
    }
  }
  #endif

  struct ShelfControl: View {
    @ObservedObject var account: Account
    let work: Work
    private var current: WatchMark? { account.shelfMark(for: work) }
    private var episodic: Bool { current == .watching || work.episodic }
    @ViewBuilder private var marks: some View {
      ForEach(WatchMark.allCases, id: \.self) { mark in
        if mark != .watching || episodic {
          Button {
            Task { await account.syncShelf(change: (work, mark)) }
          } label: {
            Label(mark.title, systemImage: current == mark ? "checkmark.circle.fill" : "circle")
          }
          .foregroundStyle(current == mark ? Color.mint : Color.primary)
          #if os(iOS)
            .buttonStyle(.bordered)
          #endif
          .accessibilityIdentifier("mark-" + mark.rawValue)
          .accessibilityValue(current == mark ? "已标记" : "未标记")
          .help(current == mark ? "从在线片单移除" : "标记为" + mark.title)
          .disabled(account.shelf == nil || account.shelfBusy)
        }
      }
      if account.shelfBusy { ProgressView().controlSize(.small) }
    }

    var body: some View {
      VStack(alignment: .leading) {
        #if os(iOS)
          ViewThatFits(in: .horizontal) {
            HStack { marks }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading) { marks }
          }
        #else
          HStack { marks }
        #endif
        if let message = account.shelfMessage {
          Text(message).foregroundStyle(.orange)
          Button("刷新片单") { Task { await account.syncShelf() } }
        }
      }.task { if account.shelf == nil { await account.syncShelf() } }
    }
  }

  struct MemberShelf: View {
    @ObservedObject var account: Account
    @Environment(\.dismiss) private var dismiss
    @State private var confirmed = false
    @State private var refresh = 0
    @State private var query = ""
    @State private var filter: WatchMark?
    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var filtered: Bool { filter != nil || !term.isEmpty }
    @State private var searching = false

    private struct Match: Identifiable {
      let entry: ShelfSnapshot.Entry
      let credit: String?
      var id: String { entry.id }
    }

    private var entries: [Match] {
      guard confirmed else { return [] }
      let search = term
      func matches(_ text: String) -> Bool { text.localizedStandardContains(search) }
      return (account.shelf?.entries ?? []).compactMap { entry -> Match? in
        guard account.permitsShelfEntry(entry), filter == nil || entry.mark == filter else { return nil }
        let work = entry.result
        if search.isEmpty || matches(work.name) { return Match(entry: entry, credit: nil) }
        if let director = work.directors.first(where: matches) {
          return Match(entry: entry, credit: "导演 · " + director)
        }
        if let actor = work.cast.first(where: matches) {
          return Match(entry: entry, credit: "演员 · " + actor)
        }
        return nil
      }.sorted { $0.entry.date > $1.entry.date }
    }
    var embedded = false
    var isPresented: () -> Bool = { true }
    var body: some View {
      Group {
        if embedded { shelfPage }
        else { NavigationStack { shelfPage } }
      }
      .task(id: refresh) {
        let request = refresh
        guard isPresented(), !Task.isCancelled, !account.shelfBusy else { return }
        await account.syncShelf()
        guard !Task.isCancelled, request == refresh else { return }
        confirmed = account.shelfMessage == nil && account.shelf != nil
      }
    }

    private var shelfPage: some View {
        let results = entries
        return ScrollView {
          VStack(alignment: .leading, spacing: 18) {
            Picker("筛选", selection: $filter) {
              Text("全部").tag(nil as WatchMark?)
              ForEach(WatchMark.allCases, id: \.self) { mark in Text(mark.title).tag(Optional(mark))
              }
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 370)
            if let message = account.shelfMessage { Text(message).foregroundStyle(.orange).accessibilityIdentifier("shelfError") }
            if account.shelfBusy { ProgressView() }
            if confirmed && !account.shelfBusy && account.shelfMessage == nil {
              if results.isEmpty {
                if filtered {
                  ContentUnavailableView {
                    Label("没有匹配的影片", systemImage: "magnifyingglass")
                  } description: {
                    Text("试试其他片名、导演或演员，或清除筛选。")
                  } actions: {
                    Button("清除筛选") {
                      searching = false
                      query = ""
                      filter = nil
                    }.buttonStyle(.bordered).accessibilityIdentifier("resetShelfFilters")
                  }.frame(minHeight: 260)
                } else {
                  ContentUnavailableView("片单还是空的", systemImage: "list.star",
                    description: Text("在影片详情中标记想看、在看或看过。"))
                    .frame(minHeight: 260)
                }
              } else {
                Text("共 \(results.count) 部").font(.subheadline).foregroundStyle(.secondary)
                  .accessibilityIdentifier("shelfResultCount")
              }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 18)], spacing: 20) {
              ForEach(results) { match in
                let entry = match.entry
                NavigationLink {
                  WorkDetail(account: account, service: account.service, work: entry.result)
                } label: {
                  VStack(alignment: .leading, spacing: 8) {
                    Cover(service: account.service, work: entry.result)
                    Text(entry.result.name).font(.headline).lineLimit(1)
                    if let credit = match.credit {
                      Text(credit).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Text(entry.mark.title).foregroundStyle(.mint)
                  }
                }.buttonStyle(.plain).accessibilityIdentifier("shelf-" + entry.id)
              }
            }
          }.padding(24)
        }
        .navigationTitle("在线片单")
        #if os(iOS)
        .navigationBarBackButtonHidden(embedded)
        .searchable(text: $query, isPresented: $searching, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "搜索片单中的片名、导演或演员")
        #else
        .searchable(text: $query, prompt: "搜索片单中的片名、导演或演员")
        #endif
        .toolbar {
          #if os(iOS)
            if account.requiresParentPIN {
              ToolbarItem(placement: .confirmationAction) { ExitPrivateArea(account: account, identifier: "lockShelf") }
            }
            ToolbarItem(placement: .cancellationAction) {
              Button("完成") { dismiss() }.accessibilityIdentifier("closeShelf")
            }
          #elseif os(macOS)
            ToolbarItem(placement: .cancellationAction) {
              Button("完成") { dismiss() }.accessibilityIdentifier("closeShelf")
            }
          #endif
          ToolbarItem(placement: .primaryAction) {
            Button {
              confirmed = false
              refresh += 1
            } label: {
              Label("刷新片单", systemImage: "arrow.clockwise")
            }
            .disabled(account.shelfBusy).accessibilityIdentifier("refreshShelf")
          }
        }
    }
  }
#endif
