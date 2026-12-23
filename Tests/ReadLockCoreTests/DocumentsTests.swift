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
        #expect(s.maxLockMinutes == 20)
        #expect(s.roundsBeforeGivingUp == 3)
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

    @Test(arguments: ["/r/docs/superpowers/specs/2026-a.md", "/r/docs/billing-design.md", "/r/PLAN.md",
                      "/r/.claude/worktrees/b/docs/a-design.md", "/r/notes/api_rfc.MD", "/r/a.prd.md",
                      "/r/docs/plans/2026-a.md", "/r/docs/specs/2026-a.md", "/Users/a/.claude/plans/1-drafts/plan-for-review.md"])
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

    @Test func extraFoldersAddToTheUsualOnes() throws {
        let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"extraFolders": ["docs/rfcs/"]}"#.utf8))
        #expect(isReviewable("/r/docs/rfcs/a.md", settings: s))
        #expect(isReviewable("/r/docs/plans/a.md", settings: s))
        #expect(!isReviewable("/r/docs/rfcs/a.txt", settings: s))
        #expect(!isReviewable("/r/docs/other/a.md", settings: s))
    }

    // People type folders in different ways, and a near miss would silently never lock.
    @Test(arguments: ["work/notes", "work/notes/", "./work/notes", "/Users/a/work/notes", "/Users/a/work/notes/", "~/work/notes", " work/notes "])
    func aFolderCanBeWrittenInAnyUsualWay(_ folder: String) {
        #expect(isInside("/Users/a/work/notes/deep/x.md", folder: folder, home: "/Users/a"))
        #expect(!isInside("/Users/a/work/notes-old/x.md", folder: folder, home: "/Users/a"))
        #expect(!isInside("/Users/a/homework/notes/x.md", folder: folder, home: "/Users/a"))
    }

    @Test func aFullPathOnlyMatchesFromTheStart() {
        #expect(!isInside("/backup/Users/a/notes/x.md", folder: "/Users/a/notes", home: "/Users/a"))
        #expect(!isInside("/Users/b/notes/x.md", folder: "~/notes", home: "/Users/a"))
    }

    @Test(arguments: ["", " ", "/", "./", "~", "~/"])
    func aFolderThatWouldMatchEverythingMatchesNothing(_ folder: String) {
        #expect(!isInside("/Users/a/x.md", folder: folder, home: "/Users/a"))
    }
}

@Suite struct WhyThisLongTests {
    @Test func theWholeReadingTime() {
        #expect(whyThisLong(words: 2300, seconds: 600, settings: Settings()) == "That's how long 2,300 words take at a normal reading pace.")
    }
    @Test func cutShortByTheLongestLock() throws {
        #expect(whyThisLong(words: 23_000, seconds: 1200, settings: Settings()) == "23,000 words take about 1 hour, 40 minutes at a normal reading pace. This lock is shorter: ReadLock keeps you for at most 20 minutes at a time.")
        let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"maxLockMinutes": 1}"#.utf8))
        #expect(whyThisLong(words: 2300, seconds: 60, settings: s).hasSuffix("at most 1 minute at a time."))
    }
    @Test func cutShortByTheDaysMinutes() {
        #expect(whyThisLong(words: 23_000, seconds: 700, settings: Settings()).hasSuffix("This lock is shorter: ReadLock keeps you for at most 60 minutes a day."))
    }
}

@Suite struct ReadingTimeTests {
    @Test func usesTheWordCountAt230WordsAMinute() { #expect(readingTime(words: 2300, estimate: nil) == 600) }
    @Test func notUnderHalf() { #expect(readingTime(words: 2300, estimate: 100) == 300) }
    @Test func notOverOneAndAHalfTimes() { #expect(readingTime(words: 2300, estimate: 2000) == 900) }
    @Test func keepsAnEstimateInRange() { #expect(readingTime(words: 2300, estimate: 700) == 700) }
}
