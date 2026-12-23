import Foundation

/// A setting that was changed so that you read less.
public enum Loosening: String, Sendable {
    case dailyMinutes, maxLockMinutes, minutesBetweenLocks, wordsPerMinute, reviewWords, roundsBeforeGivingUp, folders, nameEndings, excludedFolders
}

/// What got looser between these two, or nil. The quiz is never looser or stricter: it's a way out, but one you have to earn.
public func loosening(from old: Settings, to new: Settings) -> Loosening? {
    if new.dailyMinutes < old.dailyMinutes { return .dailyMinutes }
    if new.maxLockMinutes < old.maxLockMinutes { return .maxLockMinutes }
    if new.minutesBetweenLocks > old.minutesBetweenLocks { return .minutesBetweenLocks }
    if new.wordsPerMinute > old.wordsPerMinute { return .wordsPerMinute }
    if new.reviewWords > old.reviewWords { return .reviewWords }
    if new.roundsBeforeGivingUp < old.roundsBeforeGivingUp { return .roundsBeforeGivingUp }
    if !missing(old.folders + old.extraFolders, from: new.folders + new.extraFolders).isEmpty { return .folders }
    if !missing(old.nameEndings, from: new.nameEndings).isEmpty { return .nameEndings }
    if !missing(new.excludedFolders, from: old.excludedFolders).isEmpty { return .excludedFolders }
    return nil
}

private func missing(_ items: [String], from others: [String]) -> [String] { items.filter { !others.contains($0) } }

/// What ReadLock knows about you, to use against you. It's only ever shown to you.
public struct ShameFacts: Sendable {
    /// How often you've gone through with loosening or pausing.
    public var times: Int
    public var minutesToday: Int
    /// The last document you had, and how many words it is.
    public var document: String?
    public var words: Int
    public init(times: Int = 0, minutesToday: Int = 0, document: String? = nil, words: Int = 0) {
        self.times = times; self.minutesToday = minutesToday; self.document = document; self.words = words
    }
}

/// The popup when you go easier on yourself.
public struct Shame: Codable, Equatable, Sendable {
    public let stamp, title, body: String
    /// What happens if you go through with it, in plain words: the rest is jokes.
    public let change: String
    /// How often you've done this before. Empty the first time.
    public let record: String
    /// The button that does it. The other one is always "Fine, I'll read".
    public let loosen: String
}

private typealias Joke = (stamp: String, title: String, body: String)

/// The popup for this change, or nil if it isn't looser. `pick` chooses the joke, so that they take turns.
public func shame(from old: Settings, to new: Settings, facts: ShameFacts, pick: Int) -> Shame? {
    guard let what = loosening(from: old, to: new) else { return nil }
    var jokes: [Joke]
    let change: String
    switch what {
    case .dailyMinutes:
        let m = minutes(new.dailyMinutes)
        change = "The most you're locked in a day goes from \(fromTo(old.dailyMinutes, new.dailyMinutes))."
        jokes = [("Skimmer", "\(m) a day?", "You've spent longer than that picking a font for your terminal. But sure, the plan for your database can have what's left."),
                 ("LGTM", "Reading, but make it optional", "At \(m) a day you're not reviewing plans. You're waving at them as they drive past."),
                 ("TL;DR", "Haggling over homework", "Claude does the work, writes it all down and hands it to you. Your whole job is to look at it. And here we are.")]
    case .maxLockMinutes:
        let m = minutes(new.maxLockMinutes)
        change = "The longest lock goes from \(fromTo(old.maxLockMinutes, new.maxLockMinutes))."
        jokes = [("Goldfish", "\(m.capitalizedFirst), then freedom", "Somewhere a goldfish just felt seen."),
                 ("Tapped out", "Is the big document scaring you?", "It's made of words. You know most of them. Some of them are even “the”.")]
        let needed = readingTime(words: facts.words, estimate: nil, wordsPerMinute: new.wordsPerMinute)
        if let document = facts.document, needed >= new.maxLockMinutes * 60 + 60 {
            jokes.insert(("Skimmer", "You'll never know how it ends", "\(document) takes about \(minutes((needed / 60).rounded())) to read. You'd be out before the good part. There was a good part. You wouldn't know."), at: 0)
        }
    case .minutesBetweenLocks:
        let m = minutes(new.minutesBetweenLocks)
        change = "The shortest break between locks goes from \(fromTo(old.minutesBetweenLocks, new.minutesBetweenLocks))."
        jokes = [("Exhausted", "\(m.capitalizedFirst) to recover?", "From reading. Sitting down. In a chair with lumbar support. Take all the time you need, champ."),
                 ("On a break", "Somebody get this person a blanket", "Boxers get one minute between rounds, and the other guy is hitting them. You had a bulleted list.")]
    case .wordsPerMinute:
        let speed = Int(new.wordsPerMinute), hours = max(1, Int((587_000 / new.wordsPerMinute / 60).rounded()))
        change = "Your reading speed goes from \(Int(old.wordsPerMinute)) to \(speed) words a minute, so every lock gets shorter."
        jokes = [("Speed reader", "\(speed) words a minute. Sure.", "That's all of War and Peace in \(hours) \(hours == 1 ? "hour" : "hours"), without blinking. You ask Claude to summarize emails."),
                 ("Scroller", "Scrolling isn't reading", "Your eyes moved, and we're all very proud. But going past words at \(speed) a minute is what wind does to a newspaper.")]
    case .reviewWords:
        change = "\(new.reviewWords.formatted(.number.locale(english))) words have to change before a document locks again, up from \(old.reviewWords.formatted(.number.locale(english)))."
        jokes = [("Probably fine", "What's \(new.reviewWords.formatted(.number.locale(english))) words between friends?", "Claude could swap out your whole login system in that. You'd find out the way your users do."),
                 ("Trust me", "“Small edits only”", "Famous last words. Well, they would be, if you'd read the last words.")]
    case .roundsBeforeGivingUp:
        let rounds = "You can give up on a quiz after \(new.roundsBeforeGivingUp.number ?? 0) failed rounds"
        change = old.roundsBeforeGivingUp.number.map { "\(rounds) instead of \($0)." } ?? "\(rounds). Until now, you never could."
        jokes = [("Quitter", "Planning to fail, are we?", "Most people wait until they've lost before they look for the exit. You're having it widened in advance."),
                 ("Training wheels", "It's an open-book test", "The book is on the screen. It's the only thing on the screen. And you'd like to give up sooner.")]
    case .folders:
        let gone = missing(old.folders + old.extraFolders, from: new.folders + new.extraFolders).map { $0.count > 1 && $0.hasSuffix("/") ? String($0.dropLast()) : $0 }
        change = "Files in \(listed(gone)) won't always lock any more."
        jokes = [("Didn't see it", "Out of sight, out of mind", "If a plan falls in \(gone.first ?? "a folder") and nobody reads it, does it still delete the wrong table? It does. Louder, actually."),
                 ("Ostrich", "Hiding the homework", "You found the one trick for getting through your reading: having less of it. Your teachers warned everyone about you.")]
    case .nameEndings:
        let gone = missing(old.nameEndings, from: new.nameEndings)
        change = "Files ending in \(listed(gone.map { "“\($0)”" })) won't lock any more."
        jokes = [("Loophole", "Nice loophole", "Now anything called “\(gone.first ?? "")” walks right past you. Claude can't take a hint, but it can name a file."),
                 ("Didn't see it", "You've outsmarted a file name", "It was \(gone.first?.count ?? 4) letters long and it never saw you coming. Put it on your résumé, under “Reading”.")]
    case .excludedFolders:
        let added = missing(new.excludedFolders, from: old.excludedFolders)
        change = "Specs and plans in folders called \(listed(added.map { "“\($0)”" })) won't lock any more."
        jokes = [("Under the rug", "Sweeping it into \(added.first ?? "a folder")", "Nobody will ever look in there. Especially not you. That's sort of the problem."),
                 ("Ostrich", "A secret place for plans you won't read", "Most people call that “the repo”. You've gone and made it official.")]
    }
    jokes.append(("Caught", "Asking yourself for permission", "You installed an app that locks your Mac because you couldn't be trusted to read. Now that same person would like a word about the rules."))
    return popup(jokes, change: change, verb: "Loosen it", facts: facts, pick: pick)
}

/// The popup when you pause ReadLock for an hour.
public func pauseShame(facts: ShameFacts, pick: Int) -> Shame {
    var jokes: [Joke] = [("Unsupervised", "Claude will be thrilled", "A whole hour of plans that nobody checks. It's going to add a microservice. It might add two."),
                         ("Out to lunch", "An hour off from reading", "You're not a surgeon. You're not landing a plane. You're hiding from a Markdown file."),
                         ("Typical", "Pausing the app that makes you read", "That's not a break. That's the exact thing you installed this for.")]
    jokes.insert(facts.minutesToday == 0
        ? ("Zero", "Tired already?", "You've been locked for 0 minutes today. What exactly are you resting from?")
        : ("So brave", "You've suffered enough", "\(minutes(Double(facts.minutesToday)).capitalizedFirst) of reading today. In a row, some of it. Songs will be sung. By someone who's read them."), at: 0)
    return popup(jokes, change: "Nothing locks for an hour.", verb: "Pause it", facts: facts, pick: pick)
}

/// The page where you give up on the quiz, after failing it this many times.
public func giveUpShame(rounds: Int, pick: Int) -> Shame {
    let jokes: [Joke] = [("Rubber stamp", "You could be replaced by a stamp", "And the stamp wouldn't have needed \(rounds) tries to get here."),
                         ("LGTM", "\(rounds) failed rounds, open book", "The answers were on the screen. Nothing else was on the screen. We made sure of that."),
                         ("Participant", "Guessing gets one in four right", "You read the document first, and it seems to have slowed you down.")]
    let joke = jokes[abs(pick % jokes.count)]
    return Shame(stamp: joke.stamp, title: joke.title, body: joke.body, change: "This approves the document. Claude is told that you don't understand it.", record: "", loosen: "Approve it anyway")
}

private func popup(_ jokes: [Joke], change: String, verb: String, facts: ShameFacts, pick: Int) -> Shame {
    let joke = jokes[abs(pick % jokes.count)], excuses = ["I'm weak", "I skim", "I have no shame"]
    let record = switch facts.times {
    case ..<1: ""
    case 1: "You've done this once before. ReadLock remembers, because one of you has to."
    default: "You've done this \(facts.times.formatted(.number.locale(english))) times before. ReadLock remembers, because one of you has to."
    }
    return Shame(stamp: joke.stamp, title: joke.title, body: joke.body, change: change, record: record, loosen: "\(verb), \(excuses[abs(pick % excuses.count)])")
}

private let english = Locale(identifier: "en_US")

private func plain(_ n: Double) -> String { n.formatted(.number.precision(.fractionLength(0...1)).locale(english)) }
private func minutes(_ n: Double) -> String { "\(plain(n)) \(n == 1 ? "minute" : "minutes")" }
/// "60 to 15 minutes", or "20 minutes to 1 minute" when the unit changes too.
private func fromTo(_ old: Double, _ new: Double) -> String {
    (old == 1) == (new == 1) ? "\(plain(old)) to \(minutes(new))" : "\(minutes(old)) to \(minutes(new))"
}

private extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }
