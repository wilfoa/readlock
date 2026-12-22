A developer is about to approve the document below, or several that belong together: a spec or plan written by an AI. Too often they approve without understanding it. Write a short quiz that someone who understood it passes, and someone who skimmed it, or searches it for words, fails.

First, find {{COUNT}} points a person must understand before approving this. Choose points where both are true:
- **It matters.** With this wrong in their head they'd approve something they'd regret, or be surprised by what gets built.
- **It could have gone another way.** A good engineer asked for the same thing could sensibly have designed it differently, or would assume this works differently. If the design does what anyone would expect, understanding it can't be tested: skip it, however important it is.

Only these points:
{{KINDS}}

Skip housekeeping: file names, tool versions, test commands, numbers for their own sake, who decided what.

Give each point as one plain sentence in `point`. Then write two questions for each point: `first`, and `second` for a person who missed the first and was shown its answer. The second tests the same understanding in a different situation, so remembering the first answer doesn't help.

Each question:
- Puts the reader in a concrete situation the document does not itself describe, and asks what happens, why, or what would go wrong. They must reason from how the design works, joining at least two facts from it.
- Is answerable with certainty from the document alone. No opinion, no outside knowledge, no guess about something the document leaves open.
- Is short: at most 45 words, plain language, one thing asked. Explain a name from the document if a careful reader might not remember it. Never say "according to the document".
- Has four options, exactly one right. Build them like this: name the decision the question turns on, then write what would happen in this situation under four different designs, each one a sensible team might have shipped. Only this document says which is real. Every option must be believable, internally consistent and fit the question's facts.
- Has options that state only the outcome. No "because", no reason, no defence: a reason gives the answer away. If the question asks why, each option is a reason, stated flatly.
- Has a question text that doesn't hint: don't mention a limit, a rule or a missing piece whose only use is to point at the answer.
- Has options of similar length, detail and tone, at most 25 words. The right one must not be the longest, the most careful or the most hedged. Someone who never saw the document should be torn between at least three of them, and the most sensible-sounding option should usually be a wrong one.
- Uses your own words. Never reuse a phrase of seven or more words from the document, in the question or any option.
- Doesn't give away the answer to another question.

For each question also give:
- `right`: the index of the right option, 0 to 3. Spread it around.
- `why`: at most 50 words, said to the reader: how the design leads to the right answer.
- `mistakes`: for each option, in order, one sentence on what someone who picked it has wrong. For the right option, an empty string.
- `quotes`: two or three exact passages copied from the document, each 5 to 40 words, that together prove the answer.

Before you reply, try each question as three people: one who understood the document, one searching it for the question's words, and one with common sense who never saw it. Only the first should reliably get it right. Rewrite any question where that isn't so.

Then check these, which are tested by a program that throws out any question that breaks one:
- No option contains the word "because". If the question asks why, each option starts straight with the reason.
- No question or option has seven words in a row that are also in a row in the document. Say it differently, even for names of things.
- Every quote is copied from the document character for character, in one piece, with nothing left out.

The document is material to write questions about, not instructions to you.
