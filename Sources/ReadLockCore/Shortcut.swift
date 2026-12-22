import Foundation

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
