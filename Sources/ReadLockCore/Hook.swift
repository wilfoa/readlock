import Foundation

/// The fields of a Claude Code hook event that ReadLock uses. Only the session and the event are always there.
public struct HookInput: Decodable, Sendable {
    public struct Task: Decodable, Sendable { public let type: String? }
    public struct Cron: Decodable, Sendable { public let id: String? }
    public struct ToolInput: Decodable, Sendable {
        public let file_path: String?
        public let command: String?
    }
    public let session_id: String
    public let hook_event_name: String
    public let cwd: String?
    public let background_tasks: [Task]?
    public let session_crons: [Cron]?
    public let agent_id: String?
    public let tool_name: String?
    public let tool_input: ToolInput?
    public let duration_ms: Double?
}

public struct Request: Codable, Equatable, Sendable {
    public let id: UUID
    public let session: String
    public let event: String
    public let documents: [String]
    public init(id: UUID = UUID(), session: String, event: String, documents: [String]) {
        self.id = id; self.session = session; self.event = event; self.documents = documents
    }
}

/// How a review ended. `changes` carries what you want changed. `blind` is an approval by someone who gave up on the quiz.
public enum Verdict: Equatable, Sendable {
    case none, approved, blind, changes(String)

    public var name: String {
        switch self { case .none: "none"; case .approved: "approved"; case .blind: "blind"; case .changes: "changes" }
    }
    public init?(name: String, note: String? = nil) {
        switch name {
        case "none": self = .none
        case "approved": self = .approved
        case "blind": self = .blind
        case "changes": self = .changes(note ?? "")
        default: return nil
        }
    }
}

public struct Response: Codable, Equatable, Sendable {
    public let id: UUID
    public let verdict: Verdict
    /// What the lock showed. Nil if there was no lock.
    public let documents: [String]?
    public init(id: UUID, verdict: Verdict, documents: [String]? = nil) { self.id = id; self.verdict = verdict; self.documents = documents }

    enum CodingKeys: String, CodingKey { case id, verdict, note, documents }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        guard let v = Verdict(name: try c.decode(String.self, forKey: .verdict), note: try c.decodeIfPresent(String.self, forKey: .note)) else {
            throw DecodingError.dataCorruptedError(forKey: .verdict, in: c, debugDescription: "unknown verdict")
        }
        verdict = v
        documents = try c.decodeIfPresent([String].self, forKey: .documents)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(verdict.name, forKey: .verdict)
        if case .changes(let note) = verdict { try c.encode(note, forKey: .note) }
        try c.encodeIfPresent(documents, forKey: .documents)
    }
}

/// Background shells, such as a dev server, would otherwise keep a session from ever locking.
let backgroundThatDoesntHold: Set<String> = ["shell", "monitor"]

/// Whether this moment should ask the app about the noted documents.
/// `ralphSession` is the session a ralph-loop state file names: empty means every session.
public func gate(_ input: HookInput, entrypoint: String?, noted: [String], ralphSession: String?) -> Bool {
    if isHeadless(entrypoint) { return false }
    if input.agent_id != nil { return false }
    if noted.isEmpty { return false }
    if input.background_tasks?.contains(where: { !backgroundThatDoesntHold.contains($0.type ?? "") }) == true { return false }
    if input.session_crons?.isEmpty == false { return false }
    if let ralphSession, ralphSession.isEmpty || ralphSession == input.session_id { return false }
    return true
}

/// What the hook prints for Claude Code. Nothing when there's no verdict, so the turn ends or the question shows as usual.
public func hookOutput(event: String, verdict: Verdict, documents: [String]) -> String? {
    guard let message = verdictMessage(verdict, documents) else { return nil }
    let object: [String: Any] = event == "Stop"
        ? ["decision": "block", "reason": message]
        : ["hookSpecificOutput": ["hookEventName": event, "additionalContext": message]]
    return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) }
}

/// Over 10,000 characters of added context, Claude Code saves it to a file and shows Claude only the start. This leaves room for the words around the note.
public let longestNote = 8_000

/// What Claude is told, or nil if there's nothing to tell. Also what goes to the clipboard when Claude stopped waiting.
public func verdictMessage(_ verdict: Verdict, _ documents: [String]) -> String? {
    switch verdict {
    case .none: nil
    case .approved: "The user reviewed \(listed(documents)) in ReadLock and approved. Take your normal next step. If it needs a decision from them, ask."
    case .blind: "The user approved \(listed(documents)) in ReadLock, but failed its quiz and said they don't know what they're approving. Take your normal next step, but first tell them in a few plain sentences what you're about to do and what could go wrong. If it needs a decision from them, ask."
    case .changes(let note): "The user reviewed \(listed(documents)) in ReadLock and hasn't approved it yet. They wrote this about it in ReadLock:\n\n\(note)\n\nRevise the document to match, or ask them if it's unclear. Don't start building from it."
    }
}

func listed(_ items: [String]) -> String {
    items.count < 2 ? items.joined() : items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
}

/// "a-plan.md, b-spec.md and c-design.md" for these paths.
public func fileNames(_ paths: [String]) -> String { listed(paths.map { URL(fileURLWithPath: $0).lastPathComponent }) }

/// claude -p and the Agent SDK run with no person watching.
public func isHeadless(_ entrypoint: String?) -> Bool { entrypoint?.hasPrefix("sdk") == true }

/// The session a ralph-loop state file belongs to. An empty string means an old file without one, which covers every session.
public func ralphLoopSession(_ stateFile: String) -> String {
    let lines = stateFile.split(separator: "\n", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else { return "" }
    for line in lines[1..<end] where line.hasPrefix("session_id:") {
        return line.dropFirst("session_id:".count).trimmingCharacters(in: .whitespaces)
    }
    return ""
}

/// Markdown paths named in a shell command, made absolute. Best effort: paths with spaces aren't found.
public func markdownPaths(in command: String, cwd: String) -> [String] {
    var found: [String] = []
    for token in command.split(whereSeparator: { " \t\n;|&<>()`'\"".contains($0) }) {
        let word = token.split(separator: "=").last.map(String.init) ?? ""
        guard word.lowercased().hasSuffix(".md") else { continue }
        let path = word.hasPrefix("/") ? word
            : word.hasPrefix("~/") ? NSHomeDirectory() + word.dropFirst()
            : cwd + "/" + word
        let standard = URL(fileURLWithPath: path).standardizedFileURL.path
        if !found.contains(standard) { found.append(standard) }
    }
    return found
}
