import AppKit
import ReadLockCore

/// Shows the documents until the reader is done, then says how it ended.
@MainActor protocol Locker: AnyObject {
    func lock(_ job: Job, readings: [Reading], seconds: TimeInterval, done: @escaping @MainActor (Verdict) -> Void)
}

/// For tests: ends by itself after a few seconds with a set verdict.
@MainActor final class AutoLocker: Locker {
    let verdict: Verdict, seconds: TimeInterval
    init(verdict: Verdict, seconds: TimeInterval) { self.verdict = verdict; self.seconds = seconds }

    func lock(_ job: Job, readings: [Reading], seconds _: TimeInterval, done: @escaping @MainActor (Verdict) -> Void) {
        let verdict = verdict
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated { done(verdict) } }
    }
}

/// An ordinary window with a countdown, Close and Approve. Stands in until the real lock exists.
@MainActor final class StandInLocker: NSObject, Locker {
    var window: NSWindow?
    var timer: Timer?
    var finish: ((Verdict) -> Void)?

    func lock(_ job: Job, readings: [Reading], seconds: TimeInterval, done: @escaping @MainActor (Verdict) -> Void) {
        let end = Date().addingTimeInterval(seconds)
        let label = NSTextField(labelWithString: "")
        let close = NSButton(title: "Close", target: self, action: #selector(closed))
        let approve = NSButton(title: "Approve", target: self, action: #selector(approved))
        close.isEnabled = false; approve.isEnabled = false
        let stack = NSStackView(views: [label, close, approve])
        stack.orientation = .vertical
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 160), styleMask: [.titled], backing: .buffered, defer: false)
        w.title = "ReadLock (stand-in)"
        w.contentView = stack
        w.center(); w.makeKeyAndOrderFront(nil)
        NSApp.activate()
        window = w
        finish = { [weak self] verdict in
            self?.timer?.invalidate(); self?.window?.orderOut(nil); self?.window = nil; self?.finish = nil
            done(verdict)
        }
        let names = readings.map(\.name).joined(separator: ", ")
        let update: @MainActor () -> Void = { [weak self] in
            let left = max(0, end.timeIntervalSinceNow)
            label.stringValue = "Reading \(names): \(Int(left) / 60):\(String(format: "%02d", Int(left) % 60)) left"
            if left == 0 { close.isEnabled = true; approve.isEnabled = true; self?.timer?.invalidate() }
        }
        update()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in MainActor.assumeIsolated { update() } }
    }

    @objc func closed() { finish?(.none) }
    @objc func approved() { finish?(.approved) }
}
