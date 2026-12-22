import Markdown

/// A part of a document you can point at: a paragraph, list item, table row or code block.
public struct Passage: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case paragraph, listItem, tableRow, code }
    public let id: Int
    public let kind: Kind
    /// The Markdown as written, with whitespace squashed.
    public let text: String
    public let words: Int
    /// The line it starts on, counted from 1.
    public let line: Int
}

public func passages(in markdown: String) -> [Passage] {
    // Split the bytes, not the Characters: in a String "\r\n" is one Character, so a CRLF document would be one line.
    var walker = PassageWalker(lines: markdown.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false).map { Array($0) })
    walker.visit(Document(parsing: markdown))
    return walker.found
}

public func squash(_ text: some StringProtocol) -> String {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

/// Words are runs of non-space text with at least one letter or digit, so table pipes and code fences don't count.
public func wordCount(_ text: some StringProtocol) -> Int {
    text.split(whereSeparator: \.isWhitespace).count { isWord($0) }
}

func isWord(_ token: some StringProtocol) -> Bool { token.contains { $0.isLetter || $0.isNumber } }

private struct PassageWalker: MarkupWalker {
    let lines: [[UInt8]]
    var found: [Passage] = []

    mutating func visitParagraph(_ p: Paragraph) { add(p, p.parent is ListItem ? .listItem : .paragraph) }
    mutating func visitTableRow(_ r: Table.Row) { add(r, .tableRow, wholeLines: true) }
    mutating func visitCodeBlock(_ c: CodeBlock) { add(c, .code) }
    mutating func visitTableHead(_ h: Table.Head) {}
    mutating func visitHeading(_ h: Heading) {}

    private mutating func add(_ markup: Markup, _ kind: Passage.Kind, wholeLines: Bool = false) {
        guard let range = markup.range else { return }
        let text = squash(source(range, wholeLines: wholeLines))
        guard !text.isEmpty else { return }
        found.append(Passage(id: found.count, kind: kind, text: text, words: wordCount(text), line: range.lowerBound.line))
    }

    /// swift-markdown counts columns in UTF-8 bytes, from 1, with an exclusive end.
    private func source(_ range: SourceRange, wholeLines: Bool) -> String {
        let first = range.lowerBound.line - 1, last = min(range.upperBound.line - 1, lines.count - 1)
        guard first >= 0, first <= last else { return "" }
        let indent = wholeLines ? 0 : range.lowerBound.column - 1
        return (first...last).map { n in
            let line = lines[n]
            // Later lines repeat the container's prefix (indentation, "> "): drop as much of it as is there.
            let start = n == first ? min(indent, line.count) : line.prefix(indent).prefix { $0 == 32 || $0 == 9 || $0 == 62 }.count
            let end = n == last && !wholeLines ? min(max(range.upperBound.column - 1, start), line.count) : line.count
            return String(decoding: line[start..<end], as: UTF8.self)
        }.joined(separator: "\n")
    }
}
