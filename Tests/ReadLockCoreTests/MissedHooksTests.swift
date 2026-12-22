import Foundation
import Testing
@testable import ReadLockCore

@Suite struct MissedHooksTests {
    let doc = "/r/docs/superpowers/specs/2026-a.md"

    func line(_ d: [String: Any]) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: d), as: UTF8.self) }
    func base(_ type: String, _ session: String, _ entrypoint: String, sidechain: Bool = false) -> [String: Any] {
        ["type": type, "sessionId": session, "entrypoint": entrypoint, "isSidechain": sidechain]
    }
    func prompt(_ text: String, _ s: String = "s1", _ e: String = "cli") -> String {
        var d = base("user", s, e); d["message"] = ["role": "user", "content": text]; return line(d)
    }
    func write(_ path: String, _ s: String = "s1", _ e: String = "cli", sidechain: Bool = false) -> String {
        var d = base("assistant", s, e, sidechain: sidechain)
        d["message"] = ["role": "assistant", "stop_reason": "tool_use",
                        "content": [["type": "tool_use", "id": "t1", "name": "Write", "input": ["file_path": path, "content": "x"]]]]
        return line(d)
    }
    func result(_ s: String = "s1", _ e: String = "cli") -> String {
        var d = base("user", s, e); d["message"] = ["role": "user", "content": [["type": "tool_result", "tool_use_id": "t1", "content": "ok"]]]; return line(d)
    }
    func end(_ s: String = "s1", _ e: String = "cli") -> String {
        var d = base("assistant", s, e); d["message"] = ["role": "assistant", "stop_reason": "end_turn", "content": [["type": "text", "text": "Done."]]]; return line(d)
    }
    func interrupted(_ s: String = "s1") -> String {
        var d = base("user", s, "cli"); d["message"] = ["role": "user", "content": [["type": "text", "text": "[Request interrupted by user]"]]]; return line(d)
    }

    @Test func anUnseenSessionThatWroteADocumentAndEndedItsTurn() {
        let log = [prompt("write the spec"), write(doc), result(), end(), "{\"type\":\"last-prompt\"}", "not json"]
        #expect(missedHook(log: log, seen: []) == doc)
    }

    @Test func nothingForASeenSession() {
        #expect(missedHook(log: [prompt("go"), write(doc), result(), end()], seen: ["s1"]) == nil)
    }

    @Test func nothingForAnInterruptedTurn() {
        #expect(missedHook(log: [prompt("go"), write(doc), result(), interrupted()], seen: []) == nil)
    }

    @Test func nothingForAnSDKSession() {
        #expect(missedHook(log: [prompt("go", "s1", "sdk-cli"), write(doc, "s1", "sdk-cli"), result("s1", "sdk-cli"), end("s1", "sdk-cli")], seen: []) == nil)
    }

    @Test func nothingWhileTheTurnIsStillGoing() {
        #expect(missedHook(log: [prompt("go"), write(doc), result()], seen: []) == nil)
    }

    @Test func onlyTheLastTurnCounts() {
        #expect(missedHook(log: [prompt("go"), write(doc), result(), end(), prompt("thanks"), end()], seen: []) == nil)
    }

    @Test func nothingForFilesThatArentReviewed() {
        #expect(missedHook(log: [prompt("go"), write("/r/src/notes.md"), result(), end()], seen: []) == nil)
    }

    @Test func subagentLinesDontCount() {
        #expect(missedHook(log: [prompt("go"), write(doc, sidechain: true), end()], seen: []) == nil)
    }
}

@Suite struct SeenTests {
    @Test func marksAndListsSessions() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "rl-seen-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let seen = Seen(folder: folder)
        seen.mark("6be6365e-5561-460b-9abd-ddba262938f1")
        seen.mark("6be6365e-5561-460b-9abd-ddba262938f1")
        #expect(seen.sessions() == ["6be6365e-5561-460b-9abd-ddba262938f1"])
    }

    @Test func oddSessionIdsGetTheSameNameInEveryProcess() {
        // FNV-1a of "a/b", in base 36. Swift's hashValue changes from run to run, so it can't be used.
        #expect(sessionName("a/b") == "x-" + String(UInt64(0xe620_c319_0468_cf61), radix: 36))
        #expect(sessionName("abc-DEF_1") == "abc-DEF_1")
    }
}
