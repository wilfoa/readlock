import Foundation

/// Handles one hook event and returns what to print. Never throws: if anything fails, Claude Code carries on.
public func runHook(_ data: Data, environment: [String: String], now: Date = Date()) -> String? {
    guard let input = try? JSONDecoder().decode(HookInput.self, from: data) else { return nil }
    let home = Home(environment: environment)
    home.seen.mark(input.session_id)
    switch input.hook_event_name {
    case "PostToolUse":
        note(input, home: home, now: now)
        return nil
    case "Stop":
        return ask(input, home: home, environment: environment, now: now)
    case "PreToolUse" where input.tool_name == "AskUserQuestion":
        return ask(input, home: home, environment: environment, now: now)
    default:
        return nil
    }
}

func note(_ input: HookInput, home: Home, now: Date) {
    let fm = FileManager.default
    var paths: [String] = []
    if input.tool_name == "Bash", let command = input.tool_input?.command {
        // Only files the command itself changed: it ran for duration_ms, give or take two seconds.
        let since = now.addingTimeInterval(-(input.duration_ms ?? 0) / 1000 - 2)
        paths = markdownPaths(in: command, cwd: input.cwd ?? fm.currentDirectoryPath).filter {
            ((try? fm.attributesOfItem(atPath: $0)[.modificationDate]) as? Date).map { $0 >= since } ?? false
        }
    } else if let path = input.tool_input?.file_path, path.lowercased().hasSuffix(".md") {
        paths = [path]
    }
    guard !paths.isEmpty else { return }       // most tool calls end here, before reading the settings
    let settings = home.settings, notes = home.notes
    for path in paths where isReviewable(path, settings: settings) {
        notes.add(session: input.session_id, path: path)
    }
}

func ask(_ input: HookInput, home: Home, environment: [String: String], now: Date) -> String? {
    let notes = home.notes
    let all = notes.paths(session: input.session_id)
    guard !all.isEmpty else { return nil }     // most turns wrote no document
    let present = all.filter { FileManager.default.fileExists(atPath: $0) }
    if present.count != all.count { notes.set(session: input.session_id, paths: present) }
    let ralph = input.cwd.flatMap { try? String(contentsOfFile: $0 + "/.claude/ralph-loop.local.md", encoding: .utf8) }.map(ralphLoopSession)
    guard gate(input, entrypoint: environment["CLAUDE_CODE_ENTRYPOINT"], noted: present, ralphSession: ralph) else { return nil }
    let documents = present
    let request = Request(session: input.session_id, event: input.hook_event_name, documents: documents)
    guard let answer = askApp(request, socketPath: home.socket) else {
        warn("ReadLock isn't running, so \(fileNames(documents)) wasn't locked.", home: home, environment: environment, now: now)
        return nil
    }
    // Read again: a lock can take minutes, and anything noted meanwhile stays.
    notes.set(session: input.session_id, paths: notes.paths(session: input.session_id).filter { !documents.contains($0) })
    // Some of them may not have been shown, such as one that changed only a little: the verdict isn't about those.
    return hookOutput(event: input.hook_event_name, verdict: answer.verdict, documents: answer.documents ?? documents)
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
    if let log = environment["READLOCK_NOTIFY_LOG"] { return appendLine(message, to: log) }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = ["-e", "on run argv", "-e", "display notification (item 1 of argv) with title \"ReadLock\"", "-e", "end run", message]
    try? p.run()
}
