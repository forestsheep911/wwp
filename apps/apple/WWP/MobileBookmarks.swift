#if os(iOS)
import AVFoundation
import SwiftUI

struct MobileBookmarks: View {
    let player: AVPlayer
    let film: Film
    @ObservedObject var history: History
    let close: () -> Void
    @State private var message = ""
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var vertical
    private var compact: Bool { typeSize.isAccessibilitySize && vertical == .compact }

    private func add() {
        let time = player.currentTime().seconds
        guard time.isFinite, time >= 0, let duration = player.currentItem?.duration.seconds,
              duration.isFinite, time < duration else { message = "当前位置不可用"; return }
        let stamp = History.clock(time)
        let times = history.bookmarks(film)
        guard !times.contains(Int(time)) else { message = "已有书签 · " + stamp; return }
        history.setBookmarks((times + [Int(time)]).sorted(), for: film)
        message = "已添加 · " + stamp
    }

    private func jump(_ second: Int) {
        guard let duration = player.currentItem?.duration.seconds, Double(second) < duration else {
            message = "书签已超出影片时长"
            return
        }
        player.seek(to: CMTime(seconds: Double(second), preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
        close()
    }

    var body: some View {
        let times = history.bookmarks(film)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("时间书签").font(.title3.bold())
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }.accessibilityLabel("关闭书签")
            }
            Button(action: add) {
                Label("添加当前位置", systemImage: "bookmark.fill")
                    .font(.headline).lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(.black).background(.mint, in: Capsule())
            }.accessibilityIdentifier("addBookmark")
            Text(message.isEmpty ? film.title : message).lineLimit(1).font(.subheadline)
                .foregroundStyle(.secondary).accessibilityIdentifier("bookmarkStatus")
            Divider()
            if times.isEmpty {
                Text("这部影片还没有书签").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 54)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(times, id: \.self) { second in
                            let stamp = History.clock(Double(second))
                            HStack {
                                Button { jump(second) } label: {
                                    HStack {
                                        Image(systemName: "play.fill")
                                        Text(stamp).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                                        Spacer()
                                    }.padding(.horizontal, 12).frame(minHeight: 48).contentShape(Rectangle())
                                }.accessibilityIdentifier("jumpBookmark")
                                Button {
                                    history.setBookmarks(times.filter { $0 != second }, for: film)
                                    message = "已删除 · " + stamp
                                } label: {
                                    Image(systemName: "trash").frame(width: 48, height: 48)
                                }.foregroundStyle(.secondary).accessibilityLabel("删除书签 " + stamp)
                                    .accessibilityIdentifier("deleteBookmark")
                            }.background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }.frame(maxHeight: min(330, CGFloat(times.count) * (typeSize.isAccessibilitySize ? 68 : 52)))
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(compact ? 10 : 16).frame(maxWidth: typeSize.isAccessibilitySize ? 540 : 390)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .padding(compact ? 6 : 16)
    }
}
#endif
