import AppKit

/// macOS's own screen lock and restart.
enum SystemLock {
    typealias LockFunction = @convention(c) () -> Int32

    /// macOS's lock function. Undocumented, so it may be missing.
    static let lockFunction: LockFunction? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_NOW),
              let symbol = dlsym(handle, "SACLockScreenImmediate") else { return nil }
        return unsafeBitCast(symbol, to: LockFunction.self)
    }()

    /// Locks the Mac. Without the lock function it sleeps the display, which locks only if macOS asks for the password at once.
    static func lockMac() {
        if let lockFunction { _ = lockFunction(); return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = ["displaysleepnow"]
        try? p.run()
    }

    /// Nil when it can't tell.
    static func asksForPasswordImmediately() -> Bool? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/sysadminctl")
        p.arguments = ["-screenLock", "status"]
        p.standardOutput = out; p.standardError = out
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).lowercased()
        if text.contains("immediate") { return true }
        if text.contains("screenlock delay") || text.contains("off") { return false }
        return nil
    }

    /// Asks macOS to restart, as the Apple menu's Restart does after its dialog: apps can still ask about unsaved work.
    /// `done` gets whether macOS took the request.
    @MainActor static func restart(done: @escaping @MainActor (Bool) -> Void) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", "tell application \"loginwindow\" to «event aevtrest»"]   // kAERestart
        p.terminationHandler = { ended in
            // An error exit means macOS refused. Being killed means the restart is under way.
            let ok = !(ended.terminationReason == .exit && ended.terminationStatus != 0)
            Task { @MainActor in done(ok) }
        }
        if (try? p.run()) == nil { done(false) }
    }
}
