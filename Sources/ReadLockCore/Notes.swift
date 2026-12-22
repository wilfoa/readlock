import Foundation

/// Where ReadLock keeps its files: $READLOCK_HOME, or ~/Library/Application Support/ReadLock.
public struct Home: Sendable {
    public let folder: URL
    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        folder = environment["READLOCK_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/ReadLock")
    }
    public var socket: String { folder.appending(path: "readlock.sock").path }
    public var settings: Settings { Settings.load(from: folder.appending(path: "settings.json")) }
    public var notes: Notes { Notes(folder: folder.appending(path: "notes")) }
    public func makeFolder() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
}

/// Documents written in each session that may need a review. One file per session, one JSON line per note.
public struct Notes: Sendable {
    public let folder: URL

    public func add(session: String, path: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let line = try? JSONEncoder().encode(["path": path]) else { return }
        let fd = open(file(session).path, O_WRONLY | O_CREAT | O_APPEND, 0o600)
        guard fd >= 0 else { return }
        _ = writeAll(fd, line + Data([10]))     // one small append is atomic, so parallel tool calls can't mix lines
        close(fd)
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

    public func remove(session: String, paths gone: [String]) {
        let left = paths(session: session).filter { !gone.contains($0) }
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
        let safe = session.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" } && !session.isEmpty
        return folder.appending(path: (safe ? session : String(session.hashValue, radix: 36)) + ".jsonl")
    }
}
