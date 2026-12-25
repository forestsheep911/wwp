#if os(tvOS)
import SwiftUI
import AVKit

@main
struct Television: App {
  var body: some Scene {
    WindowGroup {
      TabView {
        TVLibrary().tabItem { Label("家庭影院", systemImage: "tv") }
        OnlineLibrary().tabItem { Label("在线影视库", systemImage: "film.stack") }
      }
      .preferredColorScheme(.dark)
      .tint(.mint)
    }
  }
}

struct TVLibrary: View {
  @StateObject private var history = History()
  @FocusState private var focused: String?
  @State private var playing: Film?
  @State private var selected: Film?

  var body: some View {
    let film = selected ?? history.latest ?? Film.library[0]
    ZStack {
      Image(film.id).resizable().scaledToFill().ignoresSafeArea()
      LinearGradient(colors: [.black.opacity(0.84), .clear], startPoint: .leading, endPoint: .trailing)
        .ignoresSafeArea()
      LinearGradient(colors: [.clear, .black.opacity(0.94)], startPoint: .center, endPoint: .bottom)
        .ignoresSafeArea()
      VStack(alignment: .leading, spacing: 22) {
        Spacer()
        Text("WWP    /    " + film.subtitle).font(.headline).tracking(5).foregroundStyle(.mint)
        Text(film.title).font(.system(size: 86, weight: .bold))
        Text(film.synopsis).font(.body).frame(maxWidth: 800, alignment: .leading)
        Button { playing = film } label: {
          Label(history.seconds(film) > 0 ? "继续观看 · " + history.caption(film) : "立即播放", systemImage: "play.fill")
        }.padding(.vertical, 24)
        Text("本地样片").font(.headline)
        HStack(spacing: 40) {
          ForEach(Film.library) { item in
            Button { playing = item } label: {
              Image(item.id).resizable().aspectRatio(16/9, contentMode: .fit)
                .overlay(alignment: .bottomLeading) {
                  HStack {
                    Text(item.title).bold()
                    Spacer()
                    Text(history.caption(item)).monospacedDigit()
                  }.font(.callout).padding(18).foregroundStyle(.white).background(.black.opacity(0.6))
                }
            }
            .buttonStyle(.card)
            .focused($focused, equals: item.id)
            .accessibilityLabel(item.title)
          }
        }.padding(.bottom, 22)
      }.padding(.horizontal, 28)
    }
    .onChange(of: focused) { _, id in
      if let id { selected = Film.library.first { $0.id == id } }
    }
    .onPlayPauseCommand { playing = film }
    .fullScreenCover(item: $playing) { Player(film: $0, history: history) }
  }
}

struct TVPlayer: UIViewControllerRepresentable {
  let player: AVPlayer
  func makeUIViewController(context: Context) -> AVPlayerViewController {
    let controller = AVPlayerViewController()
    controller.player = player
    return controller
  }
  func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
    if controller.player !== player { controller.player = player }
  }
}
#endif
