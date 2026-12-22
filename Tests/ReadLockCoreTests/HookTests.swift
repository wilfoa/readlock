import Foundation
import Testing
@testable import ReadLockCore

func hookInput(_ json: String) throws -> HookInput { try JSONDecoder().decode(HookInput.self, from: Data(json.utf8)) }

@Suite struct GateTests {
    let doc = ["/r/docs/a-design.md"]
    func stop(_ extra: String = "") throws -> HookInput {
        try hookInput(#"{"session_id": "s1", "hook_event_name": "Stop", "stop_hook_active": false\#(extra)}"#)
    }

    @Test func aPersonsSessionWithANotedDocumentAsks() throws {
        #expect(gate(try stop(), entrypoint: "cli", noted: doc, ralphSession: nil) == .ask(documents: doc))
    }
    @Test func nothingNotedPasses() throws {
        #expect(gate(try stop(), entrypoint: "cli", noted: [], ralphSession: nil) == .pass)
    }
    @Test func claudeDashPPasses() throws {
        #expect(gate(try stop(), entrypoint: "sdk-cli", noted: doc, ralphSession: nil) == .pass)
        #expect(gate(try stop(), entrypoint: "sdk-ts", noted: doc, ralphSession: nil) == .pass)
    }
    @Test func anUnknownEntrypointCountsAsAPerson() throws {
        #expect(gate(try stop(), entrypoint: nil, noted: doc, ralphSession: nil) == .ask(documents: doc))
    }
    @Test(arguments: ["shell", "monitor"]) func backgroundShellsDontHoldItOff(_ type: String) throws {
        let input = try stop(#", "background_tasks": [{"id": "1", "type": "\#(type)", "status": "running", "description": "dev server"}]"#)
        #expect(gate(input, entrypoint: "cli", noted: doc, ralphSession: nil) == .ask(documents: doc))
    }
    @Test(arguments: ["subagent", "workflow", "teammate", "MCP task"]) func otherBackgroundWorkPasses(_ type: String) throws {
        let input = try stop(#", "background_tasks": [{"id": "1", "type": "\#(type)", "status": "running", "description": "x"}]"#)
        #expect(gate(input, entrypoint: "cli", noted: doc, ralphSession: nil) == .pass)
    }
    @Test func aScheduledWakeupPasses() throws {
        let input = try stop(#", "session_crons": [{"id": "c", "schedule": "*/5 * * * *", "recurring": true, "prompt": "go"}]"#)
        #expect(gate(input, entrypoint: "cli", noted: doc, ralphSession: nil) == .pass)
    }
    @Test func thisSessionsRalphLoopPasses() throws {
        #expect(gate(try stop(), entrypoint: "cli", noted: doc, ralphSession: "s1") == .pass)
        #expect(gate(try stop(), entrypoint: "cli", noted: doc, ralphSession: "") == .pass)
        #expect(gate(try stop(), entrypoint: "cli", noted: doc, ralphSession: "other") == .ask(documents: doc))
    }
    @Test func aSubagentsQuestionPasses() throws {
        let input = try hookInput(#"{"session_id": "s1", "hook_event_name": "PreToolUse", "tool_name": "AskUserQuestion", "agent_id": "a1", "tool_input": {}}"#)
        #expect(gate(input, entrypoint: "cli", noted: doc, ralphSession: nil) == .pass)
    }
    @Test func aContinuedTurnStillAsks() throws {
        let active = try hookInput(#"{"session_id": "s1", "hook_event_name": "Stop", "stop_hook_active": true}"#)
        #expect(gate(active, entrypoint: "cli", noted: doc, ralphSession: nil) == .ask(documents: doc))
    }
}

@Suite struct HookOutputTests {
    let docs = ["/r/docs/a-design.md", "/r/docs/b-plan.md"]
    let message = "The user reviewed /r/docs/a-design.md and /r/docs/b-plan.md in ReadLock and approved. Take your normal next step. If it needs a decision from them, ask."

    func json(_ s: String?) throws -> [String: Any] { try JSONSerialization.jsonObject(with: Data((s ?? "").utf8)) as! [String: Any] }

    @Test func noVerdictSaysNothing() {
        #expect(hookOutput(event: "Stop", verdict: .none, documents: docs) == nil)
        #expect(hookOutput(event: "PreToolUse", verdict: .none, documents: docs) == nil)
    }
    @Test func approvedOnStopMakesClaudeContinue() throws {
        let out = try json(hookOutput(event: "Stop", verdict: .approved, documents: docs))
        #expect(out["decision"] as? String == "block")
        #expect(out["reason"] as? String == message)
    }
    @Test func approvedOnAQuestionAddsContext() throws {
        let out = try json(hookOutput(event: "PreToolUse", verdict: .approved, documents: docs))
        let specific = out["hookSpecificOutput"] as? [String: Any]
        #expect(specific?["hookEventName"] as? String == "PreToolUse")
        #expect(specific?["additionalContext"] as? String == message)
        #expect(specific?["permissionDecision"] == nil)
    }
}

@Suite struct HookInputTests {
    @Test func readsARealStopEvent() throws {
        let input = try hookInput(#"{"session_id":"9c25","transcript_path":"/t.jsonl","cwd":"/w","scratchpad_dir":"/s","prompt_id":"p","permission_mode":"bypassPermissions","effort":{"level":"high"},"model":"claude-sonnet-5-5","context_window":{"context_window_size":1000000},"hook_event_name":"Stop","stop_hook_active":false,"last_assistant_message":"done","background_tasks":[],"session_crons":[]}"#)
        #expect(input.session_id == "9c25")
        #expect(input.cwd == "/w")
        #expect(input.background_tasks?.isEmpty == true)
    }
    @Test func readsARealPostToolUseEvent() throws {
        let input = try hookInput(#"{"session_id":"s","hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"echo hi > x-design.md","description":"d"},"tool_response":{"stdout":""},"tool_use_id":"t","duration_ms":354}"#)
        #expect(input.tool_input?.command == "echo hi > x-design.md")
        #expect(input.duration_ms == 354)
    }
    @Test func onlySessionAndEventAreRequired() throws {
        #expect(throws: (any Error).self) { try hookInput(#"{"hook_event_name":"Stop"}"#) }
        #expect(try hookInput(#"{"session_id":"s","hook_event_name":"Stop"}"#).tool_name == nil)
    }
}

@Suite struct RalphTests {
    @Test func readsTheSessionFromTheStateFile() {
        #expect(ralphLoopSession("---\niteration: 2\nsession_id: abc-1\n---\nprompt") == "abc-1")
    }
    @Test func anOldStateFileWithoutASessionMeansEverySession() {
        #expect(ralphLoopSession("---\niteration: 2\n---\nprompt") == "")
    }
}

@Suite struct ShellPathTests {
    @Test func findsMarkdownPathsInACommand() {
        let paths = markdownPaths(in: #"cat a.md > 'docs/x-design.md' && cp "/abs/b-plan.md" ../c.MD; echo notes.mdx"#, cwd: "/w/p")
        #expect(paths == ["/w/p/a.md", "/w/p/docs/x-design.md", "/abs/b-plan.md", "/w/c.MD"])
    }
    @Test func findsAPathAfterAnEqualsSign() {
        #expect(markdownPaths(in: "tool --out=docs/x-plan.md", cwd: "/w") == ["/w/docs/x-plan.md"])
    }
}
