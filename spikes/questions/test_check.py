import copy, json, pathlib, re, subprocess, sys, tempfile, unittest

HERE = pathlib.Path(__file__).parent
DOC = """# Export
## Why
Support handles 40 requests a week by hand.
| Format | Who |
|---|---|
| CSV | everyone |
```sh
export   --format csv
```
The file is emailed
to the user as a link. Exports stop at 10,000 rows.
"""

def claim(topic, quote):
    return {"topic": topic, "quote": quote,
            "first": {"text": "a", "answer": True}, "second": {"text": "b", "answer": False}}

GOOD = {
    "reading_minutes": 1, "why_stated": True,
    "decisions": [{"question": q, "options": ["x", "y"], "document_choice": "x", "reason": "r",
                   "quote": "Exports stop at 10,000 rows."} for q in "123"],
    "claims": [claim("what", "The file is emailed to the user as a link."),
               claim("why", "Support handles 40 requests a week by hand."),
               claim("change", "| CSV | everyone |"), claim("change", "export --format csv"),
               claim("risk", "Exports stop at 10,000 rows."), claim("what", "| CSV | everyone |")],
}

class Check(unittest.TestCase):
    def run_check(self, data, doc=DOC):
        with tempfile.TemporaryDirectory() as d:
            (pathlib.Path(d)/"d.md").write_text(doc); (pathlib.Path(d)/"q.json").write_text(json.dumps(data))
            r = subprocess.run([sys.executable, str(HERE/"check.py"), f"{d}/d.md", f"{d}/q.json"], capture_output=True, text=True)
        self.assertNotIn("Traceback", r.stderr)
        return r.returncode, r.stdout
    def bad(self, change, expect, doc=DOC):
        data = copy.deepcopy(GOOD); change(data)
        code, out = self.run_check(data, doc)
        self.assertEqual(code, 1, out); self.assertIn(expect, out)

    def test_good_file_passes_with_table_code_and_wrapped_quotes(self):
        self.assertEqual(self.run_check(GOOD)[0], 0)
    def test_invented_claim_quote_fails(self):
        self.bad(lambda d: d["claims"][0].update(quote="The file is faxed."), "claim 1: quote not in document")
    def test_invented_decision_quote_fails(self):
        self.bad(lambda d: d["decisions"][1].update(quote="Nope."), "decision 2: quote not in document")
    def test_empty_quote_fails(self):
        self.bad(lambda d: d["claims"][0].update(quote=" "), "claim 1: quote not in document")
    def test_too_few_decisions_fails(self):
        self.bad(lambda d: d["decisions"].pop(), "2 decisions, expected 3 to 5")
    def test_choice_missing_from_options_fails(self):
        self.bad(lambda d: d["decisions"][0].update(document_choice="z"), "decision 1: document_choice is not one of its options")
    def test_wrong_number_of_claims_fails(self):
        self.bad(lambda d: d["claims"].pop(), "5 claims, expected 6")
    def test_long_document_needs_more_claims(self):
        self.bad(lambda d: None, "6 claims, expected 8", DOC + "word " * 4100)
    def test_claims_are_capped_at_ten(self):
        self.bad(lambda d: None, "6 claims, expected 10", DOC + "word " * 20000)
    def test_missing_topic_fails(self):
        self.bad(lambda d: d["claims"][4].update(topic="what"), "no claim about risk")
    def test_missing_why_fails_when_the_document_gives_a_reason(self):
        self.bad(lambda d: d["claims"][1].update(topic="what"), "no claim about why")
    def test_missing_why_is_fine_when_no_reason_is_given(self):
        data = copy.deepcopy(GOOD); data["why_stated"] = False; data["claims"][1]["topic"] = "what"
        self.assertEqual(self.run_check(data)[0], 0)

class Pick(unittest.TestCase):
    """pick.py turns true/false pairs into claims, choosing at random which version is shown."""
    PAIRS = {"claims": [{"topic": "what", "quote": "q", "first": {"if_true": f"T{i}", "if_false": f"F{i}"},
                         "second": {"if_true": f"t{i}", "if_false": f"f{i}"}} for i in range(200)]}
    def pick(self):
        r = subprocess.run([sys.executable, str(HERE/"pick.py")], input=json.dumps(self.PAIRS), capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(r.stdout)["claims"]
    def test_the_answer_matches_the_version_shown(self):
        for i, c in enumerate(self.pick()):
            self.assertEqual(c["first"], {"text": f"T{i}" if c["first"]["answer"] else f"F{i}", "answer": c["first"]["answer"]})
            self.assertEqual(c["second"]["text"], f"t{i}" if c["second"]["answer"] else f"f{i}")
            self.assertEqual((c["topic"], c["quote"]), ("what", "q"))
    def test_answers_are_balanced_and_the_second_does_not_follow_the_first(self):
        claims = self.pick()
        self.assertTrue(70 < sum(c["first"]["answer"] for c in claims) < 130)
        self.assertTrue(70 < sum(c["first"]["answer"] == c["second"]["answer"] for c in claims) < 130)

class Judge(unittest.TestCase):
    def page(self, quote):
        data = copy.deepcopy(GOOD); data["decisions"][0]["quote"] = quote
        with tempfile.TemporaryDirectory() as d:
            (pathlib.Path(d)/"doc.m.json").write_text(json.dumps(data))
            subprocess.run([sys.executable, str(HERE/"judge.py"), f"{d}/page.html", f"{d}/doc.m.json"], check=True)
            return (pathlib.Path(d)/"page.html").read_text()
    def test_marks_are_not_shared_between_pages_of_the_same_size(self):
        keys = [re.search(r"key='(judge:[^']*)'", self.page(q)).group(1) for q in ("one", "one", "two")]
        self.assertEqual(keys[0], keys[1]); self.assertNotEqual(keys[0], keys[2])
    def test_forgetting_the_output_name_does_not_overwrite_the_questions(self):
        with tempfile.TemporaryDirectory() as d:
            files = [pathlib.Path(d)/"a.json", pathlib.Path(d)/"b.json"]
            for f in files: f.write_text(json.dumps(GOOD))
            r = subprocess.run([sys.executable, str(HERE/"judge.py"), *map(str, files)], capture_output=True, text=True)
            self.assertNotEqual(r.returncode, 0); self.assertEqual(json.loads(files[0].read_text()), GOOD)
    def test_a_decision_shows_its_reason_and_its_quote(self):
        page = self.page("a <quoted> line")
        self.assertIn("</span> r</p>", page); self.assertIn("a &lt;quoted&gt; line", page)

if __name__ == "__main__":
    unittest.main()
