import Foundation

/// Written when you choose Restart Mac during a lock. If the Mac is still up a minute later, the lock comes back.
public struct RestartMarker: Codable, Equatable, Sendable {
    public let boot: Int     // kern.boottime when Restart was chosen
    public let at: Date
    public init(boot: Int, at: Date) { self.boot = boot; self.at = at }
}

public enum AfterRelaunch: Equatable, Sendable {
    case lockAgain(in: TimeInterval)
    case skipped
}

/// What to do with a lock the app didn't finish, when it starts again.
/// Same boot and a recent marker: a restart was cancelled, so the lock comes back a minute after the click.
/// Anything else: the lock was cut short, by a restart, a crash or the watchdog, and counts as skipped.
public func afterRelaunch(_ marker: RestartMarker?, boot: Int, now: Date) -> AfterRelaunch {
    guard let marker, marker.boot == boot else { return .skipped }
    let since = now.timeIntervalSince(marker.at)
    guard since < 3600 else { return .skipped }
    return .lockAgain(in: max(0, 60 - since))
}

/// When the Mac last started, in seconds since 1970.
public func bootTime() -> Int {
    var boot = timeval()
    var size = MemoryLayout<timeval>.size
    guard sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0 else { return 0 }
    return boot.tv_sec
}

public enum Shortcut: Equatable, Sendable { case lockMac, debugUnlock }

public struct Modifiers: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let control = Modifiers(rawValue: 1), option = Modifiers(rawValue: 2), command = Modifiers(rawValue: 4), shift = Modifiers(rawValue: 8)
}

/// The lock's own shortcuts. Matched by the key's place on the keyboard as well as by its letter,
/// so they work with layouts like Hebrew, where the Q key types "/".
public func shortcut(keyCode: UInt16, characters: String, modifiers: Modifiers) -> Shortcut? {
    let key = characters.lowercased()
    if modifiers == [.control, .command], keyCode == 12 || key == "q" { return .lockMac }
    if modifiers == [.control, .option, .command], keyCode == 32 || key == "u" { return .debugUnlock }
    return nil
}
