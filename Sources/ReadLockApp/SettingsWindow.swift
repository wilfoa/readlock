import AppKit
import ReadLockCore
import WebKit

/// A window of ours that isn't the lock: Cmd-W closes it, though the app has no menu that says so.
final class PlainWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, event.charactersIgnoringModifiers == "w" { performClose(nil); return true }
        return super.performKeyEquivalent(with: event)
    }

    convenience init(title: String, size: NSSize, style: NSWindow.StyleMask, view: NSView) {
        self.init(contentRect: NSRect(origin: .zero, size: size), styleMask: style.union([.titled, .closable, .fullSizeContentView]), backing: .buffered, defer: false)
        self.title = title
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        appearance = NSAppearance(named: .aqua)
        backgroundColor = NSColor(calibratedRed: 0.984, green: 0.988, blue: 0.996, alpha: 1)
        contentView = view
        center()
    }
}

/// The settings page in a web view, and what it may ask for. The page is made again each time the window opens.
@MainActor class SettingsPage: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    fileprivate(set) var web: WKWebView?
    private var loaded = false
    /// Only the popup, without the settings behind it.
    fileprivate var alone: Bool { false }

    func make() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.userContentController.add(WeakHandler(self), name: "readlock")
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        self.web = web
        load()
        return web
    }

    private func load() {
        loaded = false
        web?.loadHTMLString(resource("settings", "html")
            .replacingOccurrences(of: "/*STYLE*/", with: resource("settings", "css") + resource("stamp", "css"))
            .replacingOccurrences(of: "/*SCRIPT*/", with: resource("settings", "js"))
            .replacingOccurrences(of: "<!--MODE-->", with: alone ? "alone" : ""), baseURL: nil)
    }

    /// Calls a function on the page with one value.
    func call(_ function: String, _ value: Any) {
        guard loaded, let data = try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed) else { return }
        web?.evaluateJavaScript("\(function)(\(String(decoding: data, as: UTF8.self)))")
    }

    func call(_ function: String, _ value: Shame) {
        if let data = try? JSONEncoder().encode(value), let object = try? JSONSerialization.jsonObject(with: data) { call(function, object) }
    }

    /// The page is ready to be filled in.
    func ready() {}
    func asked(_ action: String, _ body: [String: Any]) {}

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let action = body["action"] as? String else { return }
        asked(action, body)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        decisionHandler(loaded ? .cancel : .allow)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { load() }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        ready()
        webView.window?.makeFirstResponder(webView)
    }
}

/// Settings. Anything stricter is saved at once. Anything looser has to get past a joke at your expense.
@MainActor final class SettingsWindow: SettingsPage, NSWindowDelegate {
    private let home: Home
    private let facts: () -> ShameFacts
    /// Which setting was saved, and whether it was loosened.
    private let changed: (String, Bool) -> Void
    private let openFile: () -> Void
    private var window: NSWindow?
    private var panel: NSOpenPanel?
    /// The change the popup is asking about.
    private var pending: (key: String, value: Any)?
    private var turn = Int.random(in: 0..<60)      // the jokes take turns, starting somewhere new each time

    init(home: Home, facts: @escaping () -> ShameFacts, changed: @escaping (String, Bool) -> Void, openFile: @escaping () -> Void) {
        self.home = home; self.facts = facts; self.changed = changed; self.openFile = openFile
    }

    func open() {
        if window == nil {
            let w = PlainWindow(title: "ReadLock Settings", size: NSSize(width: 1000, height: 740), style: [.resizable, .miniaturizable], view: make())
            w.minSize = NSSize(width: 700, height: 480)
            w.delegate = self
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel?.cancel(nil)
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        window = nil; web = nil; pending = nil
    }

    /// You may have edited the file meanwhile.
    func windowDidBecomeKey(_ notification: Notification) { if pending == nil { show() } }

    override func ready() {
        show()
        pending = nil
    }

    private func show() {
        let facts = facts(), settings = home.settings
        guard let data = try? JSONEncoder().encode(settings), let fields = try? JSONSerialization.jsonObject(with: data) else { return }
        var state: [String: Any] = ["settings": fields, "limits": settings.limits.mapValues { [$0.lowerBound, $0.upperBound] },
                                    "today": facts.minutesToday, "broken": Settings.isBroken(home.settingsFile)]
        if let document = facts.document, facts.words > 0 { state["document"] = document; state["words"] = facts.words }
        call("show", state)
    }

    override func asked(_ action: String, _ body: [String: Any]) {
        switch action {
        case "change":
            if let key = body["key"] as? String, let value = body["value"] { change(key, value) }
        case "loosen":
            guard let (key, value) = pending else { return }
            pending = nil
            save(key, value, loosened: true)
        case "stay":
            guard pending != nil else { return }
            pending = nil
            show()
            call("said", "Good choice. Nothing changed.")
        case "file": openFile()
        case "choose": choose()
        default: break
        }
    }

    private func change(_ key: String, _ value: Any) {
        let now = home.settings
        guard let new = now.changing(key, to: value) else {
            show()
            return call("said", key == "nameEndings" ? "An ending is one word, like “brief”." : key == "excludedFolders" ? "Type one folder's name, without a path." : "That would match every file, so it wasn't added.")
        }
        if new == now { show(); return call("added", key) }
        if let joke = shame(from: now, to: new, facts: facts(), pick: turn) {
            turn += 1
            pending = (key, value)
            return call("shame", joke)
        }
        save(key, value, loosened: false)
    }

    /// Checked again against the file as it is now, which can have changed while the popup was up.
    private func save(_ key: String, _ value: Any, loosened: Bool) {
        let now = home.settings
        do {
            guard let new = now.changing(key, to: value) else { return show() }
            home.makeFolder()
            try new.save(key, to: home.settingsFile)
            changed(key, loosened)
            show()
            call("added", key)
            call("said", loosened ? "Loosened. Your plans will miss you." : loosening(from: new, to: now) != nil ? "Saved. Stricter, too. Look at you." : "Saved.")
        } catch {
            show()
            call("said", "Couldn't save settings.json. Check that you can write to it.")
        }
    }

    private func choose() {
        guard let window, panel == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.prompt = "Add"
        panel.message = "Every Markdown file in this folder will lock."
        self.panel = panel
        panel.beginSheetModal(for: window) { [weak self] answer in
            guard let self else { return }
            self.panel = nil
            guard answer == .OK, let path = panel.url?.path else { return }
            self.change("extraFolders", self.home.settings.extraFolders + [(path as NSString).abbreviatingWithTildeInPath])
        }
    }
}

/// The popup on its own, for Pause for an hour.
@MainActor final class PausePopup: SettingsPage, NSWindowDelegate {
    private let pause: () -> Void
    private var window: NSWindow?
    private var joke: Shame?
    private var turn = Int.random(in: 0..<60)
    fileprivate override var alone: Bool { true }

    init(pause: @escaping () -> Void) { self.pause = pause }

    func prepare(_ facts: ShameFacts) {
        joke = pauseShame(facts: facts, pick: turn)
        turn += 1
    }

    func open(_ facts: ShameFacts) {
        if window == nil {
            prepare(facts)
            let w = PlainWindow(title: "Pause ReadLock", size: NSSize(width: 500, height: 430), style: [], view: make())
            w.delegate = self
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func close() { window?.close() }
    func windowWillClose(_ notification: Notification) { window = nil; web = nil; joke = nil }
    override func ready() { if let joke { call("shame", joke) } }

    override func asked(_ action: String, _ body: [String: Any]) {
        if action == "size", let height = body["height"] as? Double, let window {
            let top = window.frame.maxY
            window.setContentSize(NSSize(width: 500, height: min(max(height, 300), 700)))
            window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX, y: top))
        }
        guard joke != nil, action == "loosen" || action == "stay" else { return }
        joke = nil
        close()
        if action == "loosen" { pause() }
    }
}
