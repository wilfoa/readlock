import Foundation

/// Handles one hook event and returns what to print. Never throws: if anything fails, Claude Code carries on.
public func runHook(_ data: Data, environment: [String: String], now: Date = Date()) -> String? {
    guard let input = try? JSONDecoder().decode(HookInput.self, from: data) else { return nil }
    let home = Home(environment: environment)
    home.seen.mark(input.session_id)
    switch input.hook_event_name {
    case "PostToolUse":
        note(input, settings: home.settings, notes: home.notes, now: now)
        return nil
    case "Stop":
        return ask(input, home: home, environment: environment, now: now)
    case "PreToolUse" where input.tool_name == "AskUserQuestion":
        return ask(input, home: home, environment: environment, now: now)
    default:
        return nil
    }
}

func note(_ input: HookInput, settings: Settings, notes: Notes, now: Date) {
    let fm = FileManager.default
    var paths: [String] = []
    if input.tool_name == "Bash", let command = input.tool_input?.command {
        // Only files the command itself changed: it ran for duration_ms, give or take two seconds.
        let since = now.addingTimeInterval(-(input.duration_ms ?? 0) / 1000 - 2)
        paths = markdownPaths(in: command, cwd: input.cwd ?? fm.currentDirectoryPath).filter {
            ((try? fm.attributesOfItem(atPath: $0)[.modificationDate]) as? Date).map { $0 >= since } ?? false
        }
    } else if let path = input.tool_input?.file_path ?? input.tool_input?.notebook_path {
        paths = [path]
    }
    for path in paths where isReviewable(path, settings: settings) {
        notes.add(session: input.session_id, path: path)
    }
}

func ask(_ input: HookInput, home: Home, environment: [String: String], now: Date) -> String? {
    let notes = home.notes
    if input.hook_event_name == "Stop" { notes.prune(now: now); home.seen.prune(now: now) }
    let all = notes.paths(session: input.session_id)
    let gone = all.filter { !FileManager.default.fileExists(atPath: $0) }
    if !gone.isEmpty { notes.remove(session: input.session_id, paths: gone) }
    let ralph = input.cwd.flatMap { try? String(contentsOfFile: $0 + "/.claude/ralph-loop.local.md", encoding: .utf8) }.map(ralphLoopSession)
    guard case .ask(let documents) = gate(input, entrypoint: environment["CLAUDE_CODE_ENTRYPOINT"],
                                          noted: all.filter { !gone.contains($0) }, ralphSession: ralph) else { return nil }
    let request = Request(session: input.session_id, event: input.hook_event_name, documents: documents)
    guard let verdict = askApp(request, socketPath: home.socket) else {
        let names = listed(documents.map { URL(fileURLWithPath: $0).lastPathComponent })
        warn("ReadLock isn't running, so \(names) wasn't locked.", home: home, environment: environment, now: now)
        return nil
    }
    notes.remove(session: input.session_id, paths: documents)
    return hookOutput(event: input.hook_event_name, verdict: verdict, documents: documents)
}

/// A notification at most once an hour.
func warn(_ message: String, home: Home, environment: [String: String], now: Date) {
    let stamp = home.folder.appending(path: "last-warning")
    if let at = try? stamp.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, now.timeIntervalSince(at) < 3600 { return }
    home.makeFolder()
    try? Data().write(to: stamp)
    postNotification(message, environment: environment)
}

/// A macOS notification. $READLOCK_NOTIFY_LOG collects them instead, for tests.
public func postNotification(_ message: String, environment: [String: String] = ProcessInfo.processInfo.environment) {
    if let log = environment["READLOCK_NOTIFY_LOG"] {
        let fd = open(log, O_WRONLY | O_CREAT | O_APPEND, 0o600)
        if fd >= 0 { _ = writeAll(fd, Data((message + "\n").utf8)); close(fd) }
        return
    }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = ["-e", "on run argv", "-e", "display notification (item 1 of argv) with title \"ReadLock\"", "-e", "end run", message]
    try? p.run()
}
