import Foundation

/// One document as the lock shows it: its text when the lock started, and the passages to review (nil means all of it).
public struct Reading: Codable, Equatable, Sendable {
    public let path: String
    public let text: String
    public let changed: Set<Int>?

    public init(path: String, text: String, changed: Set<Int>?) {
        self.path = path; self.text = text; self.changed = changed
    }

    /// Words to read: the whole document, or only the changed passages.
    public var words: Int {
        changedPassages?.reduce(0) { $0 + $1.words } ?? wordCount(text)
    }

    /// The passages to review, or nil for the whole document.
    var changedPassages: [Passage]? {
        changed.map { ids in passages(in: text).filter { ids.contains($0.id) } }
    }

    public var name: String { URL(fileURLWithPath: path).lastPathComponent }
}

/// What a document needs right now, read fresh from disk. Nil if it's gone or needs no lock.
public func reading(_ path: String, history: History, reviewWords: Int = Settings().reviewWords) -> Reading? {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
    switch history.review(for: path, text: text, reviewWords: reviewWords) {
    case .full: return Reading(path: path, text: text, changed: nil)
    case .changes(let passages): return Reading(path: path, text: text, changed: passages)
    case .none, .notify, .removed: return nil
    }
}

extension Array where Element == Reading {
    /// Words to read across all of them.
    public var words: Int { reduce(0) { $0 + $1.words } }
}
