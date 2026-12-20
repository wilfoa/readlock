// Throwaway test: can a background app take over the screen and keep it?
// usage: readlock-spike <seconds> <delay> <hang 0|1> <log file> <pid file> <armed file>
//        readlock-spike --blocks <key code> <modifier>...    Would the lock swallow this shortcut? Doesn't lock.
//        readlock-spike --preview <png>                      Draw the lock screen to a file. Doesn't lock.
import AppKit

// Key codes, not characters, so the keyboard layout doesn't matter.
let keyNames: [UInt16: String] = [12: "q", 13: "w", 4: "h", 46: "m", 48: "tab", 49: "space", 53: "esc", 96: "f5"]
func shortcut(_ code: UInt16, _ mods: NSEvent.ModifierFlags) -> String {
    let held: [(NSEvent.ModifierFlags, String)] = [(.control, "ctrl"), (.option, "opt"), (.shift, "shift"), (.command, "cmd")]
    return (held.filter { mods.contains($0.0) }.map(\.1) + [keyNames[code] ?? "key\(code)"]).joined(separator: "+")
}
// Only what could close or hide the lock. Everything else goes through, so Ctrl-Cmd-Q and VoiceOver get their chance.
func blocks(_ code: UInt16, _ mods: NSEvent.ModifierFlags) -> Bool {
    ["cmd+q", "cmd+w", "cmd+h", "cmd+m"].contains(shortcut(code, mods))
}

let checklist = """
Try each one, then tell Claude which did something:

Should do nothing
1  Cmd-Tab
2  Cmd-Opt-Esc
3  Cmd-H, then Cmd-Q
4  Mission Control (F3, or swipe up)
5  Switch Spaces (Ctrl-arrow, or swipe)
6  Mouse into each corner
7  Spotlight (Cmd-Space)
8  Click the notification that appears
9  Open the laptop lid: is that screen covered too?

Should work
10  Cmd-F5 starts VoiceOver. Press it again to stop.
11  Ctrl-Cmd-Q locks the Mac. Leave this for last.
"""

@MainActor func lockView(_ size: NSSize) -> (view: NSView, time: NSTextField) {
    let view = NSView(frame: NSRect(origin: .zero, size: size))
    view.wantsLayer = true
    view.layer?.backgroundColor = NSColor(srgbRed: 0x1d/255, green: 0x2a/255, blue: 0x49/255, alpha: 1).cgColor
    let time = NSTextField(labelWithString: ""), list = NSTextField(labelWithString: checklist)
    time.font = .monospacedDigitSystemFont(ofSize: 44, weight: .semibold); time.alignment = .center
    list.font = .systemFont(ofSize: 22); list.maximumNumberOfLines = 0
    let fit = list.fittingSize
    list.frame = NSRect(x: (size.width - fit.width) / 2, y: (size.height - fit.height) / 2 - 40, width: fit.width, height: fit.height)
    time.frame = NSRect(x: 0, y: list.frame.maxY + 24, width: size.width, height: 56)
    for label in [time, list] { label.textColor = .white; view.addSubview(label) }
    return (view, time)
}

let args = CommandLine.arguments
if args.count >= 3, args[1] == "--blocks", let code = UInt16(args[2]) {
    let names: [String: NSEvent.ModifierFlags] = ["ctrl": .control, "opt": .option, "shift": .shift, "cmd": .command]
    print(blocks(code, NSEvent.ModifierFlags(args.dropFirst(3).compactMap { names[$0] })) ? "blocked" : "passed on"); exit(0)
}
if args.count == 3, args[1] == "--preview" {
    MainActor.assumeIsolated {
        let (view, time) = lockView(NSSize(width: 1512, height: 982))
        time.stringValue = "Unlocks in 90 s"
        guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
        view.cacheDisplay(in: view.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: args[2]))
    }
    exit(0)
}
guard args.count == 7 else { exit(2) }
let seconds = Double(args[1]) ?? 999, delay = Double(args[2]) ?? 0
guard seconds <= 120 else { exit(2) }
let hang = args[3] == "1", logPath = args[4], pidPath = args[5], armedPath = args[6]

func log(_ fields: [String: Any]) {
    var line = fields
    line["t"] = Date().timeIntervalSince1970
    guard let data = try? JSONSerialization.data(withJSONObject: line, options: .sortedKeys) else { return }
    if !FileManager.default.fileExists(atPath: logPath) { FileManager.default.createFile(atPath: logPath, contents: nil) }
    guard let file = FileHandle(forWritingAtPath: logPath) else { return }
    file.seekToEndOfFile(); file.write(data + Data("\n".utf8)); file.closeFile()
}

final class LockWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor final class Lock: NSObject, NSApplicationDelegate {
    var windows: [LockWindow] = [], labels: [NSTextField] = []
    var locked = false, lockedAt = 0.0, focusLostAt: Double?, focusCall = "none"
    var now: Double { ProcessInfo.processInfo.systemUptime }

    func applicationDidFinishLaunching(_ note: Notification) {
        try? String(getpid()).write(toFile: pidPath, atomically: true, encoding: .utf8)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.lock() }
    }

    func lock() {
        // Never lock without the watchdog: it is the only way out if this app hangs.
        guard (try? String(contentsOfFile: armedPath, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) == String(getpid()) else {
            log(["event": "refused", "why": "watchdog not armed"]); exit(3)
        }
        locked = true; lockedAt = now; focusLostAt = now
        log(["event": "lock", "front": NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"])
        var options: NSApplication.PresentationOptions = [.hideDock, .hideMenuBar, .disableAppleMenu, .disableProcessSwitching,
                                                          .disableForceQuit, .disableSessionTermination, .disableHideApplication]
        if #available(macOS 27.0, *) { options.insert(.disableScreenCornerInteractions) }
        NSApp.presentationOptions = options
        coverScreens(); takeFocus()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { self.coverScreens(); log(["event": "screens", "screens": NSScreen.screens.count]) }
        }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { press in
            guard press.modifierFlags.contains(.command) else { return press }
            let stop = blocks(press.keyCode, press.modifierFlags)
            log(["event": "key", "keys": shortcut(press.keyCode, press.modifierFlags), "blocked": stop])
            return stop ? nil : press
        }
        let timer = Timer(timeInterval: 0.5, repeats: true) { _ in MainActor.assumeIsolated { self.tick() } }
        RunLoop.main.add(timer, forMode: .common)
        if hang { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { log(["event": "hanging"]); while true { sleep(1) } } }
    }

    func coverScreens() {
        windows.forEach { $0.orderOut(nil) }; windows = []; labels = []
        for screen in NSScreen.screens {
            let w = LockWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            let (view, time) = lockView(screen.frame.size)
            w.contentView = view; w.setFrame(screen.frame, display: true); w.orderFrontRegardless()
            windows.append(w); labels.append(time)
        }
        windows.first?.makeKeyAndOrderFront(nil); showTime()
    }

    func showTime() {
        let left = max(0, Int((seconds - (now - lockedAt)).rounded(.up)))
        labels.forEach { $0.stringValue = "Unlocks in \(left) s" }
    }

    func takeFocus() {
        focusCall = "activate"; NSApp.activate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard self.locked, !NSApp.isActive else { return }
            self.focusCall = "ignoringOtherApps"; NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationDidBecomeActive(_ note: Notification) {
        guard locked, let lost = focusLostAt else { return }
        log(["event": "focus", "call": focusCall, "ms": Int((now - lost) * 1000)]); focusLostAt = nil
        windows.first?.makeKeyAndOrderFront(nil)
    }

    func applicationDidResignActive(_ note: Notification) {
        guard locked else { return }
        focusLostAt = now
        log(["event": "lost", "to": NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"]); takeFocus()
    }

    func tick() {
        log(["locked": locked, "active": NSApp.isActive, "options": NSApp.currentSystemPresentationOptions.rawValue, "screens": NSScreen.screens.count])
        if now - lockedAt >= seconds {
            locked = false; NSApp.presentationOptions = []; windows.forEach { $0.orderOut(nil) }
            log(["event": "unlock"]); exit(0)
        }
        showTime()
        if !NSApp.isActive, let lost = focusLostAt, now - lost > 1 { takeFocus() }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = Lock()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
