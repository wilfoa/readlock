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
    var savedCount: DayCount?
    lazy var settingsWindow = SettingsWindow(home: home, facts: { [weak self] in self?.facts ?? ShameFacts() },
                                             changed: { [weak self] key, loosened in self?.settingsChanged(key, loosened: loosened) },
                                             openFile: { [weak self] in self?.openSettingsFile() })
    lazy var pausePopup = PausePopup { [weak self] in self?.countLoosening(); self?.pause() }
    /// The quiz for the lock that's up.
    var quiz: QuizMaker?

    init(home: Home, locker: Locker) {
        self.home = home
        self.locker = locker
        settings = home.settings
        history = History(folder: home.folder)
        coordinator = Coordinator(settings: settings)
    }

    var lockedFile: URL { home.lockedFile }

    func start() throws {
        home.makeFolder()
        recover()
        if let data = try? Data(contentsOf: home.countFile), let count = try? JSONDecoder().decode(DayCount.self, from: data) { coordinator.restore(count, at: Date()) }
        restorePause()
        let server = Server(path: home.socket) { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        try server.start()
        self.server = server
        menu.onPauseClicked = { [weak self] in
            guard let self else { return }
            self.pausedUntil == nil ? self.pausePopup.open(self.facts) : self.resume()
        }
        menu.onSettings = { [weak self] in self?.settingsWindow.open() }
        menu.onQuit = { NSApp.terminate(nil) }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        let environment = ProcessInfo.processInfo.environment
        let watcher = MissedWatcher(projects: MissedWatcher.projectsFolder(environment: environment), home: home,
                                    tell: { message in DispatchQueue.main.async { Notifier.post(message) } })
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
        quiz?.cancel()
        saveCount(Date())
        for (id, c) in connections { c.reply(Response(id: id, verdict: .none)) }
        unlink(home.socket)
    }

    /// A lock the app didn't live to finish, because the Mac was turned off or ReadLock crashed, counts as skipped, not approved.
    func recover() {
        guard let data = try? Data(contentsOf: lockedFile), let readings = try? JSONDecoder().decode([Reading].self, from: data) else { return }
        for r in readings {
            history.record(path: r.path, text: r.text, outcome: .skipped)
            log("skipped \(r.name)")
        }
        try? FileManager.default.removeItem(at: lockedFile)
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
            switch history.review(for: path, text: text, reviewWords: settings.reviewWords) {
            case .none: continue
            case .notify(let words):
                Notifier.post("\(fileNames([path])) changed by \(words) words since you reviewed it. It locks again after \(settings.reviewWords).")
            case .removed(let words):
                Notifier.post("\(fileNames([path])) lost \(words) words since you reviewed it, and nothing was added, so there's nothing new to read.")
                history.accept(path: path, text: text)
            case .full, .changes: need.append(path)
            }
        }
        if need.isEmpty { return perform([.reply(r.id, .none)]) }
        checkCall(Date(), arriving: true)
        perform(coordinator.handle(.request(Request(id: r.id, session: r.session, event: r.event, documents: need)), at: Date()))
    }

    func readings(_ documents: [String]) -> [Reading] {
        documents.compactMap { reading($0, history: history, reviewWords: settings.reviewWords) }
    }

    func tick() {
        let now = Date()
        if let until = pausedUntil, now >= until { resume() }
        checkCall(now)
        perform(coordinator.handle(.tick, at: now))
        saveCount(now)
    }

    /// Every few seconds during a lock too, because that's when a Mac gets turned off.
    func saveCount(_ now: Date) {
        let count = coordinator.count(at: now)
        if let saved = savedCount, saved.day == count.day, abs(count.seconds - saved.seconds) < (coordinator.isLocked ? 5 : 0.1) { return }
        savedCount = count
        if let data = try? JSONEncoder().encode(count) { try? data.write(to: home.countFile, options: .atomic) }
    }

    /// A call only matters while a lock waits to start, so the check, a few milliseconds long, runs only then,
    /// and once when a request arrives.
    func checkCall(_ now: Date, arriving: Bool = false) {
        let inUse = arriving || coordinator.waiting > 0 || coordinator.isWarning ? CallDetector.inUse() : nil
        guard inUse != call else { return }
        let was = call
        call = inUse
        if was == nil { perform(coordinator.handle(.callStarted, at: now)) }
        if inUse == nil { perform(coordinator.handle(.callEnded, at: now)) }
    }

    func perform(_ actions: [Action]) {
        for action in actions {
            switch action {
            case .warn(let job):
                log("warn \(fileNames(job.documents))")
                Notifier.post("ReadLock locks in \(Int(settings.warningSeconds)) seconds to show \(fileNames(job.documents)).")
            case .cancelWarning:
                log("warning cancelled")
            case .lock(let job):
                startLock(job)
            case .notify(let message):
                Notifier.post(message)
            case .reply(let id, let verdict, let shown):
                connections.removeValue(forKey: id)?.reply(Response(id: id, verdict: verdict, documents: shown.isEmpty ? nil : shown))
            case .copy(let text):
                Notifier.copy(text)
                Notifier.post("Claude stopped waiting, so your verdict is on the clipboard. Paste it into the session.")
            }
        }
        refreshMenu()
    }

    func startLock(_ job: Job) {
        let readings = readings(job.documents)
        guard !readings.isEmpty else {
            log("nothing left to lock")
            return perform(coordinator.handle(.finished(job, .none), at: Date()))
        }
        settingsWindow.close()          // nothing else of ours may want the keyboard while the lock is up
        pausePopup.close()
        if let data = try? JSONEncoder().encode(readings) { try? data.write(to: lockedFile, options: .atomic) }
        let seconds = min(readingTime(words: readings.words, estimate: nil, wordsPerMinute: settings.wordsPerMinute), coordinator.longestLock(at: Date()))
        lockedNames = fileNames(readings.map(\.path))
        log("lock \(lockedNames) for \(Int(seconds.rounded())) s")
        perform(coordinator.handle(.started(job, seconds: seconds), at: Date()))
        let settings = home.settings        // read now: turning the quiz off has to work for a document that's already waiting
        quiz = settings.quiz ? QuizMaker.make(readings, settings: settings, log: { [weak self] in self?.log($0) }) : nil
        locker.lock(readings: readings, seconds: seconds, quiz: quiz) { [weak self] verdict in
            self?.finished(job, readings, verdict)
        }
        quiz?.start()       // last, so that nothing is paid for if the lock didn't start
    }

    /// A nil verdict means the lock never showed, so nothing counts as reviewed.
    func finished(_ job: Job, _ readings: [Reading], _ verdict: Verdict?) {
        quiz?.cancel()
        quiz = nil
        if let verdict {
            for r in readings { history.record(path: r.path, text: r.text, outcome: verdict.outcome) }
        }
        try? FileManager.default.removeItem(at: lockedFile)
        log("finished \(verdict?.name ?? "without locking")")
        perform(coordinator.handle(.finished(job, verdict ?? .none, shown: readings.map(\.path)), at: Date()))
    }

    func pause() {
        pausedUntil = Date().addingTimeInterval(pauseLength)
        home.savePause(until: pausedUntil)
        log("paused for an hour")
        perform(coordinator.handle(.paused, at: Date()))
    }

    func resume() {
        pausedUntil = nil
        home.savePause(until: nil)
        log("resumed")
        perform(coordinator.handle(.resumed, at: Date()))
    }

    /// A pause from before a restart or an update still counts.
    func restorePause() {
        guard let until = home.pausedUntil(at: Date()) else { return home.savePause(until: nil) }
        pausedUntil = until
        log("still paused")
        perform(coordinator.handle(.paused, at: Date()))
    }

    /// What the jokes can use.
    var facts: ShameFacts {
        let last = history.latest
        let times = (try? Data(contentsOf: home.loosenedFile)).flatMap { try? JSONDecoder().decode([String: Int].self, from: $0) }?["times"] ?? 0
        return ShameFacts(times: times, minutesToday: coordinator.minutesLocked(at: Date()), document: last?.name, words: last?.words ?? 0)
    }

    func countLoosening() {
        if let data = try? JSONEncoder().encode(["times": facts.times + 1]) { try? data.write(to: home.loosenedFile, options: .atomic) }
    }

    func settingsChanged(_ key: String, loosened: Bool) {
        if loosened { countLoosening() }
        settings = home.settings
        coordinator.update(settings)
        log("\(loosened ? "loosened" : "changed") \(key)")
        refreshMenu()
    }

    func openSettingsFile() {
        let file = home.settingsFile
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

    func log(_ line: String) { home.log(line) }
}
