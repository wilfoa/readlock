import AppKit
import ReadLockCore

/// Shows the documents until the reader is done, then says how it ended: nil if the lock never showed.
@MainActor protocol Locker: AnyObject {
    func lock(readings: [Reading], seconds: TimeInterval, quiz: QuizMaker?, done: @escaping @MainActor (Verdict?) -> Void)
}

/// For tests: ends by itself after a few seconds with a set verdict. With READLOCK_FAKE_QUIZ, Quiz me is pressed first.
@MainActor final class AutoLocker: Locker {
    let verdict: Verdict, seconds: TimeInterval
    init(verdict: Verdict, seconds: TimeInterval) { self.verdict = verdict; self.seconds = seconds }

    func lock(readings: [Reading], seconds _: TimeInterval, quiz: QuizMaker?, done: @escaping @MainActor (Verdict?) -> Void) {
        let verdict = verdict
        if ProcessInfo.processInfo.environment["READLOCK_FAKE_QUIZ"] != nil { quiz?.start() }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated { done(verdict) } }
    }
}

/// The lock's content in an ordinary window, for everything that doesn't need a real lock.
@MainActor final class WindowLocker: Locker {
    let content: Reader
    var window: NSWindow?
    init(content: Reader) { self.content = content }

    func lock(readings: [Reading], seconds: TimeInterval, quiz: QuizMaker?, done: @escaping @MainActor (Verdict?) -> Void) {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 760), styleMask: [.titled, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "ReadLock (window)"
        w.isReleasedWhenClosed = false
        w.contentView = content.make(readings: readings, seconds: seconds, quiz: quiz) { [weak self] verdict in
            self?.window?.orderOut(nil); self?.window = nil
            done(verdict)
        }
        w.center(); w.makeKeyAndOrderFront(nil)
        NSApp.activate()
        window = w
    }
}
