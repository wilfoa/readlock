import Foundation

/// A number of failed quiz rounds, or `never`. In the file it's a number of at least 2, so there's always a retry, or "never".
public enum Rounds: Codable, Comparable, Sendable, ExpressibleByIntegerLiteral {
    case after(Int), never

    public init(integerLiteral rounds: Int) { self = .after(rounds) }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let rounds = try? c.decode(Int.self) { self = .after(max(2, rounds)); return }
        guard try c.decode(String.self).trimmingCharacters(in: .whitespaces).lowercased() == "never" else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "neither a number nor never")
        }
        self = .never
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self { case .after(let rounds): try c.encode(rounds); case .never: try c.encode("never") }
    }

    /// Nil for never.
    public var number: Int? { if case .after(let rounds) = self { rounds } else { nil } }
}

/// Read from settings.json. A missing key means its default.
public struct Settings: Codable, Equatable, Sendable {
    public var folders = ["docs/superpowers/specs/", "docs/superpowers/plans/", "docs/specs/", "docs/plans/", ".claude/plans/"]
    /// Yours, on top of `folders`, so that adding one doesn't mean copying the defaults.
    public var extraFolders: [String] = []
    public var nameEndings = ["spec", "plan", "design", "rfc", "prd"]
    public var excludedFolders = ["tmp", "temp", "scratch", "scratchpad", "memory", ".claude"]
    public var excludedPrefixes = ["/tmp/", "/private/tmp/", "/var/folders/", "/private/var/folders/"]
    public var warningSeconds = 10.0
    public var wordsPerMinute = 230.0
    public var reviewWords = 300
    public var dailyMinutes = 60.0
    /// The longest one lock can last, so that a huge document can't take the whole day's minutes at once.
    public var maxLockMinutes = 20.0
    public var minutesBetweenLocks = 5.0
    /// Whether locks offer a quiz, and which model writes it.
    public var quiz = true
    public var quizModel = "haiku"
    /// How many rounds of the quiz you have to fail before you can approve without understanding, once the timer has ended.
    public var roundsBeforeGivingUp: Rounds = 3

    public init() {}

    /// `maxLockMinutes` in seconds. Under a minute isn't worth a lock, so 0 or a mistake means a minute.
    var maxLockSeconds: TimeInterval { max(1, maxLockMinutes) * 60 }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) throws {
            if let v = try c.decodeIfPresent(T.self, forKey: key) { value = v }
        }
        try read(.folders, &folders)
        try read(.extraFolders, &extraFolders)
        try read(.nameEndings, &nameEndings)
        try read(.excludedFolders, &excludedFolders)
        try read(.excludedPrefixes, &excludedPrefixes)
        try read(.warningSeconds, &warningSeconds)
        try read(.wordsPerMinute, &wordsPerMinute)
        try read(.reviewWords, &reviewWords)
        try read(.dailyMinutes, &dailyMinutes)
        try read(.maxLockMinutes, &maxLockMinutes)
        try read(.minutesBetweenLocks, &minutesBetweenLocks)
        try read(.quiz, &quiz)
        try read(.quizModel, &quizModel)
        try read(.roundsBeforeGivingUp, &roundsBeforeGivingUp)
    }

    /// Defaults when the file is missing or can't be read. In the second case the quiz stays off: you may have turned it off in there.
    public static func load(from file: URL) -> Settings {
        guard let data = try? Data(contentsOf: file) else {
            var settings = Settings()
            settings.quiz = !FileManager.default.fileExists(atPath: file.path)
            return settings
        }
        if let settings = try? JSONDecoder().decode(Settings.self, from: data) { return settings }
        var settings = Settings()
        settings.quiz = false
        return settings
    }
}
