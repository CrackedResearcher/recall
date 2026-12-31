import Foundation

public enum Naming {
    public static func isDefaultName(_ stem: String) -> Bool {
        stem.range(of: #"^(Screenshot|Screen Shot|CleanShot|SCR[-_ ])\s?.*\d"#, options: .regularExpression) != nil
    }

    public static func pretty(_ stem: String) -> String {
        let s = stem.replacingOccurrences(of: #"[-_]+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// Turns raw model output into a short title, or nil when there is nothing worth keeping.
    public static func clean(_ raw: String) -> String? {
        var s = raw
        if let end = s.range(of: "</think>", options: .backwards), !s[end.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            s = String(s[end.upperBound...])
        }
        s = s.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        for p in [#"^(this|the)\s+(screenshot|image|picture)\s+(is|shows|displays|depicts|features)\s+(of\s+)?((a|an|the)\s+)?"#,
                  #"^(a\s+)?(screenshot|image|name|title)\s*(of|:|-)\s*((a|an|the)\s+)?"#,
                  #"\.(png|jpe?g|heic)\b"#,
                  #"\S+@\S+\.\S+"#,
                  #"\b(?=[A-Za-z_\-]*\d)[A-Za-z0-9_\-]{20,}\b"#] {
            s = s.replacingOccurrences(of: p, with: "", options: [.regularExpression, .caseInsensitive])
        }
        // The model joins separate bits of text with bars. Keep them only until there is enough to go on.
        var kept: [Substring] = []
        for part in s.split(separator: "|") where part.contains(where: \.isLetter) {
            if kept.joined(separator: " ").split(separator: " ").count >= 4 { break }
            kept.append(part)
        }
        s = kept.joined(separator: " ")
        s = s.replacingOccurrences(of: #"[\"“”`*#<>\\]"#, with: " ", options: .regularExpression)

        var words: [String] = [], seen = Set<String>()
        var count = 0
        for w in s.split(whereSeparator: \.isWhitespace).map(String.init) {
            let key = w.lowercased().trimmingCharacters(in: .punctuationCharacters)
            if key.isEmpty { if !words.isEmpty { words.append(w) }; continue }
            // Small models loop; a repeated longer word means the useful part is over.
            if key.count > 3, !seen.insert(key).inserted { break }
            if count == 9 || (words + [w]).joined(separator: " ").count > 64 { break }
            words.append(w); count += 1
        }
        let weak: Set<String> = ["a", "an", "the", "and", "or", "of", "for", "with", "to", "in", "on", "by", "from", "at", "is", "&", "-", "–"]
        while let l = words.last, weak.contains(l.lowercased().trimmingCharacters(in: .punctuationCharacters)) || l.allSatisfy({ $0.isPunctuation }) { words.removeLast() }
        s = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " .,:;-–'/"))
        guard s.filter(\.isLetter).count >= 3 else { return nil }
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// A title from the text alone, for when the model is not installed. Lines come largest first.
    public static func fallback(lines: [String], app: String?) -> String? {
        let line = lines.first { l in
            let letters = l.filter(\.isLetter).count
            return letters >= 5 && letters * 2 > l.count && l.split(separator: " ").count >= 2
        } ?? lines.first { $0.filter(\.isLetter).count >= 5 }
        guard let title = line.flatMap(clean) else { return app.map { "\($0) screenshot" } }
        guard let app, !title.localizedCaseInsensitiveContains(app) else { return title }
        return "\(app) \(title)"
    }

    public static func fileName(title: String, date: Date, ext: String, timeZone: TimeZone = .current, taken: (String) -> Bool) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd HH.mm"
        var safe = title.replacingOccurrences(of: ": ", with: " - ").replacingOccurrences(of: #"[/:\x00-\x1F]"#, with: "-", options: .regularExpression)
        while safe.hasPrefix(".") { safe.removeFirst() }
        let base = "\(safe) \(f.string(from: date))"
        var name = "\(base).\(ext)", n = 2
        while taken(name) { name = "\(base) \(n).\(ext)"; n += 1 }
        return name
    }
}
