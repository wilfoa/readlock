import Foundation
import Testing
@testable import ReadLockCore

/// A document of `count` paragraphs, each `size` distinct words.
func document(_ count: Int, size: Int = 10, tag: String = "w") -> String {
    (0..<count).map { p in (0..<size).map { "\(tag)\(p)x\($0)" }.joined(separator: " ") + "." }.joined(separator: "\n\n")
}

func changedWords(from old: String, to new: String) -> Int { changes(from: passages(in: old), to: passages(in: new)).words }
func changedPassages(from old: String, to new: String) -> Set<Int> { changes(from: passages(in: old), to: passages(in: new)).passages }

@Suite struct ChangesTests {
    @Test func countsTheLargerOfAddedAndRemoved() {
        #expect(changedWords(from: "one two three", to: "one two three") == 0)
        #expect(changedWords(from: "one two three", to: "one two three four five") == 2)
        #expect(changedWords(from: "one two three four five", to: "one six") == 4)
    }

    @Test func tablePipesAndCodeFencesArentWords() {
        #expect(changedWords(from: "Intro.", to: "Intro.\n\n| a | b |\n|---|---|\n| c | d |") == 2)   // the body row's c and d
        #expect(changedWords(from: "Intro.", to: "Intro.\n\n```\nx = { }\n```") == 1)
    }

    @Test func movingAParagraphChangesNothing() {
        #expect(changedWords(from: "First one.\n\nSecond one.", to: "Second one.\n\nFirst one.") == 0)
    }

    @Test func marksOnlyNewOrEditedPassages() {
        let old = "Keep this.\n\nEdit this.\n\n- list item"
        let new = "Keep this.\n\nEdit this now.\n\n- list item\n- new item"
        #expect(changedPassages(from: old, to: new) == [1, 3])
    }

    @Test func aRepeatedPassageCountsOnce() {
        #expect(changedPassages(from: "Same.", to: "Same.\n\nSame.") == [1])
    }

    @Test func elevenThousandWordsUnder200ms() {
        let old = document(1100), new = document(1090) + "\n\n" + document(10, tag: "n")
        let start = ContinuousClock.now
        #expect(changedWords(from: old, to: new) == 100)
        #expect(changedPassages(from: old, to: new).count == 10)
        #expect(ContinuousClock.now - start < .milliseconds(200))
    }
}
