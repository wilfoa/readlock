import Foundation
import ReadLockCore

/// The quiz for one lock: has it written in the background, and keeps score. The page only sends picks; right and wrong are decided here.
@MainActor final class QuizMaker {
    let readings: [Reading]
    private(set) var quiz = Quiz()
    var onChange: () -> Void = {}
    private let writer: QuizWriter?
    private let log: @MainActor (String) -> Void
    private var task: Task<Void, Never>?
    /// Whether another try has been made after a failure.
    var retried = false

    /// No writer means no quiz, for example when Claude Code isn't installed.
    init(readings: [Reading], writer: QuizWriter?, log: @escaping @MainActor (String) -> Void) {
        self.readings = readings; self.writer = writer; self.log = log
    }

    static func make(_ readings: [Reading], settings: Settings, log: @escaping @MainActor (String) -> Void) -> QuizMaker {
        guard let path = ClaudeRunner.find() else {
            log("no quiz: claude wasn't found")
            return QuizMaker(readings: readings, writer: nil, log: log)
        }
        let runner = ClaudeRunner(path: path, model: settings.quizModel)
        let writer = QuizWriter(template: resource("quiz-prompt", "md"), ask: { try await runner.ask($0, $1, $2) },
                                note: { line in Task { @MainActor in log("quiz: \(line)") } })
        return QuizMaker(readings: readings, writer: writer, log: log)
    }

    func begin() {
        let readings = readings
        write { try await $0.write(readings) }
    }

    private func write(_ make: @escaping @Sendable (QuizWriter) async throws -> [QuizPoint]) {
        guard let writer else { quiz.fail(); return onChange() }
        let start = Date()
        task = Task { [weak self] in
            do {
                let points = try await make(writer)
                guard let self, !Task.isCancelled else { return }
                self.quiz.add(points)
                self.log("quiz ready: \(points.count) points after \(Int(Date().timeIntervalSince(start))) s")
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.quiz.fail()
                self.log("no quiz: \(reason(error))")
            }
            self?.onChange()
        }
    }

    func start() { quiz.start(); onChange() }

    func submit(_ picks: [Int]) {
        guard quiz.submit(picks) else { return }
        log("quiz: \(picks.count - quiz.missed.count) of \(picks.count) right")
        // Written while you go through what you missed.
        let need = quiz.needsFresh, readings = readings
        if !need.isEmpty { write { try await $0.fresh(readings, points: need) } }
        onChange()
    }

    func next() { quiz.next(); onChange() }

    func cancel() { task?.cancel(); task = nil; onChange = {} }

    /// What the page may know. The right answers are in it only for questions already answered.
    var pageState: String {
        var state: [String: Any] = ["phase": quiz.phase.rawValue, "round": quiz.set.first?.text ?? ""]
        if quiz.phase == .asking { state["questions"] = quiz.set.map { ["text": $0.text, "options": $0.options] as [String: Any] } }
        if quiz.phase == .passed { state["longestNote"] = longestNote }
        if quiz.phase == .review {
            state["total"] = quiz.set.count
            state["missed"] = quiz.missed.map { m -> [String: Any] in
                let q = m.question
                return ["text": q.text, "picked": q.options[m.picked], "mistake": q.mistakes[m.picked], "right": q.options[q.right], "why": q.why, "quotes": q.quotes]
            }
        }
        return (try? JSONSerialization.data(withJSONObject: state)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}
