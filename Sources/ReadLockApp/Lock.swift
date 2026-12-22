import AppKit
import ReadLockCore

/// What the lock shows on the main display. Calls `done` once the reader is finished.
@MainActor protocol LockContent: AnyObject {
    func make(readings: [Reading], seconds: TimeInterval, done: @escaping @MainActor (Verdict) -> Void) -> NSView
}

final class LockWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Covers every display and keeps focus until the reader is done. Never locks without the watchdog,
/// and ends if the watchdog stops. Debug builds end after 120 seconds, or at once on Ctrl-Opt-Cmd-U.
@MainActor final class ScreenLock: NSObject, Locker {
    let content: LockContent
    let watchdogPath: String
    let hang: Bool
    let log: (String) -> Void
    private var main: LockWindow?
    private var covers: [LockWindow] = []
    private var watchdog: Process?
    private var heartbeat: Int32 = -1
    private var timers: [Timer] = []
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var finish: ((Verdict) -> Void)?
    private var engaged = false
    private var restartCheck: DispatchWorkItem?

    init(content: LockContent, watchdogPath: String, hang: Bool, log: @escaping (String) -> Void) {
        self.content = content
        self.watchdogPath = watchdogPath
        self.hang = hang
        self.log = log
    }

    func lock(_ job: Job, readings: [Reading], seconds: TimeInterval, done: @escaping @MainActor (Verdict) -> Void) {
        guard startWatchdog() else {
            log("no watchdog")
            Notifier.post("ReadLock couldn't start its watchdog, so it didn't lock \(readings.map(\.name).joined(separator: ", ")).")
            return done(.none)
        }
        finish = { [weak self] verdict in
            self?.release()
            done(verdict)
        }
        let view = content.make(readings: readings, seconds: seconds) { [weak self] verdict in self?.finish?(verdict) }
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

    private func startWatchdog() -> Bool {
        let p = Process(), input = Pipe(), output = Pipe()
        p.executableURL = URL(fileURLWithPath: watchdogPath)
        p.arguments = [String(getpid())]
        p.standardInput = input
        p.standardOutput = output
        p.terminationHandler = { [weak self] _ in Task { @MainActor in self?.watchdogStopped() } }
        guard (try? p.run()) != nil else { return false }
        var ready = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
        let armed = poll(&ready, 1, 3000) > 0 && String(decoding: output.fileHandleForReading.availableData, as: UTF8.self).hasPrefix("armed")
        guard armed else { p.terminate(); return false }
        watchdog = p
        heartbeat = dup(input.fileHandleForWriting.fileDescriptor)
        // From the main thread, so a frozen app stops the beat.
        every(1) { [weak self] in
            guard let self, self.heartbeat >= 0 else { return }
            var dot: UInt8 = 46
            _ = write(self.heartbeat, &dot, 1)
        }
        return true
    }

    private func watchdogStopped() {
        guard watchdog != nil else { return }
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
            restart.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16), restart.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),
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
                MainActor.assumeIsolated { guard let self, self.engaged else { return }; self.cover(); self.log("screens \(NSScreen.screens.count)") }
            },
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { guard let self, self.engaged else { return }; self.takeFocus() }
            },
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: main, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { guard let self, self.engaged else { return }; self.main?.makeKeyAndOrderFront(nil) }
            },
        ]
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] press in
            let key = press.charactersIgnoringModifiers?.lowercased() ?? ""
            let mods = press.modifierFlags.intersection([.command, .control, .option, .shift])
            return MainActor.assumeIsolated { self?.handled(key, mods) ?? false } ? nil : press
        }) { monitors.append(m) }
        every(0.5) { [weak self] in
            guard let self, self.engaged else { return }
            if !NSApp.isActive { self.takeFocus() }
            if self.main?.isKeyWindow == false { self.main?.makeKeyAndOrderFront(nil) }
        }
    }

    /// True for the shortcuts the lock handles itself.
    private func handled(_ key: String, _ mods: NSEvent.ModifierFlags) -> Bool {
        if mods == [.control, .command], key == "q" {
            log("lock the Mac")
            SystemLock.lockMac()
            return true
        }
        #if DEBUG
        if mods == [.control, .option, .command], key == "u" {
            log("debug way out")
            finish?(.none)
            return true
        }
        #endif
        return false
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
        guard alert.runModal() == .alertFirstButtonReturn else { return main?.makeKeyAndOrderFront(nil) ?? () }
        log("restart")
        disengage()
        SystemLock.restart()
        let check = DispatchWorkItem { [weak self] in
            guard let self, self.finish != nil else { return }
            self.log("still up after restart, locking again")
            self.engage()
        }
        restartCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: check)
    }

    // MARK: Ending

    private func release() {
        finish = nil
        restartCheck?.cancel()
        disengage()
        timers.forEach { $0.invalidate() }
        timers = []
        if heartbeat >= 0 { close(heartbeat); heartbeat = -1 }   // the watchdog sees the pipe close and exits
        watchdog = nil
        main = nil
        covers = []
    }

    private func every(_ seconds: TimeInterval, repeats: Bool = true, _ body: @escaping @MainActor () -> Void) {
        let t = Timer(timeInterval: seconds, repeats: repeats) { _ in MainActor.assumeIsolated { body() } }
        RunLoop.main.add(t, forMode: .common)
        timers.append(t)
    }
}

/// Until the reading screen exists: document names, a countdown, Close and Approve.
@MainActor final class BasicContent: LockContent {
    func make(readings: [Reading], seconds: TimeInterval, done: @escaping @MainActor (Verdict) -> Void) -> NSView {
        let end = Date().addingTimeInterval(seconds)
        let title = NSTextField(labelWithString: "Read " + readings.map(\.name).joined(separator: ", "))
        title.font = .systemFont(ofSize: 28, weight: .semibold)
        title.textColor = .white
        let left = NSTextField(labelWithString: "")
        left.font = .monospacedDigitSystemFont(ofSize: 20, weight: .regular)
        left.textColor = .white
        let close = ActionButton(title: "Close") { done(.none) }
        let approve = ActionButton(title: "Approve") { done(.approved) }
        close.isEnabled = false; approve.isEnabled = false
        let stack = NSStackView(views: [title, left, close, approve])
        stack.orientation = .vertical
        stack.alignment = .centerX
        let update: @MainActor () -> Bool = {
            let s = max(0, end.timeIntervalSinceNow)
            left.stringValue = s > 0 ? "Close in \(Int(s) / 60):\(String(format: "%02d", Int(s.rounded(.up)) % 60))" : "Time's up"
            if s == 0 { close.isEnabled = true; approve.isEnabled = true }
            return s > 0
        }
        _ = update()
        let timer = Timer(timeInterval: 1, repeats: true) { t in if !MainActor.assumeIsolated({ update() }) { t.invalidate() } }
        RunLoop.main.add(timer, forMode: .common)
        return stack
    }
}

/// A button that runs a closure.
final class ActionButton: NSButton {
    private var run: (@MainActor () -> Void)?
    convenience init(title: String, run: @escaping @MainActor () -> Void) {
        self.init(frame: .zero)
        self.title = title
        bezelStyle = .rounded
        self.run = run
        target = self
        action = #selector(clicked)
    }
    @objc private func clicked() { MainActor.assumeIsolated { run?() } }
}
