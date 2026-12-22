import Foundation

/// Time left to read. Pauses while the display sleeps or macOS is locked.
public struct Countdown: Sendable {
    public let total: TimeInterval
    let start: Date
    var pausedAt: Date?
    var pausedFor: TimeInterval = 0

    public init(seconds: TimeInterval, start: Date) {
        total = seconds
        self.start = start
    }

    public var isPaused: Bool { pausedAt != nil }

    public mutating func pause(at now: Date) {
        if pausedAt == nil { pausedAt = now }
    }

    public mutating func resume(at now: Date) {
        guard let at = pausedAt else { return }
        pausedFor += now.timeIntervalSince(at)
        pausedAt = nil
    }

    public func left(at now: Date) -> TimeInterval {
        max(0, total - ((pausedAt ?? now).timeIntervalSince(start) - pausedFor))
    }
}
