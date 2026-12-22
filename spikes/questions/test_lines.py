import json, os, pathlib, shutil, subprocess, sys, tempfile, unittest

HERE = pathlib.Path(__file__).parent
sys.path.insert(0, str(HERE))
import lines

def passage(i, text, kind="paragraph"):
    return {"id": i, "kind": kind, "text": text, "words": len(text.split()), "line": i + 1}

PASSAGES = [passage(0, "Support handles 40 requests a week by hand."),
            passage(1, "**CSV** for everyone, sent as a link.", "listItem"),
            passage(2, "| CSV | everyone |", "tableRow"),
            passage(3, "Exports stop at 10,000 rows, and larger ones fail.")]

def q(topic, answers, text="?"):
    return {"topic": topic, "question": text, "answers": answers}

def questions(*items, why=True):
    return {"why_stated": why, "questions": list(items)}

def picks(*ids):
    return {"picks": [{"question": n, "passage": p} for n, p in enumerate(ids, 1)]}

class Keep(unittest.TestCase):
    def test_keeps_a_question_the_checker_answered_right(self):
        kept = lines.keep(PASSAGES, questions(q("risk", ["larger ones fail."])), picks(3), need=0)
        self.assertEqual(kept["questions"], [q("risk", [3])])
        self.assertTrue(kept["ok"])

    def test_drops_an_invented_quote(self):
        kept = lines.keep(PASSAGES, questions(q("risk", ["larger ones fail.", "Exports are faxed."])), picks(3), need=0)
        self.assertEqual(kept["questions"], [])
        self.assertEqual(kept["dropped"], [{"question": 1, "reason": "quote not in any passage: Exports are faxed."}])

    def test_drops_a_question_the_checker_answered_wrong(self):
        kept = lines.keep(PASSAGES, questions(q("risk", ["larger ones fail."])), picks(0), need=0)
        self.assertEqual(kept["dropped"], [{"question": 1, "reason": "the checker picked passage 0"}])

    def test_drops_a_question_the_checker_skipped(self):
        kept = lines.keep(PASSAGES, questions(q("risk", ["larger ones fail."])), {"picks": []}, need=0)
        self.assertEqual(kept["dropped"], [{"question": 1, "reason": "the checker gave no pick"}])

    def test_every_listed_passage_counts(self):
        kept = lines.keep(PASSAGES, questions(q("what", ["CSV", "Exports stop"])), picks(2), need=0)
        self.assertEqual(kept["questions"][0]["answers"], [1, 2, 3])

    def test_ignores_whitespace_and_list_bullets(self):
        kept = lines.keep(PASSAGES, questions(q("what", ["- **CSV** for\n  everyone,"])), picks(1), need=0)
        self.assertEqual(kept["questions"][0]["answers"], [1])

    def test_needs_the_game_count_plus_a_spare(self):
        two = questions(q("what", ["**CSV** for"]), q("risk", ["larger ones fail."]))
        self.assertFalse(lines.keep(PASSAGES, two, picks(1, 3), need=2)["ok"])
        self.assertTrue(lines.keep(PASSAGES, two, picks(1, 3), need=1)["ok"])

    def test_reports_missing_topics(self):
        kept = lines.keep(PASSAGES, questions(q("risk", ["larger ones fail."])), picks(3), need=0)
        self.assertEqual(kept["missing_topics"], ["what", "why", "change"])
        kept = lines.keep(PASSAGES, questions(q("risk", ["larger ones fail."]), why=False), picks(3), need=0)
        self.assertEqual(kept["missing_topics"], ["what", "change"])

class Match(unittest.TestCase):
    def test_finds_the_planted_passage(self):
        self.assertEqual(lines.best_match(PASSAGES, "When do exports stop?"), 3)

    def test_rarer_words_count_more(self):
        ps = [passage(0, "red blue"), passage(1, "red green"), passage(2, "red yellow"), passage(3, "teal")]
        self.assertEqual(lines.best_match(ps, "red teal"), 3)

    def test_scores_kept_questions(self):
        kept = {"questions": [q("risk", [3], "When do exports stop?"), q("why", [0], "When do exports stop?")]}
        self.assertEqual(lines.match(PASSAGES, kept), {"right": 1, "of": 2})

class Numbered(unittest.TestCase):
    def test_lists_passages_and_questions_without_answers(self):
        text = lines.numbered(PASSAGES, questions(q("risk", ["larger ones fail."], "What breaks?")))
        self.assertIn("[3] Exports stop at 10,000 rows, and larger ones fail.", text)
        self.assertIn("1. What breaks?", text)
        self.assertNotIn("larger ones fail.\n</questions>", text)

class Script(unittest.TestCase):
    """lines.sh against a stand-in claude that replays canned replies in order."""

    def setUp(self):
        self.t = pathlib.Path(tempfile.mkdtemp()); self.addCleanup(shutil.rmtree, self.t)
        (self.t / "bin").mkdir(); (self.t / "replies").mkdir()
        stub = self.t / "bin" / "claude"
        stub.write_text('#!/bin/bash\nn=$(( $(cat "$REPLIES/n" 2>/dev/null || echo 0) + 1 )); echo $n > "$REPLIES/n"\n'
                        'cat > "$REPLIES/input-$n"; cat "$REPLIES/$n" 2>/dev/null\n')
        stub.chmod(0o755)
        (self.t / "d.md").write_text("Support handles 40 requests a week by hand.\n\n- **CSV** for everyone, sent as a link.\n\n"
                                     "| Format | Who |\n|---|---|\n| CSV | everyone |\n\nExports stop at 10,000 rows, and larger ones fail.\n")
        (self.t / "r.txt").write_text("please export")
        self.env = dict(os.environ, PATH=f"{self.t / 'bin'}:{os.environ['PATH']}", REPLIES=str(self.t / "replies"), OUT_DIR=str(self.t / "out"))

    def reply(self, n, body):
        (self.t / "replies" / str(n)).write_text(json.dumps({"structured_output": body}))

    def run_lines(self):
        r = subprocess.run([str(HERE / "lines.sh"), str(self.t / "d.md"), str(self.t / "r.txt"), "m"], env=self.env, capture_output=True, text=True)
        meta = json.loads((self.t / "out" / "d.m.lines.meta.json").read_text())
        return r.returncode, meta

    def test_writes_then_checks_and_keeps(self):
        good = questions(*[q("risk", ["larger ones fail."])] * 7)
        self.reply(1, good); self.reply(2, picks(*[3] * 7))
        code, meta = self.run_lines()
        self.assertEqual((code, meta["ok"], meta["attempts"], meta["need"], meta["kept"]), (0, True, 1, 6, 7))
        self.assertIn("exactly 9.", (self.t / "replies" / "input-1").read_text())
        self.assertIn("[3] Exports stop", (self.t / "replies" / "input-2").read_text())

    def test_too_few_left_retries_once_with_the_reasons(self):
        bad = questions(*[q("risk", ["Exports are faxed."])] * 7)
        self.reply(1, bad); self.reply(2, picks(*[3] * 7)); self.reply(3, bad); self.reply(4, picks(*[3] * 7))
        code, meta = self.run_lines()
        self.assertEqual((code, meta["ok"], meta["attempts"], meta["kept"]), (1, False, 2, 0))
        self.assertIn("question 1: quote not in any passage: Exports are faxed.", (self.t / "replies" / "input-3").read_text())


import play

class Play(unittest.TestCase):
    def test_puts_headings_between_passages_by_line(self):
        doc = "# Title\n\nFirst.\n\n## Risks\n\nSecond.\n"
        items = play.layout(doc, [passage(0, "First.") | {"line": 3}, passage(1, "Second.") | {"line": 7}])
        self.assertEqual([(i["kind"], i["text"]) for i in items],
                         [("heading", "Title"), ("paragraph", "First."), ("heading", "Risks"), ("paragraph", "Second.")])

    def test_ignores_hashes_inside_code(self):
        doc = "```\n# not a heading\n```\n"
        self.assertEqual(play.layout(doc, [passage(0, "``` # not a heading ```", "code") | {"line": 1}])[0]["kind"], "code")
        self.assertEqual(len(play.layout(doc, [passage(0, "x", "code") | {"line": 1}])), 1)

    def test_shows_table_headers_without_making_them_clickable(self):
        doc = "| Size | Time |\n|---|---|\n| big | 4 s |\n"
        items = play.layout(doc, [passage(0, "| big | 4 s |", "tableRow") | {"line": 3}])
        self.assertEqual([i["kind"] for i in items], ["tableHead", "tableRow"])
        self.assertNotIn("data-id", play.render(items[0]))
        self.assertIn("<span>Size</span>", play.render(items[0]))

    def test_shows_text_not_markup(self):
        html = play.inline("<script>x</script> **bold** `code` [link](http://a)")
        self.assertEqual(html, "&lt;script&gt;x&lt;/script&gt; <b>bold</b> <code>code</code> link")

    def test_report_adds_up(self):
        rows = [{"doc": "a", "right": True, "ms": 10000, "mark": "fair"}, {"doc": "a", "right": False, "ms": 30000, "mark": "unfair"},
                {"doc": "b", "right": True, "ms": 20000, "mark": "fair"}, {"doc": "b", "right": True, "ms": 20000, "mark": "trivial"}]
        r = play.report(rows)
        self.assertEqual(r["all"], {"questions": 4, "fair": 2, "unfair": 1, "trivial": 1, "fair_share": 0.5, "right": 3, "median_seconds": 20.0})
        self.assertEqual(r["a"]["right"], 1)

if __name__ == "__main__":
    unittest.main()
