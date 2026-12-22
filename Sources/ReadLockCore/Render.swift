import Markdown

/// The document as HTML for the reading screen. Every passage carries data-passage="<id>" matching passages(in:),
/// and changed ones also class="changed". Raw HTML in the document is shown as text, and links as text with their address.
public func html(for markdown: String, changed: Set<Int>) -> String {
    var renderer = HTMLRenderer(passages: passages(in: markdown), changed: changed)
    return renderer.visit(Document(parsing: markdown))
}

public func escapeHTML(_ s: String) -> String {
    var out = ""
    out.reserveCapacity(s.count)
    for c in s {
        switch c {
        case "&": out += "&amp;"
        case "<": out += "&lt;"
        case ">": out += "&gt;"
        case "\"": out += "&quot;"
        case "'": out += "&#39;"
        default: out.append(c)
        }
    }
    return out
}

private struct HTMLRenderer: MarkupVisitor {
    let passages: [Passage]
    let changed: Set<Int>
    var next = 0

    init(passages: [Passage], changed: Set<Int>) {
        self.passages = passages
        self.changed = changed
    }

    /// The attributes of the next passage, if this element is it. Matching by line keeps the ids in step with passages(in:).
    mutating func passage(_ m: Markup, _ kind: Passage.Kind) -> String {
        guard next < passages.count, let line = m.range?.lowerBound.line, passages[next].line == line, passages[next].kind == kind else { return "" }
        let id = passages[next].id
        next += 1
        return " data-passage=\"\(id)\"" + (changed.contains(id) ? " class=\"changed\"" : "")
    }

    mutating func children(_ m: Markup) -> String {
        var out = ""
        for child in m.children { out += visit(child) }
        return out
    }

    mutating func defaultVisit(_ m: Markup) -> String { children(m) }

    mutating func visitHeading(_ h: Heading) -> String { "<h\(h.level)>\(children(h))</h\(h.level)>\n" }
    mutating func visitParagraph(_ p: Paragraph) -> String {
        let attributes = passage(p, p.parent is ListItem ? .listItem : .paragraph)
        return "<p\(attributes)>\(children(p))</p>\n"
    }
    mutating func visitBlockQuote(_ b: BlockQuote) -> String { "<blockquote>\(children(b))</blockquote>\n" }
    mutating func visitUnorderedList(_ l: UnorderedList) -> String { "<ul>\n\(children(l))</ul>\n" }
    mutating func visitOrderedList(_ l: OrderedList) -> String {
        "<ol\(l.startIndex == 1 ? "" : " start=\"\(l.startIndex)\"")>\n\(children(l))</ol>\n"
    }
    mutating func visitListItem(_ i: ListItem) -> String {
        let box = i.checkbox.map { $0 == .checked ? "☑ " : "☐ " } ?? ""
        return "<li>\(box)\(children(i))</li>\n"
    }
    mutating func visitCodeBlock(_ c: CodeBlock) -> String { "<pre\(passage(c, .code))><code>\(escapeHTML(c.code))</code></pre>\n" }
    mutating func visitHTMLBlock(_ h: HTMLBlock) -> String { "<pre class=\"raw\">\(escapeHTML(h.rawHTML))</pre>\n" }
    mutating func visitThematicBreak(_ t: ThematicBreak) -> String { "<hr>\n" }

    mutating func visitTable(_ t: Table) -> String {
        "<table>\n<thead>\(visit(t.head))</thead>\n<tbody>\n\(visit(t.body))</tbody>\n</table>\n"
    }
    mutating func visitTableHead(_ h: Table.Head) -> String {
        var cells = ""
        for cell in h.cells { cells += "<th>\(children(cell))</th>" }
        return "<tr>\(cells)</tr>"
    }
    mutating func visitTableBody(_ b: Table.Body) -> String { children(b) }
    mutating func visitTableRow(_ r: Table.Row) -> String {
        let attributes = passage(r, .tableRow)
        var cells = ""
        for cell in r.cells { cells += "<td>\(children(cell))</td>" }
        return "<tr\(attributes)>\(cells)</tr>\n"
    }

    mutating func visitText(_ t: Text) -> String { escapeHTML(t.string) }
    mutating func visitEmphasis(_ e: Emphasis) -> String { "<em>\(children(e))</em>" }
    mutating func visitStrong(_ s: Strong) -> String { "<strong>\(children(s))</strong>" }
    mutating func visitStrikethrough(_ s: Strikethrough) -> String { "<del>\(children(s))</del>" }
    mutating func visitInlineCode(_ c: InlineCode) -> String { "<code>\(escapeHTML(c.code))</code>" }
    mutating func visitInlineHTML(_ h: InlineHTML) -> String { escapeHTML(h.rawHTML) }
    mutating func visitSoftBreak(_ s: SoftBreak) -> String { "\n" }
    mutating func visitLineBreak(_ l: LineBreak) -> String { "<br>\n" }
    mutating func visitSymbolLink(_ s: SymbolLink) -> String { "<code>\(escapeHTML(s.destination ?? ""))</code>" }
    mutating func visitLink(_ l: Link) -> String {
        let address = escapeHTML(l.destination ?? "")
        if l.plainText == (l.destination ?? "") { return "<span class=\"url\">\(address)</span>" }
        return "\(children(l)) <span class=\"url\">(\(address))</span>"
    }
    mutating func visitImage(_ i: Image) -> String {
        "[\(escapeHTML(i.plainText))] <span class=\"url\">(\(escapeHTML(i.source ?? "")))</span>"
    }
}
