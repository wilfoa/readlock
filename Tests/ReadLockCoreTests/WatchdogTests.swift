import Testing
@testable import ReadLockCore

@Suite struct WatchdogTests {
    let second: UInt64 = 1_000_000_000

    @Test func tenSecondsWithoutAByteIsAFreeze() {
        #expect(!isFrozen(lastByte: 5 * second, now: 15 * second - 1))
        #expect(isFrozen(lastByte: 5 * second, now: 15 * second + 1))
    }

    @Test func aByteFromTheFutureIsntAFreeze() {
        #expect(!isFrozen(lastByte: 20 * second, now: 5 * second))
    }
}
