import Foundation

public enum Review: Equatable, Sendable {
    case none
    case notify(changedWords: Int)
    case full
    case changes(passages: Set<Int>)
    /// Text was only taken out: nothing new to read.
    case removed(words: Int)
}

/// All three count as reviewed.
public enum Outcome: String, Codable, Sendable { case closed, approved, skipped }

/// What you last reviewed of each document. Kept in a private folder, because it holds the documents' text.
public final class History {
    struct Entry: Codable {
        var text: String
        var outcome: Outcome
        var at: Date
    }

    private let file: URL
    private var entries: [String: Entry]
    public let reviewWords: Int

    public init(folder: URL, reviewWords: Int = Settings().reviewWords) {
        file = folder.appending(path: "history.json")
        self.reviewWords = reviewWords
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        guard let data = try? Data(contentsOf: file) else { entries = [:]; return }
        if let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) {
            entries = decoded
        } else {
            try? fm.moveItem(at: file, to: folder.appending(path: "history.json.corrupt-\(Int(Date().timeIntervalSince1970))"))
            entries = [:]
        }
    }

    public func review(for path: String, text: String) -> Review {
        guard let last = entries[key(path)] else { return .full }
        if last.text == text { return .none }
        let (words, edited) = changes(from: passages(in: last.text), to: passages(in: text))
        if words == 0 { return .none }
        if words < reviewWords { return .notify(changedWords: words) }
        return edited.isEmpty ? .removed(words: words) : .changes(passages: edited)
    }

    /// Takes the new text as reviewed, keeping the last outcome. For revisions with nothing new to read.
    public func accept(path: String, text: String) {
        record(path: path, text: text, outcome: entries[key(path)]?.outcome ?? .closed)
    }

    public func record(path: String, text: String, outcome: Outcome) {
        entries[key(path)] = Entry(text: text, outcome: outcome, at: Date())
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: file, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    private func key(_ path: String) -> String { URL(fileURLWithPath: path).standardizedFileURL.path }
}
