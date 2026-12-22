import Foundation
import ReadLockCore

let args = Array(CommandLine.arguments.dropFirst())
let usage = "usage: readlock hook          (reads a Claude Code hook event on stdin)\n       readlock passages <file>"

func fail() -> Never {
    FileHandle.standardError.write(Data((usage + "\n").utf8))
    exit(2)
}

switch args.first {
case "hook":
    // Whatever happens, exit 0 so Claude Code carries on.
    if let out = runHook(FileHandle.standardInput.readDataToEndOfFile(), environment: ProcessInfo.processInfo.environment) {
        FileHandle.standardOutput.write(Data((out + "\n").utf8))
    }
    exit(0)
case "passages":
    guard args.count == 2, let text = try? String(contentsOfFile: args[1], encoding: .utf8) else { fail() }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    FileHandle.standardOutput.write(try encoder.encode(passages(in: text)) + Data("\n".utf8))
default:
    fail()
}
