import Foundation

/// A spec or plan: Markdown in one of the folders for them, or named like one outside scratch and temporary folders.
public func isReviewable(_ path: String, settings: Settings) -> Bool {
    let url = URL(fileURLWithPath: path)
    guard url.pathExtension.lowercased() == "md" else { return false }
    if (settings.folders + settings.extraFolders).contains(where: { isInside(path, folder: $0, home: NSHomeDirectory()) }) { return true }
    let words = plainWords(url.deletingPathExtension().lastPathComponent)
    guard let last = words.last, settings.nameEndings.contains(String(last)) else { return false }
    if settings.excludedPrefixes.contains(where: { path.hasPrefix($0) }) { return false }
    // A worktree is a real project: judge only the part inside it.
    var inside = path
    if let r = path.range(of: "/.claude/worktrees/") {
        inside = String(path[r.upperBound...].drop { $0 != "/" })
    }
    let folders = inside.split(separator: "/").dropLast().map { $0.lowercased() }
    return !folders.contains { settings.excludedFolders.contains($0) }
}

/// Seconds to read `words`. An estimate is kept between half and one and a half times the word count's time.
public func readingTime(words: Int, estimate: TimeInterval?, wordsPerMinute: Double = 230) -> TimeInterval {
    let base = Double(words) / wordsPerMinute * 60
    guard let estimate else { return base }
    return min(max(estimate, base / 2), base * 1.5)
}

/// Whether the file is somewhere in this folder. A full path or one from ~ is that one folder; anything else is matched in every project.
/// People type these by hand, so spaces, a leading ./ and the last slash don't matter. One that would match every file matches none.
func isInside(_ path: String, folder: String, home: String) -> Bool {
    var folder = plainFolder(folder)
    if folder.isEmpty { return false }
    if folder.hasPrefix("~/") { folder = home + folder.dropFirst() }
    return folder.hasPrefix("/") ? path.hasPrefix(folder + "/") : path.contains("/" + folder + "/")
}

private func plainFolder(_ typed: String) -> String {
    var folder = typed.trimmingCharacters(in: .whitespaces)
    if folder.hasPrefix("./") { folder.removeFirst(2) }
    while folder.hasSuffix("/") { folder.removeLast() }
    return folder
}

/// Whether a folder someone typed can match anything.
func isUsableFolder(_ typed: String) -> Bool { !["", "~", "."].contains(plainFolder(typed)) }

/// Why the lock lasts this long, for the reading screen.
public func whyThisLong(words: Int, seconds: TimeInterval, settings: Settings) -> String {
    let needed = readingTime(words: words, estimate: nil, wordsPerMinute: settings.wordsPerMinute)
    let count = words.formatted(.number.locale(Locale(identifier: "en_US")))
    guard needed >= seconds + 60 else { return "That's how long \(count) words take at a normal reading pace." }
    func spoken(_ seconds: TimeInterval, _ units: Set<Duration.UnitsFormatStyle.Unit>) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: units, width: .wide).locale(Locale(identifier: "en_US")))
    }
    let limit = seconds >= settings.maxLockSeconds ? "\(spoken(settings.maxLockSeconds, [.minutes, .seconds])) at a time" : "\(Int(settings.dailyMinutes)) minutes a day"
    return "\(count) words take about \(spoken(needed, [.hours, .minutes])) at a normal reading pace. This lock is shorter: ReadLock keeps you for at most \(limit)."
}
