import Foundation
import Testing
@testable import ReadLockCore

@Suite struct HistoryTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "history-\(UUID().uuidString)")
    let path = "/r/docs/a-plan.md"
    let base = document(40)

    @Test func aNewDocumentIsAFullReview() {
        #expect(History(folder: folder).review(for: path, text: base) == .full)
    }

    @Test func knowsTheDocumentYouHadLast() {
        let h = History(folder: folder)
        #expect(h.latest == nil)
        h.record(path: "/r/old-plan.md", text: "one two three", outcome: .closed)
        h.record(path: "/r/new-plan.md", text: "one two", outcome: .approved)
        #expect(h.latest?.name == "new-plan.md" && h.latest?.words == 2)
    }

    @Test func unchangedNeedsNothing() {
        let h = History(folder: folder)
        h.record(path: path, text: base, outcome: .closed)
        #expect(h.review(for: path, text: base) == .none)
    }

    @Test func under300ChangedWordsOnlyNotifies() {
        let h = History(folder: folder)
        h.record(path: path, text: base, outcome: .approved)
        #expect(h.review(for: path, text: base + "\n\n" + document(1, size: 299, tag: "n")) == .notify(changedWords: 299))
    }

    @Test func at300ChangedWordsReviewsTheChanges() {
        let h = History(folder: folder)
        h.record(path: path, text: base, outcome: .approved)
        #expect(h.review(for: path, text: base + "\n\n" + document(1, size: 300, tag: "n")) == .changes(passages: [40]))
    }

    @Test func aRevisionThatOnlyRemovedTextHasNothingToRead() {
        let h = History(folder: folder)
        h.record(path: path, text: base, outcome: .approved)
        let shorter = document(5)                                  // 35 of the 40 passages gone: 350 words
        #expect(h.review(for: path, text: shorter) == .removed(words: 350))
        h.accept(path: path, text: shorter)                        // so later edits are measured from the shorter text
        #expect(h.review(for: path, text: shorter) == .none)
    }

    @Test func smallEditsAddUp() {
        let h = History(folder: folder)
        h.record(path: path, text: base, outcome: .approved)
        let once = base + "\n\n" + document(1, size: 150, tag: "n")
        #expect(h.review(for: path, text: once) == .notify(changedWords: 150))
        #expect(h.review(for: path, text: once + "\n\n" + document(1, size: 150, tag: "m")) == .changes(passages: [40, 41]))
    }

    @Test func aSkippedVersionIsNotAskedAgain() {
        let h = History(folder: folder)
        h.record(path: path, text: base, outcome: .skipped)
        #expect(h.review(for: path, text: base) == .none)
    }

    @Test func survivesBeingReopened() {
        History(folder: folder).record(path: path, text: base, outcome: .closed)
        #expect(History(folder: folder).review(for: path, text: base) == .none)
    }

    @Test func keepsItsFolderPrivate() throws {
        History(folder: folder).record(path: path, text: base, outcome: .closed)
        let mode = try FileManager.default.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int
        #expect(mode == 0o700)
    }

    @Test func aCorruptFileIsSetAside() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{not json".utf8).write(to: folder.appending(path: "history.json"))
        let h = History(folder: folder)
        #expect(h.review(for: path, text: base) == .full)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.contains { $0.hasPrefix("history.json.corrupt-") })
    }
}
