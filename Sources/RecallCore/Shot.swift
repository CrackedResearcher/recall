import Foundation

public struct Shot: Codable, Identifiable, Equatable, Sendable {
    /// Inode plus creation time, so a shot keeps its details when the file is renamed or moved.
    public let id: String
    public var path: String
    public var date: Date
    public var folder: String
    public var title: String?
    public var text: String?
    public var app: String?
    public var originalName: String?
    public var pinned = false
    /// Already dragged or copied somewhere, so its path may be in use and must not change.
    public var used = false
    public var named = false

    public init(id: String, path: String, date: Date, folder: String) {
        self.id = id; self.path = path; self.date = date; self.folder = folder
    }

    public var url: URL { URL(fileURLWithPath: path) }
    public var fileName: String { (path as NSString).lastPathComponent }
    public var stem: String { (fileName as NSString).deletingPathExtension }

    public var displayTitle: String {
        if let title, !title.isEmpty { return title }
        return Naming.isDefaultName(stem) ? "Screenshot" : Naming.pretty(stem)
    }
}

public struct ShotGroup: Identifiable, Equatable {
    public let name: String
    public let shots: [Shot]
    public var id: String { name }

    public init(name: String, shots: [Shot]) { self.name = name; self.shots = shots }

    public static func make(_ shots: [Shot], now: Date = Date(), calendar: Calendar = .current) -> [ShotGroup] {
        var order: [String] = [], groups: [String: [Shot]] = [:]
        let sorted = shots.sorted { $0.pinned != $1.pinned ? $0.pinned : $0.date > $1.date }
        for s in sorted {
            let name = s.pinned ? "Pinned" : label(s.date, now: now, calendar: calendar)
            if groups[name] == nil { order.append(name) }
            groups[name, default: []].append(s)
        }
        return order.map { ShotGroup(name: $0, shots: groups[$0]!) }
    }

    static func label(_ date: Date, now: Date, calendar: Calendar) -> String {
        if now.timeIntervalSince(date) < 600 { return "Just now" }
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: y) { return "Yesterday" }
        if now.timeIntervalSince(date) < 7 * 86400 { return "This week" }
        let f = DateFormatter()
        f.calendar = calendar; f.timeZone = calendar.timeZone
        f.dateFormat = calendar.isDate(date, equalTo: now, toGranularity: .year) ? "MMMM" : "MMMM yyyy"
        return f.string(from: date)
    }
}
