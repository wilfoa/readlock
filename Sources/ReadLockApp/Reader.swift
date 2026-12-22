import AppKit
import ReadLockCore
import WebKit

/// The reading screen: the documents, time left, Close, and Approve when there's little to read.
/// The countdown runs here and pauses while the display sleeps or macOS is locked. The page can't navigate anywhere.
@MainActor final class Reader: NSObject, LockContent, WKNavigationDelegate, WKScriptMessageHandler {
    let settings: () -> Settings
    private var countdown = Countdown(seconds: 0, start: Date())
    private var web: WKWebView?
    private var finish: ((Verdict) -> Void)?
    private var canApprove = false
    private var loaded = false
    private var timer: Timer?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var page = ""

    init(settings: @escaping () -> Settings) { self.settings = settings }

    func make(readings: [Reading], seconds: TimeInterval, done: @escaping @MainActor (Verdict) -> Void) -> NSView {
        let words = readings.reduce(0) { $0 + $1.words }
        canApprove = words < settings().reviewWords
        countdown = Countdown(seconds: seconds.rounded(.up), start: Date(), away: Reader.away())
        loaded = false
        finish = { [weak self] verdict in
            self?.stop()
            done(verdict)
        }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.userContentController.add(WeakHandler(self), name: "readlock")
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.setAccessibilityLabel("ReadLock")
        page = Reader.page(readings: readings, seconds: countdown.total, approve: canApprove)
        web.loadHTMLString(page, baseURL: nil)
        self.web = web
        let tick = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.update() } }
        RunLoop.main.add(tick, forMode: .common)
        timer = tick
        watchScreen()
        return web
    }

    static func page(readings: [Reading], seconds: TimeInterval, approve: Bool) -> String {
        func resource(_ name: String, _ ext: String) -> String {
            let url = Bundle.main.url(forResource: name, withExtension: ext)
                ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Resources/\(name).\(ext)")
            return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        }
        let words = readings.reduce(0) { $0 + $1.words }
        let documents = readings.enumerated().map { i, r in
            let label = readings.count > 1 ? "\(i + 1) of \(readings.count): \(r.name)" : r.name
            let note = r.changed == nil ? "" : "<p class=\"note\">Only the highlighted passages changed since you last reviewed it.</p>\n"
            return "<section class=\"doc\" aria-label=\"\(escapeHTML(r.name))\"><p class=\"docname\">\(escapeHTML(label))</p>\n\(note)\(html(for: r.text, changed: r.changed ?? []))</section>\n"
        }.joined()
        let minutes = Int(seconds) / 60, rest = Int(seconds) % 60
        return resource("reader", "html")
            .replacingOccurrences(of: "/*STYLE*/", with: resource("reader", "css"))
            .replacingOccurrences(of: "/*SCRIPT*/", with: resource("reader", "js"))
            .replacingOccurrences(of: "<!--TIME-->", with: "\(minutes):\(String(format: "%02d", rest))")
            .replacingOccurrences(of: "<!--NOTE-->", with: "That's how long \(words.formatted()) words take at a normal reading pace.")
            .replacingOccurrences(of: "<!--APPROVE-->", with: approve ? "<button class=\"secondary\" id=\"approve\" disabled>Approve</button>" : "")
            .replacingOccurrences(of: "<!--DOCUMENTS-->", with: documents)
    }

    private func update() {
        let left = Int(countdown.left(at: Date()).rounded(.up))
        web?.evaluateJavaScript("update(\(left), \(Int(countdown.total)), \(countdown.isPaused))")
    }

    /// Why nobody can be reading right now: macOS is locked, or the display sleeps.
    static func away() -> Set<String> {
        #if DEBUG
        if let fake = ProcessInfo.processInfo.environment["READLOCK_FAKE_AWAY"] { return [fake] }
        #endif
        var reasons: Set<String> = []
        if let session = CGSessionCopyCurrentDictionary() as? [String: Any], session["CGSSessionScreenIsLocked"] as? Bool == true { reasons.insert("locked") }
        if CGDisplayIsAsleep(CGMainDisplayID()) != 0 { reasons.insert("asleep") }
        return reasons
    }

    private func watchScreen() {
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ change: @escaping @MainActor (inout Countdown, Date) -> Void) -> (NotificationCenter, NSObjectProtocol) {
            (center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    change(&self.countdown, Date())
                    self.update()
                }
            })
        }
        let workspace = NSWorkspace.shared.notificationCenter, distributed = DistributedNotificationCenter.default()
        observers = [
            on(workspace, NSWorkspace.screensDidSleepNotification) { $0.pause("asleep", at: $1) },
            on(workspace, NSWorkspace.screensDidWakeNotification) { $0.resume("asleep", at: $1) },
            on(distributed, .init("com.apple.screenIsLocked")) { $0.pause("locked", at: $1) },
            on(distributed, .init("com.apple.screenIsUnlocked")) { $0.resume("locked", at: $1) },
        ]
    }

    private func stop() {
        finish = nil
        timer?.invalidate()
        timer = nil
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        web?.configuration.userContentController.removeScriptMessageHandler(forName: "readlock")
        web = nil
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        // The page only asks. The app decides, so nothing on the page can end the lock early.
        guard countdown.left(at: Date()) == 0, let action = (message.body as? [String: Any])?["action"] as? String else { return }
        if action == "close" { finish?(.none) }
        if action == "approve", canApprove { finish?(.approved) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        decisionHandler(loaded ? .cancel : .allow)
    }

    /// WebKit's page process crashed: load the page again, or the reader would be left with a blank screen and no Close.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard finish != nil else { return }
        loaded = false
        webView.loadHTMLString(page, baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        update()
        webView.window?.makeFirstResponder(webView)
    }
}

/// WKUserContentController keeps its handlers, so this stops it keeping the reader too.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?
    init(_ target: any WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { target?.userContentController(c, didReceive: m) }
}
