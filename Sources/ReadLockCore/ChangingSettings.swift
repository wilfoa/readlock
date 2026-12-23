import Foundation

/// Changes from the settings window. The window only asks: what it sends is checked and tidied here.
extension Settings {
    /// What each slider can be set to. A value you typed in the file yourself can be outside this, and stays reachable.
    public var limits: [String: ClosedRange<Double>] {
        func range(_ usual: ClosedRange<Double>, _ now: Double) -> ClosedRange<Double> { min(usual.lowerBound, now)...max(usual.upperBound, now) }
        return ["dailyMinutes": range(5...240, dailyMinutes), "maxLockMinutes": range(1...60, maxLockMinutes),
                "minutesBetweenLocks": range(0...60, minutesBetweenLocks), "wordsPerMinute": range(100...1000, wordsPerMinute),
                "reviewWords": range(50...2000, Double(reviewWords)), "warningSeconds": range(5...60, warningSeconds),
                "roundsBeforeGivingUp": range(2...10, Double(roundsBeforeGivingUp.number ?? 2))]
    }

    /// These settings with one of them changed, or nil if the value makes no sense for it.
    public func changing(_ key: String, to value: Any) -> Settings? {
        guard var all = fields, all[key] != nil else { return nil }
        if key == "roundsBeforeGivingUp", value as? String == "never" {
            all[key] = value
        } else if let limit = limits[key] {
            guard let number = value as? Double ?? (value as? Int).map(Double.init), number.isFinite else { return nil }
            all[key] = min(max(number, limit.lowerBound), limit.upperBound)
        } else if all[key] is [Any] {
            guard let list = value as? [String], let tidy = tidied(list, for: key) else { return nil }
            all[key] = tidy
        } else if let text = value as? String {
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            all[key] = text
        } else {
            all[key] = value
        }
        return (try? JSONSerialization.data(withJSONObject: all)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
    }

    /// Every entry in a form that can match something, without repeats. Nil if one of them never could.
    private func tidied(_ list: [String], for key: String) -> [String]? {
        var kept: [String] = []
        for entry in list.map({ $0.trimmingCharacters(in: .whitespaces) }) where !entry.isEmpty {
            var entry = entry
            switch key {
            case "folders", "extraFolders":
                guard isUsableFolder(entry) else { return nil }
            case "nameEndings":
                if entry.lowercased().hasSuffix(".md") { entry.removeLast(3) }
                let words = plainWords(entry)
                guard words.count == 1 else { return nil }
                entry = String(words[0])
            case "excludedFolders":
                entry = entry.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                guard !entry.isEmpty, !entry.contains("/") else { return nil }
            default: break
            }
            if !kept.contains(entry) { kept.append(entry) }
        }
        return kept
    }

    /// The file is there but can't be used, so ReadLock runs on its defaults.
    public static func isBroken(_ file: URL) -> Bool {
        guard let data = try? Data(contentsOf: file) else { return false }
        return (try? JSONDecoder().decode(Settings.self, from: data)) == nil
    }

    /// Writes this one setting and leaves the rest of the file as it was, so settings you never touched keep following the defaults.
    /// A file with a typo is kept next to the new one.
    public func save(_ key: String, to file: URL) throws {
        let file = file.resolvingSymlinksInPath()       // writing would otherwise replace a link into someone's dotfiles
        var all: [String: Any] = [:]
        if Settings.isBroken(file) {
            try FileManager.default.moveItem(at: file, to: file.appendingPathExtension("broken-\(Int(Date().timeIntervalSince1970))"))
            all["quiz"] = quiz                          // off while the file was broken, and it has to stay off
        } else if let data = try? Data(contentsOf: file) {
            all = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        }
        all[key] = fields?[key]
        try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]).write(to: file, options: .atomic)
    }

    var fields: [String: Any]? {
        (try? JSONEncoder().encode(self)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
}
