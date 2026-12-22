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

    func applicationWillTerminate(_ notification: Notification) { model.stop() }
}

let args = CommandLine.arguments
#if DEBUG
// --page <file>...: print the reading screen for these documents, for checking it in a browser.
if let i = args.firstIndex(of: "--page") {
    let readings = args[(i + 1)...].compactMap { path in (try? String(contentsOfFile: path, encoding: .utf8)).map { Reading(path: path, text: $0, changed: nil) } }
    print(Reader.page(readings: readings, seconds: readingTime(words: readings.reduce(0) { $0 + $1.words }, estimate: nil), approve: false))
    exit(0)
}
// --check-page <seconds> <file>...: see PageCheck.
if let i = args.firstIndex(of: "--check-page"), i + 2 < args.count, let seconds = Double(args[i + 1]) {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let check = PageCheck()
    check.run(seconds: seconds, paths: Array(args[(i + 2)...]))
    app.run()
}
#endif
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
let environment = ProcessInfo.processInfo.environment
let watchdog = environment["READLOCK_WATCHDOG"]
    ?? Bundle.main.executableURL!.deletingLastPathComponent().appending(path: "readlock-watchdog").path
#if DEBUG
let hang = args.contains("--hang")
#else
let hang = false
#endif

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
var logLine: (String) -> Void = { _ in }
let content = Reader(settings: { home.settings })
let locker: Locker
if let i = args.firstIndex(of: "--auto"), i + 2 < args.count, let verdict = Verdict(rawValue: args[i + 1]), let seconds = Double(args[i + 2]) {
    locker = AutoLocker(verdict: verdict, seconds: seconds)
} else if args.contains("--window") {
    locker = WindowLocker(content: content)
} else {
    locker = ScreenLock(content: content, watchdogPath: watchdog, hang: hang, log: { logLine($0) })
}
let model = AppModel(home: home, locker: locker)
logLine = { model.log($0) }
let delegate = AppDelegate(model: model)
app.delegate = delegate
app.run()
