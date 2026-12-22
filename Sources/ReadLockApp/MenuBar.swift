import AppKit

/// The menu bar item: what ReadLock is doing, how much of today's limit is used, Pause, Open settings and Quit.
@MainActor final class MenuBar: NSObject {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let state = NSMenuItem(title: "Ready", action: nil, keyEquivalent: "")
    let today = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let pause = NSMenuItem(title: "Pause for an hour", action: #selector(pauseClicked), keyEquivalent: "")
    let settings = NSMenuItem(title: "Open settings", action: #selector(settingsClicked), keyEquivalent: "")
    let quit = NSMenuItem(title: "Quit ReadLock", action: #selector(quitClicked), keyEquivalent: "")
    var onPauseClicked: () -> Void = {}, onSettings: () -> Void = {}, onQuit: () -> Void = {}
    private var shown: (String, String, Bool, Bool)?

    override init() {
        super.init()
        item.button?.image = NSImage(systemSymbolName: "book.closed", accessibilityDescription: "ReadLock")
        let menu = NSMenu()
        menu.autoenablesItems = false
        state.isEnabled = false; today.isEnabled = false
        for i in [pause, settings, quit] { i.target = self }
        [state, today, .separator(), pause, settings, .separator(), quit].forEach(menu.addItem)
        item.menu = menu
    }

    /// Called every second, so it only touches the menu when something changed.
    func show(state text: String, today used: String, locked: Bool, paused: Bool) {
        if let shown, shown == (text, used, locked, paused) { return }
        shown = (text, used, locked, paused)
        state.title = text
        today.title = used
        pause.title = paused ? "Resume" : "Pause for an hour"
        pause.isEnabled = !locked
        quit.isEnabled = !locked
    }

    @objc func pauseClicked() { onPauseClicked() }
    @objc func settingsClicked() { onSettings() }
    @objc func quitClicked() { onQuit() }
}
