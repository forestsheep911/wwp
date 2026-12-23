import AVKit
import SwiftUI

@main
struct MacDisplayChecks {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let movie = URL(fileURLWithPath: CommandLine.arguments[1])
        let captions = MacSubtitles()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 270),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let first = AVPlayer(url: movie)
        let host = NSHostingView(rootView: CinemaVideo(player: first).environmentObject(captions))
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        for player in [first, AVPlayer(url: movie)] {
            player.isMuted = true
            host.rootView = CinemaVideo(player: player).environmentObject(captions)
            try await Task.sleep(for: .seconds(1))
            precondition(player.preventsDisplaySleepDuringVideoPlayback)
            player.play()
            try await Task.sleep(for: .seconds(4))
            let position = player.currentTime().seconds
            precondition(position > 0)
            print("Playing", position)
            player.pause()
            try await Task.sleep(for: .seconds(14))
            precondition(abs(player.currentTime().seconds - position) < 0.2)
            print("Paused", player.currentTime().seconds)
        }
    }
}
