import Foundation
import Testing
@testable import ReadLockCore

let quizDoc = "# Exports\n\nWhen an export fails, the job is put back at the end of the queue and tried again the next morning.\n\nReports are never faxed."

func question(_ text: String = "An export breaks at noon. When does it run next?", right: Int = 1, options: [String] = ["Straight away", "The following day", "Once you ask", "Never again"],
              quotes: [String] = ["put back at the end of the queue"], guess: Double = 0.2) -> Question {
    Question(text: text, options: options, right: right, why: "It waits.", mistakes: ["a", "", "c", "d"], quotes: quotes, guess: guess)
}
func point(_ name: String, guess: Double = 0.2) -> QuizPoint {
    QuizPoint(point: name, questions: [question("\(name) one", quotes: ["about \(name)"], guess: guess), question("\(name) two", quotes: ["about \(name)"], guess: guess)])
}

@Suite struct QuestionTests {
    @Test func aSoundQuestionHasNoProblems() { #expect(questionProblems(question(), in: quizDoc) == []) }

    @Test func badShapesAreRefused() {
        #expect(!questionProblems(question(options: ["a", "b"]), in: quizDoc).isEmpty)
        #expect(!questionProblems(question(right: 4), in: quizDoc).isEmpty)
        #expect(!questionProblems(question(options: ["Same", "Same", "c", "d"]), in: quizDoc).isEmpty)
    }

    @Test func copyingTheDocumentIsRefused() {
        let copied = question(options: ["Straight away", "At the end of the queue and tried again", "Once you ask", "Never"])
        #expect(!questionProblems(copied, in: quizDoc).isEmpty)
    }

    @Test func quotesMustBeInTheDocumentWhateverTheSpacing() {
        #expect(questionProblems(question(quotes: ["put back at\n the end of the queue"]), in: quizDoc) == [])
        #expect(!questionProblems(question(quotes: ["reports are faxed daily"]), in: quizDoc).isEmpty)
        #expect(!questionProblems(question(quotes: []), in: quizDoc).isEmpty)
    }

    @Test func anOptionWithAReasonIsRefused() {
        #expect(!questionProblems(question(options: ["Now", "Tomorrow, because it queues", "On request", "Never"]), in: quizDoc).isEmpty)
    }

    @Test func longerDocumentsGetMorePoints() {
        #expect([100, 300, 1500, 4000].map(pointCount(words:)) == [3, 4, 5, 6])
    }

    @Test func theHardestToGuessAreChosen() {
        let chosen = choosePoints([point("easy", guess: 0.9), point("hard", guess: 0.1), point("mid", guess: 0.4)], want: 2)
        #expect(chosen.map(\.point) == ["hard", "mid"])
        let single = QuizPoint(point: "single", questions: [question("s", quotes: ["about s"], guess: 0.4)])
        #expect(choosePoints([single, point("mid", guess: 0.35)], want: 1).map(\.point) == ["mid"])       // having one question doesn't make it harder
    }

    @Test func pointsThatRestOnTheSamePassageArentAskedTogether() {
        func on(_ name: String, _ quotes: [String], _ guess: Double) -> QuizPoint {
            QuizPoint(point: name, questions: [question("\(name) one", quotes: quotes, guess: guess), question("\(name) two", quotes: quotes, guess: guess)])
        }
        let limit = on("limit", ["At most 60 minutes a day, then only a notification."], 0.1)
        let same = on("limit again", ["at most 60 minutes a day"], 0.2)
        let other = on("fax", ["Reports are never faxed."], 0.8)
        #expect(choosePoints([limit, same, other], want: 2).map(\.point) == ["limit", "fax"])
        let more = on("mail", ["Mail goes out at noon."], 0.9)
        #expect(choosePoints([limit, same, other, more], want: 4).map(\.point) == ["limit", "fax", "mail"])     // one fewer beats one given away
        #expect(choosePoints([limit, same, other], want: 3).map(\.point) == ["limit", "fax", "limit again"])    // but fewer than three are too easy to guess
    }
}

@Suite struct QuizTests {
    func ready(_ names: String...) -> Quiz { var q = Quiz(); q.add(names.map { point($0) }); return q }

    @Test func writesFirstThenAsksOnlyWhenYouStart() {
        var q = Quiz()
        q.start(); q.start(); #expect(q.phase == .writing)
        q.add([point("a")]); #expect(q.phase == .ready)
        q.start(); #expect(q.phase == .asking); #expect(q.set.map(\.text) == ["a one"])
    }

    @Test func allRightPasses() {
        var q = ready("a", "b"); q.start(); q.submit([1, 1])
        #expect(q.phase == .passed)
    }

    @Test func aMissIsReviewedThenOnlyThatPointIsAskedAgainWithANewQuestion() {
        var q = ready("a", "b"); q.start(); q.submit([1, 0])
        #expect(q.phase == .review)
        #expect(q.missed == [Miss(question: point("b").questions[0], picked: 0)])
        q.next(); #expect(q.phase == .asking); #expect(q.set.map(\.text) == ["b two"])
        q.submit([1]); #expect(q.phase == .passed)
    }

    @Test func aSecondMissNeedsFreshQuestions() {
        var q = ready("a"); q.start(); q.submit([0]); q.next(); q.submit([0])
        #expect(q.phase == .review)
        #expect(q.needsFresh.map(\.point) == ["a"])
        q.next(); #expect(q.phase == .writing)                 // until they arrive
        var more = point("a"); more.questions = [question("a one"), question("a three")]
        q.add([more])
        #expect(q.phase == .ready); q.start()
        #expect(q.set.map(\.text) == ["a three"])              // never one you've seen
        q.submit([1]); #expect(q.phase == .passed)
    }

    @Test func freshQuestionsThatArriveDuringTheReviewWait() {
        var q = ready("a"); q.start(); q.submit([0]); q.next(); q.submit([0])
        q.add([QuizPoint(point: "a", questions: [question("a three")])])
        #expect(q.phase == .review)
        q.next(); #expect(q.phase == .asking); #expect(q.set.map(\.text) == ["a three"])
    }

    @Test func pointsWithTheSameNameEachGetTheirOwnFreshQuestions() {
        func named(_ text: String) -> QuizPoint { QuizPoint(point: "same", questions: [question("\(text) one"), question("\(text) two")]) }
        var q = Quiz(); q.add([named("a"), named("b")])
        q.start(); q.submit([0, 0]); q.next(); q.submit([0, 0]); q.next()
        #expect(q.needsFresh.count == 2)
        q.add([QuizPoint(point: "same", questions: [question("c")]), QuizPoint(point: "same", questions: [question("d")])])
        #expect(q.phase == .ready)
        q.start(); #expect(q.set.map(\.text) == ["c", "d"])
    }

    @Test func aPointWithNothingNewToAskEndsTheQuiz() {
        var q = ready("a"); q.start(); q.submit([0]); q.next(); q.submit([0]); q.next()
        q.add([]); #expect(q.phase == .unavailable)
    }

    @Test func givingUpIsOfferedAfterEnoughFailedRounds() {
        var q = ready("a", "b"); q.start()
        #expect(!q.isFailing)
        q.submit([0, 1])
        #expect(q.failedRounds == 1 && q.isFailing && !q.canGiveUp(after: 2))
        q.next(); q.submit([9])                                 // not an answer, so not a round
        #expect(q.failedRounds == 1)
        q.submit([0])
        #expect(q.canGiveUp(after: 2))
        q.next()
        #expect(q.phase == .writing && q.canGiveUp(after: 2))   // still there while new questions are written
        q.fail()
        #expect(q.phase == .unavailable && q.canGiveUp(after: 2))
    }

    @Test func neverMeansYouKeepAtItUntilYouPass() {
        var q = ready("a"); q.start(); q.submit([0]); q.next(); q.submit([0])
        for n in 3...30 {
            q.add([QuizPoint(point: "a", questions: [question("a \(n)")])])
            q.next(); q.submit([0])
        }
        #expect(q.failedRounds == 30 && q.isFailing && !q.canGiveUp(after: .never))
    }

    @Test func givingUpTakesAtLeastOneRetryAndEndsWhenYouPass() {
        var q = ready("a", "b"); q.start(); q.submit([0, 0])
        #expect([-1, 0, 1].allSatisfy { !q.canGiveUp(after: $0) })
        q.next(); q.submit([1, 0])
        #expect([-1, 0, 1, 2].allSatisfy { q.canGiveUp(after: $0) })
        q.add([QuizPoint(point: "b", questions: [question("b three")])])
        q.next(); q.submit([1])
        #expect(q.phase == .passed && !q.isFailing && !q.canGiveUp(after: 2))
    }

    @Test func madeUpAnswersChangeNothing() {
        var q = ready("a", "b")
        q.submit([1, 1]); #expect(q.phase == .ready)
        q.start()
        for bad in [[], [1], [1, 1, 1], [1, 4], [1, -1]] { q.submit(bad); #expect(q.phase == .asking) }
        q.next(); #expect(q.phase == .asking)
    }

    @Test func noQuestionsMeansNoQuiz() {
        var q = Quiz(); q.add([]); #expect(q.phase == .unavailable)
        q = Quiz(); q.fail(); #expect(q.phase == .unavailable); q.start(); #expect(q.phase == .unavailable)
    }
}

/// Stands in for Claude: answers each kind of call from a closure.
struct WriterTests {
    let reading = Reading(path: "/r/x-design.md", text: quizDoc, changed: nil)

    static func batch(_ questions: [[String: Any]]) -> Data {
        try! JSONSerialization.data(withJSONObject: ["points": [["point": "p", "first": questions[0], "second": questions[1]]]])
    }
    static func raw(_ text: String, quote: String = "put back at the end of the queue") -> [String: Any] {
        ["text": text, "options": ["Now", "The following day", "On request", "Never"], "right": 1, "why": "w", "mistakes": ["a", "", "c", "d"], "quotes": [quote]]
    }
    /// The right option's place after shuffling, read from the prompt.
    static func rights(_ prompt: String) -> [Int] {
        prompt.split(separator: "\n").compactMap { l in l.hasSuffix(". The following day") ? Int(l.trimmingCharacters(in: .whitespaces).prefix(1)) : nil }
    }
    static func answer(_ kind: AskKind, _ prompt: String) -> Data {
        switch kind {
        case .write: return batch([raw("one \(prompt.hashValue)"), raw("two \(prompt.hashValue)")])
        case .read: return try! JSONSerialization.data(withJSONObject: ["answers": rights(prompt).map { ["choice": $0, "problem": ""] }])
        case .guess: return try! JSONSerialization.data(withJSONObject: ["percent": [25, 25, 25, 25]])
        }
    }

    @Test func writesCheckedPoints() async throws {
        let points = try await QuizWriter(template: "{{COUNT}} {{KINDS}}", ask: { k, p, _ in Self.answer(k, p) }).write([reading])
        #expect(points.count == 3)                              // a short document wants three of the five
        #expect(points.allSatisfy { $0.questions.count == 2 && $0.questions.allSatisfy { $0.options[$0.right] == "The following day" && $0.guess == 0.25 } })
    }

    @Test func someFailingCallsStillGiveAQuizAndAllFailingDoesnt() async throws {
        struct Down: Error {}
        let some = QuizWriter(template: "{{KINDS}}", ask: { k, p, _ in if k == .write, p.contains("purpose") { throw Down() }; return Self.answer(k, p) })
        #expect(try await some.write([reading]).count == 3)
        await #expect(throws: (any Error).self) { try await QuizWriter(template: "", ask: { _, _, _ in throw Down() }).write([reading]) }
    }

    @Test func fewerThanThreePointsIsNoQuiz() async throws {
        struct Down: Error {}
        let one = QuizWriter(template: "{{KINDS}}", ask: { k, p, _ in
            if k == .write { guard p.contains("purpose") else { throw Down() }; return Self.batch([Self.raw("a"), Self.raw("b")]) }
            return Self.answer(k, p) })
        await #expect(throws: NoQuestions.self) { try await one.write([reading]) }
    }

    @Test func aFailedGuessDoesntLoseTheQuestions() async throws {
        struct Down: Error {}
        let w = QuizWriter(template: "{{KINDS}}", ask: { k, p, _ in if k == .guess { throw Down() }; return Self.answer(k, p) })
        #expect(try await w.write([reading]).count == 3)
        #expect(try await w.fresh([reading], points: [point("the queue")]).count == 1)
    }

    @Test func onlyQuestionsThatCanBeUsedAreChecked() async throws {
        let seen = Seen2()
        let w = QuizWriter(template: "{{KINDS}}", ask: { k, p, _ in
            if k == .guess { await seen.add(p) }
            if k == .write, p.contains("purpose") { return Self.batch([Self.raw("x", quote: "not there at all"), Self.raw("y")]) }
            return Self.answer(k, p) })
        _ = try await w.write([reading]); #expect(await seen.all.count == 18)                   // all but the one with a made-up quote
        _ = try await w.fresh([reading], points: [point("the queue")]); #expect(await seen.all.count == 18)      // fresh ones aren't ranked
    }

    @Test func aPointIsKeptWithOneGoodQuestion() async throws {
        let w = QuizWriter(template: "{{KINDS}}", ask: { k, p, _ in k == .write ? Self.batch([Self.raw("x \(p.hashValue)", quote: "not there at all"), Self.raw("y \(p.hashValue)")]) : Self.answer(k, p) })
        let points = try await w.write([reading])
        #expect(points.count == 3 && points.allSatisfy { $0.questions.count == 1 })
    }

    @Test func oneReaderChecksTheWholeQuizAndIsAskedAgainIfThatFails() async throws {
        struct Down: Error {}
        let seen = Seen2()
        let w = QuizWriter(template: "{{KINDS}}", ask: { k, p, _ in
            if k == .read { await seen.add(p); if await seen.all.count == 1 { throw Down() } }
            return Self.answer(k, p) })
        #expect(try await w.write([reading]).count == 3)
        #expect(await seen.all.count == 2)
    }

    @Test func freshQuestionsAreWrittenOnceMoreIfNoneCanBeUsed() async throws {
        let seen = Seen2()
        let w = QuizWriter(template: "{{KINDS}}", ask: { k, p, _ in
            if k == .write { await seen.add(p); if await seen.all.count == 1 { return Self.batch([Self.raw("x", quote: "not there at all"), Self.raw("y", quote: "nor is this")]) } }
            return Self.answer(k, p) })
        #expect(try await w.fresh([reading], points: [point("the queue")]).map(\.point) == ["the queue"])
        #expect(await seen.all.count == 2)
    }

    @Test func unsoundQuestionsAreDropped() async throws {
        let wrongReader = QuizWriter(template: "{{KINDS}}", ask: { k, p, _ in
            k == .read ? try JSONSerialization.data(withJSONObject: ["answers": Self.rights(p).map { ["choice": ($0 + 1) % 4, "problem": ""] }]) : Self.answer(k, p) })
        await #expect(throws: (any Error).self) { try await wrongReader.write([reading]) }
        let badQuote = QuizWriter(template: "{{KINDS}}", ask: { k, p, _ in k == .write ? Self.batch([Self.raw("x", quote: "not there at all"), Self.raw("y", quote: "nor is this")]) : Self.answer(k, p) })
        await #expect(throws: (any Error).self) { try await badQuote.write([reading]) }
    }

    @Test func aReviewOfChangesNamesOnlyTheChangedPassages() async throws {
        let seen = Seen2()
        let id = passages(in: quizDoc).first { $0.text.contains("faxed") }!.id
        _ = try? await QuizWriter(template: "{{KINDS}}", ask: { k, p, _ in if k == .write { await seen.add(p) }; return Self.answer(k, p) })
            .write([Reading(path: "/r/x-design.md", text: quizDoc, changed: [id])])
        let prompt = await seen.all.first ?? ""
        let changed = prompt.components(separatedBy: "<changed>").last?.components(separatedBy: "</changed>").first ?? ""
        #expect(changed.contains("Reports are never faxed.") && !changed.contains("queue"))
    }

    @Test func freshQuestionsAreAboutTheMissedPointsAndKeepTheirNames() async throws {
        let seen = Seen2()
        let fresh = try await QuizWriter(template: "{{KINDS}}", ask: { k, p, _ in if k == .write { await seen.add(p) }; return Self.answer(k, p) }).fresh([reading], points: [point("the queue")])
        #expect(fresh.map(\.point) == ["the queue"])
        #expect(await seen.all.count == 1)
        #expect(await seen.all[0].contains("the queue"))
        #expect(await seen.all[0].contains("the queue one"))    // told what was already asked
    }
}
actor Seen2 { var all: [String] = []; func add(_ s: String) { all.append(s) } }

@Suite struct ChangesVerdictTests {
    @Test func aVerdictSurvivesTheSocket() throws {
        for v in [Verdict.none, .approved, .changes("Use \"UTC\"\nnot local time")] {
            let r = Response(id: UUID(), verdict: v)
            #expect(try JSONDecoder().decode(Response.self, from: JSONEncoder().encode(r)) == r)
        }
        let old = #"{"id":"49BF9D30-3F3E-4CFA-B22C-CBB9CDB09513","verdict":"approved"}"#
        #expect(try JSONDecoder().decode(Response.self, from: Data(old.utf8)).verdict == .approved)
    }

    @Test func aVerdictNamesOnlyWhatTheLockShowed() throws {
        let r = Response(id: UUID(), verdict: .approved, documents: ["/r/y.md"])
        #expect(try JSONDecoder().decode(Response.self, from: JSONEncoder().encode(r)) == r)
        var c = Coordinator(settings: Settings()); let t = Date(timeIntervalSince1970: 1_800_000_000)
        let request = Request(session: "s", event: "Stop", documents: ["/r/x.md", "/r/y.md"])
        guard case .warn(let job)? = c.handle(.request(request), at: t).first else { Issue.record("no warning"); return }
        _ = c.handle(.tick, at: t.addingTimeInterval(11))
        var alone = c; _ = alone.handle(.disconnected(request.id), at: t.addingTimeInterval(12))
        #expect(c.handle(.finished(job, .approved, shown: ["/r/y.md"]), at: t.addingTimeInterval(60)) == [.reply(request.id, .approved, shown: ["/r/y.md"])])
        #expect(alone.handle(.finished(job, .approved, shown: ["/r/y.md"]), at: t.addingTimeInterval(60)) == [.copy(verdictMessage(.approved, ["/r/y.md"])!)])
    }

    @Test func theLongestNoteFitsInWhatClaudeCodePassesOn() throws {
        let documents = (1...10).map { "/Users/someone/Development/a-project/docs/superpowers/specs/2026-12-22-part-\($0)-design.md" }
        #expect(try #require(verdictMessage(.changes(String(repeating: "x", count: longestNote)), documents)).count <= 10_000)
    }

    @Test func claudeIsToldWhatToChange() throws {
        let stop = try #require(hookOutput(event: "Stop", verdict: .changes("Use UTC"), documents: ["/r/x-design.md"]))
        #expect(stop.contains("Use UTC") && stop.contains("\"block\"") && stop.contains("/r/x-design.md") && !stop.contains("approved."))
        #expect(try #require(hookOutput(event: "PreToolUse", verdict: .changes("Use UTC"), documents: ["/r/x-design.md"])).contains("additionalContext"))
    }

    @Test func claudeIsToldWhenYouApprovedWithoutUnderstanding() throws {
        #expect(Verdict(name: "blind") == .blind && Verdict.blind.name == "blind" && Verdict.blind.outcome == .approved)
        let response = Response(id: UUID(), verdict: .blind)
        #expect(try JSONDecoder().decode(Response.self, from: JSONEncoder().encode(response)) == response)
        let told = try #require(verdictMessage(.blind, ["/r/a-plan.md"]))
        #expect(told.contains("approved") && told.contains("don't know what they're approving") && told.contains("what could go wrong"))
        #expect(try #require(hookOutput(event: "Stop", verdict: .blind, documents: ["/r/a-plan.md"])).contains("block"))
    }

    @Test func aRevisionAfterChangesAlwaysLocks() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString); defer { try? FileManager.default.removeItem(at: folder) }
        let h = History(folder: folder)
        h.record(path: "/r/x.md", text: "One line here.\n\nAnother line.", outcome: .changes)
        #expect(h.review(for: "/r/x.md", text: "One line here.\n\nAnother new line.") == .changes(passages: [1]))
        #expect(h.review(for: "/r/x.md", text: "One line here.\n\nAnother line.") == .none)
        #expect(h.review(for: "/r/x.md", text: "One line here.") == .full)                      // only removed something
        #expect(h.review(for: "/r/x.md", text: "Another line.\n\nOne line here.") == .full)     // only moved something
        h.record(path: "/r/x.md", text: "# Old name\n\nOne line here.", outcome: .changes)
        #expect(h.review(for: "/r/x.md", text: "# New name\n\nOne line here.") != .none)
    }

    @Test func aNoteNobodyWaitsForGoesToTheClipboard() {
        var c = Coordinator(settings: Settings()); let t = Date(timeIntervalSince1970: 1_800_000_000)
        let r = Request(session: "s", event: "Stop", documents: ["/r/x.md"])
        guard case .warn(let job)? = c.handle(.request(r), at: t).first else { Issue.record("no warning"); return }
        _ = c.handle(.tick, at: t.addingTimeInterval(11)); _ = c.handle(.disconnected(r.id), at: t.addingTimeInterval(12))
        let actions = c.handle(.finished(job, .changes("Use UTC")), at: t.addingTimeInterval(60))
        #expect(actions.contains { if case .copy(let s) = $0 { s.contains("Use UTC") } else { false } })
    }

    @Test func nothingIsWrittenBeforeYouAsk() {
        var q = Quiz()
        #expect(q.phase == .idle)
        q.start(); #expect(q.phase == .writing)
        q.fail(); #expect(q.phase == .unavailable)
        var never = Quiz(); never.fail()        // no claude to ask
        #expect(never.phase == .unavailable)
    }

    @Test func theQuizCanBeTurnedOff() throws {
        #expect(Settings().quiz && Settings().quizModel == "haiku")
        #expect(try JSONDecoder().decode(Settings.self, from: Data(#"{"quiz": false}"#.utf8)).quiz == false)
    }
}
