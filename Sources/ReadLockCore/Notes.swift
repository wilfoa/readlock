import Foundation

/// Where ReadLock keeps its files: $READLOCK_HOME, or ~/Library/Application Support/ReadLock.
public struct Home: Sendable {
    public let folder: URL
    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        folder = environment["READLOCK_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/ReadLock")
    }
    public var socket: String { folder.appending(path: "readlock.sock").path }
    public var settingsFile: URL { folder.appending(path: "settings.json") }
    /// The documents of a lock that's up, so a lock the app didn't finish is known when it starts again.
    public var lockedFile: URL { folder.appending(path: "locked.json") }
    /// How long you've been locked today, so that starting again doesn't start the day again.
    public var countFile: URL { folder.appending(path: "today.json") }
    /// How often you've loosened or paused ReadLock.
    public var loosenedFile: URL { folder.appending(path: "loosened.json") }
    /// When the pause you asked for ends, so that a restart doesn't end it early.
    public var pausedFile: URL { folder.appending(path: "paused.json") }
    public var settings: Settings { Settings.load(from: settingsFile) }

    /// Nil once it's over. More than an hour to go can't be a real pause: the clock was set back, or the file was edited.
    public func pausedUntil(at now: Date) -> Date? {
        guard let data = try? Data(contentsOf: pausedFile), let until = try? JSONDecoder().decode([String: Date].self, from: data)["until"],
              until > now, until <= now.addingTimeInterval(pauseLength) else { return nil }
        return until
    }

    /// Nil when it's over.
    public func savePause(until: Date?) {
        guard let until else { return (try? FileManager.default.removeItem(at: pausedFile)) ?? () }
        if let data = try? JSONEncoder().encode(["until": until]) { try? data.write(to: pausedFile, options: .atomic) }
    }
    public var notes: Notes { Notes(folder: folder.appending(path: "notes")) }
    public var seen: Seen { Seen(folder: folder.appending(path: "sessions")) }
    public func makeFolder() { makePrivateFolder(folder) }

    /// The app's log: file names and events only, never what the documents say.
    public func log(_ line: String) { appendLine("\(Date().ISO8601Format()) \(line)", to: folder.appending(path: "app.log").path) }
}

/// Pause for an hour.
public let pauseLength: TimeInterval = 3600

/// A folder only this user can open.
public func makePrivateFolder(_ url: URL) {
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
}

/// Appends one line. One small append is atomic, so writers working in parallel can't mix their lines.
public func appendLine(_ line: String, to path: String) {
    let fd = open(path, O_WRONLY | O_CREAT | O_APPEND, 0o600)
    guard fd >= 0 else { return }
    _ = writeAll(fd, Data((line + "\n").utf8))
    close(fd)
}

/// Documents written in each session that may need a review. One file per session, one JSON line per note.
public struct Notes: Sendable {
    public let folder: URL

    public func add(session: String, path: String) {
        makePrivateFolder(folder)
        guard let line = try? JSONEncoder().encode(["path": path]) else { return }
        appendLine(String(decoding: line, as: UTF8.self), to: file(session).path)
    }

    /// Noted paths for the session, oldest first, without repeats.
    public func paths(session: String) -> [String] {
        guard let text = try? String(contentsOf: file(session), encoding: .utf8) else { return [] }
        var found: [String] = []
        for line in text.split(separator: "\n") {
            if let path = (try? JSONDecoder().decode([String: String].self, from: Data(line.utf8)))?["path"], !found.contains(path) {
                found.append(path)
            }
        }
        return found
    }

    /// Keeps only these paths for the session.
    public func set(session: String, paths left: [String]) {
        if left.isEmpty { try? FileManager.default.removeItem(at: file(session)); return }
        let body = left.compactMap { try? JSONEncoder().encode(["path": $0]) }.map { $0 + Data([10]) }.reduce(Data(), +)
        try? body.write(to: file(session), options: .atomic)
    }

    /// Forget sessions not written to for a week.
    public func prune(now: Date = Date()) {
        let fm = FileManager.default
        for url in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            if let at = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, now.timeIntervalSince(at) > 7 * 86400 {
                try? fm.removeItem(at: url)
            }
        }
    }

    func file(_ session: String) -> URL {
        folder.appending(path: sessionName(session) + ".jsonl")
    }
}
