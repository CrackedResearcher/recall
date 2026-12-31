import Foundation

/// Every word must match somewhere. Titles count most, then app and file name, then the text inside the image.
public struct SearchIndex {
    private struct Entry { let title, meta, text: String }
    private var entries: [String: Entry] = [:]
    private let calendar: Calendar

    public init(calendar: Calendar = .current) { self.calendar = calendar }

    static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    public mutating func update(_ s: Shot) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = calendar.timeZone
        f.dateFormat = "EEEE MMMM d yyyy yyyy-MM-dd"
        let folder = ((s.path as NSString).deletingLastPathComponent as NSString).lastPathComponent
        entries[s.id] = Entry(title: Self.fold(s.displayTitle),
                              meta: Self.fold([s.app ?? "", s.fileName, folder, f.string(from: s.date)].joined(separator: " ")),
                              text: Self.fold(s.text ?? ""))
    }

    public mutating func remove(_ id: String) { entries[id] = nil }

    public func search(_ query: String, in shots: [Shot], now: Date = Date()) -> [Shot] {
        var words = Self.fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return shots }
        var day: Date?
        if let i = words.firstIndex(of: "today") { day = now; words.remove(at: i) }
        else if let i = words.firstIndex(of: "yesterday") { day = calendar.date(byAdding: .day, value: -1, to: now); words.remove(at: i) }

        return shots.compactMap { s -> (Shot, Double)? in
            if let day, !calendar.isDate(s.date, inSameDayAs: day) { return nil }
            guard let e = entries[s.id] else { return nil }
            var score = 0.0
            for w in words {
                let hit = max(rank(w, e.title) * 10, rank(w, e.meta) * 4, rank(w, e.text))
                if hit == 0 { return nil }
                score += hit
            }
            return (s, score)
        }
        .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.date > $1.0.date }
        .map(\.0)
    }

    /// 1 when the word starts at a word boundary, 0.5 when it is only inside another word.
    private func rank(_ w: String, _ hay: String) -> Double {
        var from = hay.startIndex, inside = false
        while let r = hay.range(of: w, options: .literal, range: from..<hay.endIndex) {
            if r.lowerBound == hay.startIndex { return 1 }
            let before = hay[hay.index(before: r.lowerBound)]
            if !before.isLetter && !before.isNumber { return 1 }
            inside = true
            from = hay.index(after: r.lowerBound)
        }
        return inside ? 0.5 : 0
    }
}
