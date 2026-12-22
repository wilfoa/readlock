/// The app sends the watchdog a byte every second. Ten seconds without one is a freeze.
/// Times come from CLOCK_UPTIME_RAW, which stops while the Mac sleeps, so waking up isn't mistaken for a freeze.
public func isFrozen(lastByte: UInt64, now: UInt64, limit: UInt64 = 10_000_000_000) -> Bool {
    now > lastByte && now - lastByte > limit
}
