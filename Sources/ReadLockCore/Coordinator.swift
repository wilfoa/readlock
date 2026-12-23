import Foundation

/// One lock: the documents to review, and every request waiting for that verdict.
public struct Job: Equatable, Sendable {
    public let id: UUID
    public var requests: [UUID]
    public let documents: [String]
}

public enum Event: Sendable {
    case request(Request), disconnected(UUID), callStarted, callEnded, tick, paused, resumed
    /// `shown` is what the lock showed, which can be less than the job asked for.
    case finished(Job, Verdict, shown: [String] = [])
    /// The lock is up and lasts this many seconds of reading.
    case started(Job, seconds: TimeInterval)
}

public enum Action: Equatable, Sendable {
    case warn(Job), cancelWarning, lock(Job), notify(String), reply(UUID, Verdict, shown: [String] = []), copy(String)
}

/// How long you've been locked on one day.
public struct DayCount: Codable, Equatable, Sendable {
    public let day: Date
    public let seconds: TimeInterval
}

/// Decides when to warn and lock. Holds no clock of its own: every event says what time it is.
public struct Coordinator: Sendable {
    var settings: Settings
    let calendar: Calendar
    var queue: [Job] = []
    var warning: (job: Job, until: Date)?
    var locked: (job: Job, since: Date, seconds: TimeInterval?)?
    var left: Set<UUID> = []
    var inCall = false
    var paused = false
    var lastUnlock: Date?
    var day: Date?
    var lockedToday: TimeInterval = 0

    public init(settings: Settings, calendar: Calendar = .current) {
        self.settings = settings
        self.calendar = calendar
    }

    public mutating func update(_ settings: Settings) { self.settings = settings }
    public var isLocked: Bool { locked != nil }
    public var isWarning: Bool { warning != nil }
    public var waiting: Int { queue.count }
    public func minutesLocked(at now: Date) -> Int { Int((lockedToday + upFor(now)) / 60) }

    /// Today's count, to keep for when the app starts again.
    public func count(at now: Date) -> DayCount { DayCount(day: calendar.startOfDay(for: now), seconds: lockedToday + upFor(now)) }

    public mutating func restore(_ saved: DayCount, at now: Date) {
        rollDay(now)
        if saved.day == day { lockedToday = saved.seconds }
    }

    /// How long you can still be locked today.
    public func secondsLeft(at now: Date) -> TimeInterval { max(0, settings.dailyMinutes * 60 - lockedToday - upFor(now)) }

    /// The longest a lock can last if it starts now, however long the document is.
    public func longestLock(at now: Date) -> TimeInterval { min(settings.maxLockSeconds, secondsLeft(at: now)) }

    /// Time the lock that's up counts toward the day: at most its reading time, so time away from the Mac doesn't count.
    func upFor(_ now: Date) -> TimeInterval {
        guard let l = locked else { return 0 }
        let up = max(0, now.timeIntervalSince(l.since))
        return l.seconds.map { min(up, $0) } ?? up
    }

    public mutating func handle(_ event: Event, at now: Date) -> [Action] {
        rollDay(now)
        switch event {
        case .request(let r):
            if paused { return [.reply(r.id, .none)] }
            if join(r) { return [] }
            if usedUp(now) { return [.notify(usedUpMessage(r.documents)), .reply(r.id, .none)] }
            queue.append(Job(id: UUID(), requests: [r.id], documents: r.documents))
            return advance(now)
        case .disconnected(let id):
            left.insert(id)
            return []
        case .callStarted:
            inCall = true
            return withdrawWarning()
        case .callEnded:
            inCall = false
            return advance(now)
        case .tick:
            if let w = warning, now >= w.until {
                warning = nil
                locked = (w.job, now, nil)
                return [.lock(w.job)]
            }
            return advance(now)
        case .started(let job, let seconds):
            if locked?.job.id == job.id { locked?.seconds = seconds }
            return []
        case .finished(let finished, let verdict, let shown):
            guard let l = locked, l.job.id == finished.id else { return [] }
            lockedToday += upFor(now)
            locked = nil
            lastUnlock = now
            return answer(l.job, verdict, shown: shown) + advance(now)
        case .paused:
            paused = true
            let actions = withdrawWarning() + queue.flatMap { answer($0, .none) }
            queue = []
            return actions
        case .resumed:
            paused = false
            return advance(now)
        }
    }

    /// The job being warned about goes back to the head of the queue.
    mutating func withdrawWarning() -> [Action] {
        guard let w = warning else { return [] }
        warning = nil
        queue.insert(w.job, at: 0)
        return [.cancelWarning]
    }

    /// The same documents again join the job already waiting for them, or the lock that's up.
    mutating func join(_ r: Request) -> Bool {
        let docs = Set(r.documents)
        if let l = locked, Set(l.job.documents) == docs { locked?.job.requests.append(r.id); return true }
        if let w = warning, Set(w.job.documents) == docs { warning?.job.requests.append(r.id); return true }
        if let i = queue.firstIndex(where: { Set($0.documents) == docs }) { queue[i].requests.append(r.id); return true }
        return false
    }

    mutating func advance(_ now: Date) -> [Action] {
        guard locked == nil, warning == nil, !inCall, !paused, !queue.isEmpty else { return [] }
        if usedUp(now) {
            let dropped = queue; queue = []
            return dropped.flatMap { job in [.notify(usedUpMessage(job.documents))] + answer(job, .none) }
        }
        if let last = lastUnlock, now < last.addingTimeInterval(settings.minutesBetweenLocks * 60) { return [] }
        let job = queue.removeFirst()
        warning = (job, now.addingTimeInterval(settings.warningSeconds))
        return [.warn(job)]
    }

    /// Requests still waiting get the verdict. If none is left to hear it, it goes to the clipboard.
    func answer(_ job: Job, _ verdict: Verdict, shown: [String] = []) -> [Action] {
        let waiting = job.requests.filter { !left.contains($0) }
        if waiting.isEmpty { return verdictMessage(verdict, shown.isEmpty ? job.documents : shown).map { [.copy($0)] } ?? [] }
        return waiting.map { .reply($0, verdict, shown: shown) }
    }

    /// Counts the lock that's up, so a long one uses up the day too. Less than a minute isn't worth a lock.
    func usedUp(_ now: Date) -> Bool {
        secondsLeft(at: now) < 60
    }

    mutating func rollDay(_ now: Date) {
        let today = calendar.startOfDay(for: now)
        if day != today { day = today; lockedToday = 0 }
    }

    func usedUpMessage(_ documents: [String]) -> String {
        "ReadLock's \(Int(settings.dailyMinutes)) minutes for today are used up, so \(fileNames(documents)) wasn't locked."
    }
}
