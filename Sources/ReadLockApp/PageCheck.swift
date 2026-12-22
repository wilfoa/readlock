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
        let view = reader.make(readings: PageCheck.readings(paths), seconds: seconds) { [weak self] verdict in self?.verdicts.append(verdict.rawValue) }
        window.contentView = view
        guard let web = view as? WKWebView else { return fail("no web view") }
        let start = Date()
        Task { @MainActor in
            while web.isLoading || web.url == nil, Date().timeIntervalSince(start) < 10 { try? await Task.sleep(for: .milliseconds(50)) }
            let state = "JSON.stringify({passages: document.querySelectorAll('[data-passage]').length, update: typeof update, closeOff: document.querySelector('#close').disabled, approve: !!document.querySelector('#approve'), heading: document.querySelector('#cl').textContent, paused: document.querySelector('#state').textContent})"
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
            if let pid = (web.value(forKey: "_webProcessIdentifier") as? NSNumber)?.int32Value, pid > 0 { kill(pid, SIGKILL) } else { step("no page process id") }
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
            let data = try! JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])
            print(String(decoding: data, as: UTF8.self))
            exit(0)
        }
    }

    private func js(_ web: WKWebView, _ script: String) async -> String {
        await withCheckedContinuation { done in
            web.evaluateJavaScript(script) { value, error in done.resume(returning: value as? String ?? "error: \(String(describing: error))") }
        }
    }

    private func json(_ web: WKWebView, _ script: String) async -> Any {
        let text = await js(web, script)
        return (try? JSONSerialization.jsonObject(with: Data(text.utf8))) ?? text
    }

    private func step(_ what: String) { FileHandle.standardError.write(Data("check-page: \(what)\n".utf8)) }

    private func fail(_ why: String) {
        FileHandle.standardError.write(Data("check-page: \(why)\n".utf8))
        exit(1)
    }
}
#endif
