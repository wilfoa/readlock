import Foundation
import Testing
@testable import ReadLockCore

@Suite struct RenderTests {
    let shapes = "# Title\n\nOne two.\n\n> Quoted *line*.\n\n- a b\n  - café c\n- d\n\n1. first\n\n| H | I |\n|---|---|\n| x | y |\n| z | w |\n\n```swift\nlet x = 1 < 2\n```\n\n---\n\nLast **bold** line.\n"

    func ids(_ html: String) -> [Int] {
        html.matches(of: /data-passage="(\d+)"/).map { Int($0.1)! }
    }

    @Test func escapesHTMLInTheDocument() {
        let out = html(for: "Hi <script>alert(1)</script> there.\n\n<div onclick=\"x()\">block</div>\n", changed: [])
        #expect(!out.contains("<script>"))
        #expect(!out.contains("<div onclick"))
        #expect(out.contains("&lt;script&gt;alert(1)&lt;/script&gt;"))
        #expect(out.contains("&lt;div onclick=&quot;x()&quot;&gt;block&lt;/div&gt;"))
    }

    @Test func linksBecomeTextWithTheirAddress() {
        let out = html(for: "See [the docs](https://example.com/a?b=1&c=2) and <https://x.y>.\n", changed: [])
        #expect(!out.contains("<a "))
        #expect(!out.contains("href"))
        #expect(out.contains("the docs <span class=\"url\">(https://example.com/a?b=1&amp;c=2)</span>"))
        #expect(out.contains("<span class=\"url\">https://x.y</span>"))
    }

    @Test func passageIdsMatchThePassages() {
        let out = html(for: shapes, changed: [])
        #expect(ids(out) == Array(0..<passages(in: shapes).count))
        #expect(out.contains("<tr data-passage=\"6\">"))
        #expect(out.contains("<pre data-passage=\"8\">"))
        #expect(out.contains("<th>H</th>"))
        #expect(out.contains("<h1>Title</h1>"))
    }

    @Test func marksChangedPassages() {
        let out = html(for: shapes, changed: [1, 6])
        #expect(out.contains("<blockquote><p data-passage=\"1\" class=\"changed\">"))
        #expect(out.contains("<tr data-passage=\"6\" class=\"changed\">"))
        #expect(!out.contains("data-passage=\"0\" class=\"changed\""))
    }

    @Test func keepsInlineFormatting() {
        let out = html(for: "A *b* **c** `d<e>` ~~f~~.\n", changed: [])
        #expect(out.contains("A <em>b</em> <strong>c</strong> <code>d&lt;e&gt;</code> <del>f</del>."))
    }
}

@Suite struct CountdownTests {
    let t0 = Date(timeIntervalSince1970: 1_000)
    func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }

    @Test func countsDown() {
        let c = Countdown(seconds: 60, start: t0)
        #expect(c.left(at: at(15)) == 45)
        #expect(c.left(at: at(90)) == 0)
    }

    @Test func pausingStopsTheClock() {
        var c = Countdown(seconds: 60, start: t0)
        c.pause("locked", at: at(10))
        #expect(c.left(at: at(25)) == 50)
        c.resume("locked", at: at(40))
        #expect(c.left(at: at(40)) == 50)
        #expect(c.left(at: at(50)) == 40)
    }

    @Test func pausingTwiceOrResumingUnpausedChangesNothing() {
        var c = Countdown(seconds: 60, start: t0)
        c.resume("locked", at: at(5))
        c.pause("locked", at: at(10)); c.pause("locked", at: at(20))
        c.resume("locked", at: at(30))
        #expect(c.left(at: at(30)) == 50)
    }

    @Test func staysPausedWhileAnyReasonHolds() {
        // The display wakes while macOS still asks for the password: still paused.
        var c = Countdown(seconds: 60, start: t0)
        c.pause("locked", at: at(10))
        c.pause("asleep", at: at(11))
        c.resume("asleep", at: at(20))
        #expect(c.isPaused)
        #expect(c.left(at: at(30)) == 50)
        c.resume("locked", at: at(30))
        #expect(c.left(at: at(40)) == 40)
    }

    @Test func aLockThatStartsWhileYouAreAwayStartsPaused() {
        var c = Countdown(seconds: 60, start: t0, away: ["locked"])
        #expect(c.left(at: at(600)) == 60)
        c.resume("locked", at: at(600))
        #expect(c.left(at: at(615)) == 45)
    }
}
