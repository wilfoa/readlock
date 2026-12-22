import AppKit
import ReadLockCore

enum Notifier {
    static func post(_ message: String) { postNotification(message) }

    @MainActor static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
