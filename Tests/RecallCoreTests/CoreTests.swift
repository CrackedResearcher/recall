import Foundation
import Testing
@testable import RecallCore

private let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
private let now = utc.date(from: DateComponents(year: 2027, month: 1, day: 15, hour: 12))!
private func shot(_ id: String, _ title: String? = nil, ago: TimeInterval = 0, text: String? = nil, app: String? = nil, pinned: Bool = false) -> Shot {
    var s = Shot(id: id, path: "/x/Screenshot 2027-01-15 at 10.00.0\(id).png", date: now.addingTimeInterval(-ago), folder: "/x")
    s.title = title; s.text = text; s.app = app; s.pinned = pinned
    return s
}

@Test(arguments: [
    ("This screenshot is a photo sharing app.", "Photo sharing app"),
    ("Cloud Console\n</think>\n\nBilling Console", "Billing Console"),
    ("Screenshot: 34 alarms, all Slack only", "34 alarms, all Slack only"),
    ("Workflow issues, merge server #6263, merge server #6263", "Workflow issues, merge server 6263"),
    ("\"Stripe failed invoice.png\"", "Stripe failed invoice"),
    ("Profile of jane@example.com", "Profile"),
    ("Key sk_live_4eC39HqLyjWDarjtT1zdp7dc settings", "Key settings"),
    ("Quota history for the", "Quota history"),
    ("<> This page could not be loaded | Try again | NEW", "This page could not be loaded"),
    ("Example News | How to sleep better | Home", "Example News How to sleep better"),
])
func cleansModelOutput(raw: String, want: String) { #expect(Naming.clean(raw) == want) }

@Test func rejectsEmptyNames() {
    #expect(Naming.clean("  \n ") == nil)
    #expect(Naming.clean("12:30 --") == nil)
}

@Test func recognisesDefaultNames() {
    #expect(Naming.isDefaultName("Screenshot 2027-01-01 at 02.01.21"))
    #expect(Naming.isDefaultName("Screen Shot 2019-01-01 at 2.01.21 PM"))
    #expect(!Naming.isDefaultName("core-9851-agency-after"))
    #expect(!Naming.isDefaultName("Screenshot tool ideas"))
}

@Test func fileNamesAreSafeAndUnique() {
    let tz = TimeZone(identifier: "UTC")!
    let first = Naming.fileName(title: "../a/b: c", date: now, ext: "png", timeZone: tz) { _ in false }
    #expect(first == "-a-b - c 2027-01-15 12.00.png")
    let second = Naming.fileName(title: "Same", date: now, ext: "png", timeZone: tz) { $0 == "Same 2027-01-15 12.00.png" }
    #expect(second == "Same 2027-01-15 12.00 2.png")
}

@Test func fallbackUsesHeadlineAndApp() {
    #expect(Naming.fallback(lines: ["12:30", "Invoice overdue", "x"], app: "Slack") == "Slack Invoice overdue")
    #expect(Naming.fallback(lines: [], app: "Figma") == "Figma screenshot")
    #expect(Naming.fallback(lines: [], app: nil) == nil)
}

@Test func groupsByAgeWithPinnedFirst() {
    let g = ShotGroup.make([shot("1", ago: 60), shot("2", ago: 7200), shot("3", ago: 86400), shot("4", ago: 3 * 86400), shot("5", ago: 40 * 86400), shot("6", ago: 90 * 86400, pinned: true)], now: now, calendar: utc)
    #expect(g.map(\.name) == ["Pinned", "Just now", "Today", "Yesterday", "This week", "December 2026"])
}

@Test func searchNeedsEveryWordAndRanksTitlesFirst() {
    var ix = SearchIndex(calendar: utc)
    let all = [shot("1", "Slack thread", text: "invoice failed"), shot("2", "Failed invoice", ago: 500), shot("3", "Invoice paid")]
    all.forEach { ix.update($0) }
    #expect(ix.search("INVOICE fail", in: all, now: now).map(\.id) == ["2", "1"])
    #expect(ix.search("nothing", in: all, now: now).isEmpty)
    #expect(ix.search(" ", in: all, now: now).count == 3)
}

@Test func searchUnderstandsDaysAndAccents() {
    var ix = SearchIndex(calendar: utc)
    let all = [shot("1", "Café menu", app: "Safari"), shot("2", "Cafe bill", ago: 86400)]
    all.forEach { ix.update($0) }
    #expect(ix.search("cafe yesterday", in: all, now: now).map(\.id) == ["2"])
    #expect(ix.search("today", in: all, now: now).map(\.id) == ["1"])
    #expect(ix.search("safari january", in: all, now: now).map(\.id) == ["1"])
}

@Test func searchStaysFastWithManyShots() {
    var ix = SearchIndex(calendar: utc)
    let body = String(repeating: "lorem ipsum dolor sit amet ", count: 80)
    let all = (0..<2000).map { shot("\($0)", "Shot \($0)", text: body) }
    all.forEach { ix.update($0) }
    let t = ContinuousClock().measure { _ = ix.search("amet zebra", in: all, now: now) }
    #expect(t < .seconds(1))
}
