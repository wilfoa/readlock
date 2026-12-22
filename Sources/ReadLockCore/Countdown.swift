import Foundation

/// Time left to read. Paused while you're away: macOS is locked or the display sleeps.
public struct Countdown: Sendable {
    public let total: TimeInterval
    let start: Date
    var pausedAt: Date?
    var pausedFor: TimeInterval = 0

    public init(seconds: TimeInterval, start: Date, away: Bool = false) {
        total = seconds
        self.start = start
        pausedAt = away ? start : nil
    }

    public var isPaused: Bool { pausedAt != nil }

    public mutating func setAway(_ away: Bool, at now: Date) {
        if away, pausedAt == nil { pausedAt = now }
        if !away, let at = pausedAt {
            pausedFor += now.timeIntervalSince(at)
            pausedAt = nil
        }
    }

    public func left(at now: Date) -> TimeInterval {
        max(0, total - ((pausedAt ?? now).timeIntervalSince(start) - pausedFor))
    }
}
