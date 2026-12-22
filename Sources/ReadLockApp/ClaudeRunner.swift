import Foundation
import ReadLockCore

/// Runs `claude -p` for the quiz: no tools, no hooks (or ReadLock would lock on its own questions), no saved session, in an empty folder.
struct ClaudeRunner: Sendable {
    let path: String
    let model: String
    let spent = Spent()
    static let limit: TimeInterval = 150

    /// Opened at login, ReadLock doesn't get the PATH your shell has, so look where Claude Code installs itself.
    static func find(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        if let path = environment["READLOCK_CLAUDE"] { return FileManager.default.isExecutableFile(atPath: path) ? path : nil }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let folders = [home + "/.local/bin", home + "/.claude/local", "/opt/homebrew/bin", "/usr/local/bin"] + (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        return folders.map { $0 + "/claude" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// A Claude Code session marks what it starts, and claude would take itself for part of that session. How you sign in stays.
    static func passesOn(_ name: String) -> Bool {
        if name == "CLAUDE_CODE_OAUTH_TOKEN" || name.hasPrefix("CLAUDE_CODE_USE_") || (name.hasPrefix("CLAUDE_CODE_SKIP_") && name.hasSuffix("_AUTH")) { return true }
        return name != "CLAUDECODE" && !name.hasPrefix("CLAUDE_CODE_")
    }

    func ask(_ kind: AskKind, _ prompt: String, _ schema: String) async throws -> Data {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["-p", "--model", kind == .write ? model : kind == .read ? "sonnet" : "haiku", "--effort", "low", "--tools", "",
                       // Claude Code's own instructions are about coding, and would be paid for in every call.
                       "--system-prompt", "You reply only with the structured output asked for.", "--strict-mcp-config",
                       "--settings", #"{"disableAllHooks": true}"#, "--no-session-persistence", "--output-format", "json", "--json-schema", schema]
        var environment = ProcessInfo.processInfo.environment.filter { ClaudeRunner.passesOn($0.key) }
        environment["PATH"] = URL(fileURLWithPath: path).deletingLastPathComponent().path + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        p.environment = environment
        let running = Running(p, spent)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { done in
                Thread.detachNewThread { done.resume(with: Result { try running.run(prompt) }) }
            }
        } onCancel: { running.stop() }
    }
}

/// What a quiz's calls cost so far, at API prices, as claude reports it.
final class Spent: @unchecked Sendable {
    private let lock = NSLock()
    private var dollars = 0.0
    func add(_ more: Double) { lock.withLock { dollars += more } }
    var text: String { String(format: "$%.2f", lock.withLock { dollars }) }
}

/// One claude process. Stopping it before it starts keeps it from starting.
private final class Running: @unchecked Sendable {
    private let process: Process
    private let lock = NSLock()
    private var stopped = false
    private let spent: Spent
    init(_ process: Process, _ spent: Spent) { self.process = process; self.spent = spent }

    func stop() {
        lock.lock(); defer { lock.unlock() }
        stopped = true
        guard process.isRunning else { return }
        process.terminate()
        // A claude that hangs doesn't act on that, and would keep running for good.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [self] in end() }
    }

    private func end() {
        lock.lock(); defer { lock.unlock() }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }

    func run(_ prompt: String) throws -> Data {
        let folder = FileManager.default.temporaryDirectory.appending(path: "readlock-quiz-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = Pipe(), output = Pipe()
        process.currentDirectoryURL = folder
        process.standardInput = input; process.standardOutput = output; process.standardError = FileHandle.nullDevice
        lock.lock()
        if stopped { lock.unlock(); throw CancellationError() }
        do { try process.run() } catch { lock.unlock(); throw error }
        lock.unlock()
        // Waiting takes threads of its own: with enough calls at once, the shared pool runs out, and then this limit would never fire.
        DispatchQueue.main.asyncAfter(deadline: .now() + ClaudeRunner.limit) { [weak self] in self?.stop() }
        // On its own thread: a long prompt fills the pipe before claude reads it.
        Thread.detachNewThread {
            try? input.fileHandleForWriting.write(contentsOf: Data(prompt.utf8))
            try? input.fileHandleForWriting.close()
        }
        let reply = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        lock.lock(); let was = stopped; lock.unlock()
        if was { throw NoQuestions(why: "stopped, or took longer than \(Int(ClaudeRunner.limit)) s") }
        // One result, or with `verbose` on in your Claude Code settings, a list of every message with the result among them.
        let object = try? JSONSerialization.jsonObject(with: reply)
        let messages = object as? [Any] ?? [object as Any]
        spent.add(messages.compactMap { ($0 as? [String: Any])?["total_cost_usd"] as? Double }.last ?? 0)
        guard let answer = messages.compactMap({ ($0 as? [String: Any])?["structured_output"] as? [String: Any] }).last else {
            throw NoQuestions(why: "claude gave no answer (exit \(process.terminationStatus))")
        }
        return try JSONSerialization.data(withJSONObject: answer)
    }
}
