import Foundation

/// write: makes questions. read: answers them with the document. guess: answers one without it.
public enum AskKind: Sendable { case write, read, guess }

public struct NoQuestions: Error { public let why: String; public init(why: String) { self.why = why } }

/// Has Claude write the quiz, then keeps the questions a second Claude with the document gets right,
/// and among those the ones a third, without it, is least able to guess.
public struct QuizWriter: Sendable {
    /// Asks Claude and returns its structured output: kind, prompt, JSON schema.
    public typealias Ask = @Sendable (AskKind, String, String) async throws -> Data
    let template: String
    let ask: Ask
    let note: @Sendable (String) -> Void

    /// `note` gets progress for the log: counts and reasons, never the questions.
    public init(template: String, ask: @escaping Ask, note: @escaping @Sendable (String) -> Void = { _ in }) {
        self.template = template; self.ask = ask; self.note = note
    }

    static let kinds = [
        "purpose: what problem this really solves, what would still be broken without it, or why it's done this way and not the obvious way",
        "trade-off: what was given up, and who or what pays for it",
        "boundary: what this deliberately leaves alone, or a case where it behaves differently than you'd assume",
        "mechanism: how the parts work together, what causes what, in what order and why that order",
        "consequence: what a person sees or what breaks in a concrete situation, including failures",
    ]

    struct Raw: Decodable { let text: String, options: [String], right: Int, why: String, mistakes: [String], quotes: [String] }
    struct RawPoint: Decodable { let point: String, first: Raw, second: Raw }
    struct Batch: Decodable { let points: [RawPoint] }
    struct Answers: Decodable { struct Answer: Decodable { let choice: Int, problem: String }; let answers: [Answer] }
    struct Odds: Decodable { let percent: [Double] }

    public func write(_ readings: [Reading]) async throws -> [QuizPoint] {
        let written = await withTaskGroup(of: [QuizPoint].self) { group in
            // One point a call: asked for two, Claude writes them one after the other, and you wait twice as long.
            for kind in Self.kinds {
                for which in ["Of these, take the one that matters most.", "Of these, leave out the one that matters most, which someone else is writing about, and take the next."] {
                    group.addTask {
                        do { return try await self.batch(readings, count: 1, kinds: "- " + kind + "\n" + which) }
                        catch { self.note("\(kind.prefix { $0 != ":" }): \(reason(error))"); return [] }
                    }
                }
            }
            return await group.reduce(into: []) { $0 += $1 }
        }
        note("\(written.count) points written")
        let sound = try await check(written, readings, rate: true)
        note("\(sound.count) of \(written.count) points can be used")
        try Task.checkCancellation()
        guard sound.count >= 3 else { throw NoQuestions(why: "too few usable questions") }    // fewer could be passed by clicking around
        return choosePoints(sound, want: pointCount(words: readings.words))
    }

    /// New questions on the same points, for someone who missed both of theirs.
    public func fresh(_ readings: [Reading], points: [QuizPoint]) async throws -> [QuizPoint] {
        let asked = points.flatMap(\.questions).map { "- " + $0.text }.joined(separator: "\n")
        var ready: [QuizPoint] = [], left = points
        for _ in 1...2 where !left.isEmpty {        // once more for the points whose questions can't be used
            var made = try await batch(readings, count: left.count, kinds: "exactly these, in this order:\n" + left.map { "- " + $0.point }.joined(separator: "\n"),
                                       extra: "\n<already_asked>\nThe reader has seen these. Use different situations.\n\(asked)\n</already_asked>\n")
            guard made.count == left.count else { continue }
            for i in made.indices { made[i].point = left[i].point }
            let sound = try await check(made, readings, rate: false)
            ready += sound
            left = zip(left, made).filter { _, m in !sound.contains { $0.point == m.point } }.map(\.0)
        }
        guard !ready.isEmpty else { throw NoQuestions(why: "too few usable questions") }
        return ready
    }

    // MARK: Asking Claude

    func batch(_ readings: [Reading], count: Int, kinds: String, extra: String = "") async throws -> [QuizPoint] {
        let prompt = template.replacingOccurrences(of: "{{COUNT}}", with: String(count)).replacingOccurrences(of: "{{KINDS}}", with: kinds)
            + extra + Self.material(readings)
        return try JSONDecoder().decode(Batch.self, from: try await ask(.write, prompt, Self.batchSchema)).points.map { p in
            QuizPoint(point: p.point, questions: [p.first, p.second].map(Self.shuffled))
        }
    }

    /// Drops questions that break a rule, that a reader of the document gets wrong or finds unclear, then points left with none.
    /// `rate` also has the rest guessed at, to choose between them.
    func check(_ points: [QuizPoint], _ readings: [Reading], rate: Bool) async throws -> [QuizPoint] {
        let text = readings.map(\.text).joined(separator: "\n\n")
        var points = points
        for i in points.indices {
            points[i].questions.removeAll { q in
                let bad = questionProblems(q, in: text)
                if !bad.isEmpty { note("dropped a question: \(bad.joined(separator: ", "))") }
                return !bad.isEmpty
            }
        }
        let all = points.flatMap(\.questions)
        guard !all.isEmpty else { return [] }
        async let read = answersTriedTwice(all, readings)
        let guesses = await withTaskGroup(of: (Int, Double).self) { group in
            // One that fails counts as easy to guess.
            if rate { for (i, q) in all.enumerated() { group.addTask { (i, (try? await self.guess(q, readings)) ?? 1) } } }
            return await group.reduce(into: [Double](repeating: 1, count: all.count)) { $0[$1.0] = $1.1 }
        }
        let answered = try await read
        var n = 0
        for i in points.indices {
            points[i].questions = points[i].questions.compactMap { q in
                defer { n += 1 }
                guard answered[n].choice == q.right, answered[n].problem.isEmpty else { note("dropped a question: a reader found it wrong or unclear"); return nil }
                var q = q; q.guess = guesses[n]; return q
            }
        }
        return points.filter { !$0.questions.isEmpty }
    }

    /// The whole quiz depends on this one call.
    func answersTriedTwice(_ questions: [Question], _ readings: [Reading]) async throws -> [Answers.Answer] {
        do { return try await answers(questions, readings) } catch { try Task.checkCancellation(); return try await answers(questions, readings) }
    }

    func answers(_ questions: [Question], _ readings: [Reading]) async throws -> [Answers.Answer] {
        let prompt = """
            Answer each question from the document alone. In `problem`, say so if more than one option is defensible, or if the document doesn't settle it; otherwise leave it empty.
            Reply with one answer per question, in order; `choice` is the option's number, 0 to 3.

            \(questions.enumerated().map { "Question \($0 + 1): \(Self.listed($1))" }.joined(separator: "\n\n"))
            \(Self.material(readings))
            """
        let answers = try JSONDecoder().decode(Answers.self, from: try await ask(.read, prompt, Self.answersSchema)).answers
        guard answers.count == questions.count else { throw NoQuestions(why: "the checker skipped questions") }
        return answers
    }

    func guess(_ q: Question, _ readings: [Reading]) async throws -> Double {
        let prompt = """
            This question is about a document you can't see, named \(readings.map(\.name).joined(separator: ", ")). It has one right option. Use common sense and any hint in the wording. \
            In `percent`, give your chance for each option in order, adding to 100.

            \(Self.listed(q))
            """
        let odds = try JSONDecoder().decode(Odds.self, from: try await ask(.guess, prompt, Self.oddsSchema)).percent
        let sum = odds.reduce(0, +)
        return odds.count == 4 && sum > 0 ? odds[q.right] / sum : 1
    }

    static func listed(_ q: Question) -> String { q.text + "\n" + q.options.enumerated().map { "   \($0). \($1)" }.joined(separator: "\n") }

    static func shuffled(_ r: Raw) -> Question {
        var q = Question(text: r.text, options: r.options, right: r.right, why: r.why, mistakes: r.mistakes, quotes: r.quotes)
        let order = r.options.indices.shuffled()
        guard r.mistakes.count == order.count, let right = order.firstIndex(of: r.right) else { return q }     // refused later
        q.options = order.map { r.options[$0] }; q.mistakes = order.map { r.mistakes[$0] }; q.right = right
        return q
    }

    static func material(_ readings: [Reading]) -> String {
        readings.map { r in
            var s = "\n<document name=\"\(r.name)\">\n\(r.text)\n</document>\n"
            if let changed = r.changedPassages {
                let parts = changed.map(\.text).joined(separator: "\n\n")
                s += "The developer reviewed an earlier version of \(r.name). Ask only about what these changed passages mean, using the rest for context:\n<changed>\n\(parts)\n</changed>\n"
            }
            return s
        }.joined()
    }

    // MARK: Schemas

    private static func object(_ fields: [(String, String)]) -> String {
        #"{"type":"object","additionalProperties":false,"required":["# + fields.map { "\"\($0.0)\"" }.joined(separator: ",") + #"],"properties":{"# + fields.map { "\"\($0.0)\":\($0.1)" }.joined(separator: ",") + "}}"
    }
    private static func list(_ item: String) -> String { #"{"type":"array","items":"# + item + "}" }
    private static let string = #"{"type":"string"}"#, integer = #"{"type":"integer"}"#
    private static let question = object([("text", string), ("options", list(string)), ("right", integer), ("why", string), ("mistakes", list(string)), ("quotes", list(string))])
    static let batchSchema = object([("points", list(object([("point", string), ("first", question), ("second", question)])))])
    static let answersSchema = object([("answers", list(object([("choice", integer), ("problem", string)])))])
    static let oddsSchema = object([("percent", list(#"{"type":"number"}"#))])
}

/// A reason fit for the log: decoding errors would quote what Claude wrote.
public func reason(_ error: Error) -> String {
    switch error {
    case let e as NoQuestions: e.why
    case is DecodingError: "the reply wasn't in the right form"
    case is CancellationError: "stopped"
    default: "Claude didn't answer (\((error as NSError).code))"
    }
}
