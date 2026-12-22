import AppKit
import ReadLockCore

/// Connects the socket, the coordinator, the history and the lock. Everything runs on the main thread.
@MainActor final class AppModel {
    let home: Home
    var settings: Settings
    let history: History
    var coordinator: Coordinator
    let locker: Locker
    let menu = MenuBar()
    var server: Server?
    var connections: [UUID: Connection] = [:]
    var call: String?
    var pausedUntil: Date?
    var lockedNames = ""
    var timer: Timer?
    var watcher: MissedWatcher?

    init(home: Home, locker: Locker) {
        self.home = home
        self.locker = locker
        settings = home.settings
        history = History(folder: home.folder, reviewWords: settings.reviewWords)
        coordinator = Coordinator(settings: settings)
    }

    var lockedFile: URL { home.folder.appending(path: "locked.json") }
    var restartFile: URL { home.folder.appending(path: "restarting.json") }

    func start() throws {
        home.makeFolder()
        recover()
        let server = Server(path: home.socket) { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        try server.start()
        self.server = server
        menu.onPause = { [weak self] in self?.pause() }
        menu.onResume = { [weak self] in self?.resume() }
        menu.onSettings = { [weak self] in self?.openSettings() }
        menu.onQuit = { NSApp.terminate(nil) }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        let environment = ProcessInfo.processInfo.environment, home = self.home
        let watcher = MissedWatcher(projects: MissedWatcher.projectsFolder(environment: environment), seen: home.seen,
                                    settings: { home.settings }, tell: { message in DispatchQueue.main.async { Notifier.post(message) } })
        watcher.start(every: environment["READLOCK_MISSED_SECONDS"].flatMap(Double.init) ?? 60)
        self.watcher = watcher
        log("started")
        if SystemLock.lockFunction == nil, SystemLock.asksForPasswordImmediately() == false {
            Notifier.post("macOS doesn't ask for your password right after the display sleeps, so Ctrl-Cmd-Q won't lock your Mac while ReadLock is up. Change it in System Settings, Lock Screen.")
        }
        refreshMenu()
    }

    /// Hooks still waiting get no verdict, so Claude carries on.
    func stop() {
        for (id, c) in connections { c.reply(Response(id: id, verdict: .none)) }
        unlink(home.socket)
    }

    /// A lock the app didn't live to finish counts as skipped, not approved.
    /// The exception is a restart that was cancelled after macOS quit ReadLock: then the lock comes back.
    func recover() {
        let marker = (try? Data(contentsOf: restartFile)).flatMap { try? JSONDecoder().decode(RestartMarker.self, from: $0) }
        try? FileManager.default.removeItem(at: restartFile)
        guard let data = try? Data(contentsOf: lockedFile), let readings = try? JSONDecoder().decode([Reading].self, from: data) else { return }
        switch afterRelaunch(marker, boot: bootTime(), now: Date()) {
        case .lockAgain(let wait):
            log("restart cancelled, locking again in \(Int(wait)) s")
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.lockAgain(readings) }
        case .skipped:
            for r in readings {
                history.record(path: r.path, text: r.text, outcome: .skipped)
                log("skipped \(r.name)")
            }
            try? FileManager.default.removeItem(at: lockedFile)
        }
    }

    /// Queues the documents as a request nobody waits for, so an approval goes to the clipboard.
    func lockAgain(_ readings: [Reading]) {
        let request = Request(session: "restart", event: "Restart", documents: readings.map(\.path))
        perform(coordinator.handle(.request(request), at: Date()))
        perform(coordinator.handle(.disconnected(request.id), at: Date()))
    }

    func handle(_ event: ServerEvent) {
        switch event {
        case .request(let r, let c):
            connections[r.id] = c
            received(r)
        case .disconnected(let id):
            if connections.removeValue(forKey: id) != nil { perform(coordinator.handle(.disconnected(id), at: Date())) }
        }
    }

    func received(_ r: Request) {
        settings = home.settings
        coordinator.update(settings)
        var need: [String] = []
        for path in r.documents {
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            switch history.review(for: path, text: text) {
            case .none: continue
            case .notify(let words):
                let name = URL(fileURLWithPath: path).lastPathComponent
                Notifier.post("\(name) changed by \(words) words since you reviewed it. It locks again after \(settings.reviewWords).")
            case .removed(let words):
                let name = URL(fileURLWithPath: path).lastPathComponent
                Notifier.post("\(name) lost \(words) words since you reviewed it, and nothing was added, so there's nothing new to read.")
                history.accept(path: path, text: text)
            case .full, .changes: need.append(path)
            }
        }
        if need.isEmpty { return perform([.reply(r.id, .none)]) }
        perform(coordinator.handle(.request(Request(id: r.id, session: r.session, event: r.event, documents: need)), at: Date()))
    }

    func tick() {
        let now = Date()
        if let until = pausedUntil, now >= until { resume() }
        let inUse = CallDetector.inUse()
        if inUse != call {
            let was = call
            call = inUse
            if was == nil { perform(coordinator.handle(.callStarted, at: now)) }
            if inUse == nil { perform(coordinator.handle(.callEnded, at: now)) }
        }
        perform(coordinator.handle(.tick, at: now))
    }

    func perform(_ actions: [Action]) {
        for action in actions {
            switch action {
            case .warn(let job):
                log("warn \(names(job.documents))")
                Notifier.post("ReadLock locks in \(Int(settings.warningSeconds)) seconds to show \(names(job.documents)).")
            case .cancelWarning:
                log("warning cancelled")
            case .lock(let job):
                startLock(job)
            case .notify(let message):
                Notifier.post(message)
            case .reply(let id, let verdict):
                connections.removeValue(forKey: id)?.reply(Response(id: id, verdict: verdict))
            case .copy(let text):
                Notifier.copy(text)
                Notifier.post("Claude stopped waiting, so your verdict is on the clipboard. Paste it into the session.")
            }
        }
        refreshMenu()
    }

    func startLock(_ job: Job) {
        let readings = job.documents.compactMap { reading($0, history: history) }
        guard !readings.isEmpty else {
            log("nothing left to lock")
            return perform(coordinator.handle(.finished(job, .none), at: Date()))
        }
        if let data = try? JSONEncoder().encode(readings) { try? data.write(to: lockedFile, options: .atomic) }
        let seconds = readingTime(words: readings.reduce(0) { $0 + $1.words }, estimate: nil, wordsPerMinute: settings.wordsPerMinute)
        lockedNames = names(readings.map(\.path))
        log("lock \(lockedNames) for \(Int(seconds)) s")
        perform(coordinator.handle(.started(job, seconds: seconds), at: Date()))
        locker.lock(job, readings: readings, seconds: seconds) { [weak self] verdict in
            self?.finished(job, readings, verdict)
        }
    }

    func finished(_ job: Job, _ readings: [Reading], _ verdict: Verdict) {
        for r in readings { history.record(path: r.path, text: r.text, outcome: verdict == .approved ? .approved : .closed) }
        try? FileManager.default.removeItem(at: lockedFile)
        log("finished \(verdict.rawValue)")
        perform(coordinator.handle(.finished(job, verdict), at: Date()))
    }

    func pause() {
        pausedUntil = Date().addingTimeInterval(3600)
        perform(coordinator.handle(.paused, at: Date()))
    }

    func resume() {
        pausedUntil = nil
        perform(coordinator.handle(.resumed, at: Date()))
    }

    func openSettings() {
        let file = home.folder.appending(path: "settings.json")
        if !FileManager.default.fileExists(atPath: file.path) {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try? encoder.encode(settings).write(to: file)
        }
        NSWorkspace.shared.open(file)
    }

    func refreshMenu() {
        let state: String
        if coordinator.isLocked { state = "Locked: \(lockedNames)" }
        else if coordinator.isWarning { state = "Locking in a moment" }
        else if let until = pausedUntil { state = "Paused until \(until.formatted(date: .omitted, time: .shortened))" }
        else if let call { state = "Waiting: \(call) in use" }
        else if coordinator.waiting > 0 { state = "Waiting for its turn" }
        else { state = "Ready" }
        menu.show(state: state, today: "\(coordinator.minutesLocked(at: Date())) of \(Int(settings.dailyMinutes)) minutes today",
                  locked: coordinator.isLocked, paused: pausedUntil != nil)
    }

    func names(_ paths: [String]) -> String { paths.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: ", ") }

    /// File names and events only. Never the documents' text.
    func log(_ line: String) {
        let fd = open(home.folder.appending(path: "app.log").path, O_WRONLY | O_CREAT | O_APPEND, 0o600)
        guard fd >= 0 else { return }
        let text = "\(Date().ISO8601Format()) \(line)\n"
        text.utf8CString.withUnsafeBufferPointer { _ = write(fd, $0.baseAddress!, $0.count - 1) }
        close(fd)
    }
}
