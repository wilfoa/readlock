import Foundation
import Testing
@testable import ReadLockCore

@Suite struct CoordinatorTests {
    var c: Coordinator
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)   // 2027-01-15 08:00 UTC
    let a = Request(session: "s1", event: "Stop", documents: ["/r/a-plan.md"])
    let b = Request(session: "s2", event: "Stop", documents: ["/r/b-plan.md"])

    init() {
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        c = Coordinator(settings: Settings(), calendar: utc)
    }

    func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }
    func job(_ actions: [Action]) -> Job? {
        for case .warn(let j) in actions { return j }
        for case .lock(let j) in actions { return j }
        return nil
    }
    func locks(_ actions: [Action]) -> Bool { actions.contains { if case .lock = $0 { true } else { false } } }
    func warns(_ actions: [Action]) -> Bool { actions.contains { if case .warn = $0 { true } else { false } } }

    @Test mutating func aLockLastsAtMostWhatsLeftOfTheDay() throws {
        #expect(c.secondsLeft(at: at(0)) == 3600)
        _ = c.handle(.request(a), at: at(0))
        let first = try #require(job(c.handle(.tick, at: at(10))))
        #expect(c.secondsLeft(at: at(10)) == 3600)
        _ = c.handle(.started(first, seconds: 2400), at: at(10))
        _ = c.handle(.finished(first, .none), at: at(10 + 2400))
        #expect(c.secondsLeft(at: at(2410)) == 1200)
    }

    @Test mutating func oneLockLastsAtMost20MinutesOrWhatsLeftOfTheDay() throws {
        #expect(c.longestLock(at: at(0)) == 1200)
        _ = c.handle(.request(a), at: at(0))
        let first = try #require(job(c.handle(.tick, at: at(10))))
        _ = c.handle(.finished(first, .none), at: at(10 + 3000))
        #expect(c.longestLock(at: at(3010)) == 600)
    }

    @Test(arguments: [(45.0, 2700.0), (90, 3600), (0, 60), (-5, 60)])
    mutating func theLongestLockIsASettingOfAtLeastAMinute(_ minutes: Double, _ seconds: Double) {
        var settings = Settings(); settings.maxLockMinutes = minutes
        c.update(settings)
        #expect(c.longestLock(at: at(0)) == seconds)
    }

    @Test mutating func theDaysCountCarriesOverARestartButNotToTheNextDay() throws {
        _ = c.handle(.request(a), at: at(0))
        let first = try #require(job(c.handle(.tick, at: at(10))))
        #expect(c.count(at: at(70)).seconds == 60)                                      // while it's up, in case the Mac is turned off
        _ = c.handle(.finished(first, .none), at: at(10 + 1800))
        let saved = try JSONDecoder().decode(DayCount.self, from: JSONEncoder().encode(c.count(at: at(2000))))
        var again = CoordinatorTests().c
        again.restore(saved, at: at(2100)); #expect(again.secondsLeft(at: at(2100)) == 1800)
        var tomorrow = CoordinatorTests().c
        tomorrow.restore(saved, at: at(17 * 3600)); #expect(tomorrow.secondsLeft(at: at(17 * 3600)) == 3600)
    }

    @Test mutating func underAMinuteLeftIsNotWorthALock() throws {
        _ = c.handle(.request(a), at: at(0))
        let first = try #require(job(c.handle(.tick, at: at(10))))
        _ = c.handle(.finished(first, .none), at: at(10 + 3570))
        #expect(!warns(c.handle(.request(b), at: at(7200))))
        #expect(c.waiting == 0)
    }

    @Test mutating func aRequestWarnsAtOnceAndLocks10SecondsLater() {
        let first = c.handle(.request(a), at: at(0))
        #expect(warns(first))
        #expect(job(first)?.documents == a.documents)
        #expect(c.handle(.tick, at: at(9.9)) == [])
        #expect(locks(c.handle(.tick, at: at(10))))
    }

    @Test mutating func duringACallTheLockWaitsUntilItEnds() {
        #expect(c.handle(.callStarted, at: at(0)) == [])
        #expect(c.handle(.request(a), at: at(1)) == [])
        #expect(c.handle(.tick, at: at(60)) == [])
        #expect(warns(c.handle(.callEnded, at: at(61))))
        #expect(locks(c.handle(.tick, at: at(71))))
    }

    @Test mutating func aCallDuringTheWarningCancelsItAndTheLockWaits() {
        _ = c.handle(.request(a), at: at(0))
        #expect(c.handle(.callStarted, at: at(5)) == [.cancelWarning])
        #expect(c.handle(.tick, at: at(20)) == [])
        #expect(warns(c.handle(.callEnded, at: at(30))))
        #expect(locks(c.handle(.tick, at: at(40))))
    }

    @Test mutating func aCallDuringTheLockDoesntEndIt() {
        _ = c.handle(.request(a), at: at(0)); _ = c.handle(.tick, at: at(10))
        #expect(c.handle(.callStarted, at: at(20)) == [])
    }

    @Test mutating func aSecondSessionsJobLocks5MinutesAfterTheFirstUnlocks() throws {
        _ = c.handle(.request(a), at: at(0))
        let first = try #require(job(c.handle(.tick, at: at(10))))
        #expect(c.handle(.request(b), at: at(20)) == [])
        #expect(c.handle(.finished(first, .approved), at: at(100)) == [.reply(a.id, .approved)])
        #expect(c.handle(.tick, at: at(399)) == [])
        let second = c.handle(.tick, at: at(400))
        #expect(warns(second) && job(second)?.documents == b.documents)
        #expect(locks(c.handle(.tick, at: at(410))))
    }

    @Test mutating func after60LockedMinutesARequestOnlyNotifies() throws {
        _ = c.handle(.request(a), at: at(0))
        let first = try #require(job(c.handle(.tick, at: at(10))))
        _ = c.handle(.finished(first, .none), at: at(10 + 3600))
        let late = c.handle(.request(b), at: at(4000))
        #expect(late.contains(.reply(b.id, .none)))
        #expect(late.contains { if case .notify(let m) = $0 { m.contains("b-plan.md") } else { false } })
        #expect(!warns(late))
    }

    @Test mutating func aLockLeftUpOverLunchCountsItsReadingTime() throws {
        let j = try #require(job(c.handle(.request(a), at: at(0))))
        #expect(locks(c.handle(.tick, at: at(10))))
        _ = c.handle(.started(j, seconds: 600), at: at(10))
        #expect(warns(c.handle(.request(b), at: at(2 * 3600))) == false)   // queued behind the lock, not used up
        #expect(c.waiting == 1)
        _ = c.handle(.finished(j, .none), at: at(3 * 3600))
        #expect(c.minutesLocked(at: at(3 * 3600)) == 10)
    }

    @Test mutating func aLockThatEndsAfterMidnightCountsOnlyItsReadingTime() throws {
        let late = 15 * 3600 + 55 * 60.0                                     // 23:55
        let j = try #require(job(c.handle(.request(a), at: at(late))))
        #expect(locks(c.handle(.tick, at: at(late + 10))))
        _ = c.handle(.started(j, seconds: 600), at: at(late + 10))
        _ = c.handle(.finished(j, .none), at: at(24 * 3600))                // 08:00 the next day
        #expect(c.minutesLocked(at: at(24 * 3600)) == 10)
    }

    @Test mutating func theLimitStartsAgainAtMidnight() throws {
        _ = c.handle(.request(a), at: at(0))
        let first = try #require(job(c.handle(.tick, at: at(10))))
        _ = c.handle(.finished(first, .none), at: at(10 + 3600))
        #expect(warns(c.handle(.request(b), at: at(16 * 3600 + 1))))    // 00:00:01 the next day
    }

    @Test mutating func aStartedLockAlwaysFinishes() throws {
        _ = c.handle(.request(a), at: at(0)); _ = c.handle(.tick, at: at(10))
        #expect(c.handle(.tick, at: at(10 + 2 * 3600)) == [])
        #expect(c.handle(.request(b), at: at(10 + 2 * 3600)) == [.notify("ReadLock's 60 minutes for today are used up, so b-plan.md wasn't locked."), .reply(b.id, .none)])
    }

    @Test mutating func aRequestThatLeavesWhileWaitingStillLocksAndTheVerdictIsCopied() throws {
        _ = c.handle(.request(a), at: at(0))
        #expect(c.handle(.disconnected(a.id), at: at(3)) == [])
        let locked = try #require(job(c.handle(.tick, at: at(10))))
        #expect(c.handle(.finished(locked, .approved), at: at(60)) == [.copy(verdictMessage(.approved, a.documents)!)])
    }

    @Test mutating func leavingDuringTheLockDoesntEndIt() throws {
        _ = c.handle(.request(a), at: at(0))
        let locked = try #require(job(c.handle(.tick, at: at(10))))
        #expect(c.handle(.disconnected(a.id), at: at(20)) == [])
        #expect(c.handle(.tick, at: at(30)) == [])
        #expect(c.handle(.finished(locked, .approved), at: at(60)) == [.copy(verdictMessage(.approved, a.documents)!)])
    }

    @Test mutating func noVerdictCopiesNothing() throws {
        _ = c.handle(.request(a), at: at(0)); _ = c.handle(.disconnected(a.id), at: at(1))
        let locked = try #require(job(c.handle(.tick, at: at(10))))
        #expect(c.handle(.finished(locked, .none), at: at(60)) == [])
    }

    @Test mutating func theSameDocumentsJoinTheWaitingJob() throws {
        let again = Request(session: "s1", event: "Stop", documents: a.documents)
        _ = c.handle(.request(a), at: at(0)); _ = c.handle(.disconnected(a.id), at: at(2))
        #expect(c.handle(.request(again), at: at(4)) == [])
        let locked = try #require(job(c.handle(.tick, at: at(10))))
        #expect(locked.requests == [a.id, again.id])
        #expect(c.handle(.finished(locked, .approved), at: at(60)) == [.reply(again.id, .approved)])
    }

    @Test mutating func theSameDocumentsJoinALockThatsUp() throws {
        _ = c.handle(.request(a), at: at(0))
        let locked = try #require(job(c.handle(.tick, at: at(10))))
        let again = Request(session: "s1", event: "Stop", documents: a.documents)
        #expect(c.handle(.request(again), at: at(20)) == [])
        #expect(c.handle(.finished(locked, .approved), at: at(60)) == [.reply(a.id, .approved), .reply(again.id, .approved)])
    }

    @Test mutating func whilePausedEveryRequestGetsNoneAtOnce() {
        #expect(c.handle(.paused, at: at(0)) == [])
        #expect(c.handle(.request(a), at: at(1)) == [.reply(a.id, .none)])
        _ = c.handle(.resumed, at: at(2))
        #expect(warns(c.handle(.request(b), at: at(3))))
    }

    @Test mutating func pausingDropsWhatsWaiting() {
        _ = c.handle(.request(a), at: at(0))
        #expect(c.handle(.paused, at: at(1)) == [.cancelWarning, .reply(a.id, .none)])
    }
}
