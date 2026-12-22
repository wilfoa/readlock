/// The larger of words added and words removed, and the ids of passages in `new` that weren't in `old` as written.
/// Word order doesn't count, so moving a passage changes nothing. Words are counted as wordCount counts them,
/// so table pipes and code fences don't add up to a review.
func changes(from old: [Passage], to new: [Passage]) -> (words: Int, passages: Set<Int>) {
    // Identical passages cancel out first, so a long document with a few edits stays cheap.
    var unmatched = Dictionary(old.map { ($0.text, 1) }, uniquingKeysWith: +)
    var edited: [Passage] = []
    for p in new {
        if let n = unmatched[p.text], n > 0 { unmatched[p.text] = n - 1 } else { edited.append(p) }
    }
    var bag: [Substring: Int] = [:]
    for (text, n) in unmatched where n > 0 {
        for w in text.split(whereSeparator: \.isWhitespace) where isWord(w) { bag[w, default: 0] += n }
    }
    var added = 0
    for p in edited {
        for w in p.text.split(whereSeparator: \.isWhitespace) where isWord(w) {
            if let n = bag[w], n > 0 { bag[w] = n - 1 } else { added += 1 }
        }
    }
    let removed = bag.values.reduce(0, +)
    return (max(added, removed), Set(edited.map(\.id)))
}
