import Foundation
import ReadLockCore

/// Reads Claude Code's session logs for turns that wrote a spec or plan without ReadLock's hooks running,
/// for example in a session started before the plugin was installed. Tells you once per session.
final class MissedWatcher: @unchecked Sendable {
    let projects: URL
    let seen: Seen
    let settings: @Sendable () -> Settings
    let tell: @Sendable (String) -> Void
    private let queue = DispatchQueue(label: "readlock.missed", qos: .utility)
    private var since = Date().addingTimeInterval(-60)    // touched only on `queue`
    private var told: Set<String> = []

    init(projects: URL, seen: Seen, settings: @escaping @Sendable () -> Settings, tell: @escaping @Sendable (String) -> Void) {
        self.projects = projects
        self.seen = seen
        self.settings = settings
        self.tell = tell
    }

    static func projectsFolder(environment: [String: String]) -> URL {
        if let folder = environment["READLOCK_CLAUDE_PROJECTS"] { return URL(fileURLWithPath: folder) }
        let config = environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude")
        return config.appending(path: "projects")
    }

    func start(every seconds: TimeInterval) {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + seconds, repeating: seconds, leeway: .seconds(1))
        timer.setEventHandler { [weak self] in self?.check() }
        timer.resume()
        source = timer
    }
    private var source: DispatchSourceTimer?

    private func check() {
        let now = Date(), fm = FileManager.default
        let seenNow = seen.sessions(), current = settings()
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        for folder in (try? fm.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? [] {
            for log in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? [] where log.pathExtension == "jsonl" {
                let session = log.deletingPathExtension().lastPathComponent
                guard !told.contains(session), !seenNow.contains(sessionName(session)),
                      let changed = try? log.resourceValues(forKeys: Set(keys)).contentModificationDate, changed > since.addingTimeInterval(-5),
                      let document = missedHook(log: tail(of: log), seen: seenNow, settings: current) else { continue }
                told.insert(session)
                tell("ReadLock didn't hear from Claude Code, so \(URL(fileURLWithPath: document).lastPathComponent) wasn't locked. Sessions started before ReadLock was installed need a restart.")
            }
        }
        since = now
    }

    /// The last 2 MB of a log, as lines. The last turn is almost always far shorter.
    private func tail(of url: URL) -> [String] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let start = size > 2_000_000 ? size - 2_000_000 : 0
        try? handle.seek(toOffset: start)
        var lines = String(decoding: handle.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").map(String.init)
        if start > 0, !lines.isEmpty { lines.removeFirst() }    // cut mid-line
        return lines
    }
}
