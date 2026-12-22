import Foundation
import Testing
@testable import ReadLockCore

@Suite struct RestartTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let boot = 1_799_990_000

    @Test func noMarkerMeansTheLockWasCutShort() {
        #expect(afterRelaunch(nil, boot: boot, now: now) == .skipped)
    }

    @Test func aRestartThatHappenedCountsAsSkipped() {
        let marker = RestartMarker(boot: boot - 500, at: now.addingTimeInterval(-90))
        #expect(afterRelaunch(marker, boot: boot, now: now) == .skipped)
    }

    @Test func aCancelledRestartLocksAgainAMinuteAfterTheClick() {
        let marker = RestartMarker(boot: boot, at: now.addingTimeInterval(-15))
        #expect(afterRelaunch(marker, boot: boot, now: now) == .lockAgain(in: 45))
        let late = RestartMarker(boot: boot, at: now.addingTimeInterval(-200))
        #expect(afterRelaunch(late, boot: boot, now: now) == .lockAgain(in: 0))
    }

    @Test func anOldMarkerIsIgnored() {
        let marker = RestartMarker(boot: boot, at: now.addingTimeInterval(-3 * 3600))
        #expect(afterRelaunch(marker, boot: boot, now: now) == .skipped)
    }
}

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
