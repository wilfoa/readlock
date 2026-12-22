import AppKit
import ReadLockCore

final class LockWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Covers every display and keeps focus until the reader is done. Never locks without the watchdog,
/// and ends if the watchdog stops. Debug builds end after 120 seconds, or at once on Ctrl-Opt-Cmd-U.
@MainActor final class ScreenLock: NSObject, Locker {
    let content: Reader
    let watchdogPath: String
    let restartMarker: URL
    let hang: Bool
    let log: (String) -> Void
    private var main: LockWindow?
    private var covers: [LockWindow] = []
    private var covered: [NSRect] = []
    private let watchdog = Watchdog()
    private var activity: NSObjectProtocol?
    private var confirming = false
    private var timers: [Timer] = []
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var finish: ((Verdict) -> Void)?
    private var engaged = false
    private var restartCheck: DispatchWorkItem?

    init(content: Reader, watchdogPath: String, restartMarker: URL, hang: Bool, log: @escaping (String) -> Void) {
        self.content = content
        self.watchdogPath = watchdogPath
        self.restartMarker = restartMarker
        self.hang = hang
        self.log = log
    }

    func lock(readings: [Reading], seconds: TimeInterval, quiz: QuizMaker?, done: @escaping @MainActor (Verdict?) -> Void) {
        guard watchdog.start(path: watchdogPath, stopped: { [weak self] in self?.watchdogStopped() }) else {
            log("no watchdog")
            Notifier.post("ReadLock couldn't start its watchdog, so it didn't lock \(fileNames(readings.map(\.path))).")
            return done(nil)
        }
        finish = { [weak self] verdict in
            self?.release()
            done(verdict)
        }
        // Keep timers on time while the display sleeps, so App Nap can't starve the watchdog's heartbeat.
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "ReadLock is showing a document")
        let view = content.make(readings: readings, seconds: seconds, quiz: quiz) { [weak self] verdict in self?.finish?(verdict) }
        main = makeMainWindow(view)
        engage()
        #if DEBUG
        every(120, repeats: false) { [weak self] in self?.log("debug limit reached"); self?.finish?(.none) }
        if hang {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.log("hanging"); while true { sleep(1) } }
        }
        #endif
    }

    // MARK: Watchdog

    private func watchdogStopped() {
        log("watchdog stopped")
        finish?(.none)
    }

    // MARK: Covering the screens

    private func makeMainWindow(_ view: NSView) -> LockWindow {
        let w = coverWindow(NSScreen.screens.first?.frame ?? .zero)
        let restart = NSButton(title: "Restart Mac", target: self, action: #selector(restartClicked))
        restart.bezelStyle = .rounded
        restart.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        container.addSubview(restart)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor), view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            view.topAnchor.constraint(equalTo: container.topAnchor), view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            restart.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -26), restart.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),
        ])
        w.contentView = container
        w.initialFirstResponder = view
        return w
    }

    private func coverWindow(_ frame: NSRect) -> LockWindow {
        let w = LockWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.level = .screenSaver
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        w.backgroundColor = NSColor(calibratedRed: 0.11, green: 0.16, blue: 0.29, alpha: 1)
        return w
    }

    /// The main display shows the content; every other display gets a plain cover.
    private func cover() {
        covered = NSScreen.screens.map(\.frame)
        covers.forEach { $0.orderOut(nil) }
        covers = NSScreen.screens.dropFirst().map { screen in
            let w = coverWindow(screen.frame)
            w.orderFrontRegardless()
            return w
        }
        if let screen = NSScreen.screens.first { main?.setFrame(screen.frame, display: true) }
        main?.orderFrontRegardless()
        main?.makeKeyAndOrderFront(nil)
    }

    // MARK: Holding focus

    private func engage() {
        engaged = true
        NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableAppleMenu, .disableProcessSwitching, .disableForceQuit,
                                     .disableSessionTermination, .disableHideApplication, .disableScreenCornerInteractions]
        cover()
        takeFocus()
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    // macOS also sends this for every frame of a brightness change. Only a different set of screens needs covering.
                    guard let self, self.engaged, NSScreen.screens.map(\.frame) != self.covered else { return }
                    self.cover()
                    self.log("screens \(NSScreen.screens.count)")
                }
            },
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { guard let self, self.engaged, !self.confirming else { return }; self.takeFocus() }
            },
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: main, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { guard let self, self.engaged, !self.confirming else { return }; self.main?.makeKeyAndOrderFront(nil) }
            },
        ]
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] press in
            let flags = press.modifierFlags
            var mods: Modifiers = []
            if flags.contains(.control) { mods.insert(.control) }
            if flags.contains(.option) { mods.insert(.option) }
            if flags.contains(.command) { mods.insert(.command) }
            if flags.contains(.shift) { mods.insert(.shift) }
            let found = shortcut(keyCode: press.keyCode, characters: press.charactersIgnoringModifiers ?? "", modifiers: mods)
            return MainActor.assumeIsolated { self?.handled(found) ?? false } ? nil : press
        }) { monitors.append(m) }
        every(0.5) { [weak self] in
            guard let self, self.engaged, !self.confirming else { return }
            if !NSApp.isActive { self.takeFocus() }
            if self.main?.isKeyWindow == false { self.main?.makeKeyAndOrderFront(nil) }
        }
    }

    /// True for the shortcuts the lock handles itself.
    private func handled(_ found: Shortcut?) -> Bool {
        switch found {
        case .lockMac:
            log("lock the Mac")
            SystemLock.lockMac()
            return true
        case .debugUnlock:
            #if DEBUG
            log("debug way out")
            finish?(.none)
            return true
            #else
            return false
            #endif
        case nil:
            return false
        }
    }

    private func takeFocus() {
        NSApp.activate()
        main?.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.engaged, !NSApp.isActive else { return }
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func disengage() {
        engaged = false
        NSApp.presentationOptions = []
        covers.forEach { $0.orderOut(nil) }
        main?.orderOut(nil)
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    // MARK: Restart

    @objc private func restartClicked() {
        let alert = NSAlert()
        alert.messageText = "Restart your Mac?"
        alert.informativeText = "The lock lifts so other apps can ask about unsaved work. If the Mac hasn't restarted within a minute, the lock comes back."
        alert.addButton(withTitle: "Restart")
        alert.addButton(withTitle: "Cancel")
        alert.window.level = .screenSaver + 1
        confirming = true                                   // let the alert keep the keyboard
        let answer = alert.runModal()
        confirming = false
        guard answer == .alertFirstButtonReturn else { return main?.makeKeyAndOrderFront(nil) ?? () }
        log("restart")
        // If macOS quits ReadLock on the way to a restart that's then cancelled, the marker brings the lock back on relaunch.
        if let data = try? JSONEncoder().encode(RestartMarker(boot: bootTime(), at: Date())) { try? data.write(to: restartMarker, options: .atomic) }
        disengage()
        content.hold(true)                                  // the time left waits, so the lock comes back where it left off
        SystemLock.restart { [weak self] ok in
            guard let self, !ok, self.finish != nil else { return }
            self.log("restart refused, locking again")
            Notifier.post("macOS didn't restart, so the lock is back.")
            self.lockAgain()
        }
        let check = DispatchWorkItem { [weak self] in
            guard let self, self.finish != nil else { return }
            self.log("still up after restart, locking again")
            self.lockAgain()
        }
        restartCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: check)
    }

    private func lockAgain() {
        restartCheck?.cancel()
        try? FileManager.default.removeItem(at: restartMarker)
        if !engaged { engage() }
        content.hold(false)
    }

    // MARK: Ending

    private func release() {
        finish = nil
        restartCheck?.cancel()
        try? FileManager.default.removeItem(at: restartMarker)
        disengage()
        timers.forEach { $0.invalidate() }
        timers = []
        watchdog.stop()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        main = nil
        covers = []
    }

    private func every(_ seconds: TimeInterval, repeats: Bool = true, _ body: @escaping @MainActor () -> Void) {
        timers.append(mainTimer(every: seconds, repeats: repeats, body))
    }
}

/// A timer on the main thread that keeps firing while a menu or an alert is open.
@MainActor func mainTimer(every seconds: TimeInterval, repeats: Bool = true, _ body: @escaping @MainActor () -> Void) -> Timer {
    let t = Timer(timeInterval: seconds, repeats: repeats) { _ in MainActor.assumeIsolated { body() } }
    RunLoop.main.add(t, forMode: .common)
    return t
}
