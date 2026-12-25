#if os(iOS)
import SwiftUI

// Keep the visible order even when progress updates reorder the recent section.
struct MobileQueue: Identifiable {
    let id = UUID()
    let films: [Film]
    let start: Int
    enum Origin { case resume, beginning, bookmark(Int) }
    let origin: Origin

    init(_ visible: [Film], starting film: Film, origin: Origin = .resume) {
        self.origin = origin
        let imported = film.id.hasPrefix("movie-")
        let group = visible.filter { $0.id.hasPrefix("movie-") == imported }
        let index = group.firstIndex { $0.id == film.id }
        films = index == nil ? [film] : group
        start = index ?? 0
    }
}

struct MobileQueuePanel: View {
    let films: [Film]
    let index: Int
    let history: History
    @Binding var automatic: Bool
    let select: (Int) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.horizontalSizeClass) private var horizontal

    private var large: Bool { typeSize.isAccessibilitySize }
    private var compact: Bool { large && vertical == .compact }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("播放列表").font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.75)
                Text("\(index + 1) / \(films.count)").font(large ? .subheadline : .body).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65).foregroundStyle(.secondary)
                Spacer()
                Button { select(index) } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }.accessibilityLabel("关闭列表")
            }
            HStack {
                Text(large ? "自动连播" : "播完自动播放下一部").font(.subheadline).accessibilityHidden(true)
                Spacer()
                Toggle("播完自动播放下一部", isOn: $automatic)
                    .labelsHidden().accessibilityIdentifier("autoNext")
            }
            Divider()
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(films.indices, id: \.self) { i in
                            let film = films[i]
                            let current = index == i
                            Button { select(i) } label: {
                                HStack(spacing: 12) {
                                    if !large || compact || horizontal == .regular {
                                        Color.clear.frame(width: 76, height: 45)
                                            .background { MobileArtwork(film: film) }
                                            .clipShape(RoundedRectangle(cornerRadius: 7))
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(film.title).font(.headline).lineLimit(large ? 2 : 1).truncationMode(.middle)
                                        Text((history.seconds(film) > 0 ? "已看 " : "") + history.caption(film))
                                            .font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if current { Image(systemName: "speaker.wave.2.fill") }
                                }
                                .padding(8).foregroundStyle(current ? Color.mint : .white)
                                .background(.mint.opacity(current ? 0.13 : 0), in: RoundedRectangle(cornerRadius: 12))
                                .contentShape(Rectangle())
                            }
                            .accessibilityIdentifier("queue-" + film.id)
                            .accessibilityAddTraits(current ? .isSelected : [])
                            .id(i)
                        }
                    }
                }
                .frame(maxHeight: min(large ? 560 : 400, CGFloat(films.count) * (large ? 94 : 66)))
                .onAppear { reader.scrollTo(index, anchor: .center) }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(compact ? 10 : 16).frame(maxWidth: large ? 640 : 430)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .padding(compact ? 6 : 16)
    }
}
#endif
