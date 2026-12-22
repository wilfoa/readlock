import Foundation

public struct Question: Codable, Equatable, Sendable {
    public var text: String
    public var options: [String]
    public var right: Int
    public var why: String
    /// For each option, what someone who picked it has wrong. Empty for the right one.
    public var mistakes: [String]
    /// Passages that prove the answer, copied from the document.
    public var quotes: [String]
    /// The chance that common sense alone picks the right option.
    public var guess: Double

    public init(text: String, options: [String], right: Int, why: String, mistakes: [String], quotes: [String], guess: Double = 1) {
        self.text = text; self.options = options; self.right = right; self.why = why; self.mistakes = mistakes; self.quotes = quotes; self.guess = guess
    }
}

/// Something to understand before approving, and the questions that test it.
public struct QuizPoint: Codable, Equatable, Sendable {
    public var point: String
    public var kind: String
    public var questions: [Question]
    public init(point: String, kind: String, questions: [Question]) { self.point = point; self.kind = kind; self.questions = questions }
}

public struct Miss: Equatable, Sendable {
    public let question: Question
    public let picked: Int
}

func plainWords(_ text: String) -> [Substring] { text.lowercased().split { !$0.isLetter && !$0.isNumber } }

/// Why a question can't be used. The reasons never quote it, so they can be logged.
public func questionProblems(_ q: Question, in document: String) -> [String] {
    guard q.options.count == 4, q.mistakes.count == 4, q.options.indices.contains(q.right), Set(q.options).count == 4, !q.text.isEmpty,
          !q.options.contains("") else { return ["wrong shape"] }
    var found: [String] = []
    let doc = plainWords(document), flat = " " + doc.joined(separator: " ") + " "
    let run = 7         // shorter runs turn up by chance: "what happens when you click the"
    for text in [q.text] + q.options {
        let words = plainWords(text)
        if words.count >= run, (0...(words.count - run)).contains(where: { flat.contains(" " + words[$0..<($0 + run)].joined(separator: " ") + " ") }) {
            found.append("copies the document"); break
        }
    }
    if q.options.contains(where: { plainWords($0).contains("because") }) { found.append("an option gives its reason") }
    if q.quotes.isEmpty || !q.quotes.allSatisfy({ let s = plainWords($0).joined(separator: " "); return !s.isEmpty && flat.contains(" " + s + " ") }) {
        found.append("a quote isn't in the document")
    }
    return found
}

public func pointCount(words: Int) -> Int { words < 300 ? 3 : words < 1500 ? 4 : words < 4000 ? 5 : 6 }

/// Every answer has to be right, so what counts is the chance of guessing the whole set: take the points that are hardest to guess.
public func choosePoints(_ points: [QuizPoint], want: Int) -> [QuizPoint] {
    func ease(_ p: QuizPoint) -> Double { zip(p.questions, [1, 0.5]).reduce(0) { $0 + $1.0.guess * $1.1 } }
    var chosen: [QuizPoint] = [], spare: [QuizPoint] = []
    for p in points.sorted(by: { ease($0) < ease($1) }) {
        if chosen.contains(where: { sharePassage($0, p) }) { spare.append(p) } else { chosen.append(p) }
    }
    // Fewer than three are too easy to guess, even if they give each other away a little.
    return Array((chosen + spare.prefix(max(0, 3 - chosen.count))).prefix(want))
}

/// Whether two points are proved by the same passage. Asked together, one would give away the other.
private func sharePassage(_ a: QuizPoint, _ b: QuizPoint) -> Bool {
    func quotes(_ p: QuizPoint) -> [String] { p.questions.flatMap(\.quotes).map { " " + plainWords($0).joined(separator: " ") + " " } }
    let others = quotes(b)
    return quotes(a).contains { q in others.contains { $0.contains(q) || q.contains($0) } }
}

/// Where the quiz stands. You pass once every point has been answered right. You never see a question twice.
public struct Quiz: Sendable {
    public enum Phase: String, Sendable { case writing, ready, asking, review, passed, unavailable }
    public private(set) var phase = Phase.writing
    /// The questions being asked, one for each point still open.
    public private(set) var set: [Question] = []
    public private(set) var missed: [Miss] = []
    private var open: [QuizPoint] = []
    private var seen: Set<String> = []
    private var begun = false, failed = false

    public init() {}

    /// Open points with no question left that you haven't seen.
    public var needsFresh: [QuizPoint] { open.filter { unseen($0) == nil } }

    private func unseen(_ p: QuizPoint) -> Question? { p.questions.first { !seen.contains($0.text) } }

    /// The first questions, or fresh ones for the points that need them.
    public mutating func add(_ points: [QuizPoint]) {
        if !begun {
            open = points.filter { !$0.questions.isEmpty }
            begun = !open.isEmpty
            phase = begun ? .ready : .unavailable
            return
        }
        for p in points { if let i = open.firstIndex(where: { $0.point == p.point }) { open[i].questions += p.questions } }
        failed = !needsFresh.isEmpty
        if phase == .writing { phase = failed ? .unavailable : .ready }
    }

    /// No questions are coming.
    public mutating func fail() {
        failed = true
        if phase == .writing { phase = .unavailable }
    }

    public mutating func start() { if phase == .ready { ask() } }

    private mutating func ask() {
        set = open.compactMap(unseen)
        seen.formUnion(set.map(\.text))
        missed = []
        phase = .asking
    }

    public mutating func submit(_ picks: [Int]) {
        guard phase == .asking, picks.count == set.count, zip(set, picks).allSatisfy({ $0.options.indices.contains($1) }) else { return }
        let wrong = set.indices.filter { picks[$0] != set[$0].right }
        missed = wrong.map { Miss(question: set[$0], picked: picks[$0]) }
        open = wrong.map { open[$0] }
        phase = wrong.isEmpty ? .passed : .review
    }

    /// Done with the review: new questions on what was missed, once there are any.
    public mutating func next() {
        guard phase == .review else { return }
        if needsFresh.isEmpty { ask() } else { phase = failed ? .unavailable : .writing }
    }
}
