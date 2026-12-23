import Foundation
import Testing
@testable import ReadLockCore

@Suite struct ChangingSettingsTests {
    let s = Settings()

    @Test func aChangeIsCheckedAndKeptInRange() {
        #expect(s.changing("dailyMinutes", to: 90)?.dailyMinutes == 90)
        #expect(s.changing("dailyMinutes", to: 0)?.dailyMinutes == 5)
        #expect(s.changing("dailyMinutes", to: 9_999)?.dailyMinutes == 240)
        #expect(s.changing("quiz", to: false)?.quiz == false)
        #expect(s.changing("quizModel", to: "opus")?.quizModel == "opus")
    }

    @Test func nonsenseChangesNothing() {
        #expect(s.changing("dailyMinutes", to: "lots") == nil)
        #expect(s.changing("dailyMinutes", to: Double.nan) == nil)
        #expect(s.changing("quiz", to: "yes") == nil)
        #expect(s.changing("quizModel", to: " ") == nil)
        #expect(s.changing("password", to: 1) == nil)
        #expect(s.changing("extraFolders", to: "docs") == nil)
    }

    @Test func aValueYouTypedInTheFileOutsideTheRangeCanStay() {
        var s = Settings(); s.dailyMinutes = 600
        #expect(s.limits["dailyMinutes"] == 5...600)
        #expect(s.changing("dailyMinutes", to: 500)?.dailyMinutes == 500)
    }

    // Each of these would otherwise be saved and then silently never match.
    @Test func listsAreTidiedSoThatEveryEntryWorks() {
        #expect(s.changing("extraFolders", to: [" docs/rfcs ", "docs/rfcs", ""])?.extraFolders == ["docs/rfcs"])
        #expect(s.changing("nameEndings", to: ["plan", "Brief", "-memo.md"])?.nameEndings == ["plan", "brief", "memo"])
        #expect(s.changing("excludedFolders", to: ["Archive/"])?.excludedFolders == ["archive"])
        for folder in ["/", "~", "~/", "./"] { #expect(s.changing("extraFolders", to: [folder]) == nil) }
        #expect(s.changing("nameEndings", to: ["two words"]) == nil)
        #expect(s.changing("excludedFolders", to: ["a/b"]) == nil)
    }
}

@Suite struct SavingSettingsTests {
    let file: URL
    init() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        file = folder.appending(path: "settings.json")
    }
    func saved() throws -> NSDictionary { try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? NSDictionary) }

    @Test func onlyWhatYouChangedIsWritten() throws {
        try #require(Settings().changing("dailyMinutes", to: 90)).save("dailyMinutes", to: file)
        #expect(try saved() == ["dailyMinutes": 90])
        try Data(#"{"dailyMinutes": 90, "mine": [1], "wordsPerMinute": 200}"#.utf8).write(to: file)
        try #require(Settings.load(from: file).changing("quiz", to: false)).save("quiz", to: file)
        #expect(try saved() == ["dailyMinutes": 90, "mine": [1], "wordsPerMinute": 200, "quiz": false])
    }

    @Test func aFileWithATypoIsKeptAsideAndTheQuizStaysOff() throws {
        try Data("{oops".utf8).write(to: file)
        #expect(Settings.isBroken(file))
        try #require(Settings.load(from: file).changing("dailyMinutes", to: 90)).save("dailyMinutes", to: file)
        #expect(try saved() == ["dailyMinutes": 90, "quiz": false])
        #expect(!Settings.isBroken(file))
        let aside = try FileManager.default.contentsOfDirectory(at: file.deletingLastPathComponent(), includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("settings.json.broken") }
        #expect(try aside.map { try String(contentsOf: $0, encoding: .utf8) } == ["{oops"])
    }

    @Test func aLinkedFileStaysALink() throws {       // people keep their settings in a dotfiles folder
        let real = file.deletingLastPathComponent().appending(path: "real.json")
        try Data("{}".utf8).write(to: real)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: real)
        try #require(Settings().changing("dailyMinutes", to: 90)).save("dailyMinutes", to: file)
        #expect(try String(contentsOf: real, encoding: .utf8).contains("90"))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.path) == real.path)
    }
}

@Suite struct LooseningTests {
    let s = Settings()
    func loosening(_ key: String, _ value: Any, from s: Settings = Settings()) throws -> Loosening? { ReadLockCore.loosening(from: s, to: try #require(s.changing(key, to: value))) }

    @Test func looserIsLessReading() throws {
        #expect(try loosening("dailyMinutes", 30) == .dailyMinutes)
        #expect(try loosening("maxLockMinutes", 10) == .maxLockMinutes)
        #expect(try loosening("minutesBetweenLocks", 30) == .minutesBetweenLocks)
        #expect(try loosening("wordsPerMinute", 500) == .wordsPerMinute)
        #expect(try loosening("reviewWords", 1000) == .reviewWords)
        #expect(try loosening("roundsBeforeGivingUp", 2) == .roundsBeforeGivingUp)
        #expect(try loosening("roundsBeforeGivingUp", 6) == nil)
        #expect(try loosening("folders", ["docs/plans/"]) == .folders)
        #expect(try loosening("nameEndings", ["plan"]) == .nameEndings)
        #expect(try loosening("excludedFolders", s.excludedFolders + ["drafts"]) == .excludedFolders)
        var mine = Settings(); mine.extraFolders = ["docs/rfcs"]
        #expect(try loosening("extraFolders", [String](), from: mine) == .folders)
    }

    @Test func stricterOrNeitherIsnt() throws {
        for (key, value) in [("dailyMinutes", 90), ("maxLockMinutes", 40), ("minutesBetweenLocks", 1), ("wordsPerMinute", 150), ("reviewWords", 100), ("warningSeconds", 30), ("dailyMinutes", 60)] as [(String, Double)] {
            #expect(try loosening(key, value) == nil)
        }
        #expect(try loosening("extraFolders", ["docs/rfcs"]) == nil)
        #expect(try loosening("nameEndings", s.nameEndings + ["memo"]) == nil)
        #expect(try loosening("excludedFolders", ["tmp"]) == nil)
        #expect(try loosening("quiz", false) == nil)         // the quiz is how you get out early
        #expect(try loosening("quizModel", "opus") == nil)
    }
}

@Suite struct ShameTests {
    let looser: [(String, Any)] = [("dailyMinutes", 15), ("maxLockMinutes", 3), ("minutesBetweenLocks", 45), ("wordsPerMinute", 900), ("reviewWords", 1500), ("roundsBeforeGivingUp", 2),
                                   ("folders", ["docs/plans/"]), ("nameEndings", ["plan"]), ("excludedFolders", ["tmp", "temp", "scratch", "scratchpad", "memory", ".claude", "drafts"])]

    @Test func everyLooseningHasSeveralJokesAndSaysWhatChanges() throws {
        for (key, value) in looser {
            let new = try #require(Settings().changing(key, to: value))
            let all = (0..<12).compactMap { shame(from: Settings(), to: new, facts: ShameFacts(), pick: $0) }
            #expect(all.count == 12)
            #expect(Set(all.map(\.title)).count >= 2, "\(key)")
            for joke in all {
                #expect(!joke.title.isEmpty && !joke.body.isEmpty && !joke.stamp.isEmpty && !joke.change.isEmpty)
                #expect(joke.loosen.hasPrefix("Loosen it"))
            }
        }
    }

    @Test func theChangeIsInPlainWords() throws {
        func change(_ key: String, _ value: Any) throws -> String? { shame(from: Settings(), to: try #require(Settings().changing(key, to: value)), facts: ShameFacts(), pick: 0)?.change }
        #expect(try change("dailyMinutes", 15) == "The most you're locked in a day goes from 60 to 15 minutes.")
        #expect(try change("maxLockMinutes", 1) == "The longest lock goes from 20 minutes to 1 minute.")
        #expect(try change("roundsBeforeGivingUp", 2) == "You can give up on a quiz after 2 failed rounds instead of 3.")
        #expect(try change("nameEndings", ["spec", "plan", "design", "rfc"]) == "Files ending in “prd” won't lock any more.")
        #expect(try change("folders", ["docs/plans/"]) == "Files in docs/superpowers/specs, docs/superpowers/plans, docs/specs and .claude/plans won't always lock any more.")
    }

    @Test func aStricterChangeHasNoShame() throws {
        #expect(shame(from: Settings(), to: try #require(Settings().changing("dailyMinutes", to: 200)), facts: ShameFacts(), pick: 0) == nil)
    }

    @Test func itUsesWhatItKnowsAboutYou() throws {
        let new = try #require(Settings().changing("maxLockMinutes", to: 3))
        let long = ShameFacts(document: "billing-design.md", words: 2300)
        #expect((0..<12).contains { shame(from: Settings(), to: new, facts: long, pick: $0)!.body.contains("billing-design.md takes about 10 minutes") })
        let short = ShameFacts(document: "tiny-plan.md", words: 100)            // it fits in 3 minutes, so there's nothing to tease
        #expect(!(0..<12).contains { shame(from: Settings(), to: new, facts: short, pick: $0)!.body.contains("tiny-plan.md") })
    }

    @Test func itKeepsCount() {
        #expect(pauseShame(facts: ShameFacts(times: 0), pick: 0).record == "")
        #expect(pauseShame(facts: ShameFacts(times: 1), pick: 0).record.contains("once before"))
        #expect(pauseShame(facts: ShameFacts(times: 7), pick: 0).record.contains("7 times before"))
    }

    @Test func givingUpHasJokesOfItsOwn() {
        let all = (0..<12).map { giveUpShame(rounds: 3, pick: $0) }
        #expect(Set(all.map(\.title)).count >= 3)
        #expect(all.allSatisfy { $0.loosen == "Approve it anyway" && $0.change.contains("Claude is told") })
        #expect(all.contains { ($0.title + $0.body).contains("3 ") })
    }

    @Test func givingUpCantBeSetBelowTwoRounds() throws {
        for n in [-3, 0, 1] {
            #expect(Settings().changing("roundsBeforeGivingUp", to: n)?.roundsBeforeGivingUp == 2)
            let typed = try JSONDecoder().decode(Settings.self, from: Data("{\"roundsBeforeGivingUp\": \(n)}".utf8))      // in the file, by hand
            #expect(typed.roundsBeforeGivingUp == 2 && typed.limits["roundsBeforeGivingUp"] == 2...10)
        }
    }

    @Test func givingUpCanBeSetToNever() throws {
        let never = try #require(Settings().changing("roundsBeforeGivingUp", to: "never"))
        #expect(never.roundsBeforeGivingUp == .never && never.limits["roundsBeforeGivingUp"] == 2...10)
        #expect(never.changing("roundsBeforeGivingUp", to: 5)?.roundsBeforeGivingUp == 5)
        #expect(Settings().changing("roundsBeforeGivingUp", to: "nope") == nil && Settings().changing("dailyMinutes", to: "never") == nil)
        #expect(Settings().changing("roundsBeforeGivingUp", to: 99)?.roundsBeforeGivingUp == 10)      // too far isn't never
        for typed in ["never", "Never "] {
            #expect(try JSONDecoder().decode(Settings.self, from: Data("{\"roundsBeforeGivingUp\": \"\(typed)\"}".utf8)) == never)
        }
        #expect(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(never)) == never)
        #expect(loosening(from: Settings(), to: never) == nil && loosening(from: never, to: Settings()) == .roundsBeforeGivingUp)
        #expect(shame(from: never, to: Settings(), facts: ShameFacts(times: 0), pick: 0)?.change == "You can give up on a quiz after 3 failed rounds. Until now, you never could.")
    }

    @Test func pausingHasJokesOfItsOwn() {
        let all = (0..<12).map { pauseShame(facts: ShameFacts(minutesToday: 0), pick: $0) }
        #expect(Set(all.map(\.title)).count >= 3)
        #expect(all.allSatisfy { $0.loosen.hasPrefix("Pause it") && $0.change == "Nothing locks for an hour." })
        #expect(all.contains { $0.body.contains("What exactly are you resting from?") })
        let tired = (0..<12).map { pauseShame(facts: ShameFacts(minutesToday: 12), pick: $0) }
        #expect(tired.contains { $0.body.contains("12 minutes") })
        #expect(!tired.contains { $0.body.contains("What exactly are you resting from?") })
    }
}
