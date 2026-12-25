import AppKit
import AVKit
import SwiftUI

// Run in a separate process so no keystrokes reach a user's open WWP window.
@main
struct MacTrackChecks {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        Task { @MainActor in
            do {
                try await exercise()
                app.terminate(nil)
            } catch {
                print("Track check failed", error)
                exit(1)
            }
        }
        app.run()
    }

    @MainActor static func exercise() async throws {
        struct Timeout: Error { let line: UInt }
        func wait(_ line: UInt = #line, until done: () -> Bool) async throws {
            for _ in 0..<120 {
                if done() { return }
                try await Task.sleep(for: .milliseconds(50))
            }
            throw Timeout(line: line)
        }
        let source = URL(fileURLWithPath: CommandLine.arguments[1])
        let player = AVPlayer(url: source)
        player.isMuted = true
        let view = AVPlayerView(frame: NSRect(x: 0, y: 0, width: 832, height: 468))
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled, .resizable, .closable],
                              backing: .buffered, defer: false)
        window.title = "WWP · 播放快捷键验证"
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentView = view
        window.center()
        view.showsFullScreenToggleButton = true
        view.controlsStyle = .inline
        view.player = player
        let keys = PlaybackKeys()
        let captions = MacSubtitles()
        keys.captions = captions
        var choices: [Int?] = []
        keys.saveChoice = { _, index in choices.append(index) }
        keys.attach(view)
        captions.attach(to: view.contentOverlayView!, player: player)
        defer {
            keys.detach()
            captions.stop()
            player.pause()
            player.replaceCurrentItem(with: nil)
            window.orderOut(nil)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        try await wait { window.isKeyWindow && player.currentItem?.status == .readyToPlay }
        let item = player.currentItem!
        if CommandLine.arguments.contains("--jump") {
            let bar = NSHostingView(rootView: MacPlaybackBar(title: "测试短片", player: player) {}
                .environmentObject(captions))
            bar.frame = view.bounds
            view.addSubview(bar)
            try await Task.sleep(for: .seconds(3.5))
            func send(_ text: String, code: UInt16, flags: NSEvent.ModifierFlags = []) async throws {
                if NSApp.keyWindow == nil, window.attachedSheet == nil {
                    window.makeKeyAndOrderFront(nil)
                    NSApp.activate(ignoringOtherApps: true)
                }
                try await wait { NSApp.keyWindow != nil }
                guard let target = NSApp.keyWindow, let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: target.windowNumber,
                    context: nil, characters: text, charactersIgnoringModifiers: text,
                    isARepeat: false, keyCode: code) else { throw Timeout(line: #line) }
                NSApp.sendEvent(event)
            }
            try await send("j", code: 38, flags: .command)
            try await wait { NSApp.keyWindow?.firstResponder is NSTextView }
            guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { throw Timeout(line: #line) }
            editor.insertText("00:09", replacementRange: editor.selectedRange())
            try await Task.sleep(for: .milliseconds(300))
            try await send("\r", code: 36)
            try await wait { abs(player.currentTime().seconds - 9) < 0.03 }
            try await wait { window.isKeyWindow && !(window.firstResponder is NSTextView) }
            precondition(player.rate == 0)
            try await send("l", code: 37)
            try await wait { abs(player.currentTime().seconds - 19) < 0.03 }
            try await send("j", code: 38)
            try await wait { abs(player.currentTime().seconds - 9) < 0.03 }
            precondition(player.rate == 0)
            try await send("k", code: 40)
            try await wait { player.currentTime().seconds > 9.25 && player.rate > 0 }
            try await send("k", code: 40)
            try await wait { player.rate == 0 }
            try await send("j", code: 38)
            try await wait { player.currentTime().seconds == 0 }
            print("J/L paused jumps, K resume and pause, and start boundary passed")
            print("Hidden toolbar Cmd-J, focus, input, Return and paused 00:09 passed")
            return
        }
        let audio = await AudioTracks.load(item)!
        let text = await EmbeddedSubtitles.load(item)!
        let original = audio.current!
        text.select(nil, on: player)
        let time = CMTime(seconds: 6, preferredTimescale: 600)
        let ok = await player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        precondition(ok && player.rate == 0)
        func event(_ char: String, flags: NSEvent.ModifierFlags = [], repeated: Bool = false) -> NSEvent {
            let codes: [String: UInt16] = ["a": 0, "s": 1, "z": 6, "x": 7, ",": 43, ".": 47]
            return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: NSApp.keyWindow!.windowNumber,
                context: nil, characters: char, charactersIgnoringModifiers: char, isARepeat: repeated,
                keyCode: codes[char]!)!
        }
        func press(_ key: String) { NSApp.sendEvent(event(key)) }
        func checkFrames() async throws {
            let fps = try await item.asset.loadTracks(withMediaType: .video).first!.load(.nominalFrameRate)
            let start = player.currentTime().seconds
            press(".")
            try await wait { abs(player.currentTime().seconds - start - 1 / Double(fps)) < 0.002 }
            precondition(player.rate == 0)
            press(",")
            try await wait { abs(player.currentTime().seconds - start) < 0.002 }
            precondition(player.rate == 0)
            print("Paused frame stepping passed", fps)
        }
        try await checkFrames()
        for modifier: NSEvent.ModifierFlags in [.command, .option, .control, .shift] {
            precondition(PlaybackKeys.handle(event(".", flags: modifier), player: player) == nil)
            precondition(!keys.trackShortcut(event("s", flags: modifier), player: player))
        }
        precondition(keys.trackShortcut(event("s", repeated: true), player: player))
        press("s")
        try await wait { text.current == 0 && choices == [0] }
        press("a")
        try await wait { audio.current == 1 - original }
        press("a")
        try await wait { audio.current == original }
        print("Window: shortcut isolation, Chinese and both audio tracks passed")
        let native = CommandLine.arguments.contains("--avkit")
        func fullScreenButton(_ parent: NSView) -> NSButton? {
            if let button = parent as? NSButton, let label = button.accessibilityLabel(),
               label.lowercased().contains("full screen") || label.contains("全屏") { return button }
            for child in parent.subviews {
                if let button = fullScreenButton(child) { return button }
            }
            return nil
        }
        if native {
            guard let button = fullScreenButton(view) else { throw Timeout(line: #line) }
            button.performClick(nil)
            try await wait { NSApp.keyWindow != nil && NSApp.keyWindow !== window }
            print("AVKit moved playback into a separate full-screen window")
        } else {
            window.toggleFullScreen(nil)
            try await wait { window.styleMask.contains(.fullScreen) && window.isKeyWindow }
        }
        try await Task.sleep(for: .milliseconds(900))
        try await checkFrames()
        press("s")
        try await wait { text.current == 1 && choices == [0, 1] }
        press("s")
        try await wait { text.current == nil && choices == [0, 1, nil] }
        captions.load(URL(fileURLWithPath: "WWP/scene0.srt"))
        try await wait { captions.enabled }
        press("z")
        precondition(captions.delay == -5)
        press("x")
        precondition(captions.delay == 0)
        press("s")
        try await wait { !captions.enabled }
        for i in [0, 1] {
            press("s")
            try await wait { text.current == i }
        }
        press("s")
        try await wait { captions.enabled && text.current == nil }
        precondition(abs(player.currentTime().seconds - 6) < 0.1 && player.rate == 0)
        print("Full-screen window: English, off, sidecar, delay, wraparound and paused position passed")
        if native {
            guard let content = NSApp.keyWindow?.contentView, let button = fullScreenButton(content) else {
                throw Timeout(line: #line)
            }
            button.performClick(nil)
        } else { window.toggleFullScreen(nil) }
        try await wait { !window.styleMask.contains(.fullScreen) && window.isKeyWindow }
        try await Task.sleep(for: .milliseconds(900))
        try await checkFrames()
        let count = choices.count
        press("s")
        player.replaceCurrentItem(with: AVPlayerItem(url: URL(fileURLWithPath: "WWP/scene1.mp4")))
        try await wait { player.currentItem?.status == .readyToPlay }
        precondition(choices.count == count)
        keys.detach()
        press("z")
        precondition(captions.delay == 0)
        print("Stale selection discarded and monitor detached")
    }
}
