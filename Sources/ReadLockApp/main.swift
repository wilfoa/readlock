import AppKit
import ReadLockCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let model: AppModel
    init(model: AppModel) { self.model = model }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do { try model.start() } catch {
            FileHandle.standardError.write(Data("ReadLock couldn't open its socket: \(error)\n".utf8))
            exit(1)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }
}

/// A mistyped test setting must never turn into a real lock.
func usage(_ text: String) -> Never {
    FileHandle.standardError.write(Data("usage: \(text)\n".utf8))
    exit(64)
}

let args = CommandLine.arguments
let watchdog = ProcessInfo.processInfo.environment["READLOCK_WATCHDOG"]
    ?? Bundle.main.executableURL!.deletingLastPathComponent().appending(path: "readlock-watchdog").path
#if DEBUG
// --page <file>...: print the reading screen for these documents, for checking it in a browser.
if let i = args.firstIndex(of: "--page") {
    let readings = PageCheck.readings(Array(args[(i + 1)...]))
    print(Reader.page(readings: readings, words: readings.words, seconds: readingTime(words: readings.words, estimate: nil), approve: false, settings: Settings()))
    exit(0)
}
// --busy: what would hold a lock back right now.
if args.contains("--busy") {
    print(CallDetector.inUse() ?? "none")
    exit(0)
}
// --check-watchdog: starts a lock's watchdog, stops it after 2 seconds, and checks the app is still alive 13 seconds later.
if args.contains("--check-watchdog") {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let dog = Watchdog()
    guard dog.start(path: watchdog, stopped: { print("watchdog stopped by itself"); exit(2) }) else { print("no watchdog"); exit(1) }
    let pid = dog.pid
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { dog.stop() }
    DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
        print(kill(pid, 0) == 0 ? "watchdog still running" : "watchdog gone")
        print("alive")
        exit(0)
    }
    app.run()
}
// --check-quiz <seconds> <approve|changes|fresh|giveup|late|never|wait|write> <file>...: see PageCheck.
if let i = args.firstIndex(of: "--check-quiz") {
    guard i + 3 < args.count, let seconds = Double(args[i + 1]) else { usage("--check-quiz <seconds> <approve|changes|fresh|giveup|late|never|wait|write> <file>...") }
    signal(SIGPIPE, SIG_IGN)
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let check = PageCheck()
    check.runQuiz(seconds: seconds, scenario: args[i + 2], paths: Array(args[(i + 3)...]))
    app.run()
}
// --check-settings: see SettingsCheck. Only ever with a folder of its own, because it changes the settings in it.
if args.contains("--check-settings") {
    let environment = ProcessInfo.processInfo.environment
    guard environment["READLOCK_HOME"] != nil, environment["READLOCK_NOTIFY_LOG"] != nil else { usage("READLOCK_HOME=<a temporary folder> READLOCK_NOTIFY_LOG=<a file> --check-settings") }
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let check = PageCheck()
    check.runSettings(home: Home())
    app.run()
}
// --check-page <seconds> <file>...: see PageCheck.
if let i = args.firstIndex(of: "--check-page") {
    guard i + 2 < args.count, let seconds = Double(args[i + 1]) else { usage("--check-page <seconds> <file>...") }
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let check = PageCheck()
    check.run(seconds: seconds, paths: Array(args[(i + 2)...]))
    app.run()
}
#endif
if let unknown = args.dropFirst().first(where: { $0.hasPrefix("--") && !["--auto", "--window", "--hang"].contains($0) }) {
    usage("ReadLockApp doesn't know \(unknown). The --check options, --page and --busy need a debug build.")
}
let home = Home()
home.makeFolder()
if Server.isRunning(at: home.socket) {
    FileHandle.standardError.write(Data("ReadLock is already running.\n".utf8))
    exit(1)
}

signal(SIGPIPE, SIG_IGN)
// install.sh and uninstall.sh stop the app with SIGTERM. Quit the normal way, so waiting sessions get an answer.
signal(SIGTERM, SIG_IGN)
let terminate = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
terminate.setEventHandler { NSApp.terminate(nil) }
terminate.resume()
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.mainMenu = editingMenu()
let content = Reader(settings: { home.settings })
let locker: Locker
if let i = args.firstIndex(of: "--auto") {
    guard i + 2 < args.count, let verdict = Verdict(name: args[i + 1], note: i + 3 < args.count ? args[i + 3] : nil), let seconds = Double(args[i + 2]) else {
        usage("--auto none|approved|blind|changes <seconds> [note]")
    }
    locker = AutoLocker(verdict: verdict, seconds: seconds)
} else if args.contains("--window") {
    locker = WindowLocker(content: content)
} else {
    locker = ScreenLock(content: content, watchdogPath: watchdog, hang: args.contains("--hang"), log: home.log)
}
let model = AppModel(home: home, locker: locker)
let delegate = AppDelegate(model: model)
app.delegate = delegate
app.run()
