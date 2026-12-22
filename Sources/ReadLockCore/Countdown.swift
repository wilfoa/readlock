import Foundation

/// Time left to read. Paused while any reason holds, such as "locked" or "asleep": nobody is reading then.
public struct Countdown: Sendable {
    public let total: TimeInterval
    let start: Date
    var away: Set<String>
    var pausedAt: Date?
    var pausedFor: TimeInterval = 0

    public init(seconds: TimeInterval, start: Date, away: Set<String> = []) {
        total = seconds
        self.start = start
        self.away = away
        pausedAt = away.isEmpty ? nil : start
    }

    public var isPaused: Bool { pausedAt != nil }

    public mutating func pause(_ reason: String, at now: Date) {
        away.insert(reason)
        if pausedAt == nil { pausedAt = now }
    }

    public mutating func resume(_ reason: String, at now: Date) {
        away.remove(reason)
        guard away.isEmpty, let at = pausedAt else { return }
        pausedFor += now.timeIntervalSince(at)
        pausedAt = nil
    }

    public func left(at now: Date) -> TimeInterval {
        max(0, total - ((pausedAt ?? now).timeIntervalSince(start) - pausedFor))
    }
}
