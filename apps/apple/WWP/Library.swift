import SwiftUI

struct Film: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let synopsis: String

    var file: URL? = nil
    var duration: Double = 24
    var mediaURL: URL? { file ?? Bundle.main.url(forResource: id, withExtension: "mp4") }

    static let library = [
        Film(id: "scene0", title: "日落之前", subtitle: "BEFORE DUSK", synopsis: "暮色落在层叠的山脊上，湖面还留着最后一缕橙光。"),
        Film(id: "scene1", title: "极夜之湖", subtitle: "POLAR NIGHT", synopsis: "群山之间，一轮冷月升起，照亮深青色的湖水。"),
        Film(id: "scene2", title: "双环星", subtitle: "ORBIT", synopsis: "紫红色的夜幕下，遥远的光环掠过地平线。")
    ]
}

#if os(iOS)
import UniformTypeIdentifiers

@main
struct Cinema: App {
    var body: some Scene {
        WindowGroup {
            OnlineLibrary().preferredColorScheme(.dark).tint(.mint)
        }
    }
}

enum PlaybackBuild {
    static let referenceInfo = "排查码含版本号、播放会话编号、尝试次数和最近三次失败或手动重连的类型。仅普通影片附带播放进度。网络错误会记录发生阶段和系统错误编号。手动重连还会记录等待阶段和秒数。跳转时重连或超时还会记录操作方式、播放器状态、缓冲情况和跳转后经过的时间。不含片名或地址。仅在本机剪贴板保留十分钟。"

    static var label: String {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else { return "WWP" }
        return "WWP \(version) (\(build))"
    }
}

struct SigningExpiryLabel: View {
    private var expiry: Date? {
        #if DEBUG && targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-fixtureSigningExpiry"),
           let value = args.dropFirst(index + 1).first, let timestamp = TimeInterval(value) {
            return Date(timeIntervalSince1970: timestamp)
        }
        #endif
        guard let seconds = Bundle.main.object(forInfoDictionaryKey: "WWPSigningExpiry") as? Int,
              seconds > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(seconds))
    }

    var body: some View {
        if let expiry {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let remaining = expiry.timeIntervalSince(context.date)
                VStack(alignment: .leading, spacing: 4) {
                    Text("测试版签名到期时间 \(expiry.formatted(date: .numeric, time: .shortened))")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("signingExpiry")
                    if remaining <= 72 * 3600 {
                        Text(remaining > 0 ? "签名即将到期，请在到期前覆盖安装续签版。" : "签名已到期，请覆盖安装续签版。")
                            .foregroundStyle(.orange)
                            .accessibilityIdentifier("signingWarning")
                    }
                }
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

enum KeyboardJumpInterval {
    static let choices = [1, 5, 10, 15, 30]
    static func seconds(_ value: Int) -> Int { choices.contains(value) ? value : 1 }
}

struct KeyboardJumpPicker: View {
    @AppStorage("doubleTapSeconds") private var jumpSeconds = 1

    var body: some View {
        Picker("键盘跳转", selection: $jumpSeconds) {
            ForEach(KeyboardJumpInterval.choices, id: \.self) { value in
                Text("\(value) 秒").tag(value)
            }
        }
        .accessibilityIdentifier("keyboardJumpInterval")
        .accessibilityValue("\(KeyboardJumpInterval.seconds(jumpSeconds)) 秒")
    }
}

private struct SwipeLimitPicker: View {
    @Binding var swipeLimit: Int
    @Environment(\.dynamicTypeSize) private var helpType
    private var limitPicker: some View {
        Picker("单次横滑上限", selection: $swipeLimit) {
            ForEach(PlaybackSwipe.limits, id: \.self) { minutes in
                Text("\(minutes) 分钟").tag(minutes)
            }
        }
        .accessibilityIdentifier("swipeLimitMinutes")
    }

    var body: some View {
        if helpType.isAccessibilitySize {
            limitPicker.pickerStyle(.menu)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("单次横滑上限")
                limitPicker.pickerStyle(.segmented)
            }
        }
    }
}

struct PlaybackHelpButton: View {
    @Environment(\.playbackBrightness) private var brightness
    @AppStorage("swipeLimitMinutes") private var swipeLimit = PlaybackSwipe.defaultMinutes
    @AppStorage("alignVideoBottom") private var alignBottom = false
    @AppStorage("holdPlaybackRate") private var holdRate = 2.0
    @AppStorage("autoHidePlayback") private var autoHide = true
    var identifier = "playbackHelp"
    var showTitle = false
    var duration: Double? = nil
    var mergedEpisodes = false

    private func example(_ fraction: Double, _ duration: Double) -> String {
        PlaybackSwipe.distance(PlaybackSwipe.travelSeconds(fraction: fraction, duration: duration, limitMinutes: swipeLimit))
    }

    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            if showTitle {
                Label("播放设置与帮助", systemImage: "play.rectangle")
            } else {
                Label("播放帮助", systemImage: "questionmark.circle")
                    .labelStyle(.iconOnly).font(.title3).frame(minWidth: 44, minHeight: 44)
            }
        }
        .accessibilityIdentifier(identifier)
        .sheet(isPresented: $showing) {
            NavigationStack {
                List {
                    Section {
                        if let brightness, brightness.canRestore {
                            Button {
                                brightness.finish()
                                showing = false
                            } label: {
                                Label("恢复原亮度", systemImage: "sun.max")
                            }
                            .accessibilityIdentifier("restoreBrightnessFromHelp")
                        }
                        Toggle("播放 5 秒无操作后隐藏工具栏", isOn: $autoHide)
                            .accessibilityIdentifier("autoHidePlayback")
                        Toggle("铺满时保留画面底部", isOn: $alignBottom)
                            .accessibilityIdentifier("alignVideoBottom")
                        Picker("长按倍速", selection: $holdRate) {
                            ForEach(PlaybackSpeed.holdRates, id: \.self) { value in
                                Text(PlaybackSpeed.title(Float(value))).tag(value)
                            }
                        }
                        .accessibilityIdentifier("holdRatePicker")
                        .accessibilityValue(PlaybackSpeed.title(Float(holdRate)))
                        KeyboardJumpPicker()
                        SwipeLimitPicker(swipeLimit: $swipeLimit)
                        if let duration, duration.isFinite, duration > 0 {
                            let scope = mergedEpisodes ? "横滑按整段视频计算，可以跨集。滑过半屏" : "本片滑过半屏"
                            Text("\(scope)约跳 \(example(0.5, duration))，滑过 85% 画面约跳 \(example(0.85, duration))。")
                                .font(.footnote).foregroundStyle(.secondary)
                                .accessibilityIdentifier("swipeExample")
                        } else {
                            Text("以 2 小时电影为例，滑过半屏约跳 \(example(0.5, 7200))，滑过 85% 画面约跳 \(example(0.85, 7200))。")
                                .font(.footnote).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("swipeMovieExample")
                        }
                    }
                    Section("播放操作") {
                        hint("chevron.down", "收起播放器", "点左上角的向下箭头，加载时也能回到片库。等待影片地址超过 8 秒，可点播放条上的圆形箭头重新获取。已暂停的影片会保持暂停。点底部播放条或“正在播放”回到原画面。中断后可点播放条上的圆形箭头重试。点播放条上的叉号或播放器左上角的返回箭头结束播放。专区影片不能收起。")
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("minimizeHelp")
                        hint("arrow.up.left.and.arrow.down.right", "双指缩放", "张开铺满屏幕，捏合恢复原始比例。铺满可能裁掉字幕。开启保留底部后，上下多出的画面只从顶部裁，左右仍可能裁切。点锁键下方的旋转按钮切换横竖屏。iPad 底栏最右侧可切换全屏和小窗，旋转按钮只在全屏时显示。")
                        hint("pip.enter", "画中画", "播放画面左侧有画中画按钮时，轻点即可切到其他应用继续观看。未开启画中画时，切到后台会暂停。")
                        hint("moon.zzz", "定时停止", "点时钟 → 定时停止，选择分钟数或“本集结束时暂停”。后者会关闭循环并阻止本次连播。按分钟定时，暂停时仍会倒计时。")
                        hint("hand.point.up", "轻点画面", "收起播放工具，再点一次显示。隐藏时仍可双击、长按和滑动。")
                        hint("keyboard", "外接键盘", "空格或 K 暂停或继续，J 后退，L 快进。也可按 ⌘ 加左右方向键，跳转秒数在键盘跳转中设置，⌘J 跳到指定时间。iPad 全屏时，按 ⌘ 加英文句号关闭倍速面板。")
                        hint("hand.tap", "双击画面", "任意位置暂停或继续。长按右上角时间按钮可前后跳转 10 秒。")
                        hint("forward.fill", "长按加速", "播放时按住画面临时加速，松手恢复。暂停时按住再横滑可调整进度，松手后保持暂停。点播放器的倍速按钮可更改长按倍速。影片不支持高速时最高 2 倍，当前速度更快时保持原速。")
                        hint("sun.max", "左侧上下滑", "上滑调亮，下滑调暗。松手后五秒内可点“恢复原亮度”。之后可从播放器的时间面板打开播放帮助恢复亮度。退出播放时也会自动恢复。")
                        hint("speaker.wave.2", "右侧上下滑", "调节系统媒体音量，也会影响其他应用。五秒内可撤销。滑到静音后可点“恢复声音”。不支持滑动时请使用设备音量键。")
                        hint("clock", "跳到指定时间", "点时钟，输入秒数或分:秒，再点“跳转”。超出片长时可点“填入”修改时间。跳转至少一秒后，五秒内可点撤销回到原处。")
                        hint("slider.horizontal.3", "拖动进度条", "先拖到大致位置，再按住向上移，看到“精细定位”后左右微调，松手跳转。跳转至少一秒后，五秒内可点撤销回到拖动前的位置。")
                        hint("arrow.left.and.right", "左右滑", "向右快进，向左后退。轻滑微调，滑得越远跳得越多。长片滑过约八成半画面可跳 \(PlaybackSwipe.minutes(swipeLimit)) 分钟。每次最多跳过全片的 60%。松手跳到预览时间，滑回起点松手可取消。跳转至少一秒后，可在五秒内点撤销回到原处。")
                    }
                    Section {
                        hint("repeat.1", "单片循环", "点底栏循环按钮，亮起后会从头重播。开启连播会关闭循环。短剧和多集合并的视频不提供循环。")
                        hint("camera", "视频截图", "点左侧相机预览当前画面，再点分享。截图不含播放按钮或外挂字幕。")
                        hint("waveform", "在线选音轨", "有多条音轨时，点波形图标选择语言。在同一详情页切集时会沿用可唯一匹配的语言。点“恢复自动选择”可取消。")
                        hint("lock", "防止误触", "点画面左侧的锁图标停用手势，再点一次解锁。")
                    }
                    Section {
                        hint("arrow.clockwise", "在线播放卡住了", "“影片 ↓”显示影片下载速度。暂时没有影片读数时，“设备 ↓”显示整机下载速度，包含其他应用的流量。缓冲超过 8 秒，可先解锁画面，再按提示点“立即重连”。播放条提示中断时，点开可重试或复制排查码。" + PlaybackBuild.referenceInfo)
                    } footer: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(PlaybackBuild.label)
                                .textSelection(.enabled)
                                .accessibilityIdentifier("appVersion")
                            SigningExpiryLabel()
                        }
                    }
                }
                .navigationTitle("播放帮助")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { showing = false }.accessibilityIdentifier("closePlaybackHelp")
                    }
                }
            }
        }
    }

    private func hint(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).foregroundStyle(.mint).font(.system(size: 19))
                .frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(.vertical, 6)
    }
}

#if WWP_LOCAL_TESTS
struct Library: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var query = ""
    @State private var searching = false
    @State private var details: Film?
    @State private var playing: MobileQueue?
    @StateObject private var files = MobileFiles()
    @State private var picking = false
    @State private var selectedFile: URL?
    @State private var confirmRemoval = false
    @State private var confirmForget = false
    private enum Section: String, CaseIterable {
        case all = "全部", recent = "继续观看", stars = "收藏", bookmarks = "时间书签"
    }
    @State private var section = Section.all
    @StateObject private var history = History()

    private var all: [Film] { files.films + Film.library }
    private var results: [Film] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = all.filter { term.isEmpty || ($0.title + " " + $0.subtitle).localizedCaseInsensitiveContains(term) }
        switch section {
        case .all: return matches
        case .bookmarks: return matches.filter { !history.bookmarks($0).isEmpty }
        case .stars: return matches.filter { files.favorites.contains($0.id) }
        case .recent:
            return matches.filter { history.seconds($0) > 0 }.sorted { history.lastPlayed($0) > history.lastPlayed($1) }
        }
    }

    private var filters: some View {
        HStack(spacing: 4) {
            ForEach(Section.allCases, id: \.self) { item in
                Button { section = item } label: {
                    Text(item.rawValue).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(section == item ? Color.black : .secondary)
                        .background(section == item ? Color.mint : .clear, in: Capsule())
                }
                .accessibilityIdentifier("local-" + item.rawValue)
                .accessibilityAddTraits(section == item ? .isSelected : [])
            }
        }.padding(4).background(.white.opacity(0.08), in: Capsule())
    }

    private func favoriteButton(_ film: Film) -> some View {
        let saved = files.favorites.contains(film.id)
        return Button { files.toggleFavorite(film) } label: {
            Image(systemName: saved ? "heart.fill" : "heart").font(.title3)
                .foregroundStyle(saved ? Color.mint : .white)
                .frame(width: 46, height: 46).background(.black.opacity(0.55), in: Circle())
        }.accessibilityLabel(saved ? "取消收藏" : "加入收藏").accessibilityIdentifier("localFavorite")
    }

    var body: some View {
        let visible = results
        let featured = visible.filter { history.seconds($0) > 0 }.max { history.lastPlayed($0) < history.lastPlayed($1) } ?? visible.first
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Image("brand").resizable().frame(width: 32, height: 32)
                    Text("WWP").font(.title.bold())
                    Spacer()
                    PlaybackHelpButton()
                    Button { picking = true } label: {
                        Image(systemName: "folder.badge.plus")
                            .font(.title3).frame(width: 44, height: 44).background(.mint.opacity(0.14), in: Circle())
                            .foregroundStyle(.mint)
                    }.accessibilityLabel("从文件添加影片").accessibilityIdentifier("addMovie")
                        .disabled(files.importing)
                    Button {
                        searching.toggle()
                        query = ""
                    } label: {
                        Image(systemName: searching ? "xmark" : "magnifyingglass")
                            .font(.title3).frame(width: 44, height: 44).background(.white.opacity(0.08), in: Circle())
                    }.accessibilityLabel(searching ? "关闭搜索" : "搜索").accessibilityIdentifier("search")
                }
                filters
                if files.importing {
                    HStack {
                        ProgressView()
                        Text("正在读取影片…")
                        Spacer()
                        Button("取消") { selectedFile = nil }
                    }
                }
                if searching {
                    TextField("搜索片名", text: $query)
                        .padding().background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                        .accessibilityIdentifier("query")
                } else if let featured {
                    hero(featured)
                    bookmarkRow(featured)
                }
                HStack {
                    Text(searching ? "搜索结果" : (section == .all ? "我的影片" : section.rawValue)).font(.title2.bold())
                    Spacer()
                    Text("本地片库 · \(visible.count) 部").foregroundStyle(.secondary).font(.subheadline)
                }
                if visible.isEmpty {
                    if !query.isEmpty {
                        ContentUnavailableView.search(text: query)
                    } else if section == .bookmarks {
                        ContentUnavailableView("还没有时间书签", systemImage: "bookmark",
                            description: Text("播放本地影片时，点书签图标添加当前位置。"))
                    } else if section == .stars {
                        ContentUnavailableView("还没有收藏", systemImage: "heart",
                            description: Text("在影片封面或详情页点爱心，加入本机收藏。"))
                    } else {
                        ContentUnavailableView("没有未看完的影片", systemImage: "clock",
                            description: Text("播放本地影片后，在这里继续观看。"))
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: sizeClass == .regular ? 3 : 2), spacing: 20) {
                    ForEach(visible) { film in
                        Button { details = film } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Color.clear.aspectRatio(1.45, contentMode: .fit)
                                    .background { MobileArtwork(film: film) }
                                    .overlay(alignment: .bottom) {
                                        if history.seconds(film) > 0 {
                                            ProgressView(value: min(1, history.seconds(film) / film.duration))
                                                .tint(.mint).padding(.horizontal, 10).padding(.bottom, 7)
                                        }
                                    }
                                    .overlay(alignment: .topTrailing) {
                                        if files.favorites.contains(film.id) {
                                            Image(systemName: "heart.fill").foregroundStyle(.mint)
                                                .padding(7).background(.black.opacity(0.55), in: Circle()).padding(6)
                                        }
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                                Text(film.title).font(.headline).lineLimit(1).truncationMode(.middle)
                                Text(film.id.hasPrefix("movie-") && history.seconds(film) == 0
                                    ? History.clock(film.duration) : history.caption(film))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }.accessibilityIdentifier("card-" + film.id)
                    }
                }
            }
            .buttonStyle(.plain).padding(20).frame(maxWidth: 990)
        }
        .background(Color(red: 0.045, green: 0.06, blue: 0.08).ignoresSafeArea())
        .fileImporter(isPresented: $picking, allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie]) { result in
            switch result {
            case .success(let url): selectedFile = url
            case .failure: files.issue = "无法读取所选文件。"
            }
        }
        .task(id: selectedFile) {
            guard let selectedFile else { return }
            await files.add(selectedFile)
            guard !Task.isCancelled else { return }
            self.selectedFile = nil
            guard files.issue == nil else { return }
            section = .all
            query = ""
            searching = false
        }
        .alert("本地片库", isPresented: issueVisible(inDetails: false)) {
            Button("好") { files.issue = nil }
        } message: { Text(files.issue ?? "") }
        .sheet(item: $details) { film in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                        .background { MobileArtwork(film: film) }.clipShape(RoundedRectangle(cornerRadius: 16))
                    Text(film.title).font(.largeTitle.bold())
                    Text(film.synopsis).foregroundStyle(.secondary)
                    HStack { playButton(film); favoriteButton(film) }
                    bookmarkRow(film)
                    if history.seconds(film) > 0 {
                        restartButton(film, compact: false)
                        Button("清除观看进度") { confirmForget = true }
                            .confirmationDialog("清除「\(film.title)」的本地进度（\(history.caption(film))）？", isPresented: $confirmForget, titleVisibility: .visible) {
                                Button("确认清除", role: .destructive) {
                                    history.forget(film)
                                    details = nil
                                }
                            } message: { Text("影片、收藏和时间书签会保留。") }
                    }
                    if film.id.hasPrefix("movie-") {
                        Button("从片库移除", role: .destructive) { confirmRemoval = true }
                            .accessibilityIdentifier("removeMovie")
                            .confirmationDialog("从片库移除「\(film.title)」及其收藏、书签、字幕偏好和进度？原文件会保留。", isPresented: $confirmRemoval, titleVisibility: .visible) {
                                Button("确认移除", role: .destructive) {
                                    if files.remove(film, history: history) { details = nil }
                                }
                            }
                    }
                }.padding(24)
            }
            .overlay(alignment: .topTrailing) {
                Button { details = nil } label: {
                    Image(systemName: "xmark").font(.headline).foregroundStyle(.white)
                        .frame(width: 44, height: 44).background(.black.opacity(0.6), in: Circle())
                }.accessibilityLabel("关闭详情").accessibilityIdentifier("closeLocalDetails").padding(30)
            }
            .alert("本地片库", isPresented: issueVisible(inDetails: true)) {
                Button("好") { files.issue = nil }
            } message: { Text(files.issue ?? "") }
            .presentationDetents([.large]).presentationDragIndicator(.visible)
            .fullScreenCover(item: $playing) { Player(queue: $0, files: files, history: history) }
        }
        .fullScreenCover(item: Binding(get: { details == nil ? playing : nil }, set: { playing = $0 })) {
            Player(queue: $0, files: files, history: history)
        }
    }

    private func issueVisible(inDetails: Bool) -> Binding<Bool> {
        Binding(get: { (details != nil) == inDetails && files.issue != nil },
                set: { if !$0 { files.issue = nil } })
    }

    private func hero(_ film: Film) -> some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear.frame(height: sizeClass == .regular ? 470 : 350)
                .background { MobileArtwork(film: film) }
            LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 10) {
                Text(film.subtitle).font(.caption.bold()).tracking(3)
                Text(film.title).font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.65).truncationMode(.middle)
                HStack {
                    playButton(film)
                    if history.seconds(film) > 0 { restartButton(film, compact: true) }
                    Button { details = film } label: {
                        Image(systemName: "info.circle").font(.title2).frame(width: 46, height: 46)
                            .background(.thinMaterial, in: Circle())
                    }.accessibilityLabel("影片详情")
                }
            }.padding(22)
        }.overlay(alignment: .topTrailing) { favoriteButton(film).padding(14) }
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }

    @ViewBuilder
    private func bookmarkRow(_ film: Film) -> some View {
        let marks = history.bookmarks(film)
        if !marks.isEmpty {
            HStack(spacing: 10) {
                Label("从书签播放", systemImage: "bookmark.fill").font(.subheadline.bold()).fixedSize()
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 8) {
                        ForEach(marks, id: \.self) { second in
                            let stamp = History.clock(Double(second))
                            Button { playing = MobileQueue(results, starting: film, origin: .bookmark(second)) } label: {
                                Label(stamp, systemImage: "play.fill")
                                    .font(.subheadline.monospacedDigit().weight(.semibold))
                                    .padding(.horizontal, 14).frame(minHeight: 44)
                                    .foregroundStyle(.mint).background(.mint.opacity(0.14), in: Capsule())
                            }.accessibilityLabel("从 " + stamp + " 播放")
                                .accessibilityIdentifier("playBookmark")
                        }
                    }
                }.id(film.id)
            }.frame(height: 48)
        }
    }

    private func restartButton(_ film: Film, compact: Bool) -> some View {
        Button { playing = MobileQueue(results, starting: film, origin: .beginning) } label: {
            if compact {
                Image(systemName: "arrow.counterclockwise").font(.title2).frame(width: 46, height: 46)
                    .background(.thinMaterial, in: Circle())
            } else {
                Label("从头播放", systemImage: "arrow.counterclockwise").frame(minHeight: 44)
            }
        }.accessibilityLabel("从头播放").accessibilityIdentifier("restartLocal")
    }

    private func playButton(_ film: Film) -> some View {
        Button { playing = MobileQueue(results, starting: film) } label: {
            Label(history.seconds(film) > 0 ? "继续观看 · " + history.caption(film) : "立即播放", systemImage: "play.fill")
                .font(.headline).lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(.black).padding(.horizontal, 14).frame(minHeight: 46)
                .background(.mint, in: Capsule())
        }.buttonStyle(.plain).accessibilityIdentifier("play")
    }
}
#endif
#endif
