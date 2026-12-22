import Foundation
import ReadLockCore

/// Runs `claude -p` for the quiz: no tools, no hooks (or ReadLock would lock on its own questions), no saved session, in an empty folder.
struct ClaudeRunner: Sendable {
    let path: String
    let model: String
    static let limit: TimeInterval = 150
    /// One quiz makes up to about 25 calls at once. More quizzes than that take turns.
    private static let gate = Gate(25)

    /// Opened at login, ReadLock doesn't get the PATH your shell has, so look where Claude Code installs itself.
    static func find(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        if let path = environment["READLOCK_CLAUDE"] { return FileManager.default.isExecutableFile(atPath: path) ? path : nil }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let folders = [home + "/.local/bin", home + "/.claude/local", "/opt/homebrew/bin", "/usr/local/bin"] + (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        return folders.map { $0 + "/claude" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func ask(_ kind: AskKind, _ prompt: String, _ schema: String) async throws -> Data {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["-p", "--model", kind == .write ? model : "sonnet", "--effort", "low", "--tools", "", "--strict-mcp-config",
                       "--settings", #"{"disableAllHooks": true}"#, "--no-session-persistence", "--output-format", "json", "--json-schema", schema]
        var environment = ProcessInfo.processInfo.environment.filter { $0.key != "CLAUDECODE" && !$0.key.hasPrefix("CLAUDE_CODE_") }
        environment["PATH"] = URL(fileURLWithPath: path).deletingLastPathComponent().path + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        p.environment = environment
        await ClaudeRunner.gate.enter()
        defer { Task { await ClaudeRunner.gate.leave() } }
        let running = Running(p)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { done in
                Thread.detachNewThread { done.resume(with: Result { try running.run(prompt) }) }
            }
        } onCancel: { running.stop() }
    }
}

/// Lets a number of calls through at a time, in order.
private actor Gate {
    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []
    init(_ free: Int) { self.free = free }

    func enter() async {
        if free > 0 { free -= 1 } else { await withCheckedContinuation { waiting.append($0) } }
    }
    func leave() {
        if waiting.isEmpty { free += 1 } else { waiting.removeFirst().resume() }
    }
}

/// One claude process. Stopping it before it starts keeps it from starting.
private final class Running: @unchecked Sendable {
    private let process: Process
    private let lock = NSLock()
    private var stopped = false
    init(_ process: Process) { self.process = process }

    func stop() {
        lock.lock(); defer { lock.unlock() }
        stopped = true
        if process.isRunning { process.terminate() }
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
        guard let object = try? JSONSerialization.jsonObject(with: reply) as? [String: Any], let answer = object["structured_output"] as? [String: Any] else {
            throw NoQuestions(why: "claude gave no answer (exit \(process.terminationStatus))")
        }
        return try JSONSerialization.data(withJSONObject: answer)
    }
}
