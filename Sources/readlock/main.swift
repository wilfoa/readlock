import Foundation
import ReadLockCore

let args = Array(CommandLine.arguments.dropFirst())

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}

switch args.first {
case "passages":
    guard args.count == 2, let text = try? String(contentsOfFile: args[1], encoding: .utf8) else { fail("usage: readlock passages <file>") }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    FileHandle.standardOutput.write(try encoder.encode(passages(in: text)) + Data("\n".utf8))
default:
    fail("usage: readlock passages <file>")
}
