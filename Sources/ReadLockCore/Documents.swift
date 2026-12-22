import Foundation

/// A spec or plan: Markdown in one of the superpowers folders, or named like one outside scratch and temporary folders.
public func isReviewable(_ path: String, settings: Settings) -> Bool {
    let url = URL(fileURLWithPath: path)
    guard url.pathExtension.lowercased() == "md" else { return false }
    if settings.folders.contains(where: { path.contains("/" + $0) }) { return true }
    let words = url.deletingPathExtension().lastPathComponent.lowercased().split { !$0.isLetter && !$0.isNumber }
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
