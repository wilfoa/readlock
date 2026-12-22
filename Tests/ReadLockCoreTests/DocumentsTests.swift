import Foundation
import Testing
@testable import ReadLockCore

@Suite struct SettingsTests {
    @Test func missingKeysMeanDefaults() throws {
        let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"wordsPerMinute": 100, "unknown": 1}"#.utf8))
        #expect(s.wordsPerMinute == 100)
        #expect(s.reviewWords == 300)
        #expect(s.warningSeconds == 10)
        #expect(s.dailyMinutes == 60)
        #expect(s.minutesBetweenLocks == 5)
        #expect(s.nameEndings == ["spec", "plan", "design", "rfc", "prd"])
    }

    @Test func aMissingOrBrokenFileMeansDefaults() {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        #expect(Settings.load(from: folder.appending(path: "settings.json")) == Settings())
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // With one exception: you may have turned the quiz off in there, and it sends documents to Claude.
        var broken = Settings(); broken.quiz = false
        for text in ["{oops", #"{"quiz": false, "dailyMinutes": "90"}"#] {
            try? Data(text.utf8).write(to: folder.appending(path: "settings.json"))
            #expect(Settings.load(from: folder.appending(path: "settings.json")) == broken)
        }
    }
}

@Suite struct ReviewableTests {
    let s = Settings()

    @Test(arguments: ["/r/docs/superpowers/specs/2026-a.md", "/r/docs/forms-help-design.md", "/r/PLAN.md",
                      "/r/.claude/worktrees/b/docs/a-design.md", "/r/notes/api_rfc.MD", "/r/a.prd.md"])
    func reviewable(_ path: String) { #expect(isReviewable(path, settings: s)) }

    @Test(arguments: ["/r/docs/superpowers/plans/a.txt", "/r/floorplan.md", "/private/tmp/x/a-plan.md", "/tmp/a-plan.md",
                      "/r/memory/a-plan.md", "/r/.claude/a-plan.md", "/private/var/folders/xy/T/a-plan.md",
                      "/r/scratchpad/a-plan.md", "/r/notes.md", "/r/.claude/worktrees/b/memory/a-plan.md"])
    func notReviewable(_ path: String) { #expect(!isReviewable(path, settings: s)) }

    @Test func endingsAndFoldersAreSettings() throws {
        let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"nameEndings": ["brief"], "excludedFolders": []}"#.utf8))
        #expect(isReviewable("/r/x-brief.md", settings: s))
        #expect(!isReviewable("/r/x-plan.md", settings: s))
        #expect(isReviewable("/r/memory/x-brief.md", settings: s))
    }
}

@Suite struct ReadingTimeTests {
    @Test func usesTheWordCountAt230WordsAMinute() { #expect(readingTime(words: 2300, estimate: nil) == 600) }
    @Test func notUnderHalf() { #expect(readingTime(words: 2300, estimate: 100) == 300) }
    @Test func notOverOneAndAHalfTimes() { #expect(readingTime(words: 2300, estimate: 2000) == 900) }
    @Test func keepsAnEstimateInRange() { #expect(readingTime(words: 2300, estimate: 700) == 700) }
}
