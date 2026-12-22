import Foundation

/// The document Claude wrote in a session's last turn, when that turn ended and the session's hooks never reached ReadLock.
/// `log` is the session log's lines; `seen` holds the names (sessionName) of sessions whose hooks arrived.
public func missedHook(log: [String], seen: Set<String>, settings: Settings = Settings()) -> String? {
    var session: String?
    var entrypoint: String?
    var written: [String] = []
    var ended = false
    for line in log {
        guard let entry = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              entry["isSidechain"] as? Bool != true,
              let message = entry["message"] as? [String: Any] else { continue }
        session = entry["sessionId"] as? String ?? session
        entrypoint = entry["entrypoint"] as? String ?? entrypoint
        let content = message["content"]
        let items = content as? [[String: Any]] ?? []
        switch entry["type"] as? String {
        case "user":
            ended = false
            let isToolResult = items.contains { $0["type"] as? String == "tool_result" }
            if !isToolResult, entry["isMeta"] as? Bool != true { written = [] }   // a new prompt, or an interruption, starts over
        case "assistant":
            for item in items where item["type"] as? String == "tool_use" {
                guard ["Write", "Edit", "MultiEdit"].contains(item["name"] as? String ?? ""),
                      let path = (item["input"] as? [String: Any])?["file_path"] as? String,
                      isReviewable(path, settings: settings) else { continue }
                written.append(path)
            }
            ended = message["stop_reason"] as? String == "end_turn"
        default:
            continue
        }
    }
    guard ended, let session, !seen.contains(sessionName(session)), !(entrypoint ?? "").hasPrefix("sdk") else { return nil }
    return written.last
}

/// A session id as a file name. Odd ids get a hash that's the same in every process.
public func sessionName(_ session: String) -> String {
    let plain = !session.isEmpty && session.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }
    if plain { return session }
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in session.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
    return "x-" + String(hash, radix: 36)
}

/// Sessions whose hooks reached the helper. One empty file per session.
public struct Seen: Sendable {
    public let folder: URL
    public init(folder: URL) { self.folder = folder }

    public func mark(_ session: String) {
        let file = folder.appending(path: sessionName(session)).path
        let fd = open(file, O_WRONLY | O_CREAT, 0o600)
        if fd < 0 {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let again = open(file, O_WRONLY | O_CREAT, 0o600)
            if again >= 0 { futimes(again, nil); close(again) }
            return
        }
        futimes(fd, nil)    // keep it fresh, so a week-old prune only drops sessions that went quiet
        close(fd)
    }

    public func prune(now: Date = Date()) { Notes(folder: folder).prune(now: now) }

    public func sessions() -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
    }
}
