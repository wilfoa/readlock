import Foundation
import Testing
@testable import ReadLockCore

@Suite struct PauseTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func home() throws -> Home {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return Home(environment: ["READLOCK_HOME": folder.path])
    }

    @Test func aPauseSurvivesARestartUntilItEnds() throws {
        let home = try home(); defer { try? FileManager.default.removeItem(at: home.folder) }
        #expect(home.pausedUntil(at: now) == nil)
        home.savePause(until: now.addingTimeInterval(3600))
        #expect(home.pausedUntil(at: now) == now.addingTimeInterval(3600))
        #expect(home.pausedUntil(at: now.addingTimeInterval(3599)) != nil)
        #expect(home.pausedUntil(at: now.addingTimeInterval(3600)) == nil)
        home.savePause(until: nil)
        #expect(home.pausedUntil(at: now) == nil && !FileManager.default.fileExists(atPath: home.pausedFile.path))
    }

    @Test func aPauseIsNeverLongerThanAnHour() throws {
        let home = try home(); defer { try? FileManager.default.removeItem(at: home.folder) }
        home.savePause(until: now.addingTimeInterval(3700))         // the clock was set back, or someone edited the file
        #expect(home.pausedUntil(at: now) == nil)
        try Data("{oops".utf8).write(to: home.pausedFile)
        #expect(home.pausedUntil(at: now) == nil)
    }
}
