import Testing
@testable import ReadLockCore

@Suite struct ShortcutTests {
    @Test func ctrlCmdQLocksTheMac() {
        #expect(shortcut(keyCode: 12, characters: "q", modifiers: [.control, .command]) == .lockMac)
    }

    @Test func ctrlCmdQWorksWithAHebrewKeyboard() {
        // On the Hebrew layout the Q key types "/".
        #expect(shortcut(keyCode: 12, characters: "/", modifiers: [.control, .command]) == .lockMac)
    }

    @Test func ctrlCmdQWorksWhereverALayoutPutsQ() {
        #expect(shortcut(keyCode: 7, characters: "q", modifiers: [.control, .command]) == .lockMac)
    }

    @Test func ctrlOptCmdUIsTheDebugWayOut() {
        #expect(shortcut(keyCode: 32, characters: "י", modifiers: [.control, .option, .command]) == .debugUnlock)
    }

    @Test func otherKeysAreLeftAlone() {
        #expect(shortcut(keyCode: 12, characters: "q", modifiers: [.command]) == nil)
        #expect(shortcut(keyCode: 12, characters: "q", modifiers: [.control, .command, .shift]) == nil)
        #expect(shortcut(keyCode: 0, characters: "a", modifiers: [.control, .command]) == nil)
    }
}
