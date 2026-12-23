import AppKit

/// The menu bar item: what ReadLock is doing, how much of today's limit is used, Pause, Open settings and Quit.
@MainActor final class MenuBar: NSObject {
    var item: NSStatusItem?
    let state = NSMenuItem(title: "Ready", action: nil, keyEquivalent: "")
    let today = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let pause = NSMenuItem(title: "Pause for an hour", action: #selector(pauseClicked), keyEquivalent: "")
    let settings = NSMenuItem(title: "Settings…", action: #selector(settingsClicked), keyEquivalent: "")
    let quit = NSMenuItem(title: "Quit ReadLock", action: #selector(quitClicked), keyEquivalent: "")
    var onPauseClicked: () -> Void = {}, onSettings: () -> Void = {}, onQuit: () -> Void = {}
    private var shown: (String, String, Bool, Bool)?

    override init() {
        super.init()
        let menu = NSMenu()
        menu.autoenablesItems = false
        state.isEnabled = false; today.isEnabled = false
        for i in [pause, settings, quit] { i.target = self }
        [state, today, .separator(), pause, settings, .separator(), quit].forEach(menu.addItem)
        #if DEBUG
        // Tests run several copies at once, and a click meant for the real ReadLock could pause one of them.
        // Don't hide the icon instead: macOS would remember that for the real one too.
        if ProcessInfo.processInfo.environment["READLOCK_NOTIFY_LOG"] != nil { return }
        #endif
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "book.closed", accessibilityDescription: "ReadLock")
        item.menu = menu
        self.item = item
    }

    /// Called every second, so it only touches the menu when something changed.
    func show(state text: String, today used: String, locked: Bool, paused: Bool) {
        if let shown, shown == (text, used, locked, paused) { return }
        shown = (text, used, locked, paused)
        state.title = text
        today.title = used
        pause.title = paused ? "Resume" : "Pause for an hour"
        pause.isEnabled = !locked
        settings.isEnabled = !locked
        quit.isEnabled = !locked
    }

    @objc func pauseClicked() { onPauseClicked() }
    @objc func settingsClicked() { onSettings() }
    @objc func quitClicked() { onQuit() }
}

/// Cmd-V, Cmd-C and the like only work if a menu has them, even in an app that never shows one. The note to Claude needs them.
/// Not titled "Edit", because macOS adds dictation and emoji to a menu with that name.
@MainActor func editingMenu() -> NSMenu {
    let editing = NSMenu(title: "Editing")
    editing.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
    editing.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
    editing.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    editing.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    editing.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    editing.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    let bar = NSMenu()
    bar.addItem(withTitle: "Editing", action: nil, keyEquivalent: "").submenu = editing
    return bar
}
