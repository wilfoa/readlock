import AppKit
import ReadLockCore

enum Notifier {
    static func post(_ message: String) { postNotification(message) }

    @MainActor static func copy(_ text: String) {
        #if DEBUG
        if ProcessInfo.processInfo.environment["READLOCK_NOTIFY_LOG"] != nil { return post(text) }     // tests leave your clipboard alone
        #endif
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
