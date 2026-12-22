# Quiz me: design

Date: 2026-12-22. Status: approved by Amir on 2026-12-22. It replaces the "Play" game, its rounds and its penalties in `2026-12-20-readlock-design.md`. Everything else there stands. **(call)** marks a choice Amir hasn't confirmed yet.

## Why

Amir finished reading a real spec and plan, then sat locked until the timer ran out. Someone who understands a document should be able to prove it and go. The proof has to be real: questions about what the change means and how it works, which searching the text or common sense won't answer.

## What you see

1. The Mac locks with the document, its timer and a **Quiz me** button. There's no choice to make first.
2. You can wait for the timer, or press the button at any moment, from the first second on. It only swaps the document for the quiz: the Mac stays locked while you read and while you answer, and the timer keeps running. If the questions aren't ready yet, the quiz screen says "Writing your questions" and shows them as soon as they are. (Amir, 2026-12-22)
3. Press it at any time. You answer the whole set, one question at a time, and hear nothing about right or wrong until the end. You can go back to the document; your answers are kept and the timer keeps running. **(call)**
4. **All right:** you've passed.
5. **Any wrong:** you see only those. Each shows your answer and what's wrong with it, the correct answer and why, and the passages that prove it. Then you get a new question on each of those points.
6. **Wrong again on a point:** the same review, then ReadLock writes fresh questions on what's left. That takes a minute or two, while you read the document or wait on the quiz screen. This is what stops random clicking: guessing your way through both prepared sets works about 2 times in 100 with five points. **(call)**

After passing, one last question: "Is anything missing, or not what you wanted?" Leave it empty and **Approve**, or write something and **Send to Claude**. This keeps the second goal, checking that the plan fits what you wanted. **(call)**

When the timer ends, the lock ends as it does today, whatever state the quiz is in. The quiz can only shorten a lock, never lengthen it. So a very short document may finish before its questions are ready, and that's fine. **(call)**

## The questions

- Three to six points, depending on length, each with two questions. A point must matter, and be something a sensible team could have designed differently.
- Each question puts you in a situation the document doesn't describe. Four options, each what would happen under a believable design. Only this document says which is real.
- The app drops a question if it copies the document's phrasing, a quote isn't in the document, or a Claude with the document gets it wrong or finds it unclear. From what's left it keeps the points that are hardest to guess for a Claude without the document.
- After a review that covers only changes, the questions are about the changes.
- You never see the same question twice for one version of a document.

## How it's built

- The app runs `claude -p` with hooks and tools off, as in `spikes/quiz/quiz.py`. Writing starts when you press Quiz me, never before: Amir ruled out paying about $1 for every lock. With Haiku writing and Sonnet checking, a quiz takes about 70 seconds and costs about $0.10. (Amir, 2026-12-22)
- The answers stay in the app. The page gets them only for questions you've already answered.
- It uses your Claude account and sends the document to Claude, which wrote it. The README has to say so, and a setting turns the quiz off. **(call)**
- If the questions can't be written, the lock says so, you read until the timer ends, and the log says why.

## Not in this version

The old rounds 1 and 3 (picking decisions yourself, and comparing them with the document), scores and streaks.

## Testing

Automated: the checks on questions, the set and retry rules, that the page can't end the lock itself, that the timer still ends every lock, and a full run with a stand-in for Claude. By hand: Amir plays real quizzes and marks each question. We tune the question prompt until at least 8 in 10 are marked good.
