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
let home = Home()
home.makeFolder()
if Server.isRunning(at: home.socket) {
    FileHandle.standardError.write(Data("ReadLock is already running.\n".utf8))
    exit(1)
}

signal(SIGPIPE, SIG_IGN)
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
let content = BasicContent()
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
