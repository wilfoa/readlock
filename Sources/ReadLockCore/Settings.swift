import Foundation

/// Read from settings.json. A missing key means its default.
public struct Settings: Codable, Equatable, Sendable {
    public var folders = ["docs/superpowers/specs/", "docs/superpowers/plans/"]
    public var nameEndings = ["spec", "plan", "design", "rfc", "prd"]
    public var excludedFolders = ["tmp", "temp", "scratch", "scratchpad", "memory", ".claude"]
    public var excludedPrefixes = ["/tmp/", "/private/tmp/", "/var/folders/", "/private/var/folders/"]
    public var warningSeconds = 10.0
    public var wordsPerMinute = 230.0
    public var reviewWords = 300
    public var dailyMinutes = 60.0
    public var minutesBetweenLocks = 5.0

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) throws {
            if let v = try c.decodeIfPresent(T.self, forKey: key) { value = v }
        }
        try read(.folders, &folders)
        try read(.nameEndings, &nameEndings)
        try read(.excludedFolders, &excludedFolders)
        try read(.excludedPrefixes, &excludedPrefixes)
        try read(.warningSeconds, &warningSeconds)
        try read(.wordsPerMinute, &wordsPerMinute)
        try read(.reviewWords, &reviewWords)
        try read(.dailyMinutes, &dailyMinutes)
        try read(.minutesBetweenLocks, &minutesBetweenLocks)
    }

    /// Defaults when the file is missing or can't be read.
    public static func load(from file: URL) -> Settings {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
    }
}
