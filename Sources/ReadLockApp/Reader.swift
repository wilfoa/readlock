import AppKit
import ReadLockCore
import WebKit

/// The reading screen: the documents, the quiz, time left, Close, and Approve when there's little to read or you passed the quiz.
/// The countdown runs here and pauses while the display sleeps or macOS is locked. The page can't navigate anywhere.
@MainActor final class Reader: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    let settings: () -> Settings
    private var countdown = Countdown(seconds: 0, start: Date())
    private var web: WKWebView?
    private var finish: ((Verdict) -> Void)?
    private var canApprove = false
    private var loaded = false
    private var timer: Timer?
    private var page = ""
    private var quiz: QuizMaker?

    init(settings: @escaping () -> Settings) { self.settings = settings }

    func make(readings: [Reading], seconds: TimeInterval, quiz: QuizMaker?, done: @escaping @MainActor (Verdict) -> Void) -> NSView {
        let words = readings.words
        canApprove = words < settings().reviewWords
        self.quiz = quiz
        quiz?.onChange = { [weak self] in self?.showQuiz() }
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
        page = Reader.page(readings: readings, words: words, seconds: countdown.total, approve: canApprove, settings: settings())
        web.loadHTMLString(page, baseURL: nil)
        self.web = web
        timer = mainTimer(every: 1) { [weak self] in self?.update() }
        return web
    }

    static func page(readings: [Reading], words: Int, seconds: TimeInterval, approve: Bool, settings: Settings) -> String {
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
            .replacingOccurrences(of: "<!--NOTE-->", with: why(words: words, seconds: seconds, settings: settings))
            .replacingOccurrences(of: "<!--APPROVE-->", with: approve ? "<button class=\"secondary\" id=\"approve\" disabled>Approve</button>" : "")
            .replacingOccurrences(of: "<!--DOCUMENTS-->", with: documents)
    }

    /// Why the lock lasts this long.
    static func why(words: Int, seconds: TimeInterval, settings: Settings) -> String {
        let needed = readingTime(words: words, estimate: nil, wordsPerMinute: settings.wordsPerMinute)
        guard needed >= seconds + 60 else { return "That's how long \(words.formatted()) words take at a normal reading pace." }
        let time = Duration.seconds(needed).formatted(.units(allowed: [.hours, .minutes], width: .wide).locale(Locale(identifier: "en_US")))
        return "\(words.formatted()) words take about \(time) at a normal reading pace. This lock is shorter: ReadLock keeps you for at most \(Int(settings.dailyMinutes)) minutes a day."
    }

    /// Each second: pause while you're away, and show the time left.
    private func update() {
        countdown.setAway(Reader.away(), at: Date())
        let left = Int(countdown.left(at: Date()).rounded(.up))
        web?.evaluateJavaScript("update(\(left), \(Int(countdown.total)), \(countdown.isPaused))")
    }

    /// macOS is locked or the display sleeps. Debug builds take READLOCK_FAKE_AWAY=1 or 0 instead, for tests.
    static func away() -> Bool {
        #if DEBUG
        if let fake = ProcessInfo.processInfo.environment["READLOCK_FAKE_AWAY"] { return fake == "1" }
        #endif
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool == true || CGDisplayIsAsleep(CGMainDisplayID()) != 0
    }

    private func stop() {
        finish = nil
        timer?.invalidate()
        timer = nil
        page = ""
        quiz?.onChange = {}
        quiz = nil
        web?.configuration.userContentController.removeScriptMessageHandler(forName: "readlock")
        web = nil
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        // The page only asks. The app decides, so nothing on the page can end the lock early.
        guard let body = message.body as? [String: Any], let action = body["action"] as? String else { return }
        let passed = quiz?.quiz.phase == .passed, over = countdown.left(at: Date()) == 0
        switch action {
        case "quiz": quiz?.start()
        case "submit": quiz?.submit(body["picks"] as? [Int] ?? [])
        case "next": quiz?.next()
        case "close" where over || passed: finish?(.none)
        case "approve" where passed || (over && canApprove): finish?(.approved)
        case "changes" where passed:
            let note = (body["note"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !note.isEmpty { finish?(.changes(String(note.prefix(longestNote)))) }
        default: break
        }
    }

    private func showQuiz() {
        guard loaded, let quiz else { return }
        web?.evaluateJavaScript("quiz(\(quiz.pageState))")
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
        showQuiz()
        webView.window?.makeFirstResponder(webView)
    }
}

/// A file from the app's Resources, or from the source folder when there's no app around it.
func resource(_ name: String, _ ext: String) -> String {
    let url = Bundle.main.url(forResource: name, withExtension: ext)
        ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Resources/\(name).\(ext)")
    return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
}

/// WKUserContentController keeps its handlers, so this stops it keeping the reader too.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?
    init(_ target: any WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { target?.userContentController(c, didReceive: m) }
}
