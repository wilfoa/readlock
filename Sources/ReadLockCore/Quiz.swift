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
    public var questions: [Question]
    public init(point: String, questions: [Question]) { self.point = point; self.questions = questions }
}

public struct Miss: Equatable, Sendable {
    public let question: Question
    public let picked: Int
}

func plainWords(_ text: String) -> [Substring] { text.lowercased().split { !$0.isLetter && !$0.isNumber } }
/// Words with a space around each, so that searching finds whole words only. Empty for no words.
func padded(_ words: some Collection<Substring>) -> String { words.isEmpty ? "" : " " + words.joined(separator: " ") + " " }

/// Why a question can't be used. The reasons never quote it, so they can be logged.
public func questionProblems(_ q: Question, in document: String) -> [String] {
    guard q.options.count == 4, q.mistakes.count == 4, q.options.indices.contains(q.right), Set(q.options).count == 4, !q.text.isEmpty,
          !q.options.contains("") else { return ["wrong shape"] }
    var found: [String] = []
    let flat = padded(plainWords(document))
    let run = 7         // shorter runs turn up by chance: "what happens when you click the"
    for text in [q.text] + q.options {
        let words = plainWords(text)
        if words.count >= run, (0...(words.count - run)).contains(where: { flat.contains(padded(words[$0..<($0 + run)])) }) {
            found.append("copies the document"); break
        }
    }
    if q.options.contains(where: { plainWords($0).contains("because") }) { found.append("an option gives its reason") }
    if q.quotes.isEmpty || !q.quotes.allSatisfy({ flat.contains(padded(plainWords($0))) }) {
        found.append("a quote isn't in the document")
    }
    return found
}

public func pointCount(words: Int) -> Int { words < 300 ? 3 : words < 1500 ? 4 : words < 4000 ? 5 : 6 }

/// Every answer has to be right, so what counts is the chance of guessing the whole set: take the points that are hardest to guess.
public func choosePoints(_ points: [QuizPoint], want: Int) -> [QuizPoint] {
    func ease(_ p: QuizPoint) -> Double {       // the second question matters less, and not every point has one
        guard let first = p.questions.first else { return .infinity }
        return first.guess + (p.questions.dropFirst().first ?? first).guess / 2
    }
    var chosen: [QuizPoint] = [], spare: [QuizPoint] = []
    for p in points.sorted(by: { ease($0) < ease($1) }) {
        if chosen.contains(where: { sharePassage($0, p) }) { spare.append(p) } else { chosen.append(p) }
    }
    // Fewer than three are too easy to guess, even if they give each other away a little.
    return Array((chosen + spare.prefix(max(0, 3 - chosen.count))).prefix(want))
}

/// Whether two points are proved by the same passage. Asked together, one would give away the other.
private func sharePassage(_ a: QuizPoint, _ b: QuizPoint) -> Bool {
    func quotes(_ p: QuizPoint) -> [String] { p.questions.flatMap(\.quotes).map { padded(plainWords($0)) } }
    let others = quotes(b)
    return quotes(a).contains { q in others.contains { $0.contains(q) || q.contains($0) } }
}

/// Where the quiz stands. You pass once every point has been answered right. You never see a question twice.
public struct Quiz: Sendable {
    public enum Phase: String, Sendable { case idle, writing, ready, asking, review, passed, unavailable }
    public private(set) var phase = Phase.idle
    /// The questions being asked, one for each point still open.
    public private(set) var set: [Question] = []
    public private(set) var missed: [Miss] = []
    /// How many times you've handed in answers and missed something.
    public private(set) var failedRounds = 0
    private var open: [QuizPoint] = []
    private var seen: Set<String> = []
    private var failed = false

    public init() {}

    /// Open points with no question left that you haven't seen.
    public var needsFresh: [QuizPoint] { open.filter { unseen($0) == nil } }

    private func unseen(_ p: QuizPoint) -> Question? { p.questions.first { !seen.contains($0.text) } }

    /// The first questions, or fresh ones for the points that need them.
    public mutating func add(_ points: [QuizPoint]) {
        if open.isEmpty {
            open = points.filter { !$0.questions.isEmpty }
            phase = open.isEmpty ? .unavailable : .ready
            return
        }
        for p in points {
            // Two points can have the same name: these go to the one that has nothing left to ask.
            let named = open.indices.filter { open[$0].point == p.point }
            if let i = named.first(where: { unseen(open[$0]) == nil }) ?? named.first { open[i].questions += p.questions }
        }
        failed = !needsFresh.isEmpty
        if phase == .writing { phase = failed ? .unavailable : .ready }
    }

    /// No questions are coming.
    public mutating func fail() {
        failed = true
        if phase == .writing || phase == .idle { phase = .unavailable }
    }

    /// You pressed Quiz me: the first time, that's when the questions get written.
    public mutating func start() {
        if phase == .idle { phase = .writing } else if phase == .ready { ask() }
    }

    private mutating func ask() {
        set = open.compactMap(unseen)
        seen.formUnion(set.map(\.text))
        missed = []
        phase = .asking
    }

    /// False if these can't be answers to the set, which changes nothing.
    @discardableResult public mutating func submit(_ picks: [Int]) -> Bool {
        guard phase == .asking, picks.count == set.count, zip(set, picks).allSatisfy({ $0.options.indices.contains($1) }) else { return false }
        let wrong = set.indices.filter { picks[$0] != set[$0].right }
        missed = wrong.map { Miss(question: set[$0], picked: picks[$0]) }
        open = wrong.map { open[$0] }
        if !wrong.isEmpty { failedRounds += 1 }
        phase = wrong.isEmpty ? .passed : .review
        return true
    }

    /// You've missed something, and haven't passed since. The end of the timer still lets you go, but not approve.
    public var isFailing: Bool { failedRounds > 0 && phase != .passed }

    /// Whether you've failed often enough to approve without understanding, once the timer has ended too. It always takes at least one retry.
    public func canGiveUp(after rounds: Rounds) -> Bool { isFailing && rounds.number.map { failedRounds >= max(2, $0) } == true }

    /// Done with the review: new questions on what was missed, once there are any.
    public mutating func next() {
        guard phase == .review else { return }
        if needsFresh.isEmpty { ask() } else { phase = failed ? .unavailable : .writing }
    }
}
