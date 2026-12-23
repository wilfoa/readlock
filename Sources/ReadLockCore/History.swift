import Foundation

public enum Review: Equatable, Sendable {
    case none
    case notify(changedWords: Int)
    case full
    case changes(passages: Set<Int>)
    /// Text was only taken out: nothing new to read.
    case removed(words: Int)
}

/// All of them count as reviewed. After `changes`, any revision is reviewed again, however small.
public enum Outcome: String, Codable, Sendable { case closed, approved, skipped, changes }

extension Verdict {
    public var outcome: Outcome {
        switch self { case .none: .closed; case .approved, .blind: .approved; case .changes: .changes }
    }
}

/// What you last reviewed of each document. Kept in a private folder, because it holds the documents' text.
public final class History {
    struct Entry: Codable {
        var text: String
        var outcome: Outcome
        var at: Date
    }

    private let file: URL
    private var entries: [String: Entry]

    public init(folder: URL) {
        file = folder.appending(path: "history.json")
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

    public func review(for path: String, text: String, reviewWords: Int = Settings().reviewWords) -> Review {
        guard let last = entries[key(path)] else { return .full }
        if last.text == text { return .none }
        let (words, edited) = changes(from: passages(in: last.text), to: passages(in: text))
        // You asked for changes, so see what came of it, even if text was only removed or moved.
        if last.outcome == .changes { return edited.isEmpty ? .full : .changes(passages: edited) }
        if words == 0 { return .none }
        if words < reviewWords { return .notify(changedWords: words) }
        return edited.isEmpty ? .removed(words: words) : .changes(passages: edited)
    }

    /// The document you had most recently.
    public var latest: Reading? {
        entries.max { $0.value.at < $1.value.at }.map { Reading(path: $0.key, text: $0.value.text, changed: nil) }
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
