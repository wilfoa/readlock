// Throwaway test: can a background app take over the screen and keep it?
// usage: readlock-spike <seconds> <delay> <hang 0|1> <log file> <pid file> <armed file>
import AppKit

let args = CommandLine.arguments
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
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { $0.modifierFlags.contains(.command) ? nil : $0 }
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
            w.backgroundColor = NSColor(srgbRed: 0x1d/255, green: 0x2a/255, blue: 0x49/255, alpha: 1)
            let label = NSTextField(labelWithString: "")
            label.font = .monospacedDigitSystemFont(ofSize: 44, weight: .semibold); label.textColor = .white
            label.alignment = .center; label.maximumNumberOfLines = 3
            label.frame = NSRect(x: 0, y: screen.frame.height / 2 - 90, width: screen.frame.width, height: 180)
            w.contentView?.addSubview(label); w.setFrame(screen.frame, display: true); w.orderFrontRegardless()
            windows.append(w); labels.append(label)
        }
        windows.first?.makeKeyAndOrderFront(nil); showTime()
    }

    func showTime() {
        let left = max(0, Int((seconds - (now - lockedAt)).rounded(.up)))
        labels.forEach { $0.stringValue = "ReadLock test\nUnlocks in \(left) s" }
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
