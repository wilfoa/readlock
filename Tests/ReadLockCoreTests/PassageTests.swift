import Testing
@testable import ReadLockCore

@Suite struct PassageTests {
    let doc = "# Title\n\nOne two.\n\n- a b\n  - café c\n- d\n\n| H | I |\n|---|---|\n| x | y |\n\n```\ncode\n```\n"

    @Test func splitsIntoPassagesInOrder() {
        #expect(passages(in: doc).map(\.text) == ["One two.", "a b", "café c", "d", "| x | y |", "``` code ```"])
        #expect(passages(in: doc).map(\.kind) == [.paragraph, .listItem, .listItem, .listItem, .tableRow, .code])
        #expect(passages(in: doc).map(\.id) == Array(0..<6))
    }

    @Test func windowsLineEndingsGiveTheSamePassages() {
        #expect(passages(in: doc.replacingOccurrences(of: "\n", with: "\r\n")) == passages(in: doc))
    }

    @Test func countsWords() {
        #expect(passages(in: doc).map(\.words) == [2, 2, 2, 1, 2, 1])
    }

    @Test func recordsTheLineEachPassageStartsOn() {
        #expect(passages(in: doc).map(\.line) == [3, 5, 6, 7, 11, 13])
    }

    @Test func emptyDocumentHasNoPassages() {
        #expect(passages(in: "").isEmpty)
    }

    @Test func multiLineParagraphIsSquashed() {
        #expect(passages(in: "First line\n  second   line.\n").map(\.text) == ["First line second line."])
    }

    @Test func accentsBeforeTheTextKeepColumnsRight() {
        #expect(passages(in: "> é\n\n- ü après\n").map(\.text) == ["é", "ü après"])
    }
}
