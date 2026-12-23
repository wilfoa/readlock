#if DEBUG
import AppKit
import ReadLockCore
import WebKit

/// --check-page <seconds> <file>...: loads the reading screen in WebKit, in a window that's never shown,
/// tries to end it early and to navigate away, waits out the time, clicks the last button, and prints what happened as JSON.
@MainActor final class PageCheck {
    let reader = Reader(settings: { Settings() })
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800), styleMask: .borderless, backing: .buffered, defer: false)
    var verdicts: [String] = []

    /// Each file read in full, as if it had never been reviewed.
    static func readings(_ paths: [String]) -> [Reading] {
        paths.compactMap { path in (try? String(contentsOfFile: path, encoding: .utf8)).map { Reading(path: path, text: $0, changed: nil) } }
    }

    func run(seconds: Double, paths: [String]) {
        let view = reader.make(readings: PageCheck.readings(paths), seconds: seconds, quiz: nil) { [weak self] verdict in self?.verdicts.append(verdict.name) }
        window.contentView = view
        guard let web = view as? WKWebView else { return fail("no web view") }
        let start = Date()
        Task { @MainActor in
            while web.isLoading || web.url == nil, Date().timeIntervalSince(start) < 10 { try? await Task.sleep(for: .milliseconds(50)) }
            let state = "JSON.stringify({passages: document.querySelectorAll('[data-passage]').length, update: typeof update, closeOff: document.querySelector('#close').disabled, approve: !!document.querySelector('#approve'), heading: document.querySelector('#cl').textContent, paused: document.querySelector('#state').textContent, exit: document.querySelector('#exit')?.innerText ?? '', why: document.querySelector('.clock').innerText})"
            step("loaded")
            var out: [String: Any] = ["before": await json(web, state)]
            step("read the page")
            _ = await js(web, "window.webkit.messageHandlers.readlock.postMessage({action: 'approve'}); window.webkit.messageHandlers.readlock.postMessage({action: 'close'}); 'sent'")
            try? await Task.sleep(for: .milliseconds(300))
            out["early"] = verdicts
            _ = await js(web, "location.href = 'https://example.com/'; 'sent'")
            try? await Task.sleep(for: .seconds(1))
            out["urlAfterNavigating"] = web.url?.absoluteString ?? ""
            step("killing the page process")
            // Kill it from outside, the way a crash would end it.
            killPage(web)
            try? await Task.sleep(for: .seconds(2))
            step("after the crash")
            out["afterCrash"] = await json(web, state)
            step("read the page again")
            let wait = seconds + 1.5 - Date().timeIntervalSince(start)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            out["after"] = await json(web, state)
            _ = await js(web, "(document.querySelector('#approve') || document.querySelector('#close')).click(); 'clicked'")
            try? await Task.sleep(for: .milliseconds(300))
            out["verdicts"] = verdicts
            finish(out)
        }
    }

    /// --check-quiz <seconds> <approve|changes|fresh|wait|write> <file>...: plays the quiz in the hidden page. Expects a stand-in claude whose right options say "The right one".
    func runQuiz(seconds: Double, scenario: String, paths: [String]) {
        let maker = QuizMaker.make(PageCheck.readings(paths), settings: Settings(), log: { [weak self] in self?.step($0) })
        let view = reader.make(readings: maker.readings, seconds: seconds, quiz: maker) { [weak self] v in
            if case .changes(let note) = v { self?.verdicts.append("changes: \(note)") } else { self?.verdicts.append(v.name) }
        }
        window.contentView = view
        guard let web = view as? WKWebView else { return fail("no web view") }
        let state = "JSON.stringify({phase: state.phase, button: document.querySelector('#quizme').textContent, off: document.querySelector('#quizme').disabled, hidden: document.querySelector('#quizme').hidden, quiz: !document.querySelector('#quiz').hidden, text: document.querySelector('#quiz').innerText, sent: JSON.stringify(state), closeOff: document.querySelector('#close').disabled, note: document.querySelector('#quiznote').textContent})"
        func post(_ message: String) async { _ = await js(web, "window.webkit.messageHandlers.readlock.postMessage(\(message)); 'sent'"); try? await Task.sleep(for: .milliseconds(80)) }
        func until(_ phase: Quiz.Phase, _ limit: Double = 10) async { let end = Date().addingTimeInterval(limit); while maker.quiz.phase != phase, Date() < end { try? await Task.sleep(for: .milliseconds(50)) }; try? await Task.sleep(for: .milliseconds(100)) }
        func click(_ selector: String) async { _ = await js(web, "document.querySelector('\(selector)').click(); 'clicked'"); try? await Task.sleep(for: .milliseconds(80)) }
        /// Answers the whole set, getting the first `wrong` wrong.
        func play(wrong: Int) async {
            for i in 0..<maker.quiz.set.count {
                _ = await js(web, "[...document.querySelectorAll('#quiz label')].find(l => (l.innerText.trim() === 'The right one') !== \(i < wrong)).querySelector('input').click(); 'picked'")
                await click("#quiz button.main")
            }
        }
        func picture(_ name: String) async { await self.picture(web, name) }
        Task { @MainActor in
            while web.isLoading || web.url == nil { try? await Task.sleep(for: .milliseconds(50)) }
            var out: [String: Any] = [:]
            try? await Task.sleep(for: .milliseconds(100))
            out["idle"] = await json(web, state); await picture("idle")
            for m in ["{action: 'submit', picks: [0]}", "{action: 'approve'}", "{action: 'changes', note: 'x'}", "{action: 'close'}", "{action: 'next'}", "'junk'"] { await post(m) }
            out["early"] = verdicts
            if scenario == "write" {        // with the real claude: what it wrote, and how long it took
                maker.start()
                let end = Date().addingTimeInterval(170)
                while maker.quiz.phase == .writing, Date() < end { try? await Task.sleep(for: .milliseconds(200)) }
                maker.start(); await picture("written")
                print(String(decoding: try! JSONEncoder().encode(maker.quiz.set), as: UTF8.self)); exit(0)
            }
            if scenario == "wait" {         // straight to the quiz, before it's written
                await click("#quizme"); try? await Task.sleep(for: .milliseconds(150)); out["waiting"] = await json(web, state); await picture("waiting")
                await until(.asking, 20); out["arrived"] = await json(web, state); out["verdicts"] = verdicts
                finish(out)
            }
            await click("#quizme"); try? await Task.sleep(for: .milliseconds(150)); out["writing"] = await json(web, state)
            await click("#quizme")          // back to the document while it's written
            await until(.ready, 20); out["ready"] = await json(web, state); await picture("ready")
            await click("#quizme"); out["asking"] = await json(web, state); await picture("asking")
            for m in ["{action: 'submit', picks: []}", "{action: 'submit', picks: [9, 9, 9]}", "{action: 'submit', picks: 'all'}", "{action: 'approve'}", "{action: 'close'}"] { await post(m) }
            out["stillAsking"] = maker.quiz.phase.rawValue; out["early2"] = verdicts
            killPage(web)
            try? await Task.sleep(for: .seconds(1.5)); out["afterCrash"] = await json(web, state)
            await click("#quizme"); await play(wrong: 1)
            out["review"] = await json(web, state); await picture("review")
            await click("#quiz button.main"); out["again"] = await json(web, state)
            if scenario == "fresh" {
                await play(wrong: 1); out["review2"] = await json(web, state)
                try? await Task.sleep(for: .seconds(2))
                await click("#quiz button.main"); await until(.asking, 3); out["fresh"] = await json(web, state)
            }
            await play(wrong: 0); out["passed"] = await json(web, state); await picture("passed")
            if scenario == "changes" {
                _ = await js(web, "const t = document.querySelector('#missing'); t.value = ' Use UTC '; t.dispatchEvent(new Event('input')); 'typed'")
                out["button"] = await js(web, "document.querySelector('#quiz button.main').textContent")
                out["longest"] = await js(web, "String(document.querySelector('#missing').maxLength)")
            }
            await click("#quiz button.main"); try? await Task.sleep(for: .milliseconds(200))
            out["verdicts"] = verdicts
            finish(out)
        }
    }

    func finish(_ out: [String: Any]) -> Never {
        print(String(decoding: try! JSONSerialization.data(withJSONObject: out, options: [.sortedKeys]), as: UTF8.self))
        exit(0)
    }

    func picture(_ web: WKWebView, _ name: String) async {
        let sharp = WKSnapshotConfiguration()
        sharp.snapshotWidth = NSNumber(value: web.bounds.width * 2)
        guard let folder = ProcessInfo.processInfo.environment["READLOCK_PICTURES"], let image = try? await web.takeSnapshot(configuration: sharp), let tiff = image.tiffRepresentation else { return }
        try? NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appending(path: name + ".png"))
    }

    private func killPage(_ web: WKWebView) {
        guard let pid = (web.value(forKey: "_webProcessIdentifier") as? NSNumber)?.int32Value, pid > 0 else { return step("no page process id") }
        kill(pid, SIGKILL)
    }

    func js(_ web: WKWebView, _ script: String) async -> String {
        await withCheckedContinuation { done in
            web.evaluateJavaScript(script) { value, error in done.resume(returning: value as? String ?? "error: \(String(describing: error))") }
        }
    }

    func json(_ web: WKWebView, _ script: String) async -> Any {
        let text = await js(web, script)
        return (try? JSONSerialization.jsonObject(with: Data(text.utf8))) ?? text
    }

    private let began = Date()
    func step(_ what: String) { FileHandle.standardError.write(Data("check-page: \(what) [\(Int(Date().timeIntervalSince(began))) s]\n".utf8)) }

    func fail(_ why: String) {
        FileHandle.standardError.write(Data("check-page: \(why)\n".utf8))
        exit(1)
    }
}
#endif
