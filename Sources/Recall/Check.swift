import AppKit
import RecallCore

/// `--check <folder>` walks through the main actions on throwaway files and saves what each step looks like.
/// It draws Recall's own windows only, so it needs no screen recording access.
@MainActor enum Check {
    static func run(_ library: Library, _ c: Controller, out: String, settings: @escaping () -> Void) {
        guard Env.testHome != nil, Env.testShots != nil else { fatalError("--check needs RECALL_HOME and RECALL_SHOTS") }
        Task {
            var failed = 0
            func expect(_ what: String, _ ok: Bool) { print(ok ? "ok   " : "FAIL ", what); if !ok { failed += 1 } }
            func wait(_ s: Double = 0.6) async { try? await Task.sleep(for: .seconds(s)) }
            func until(_ limit: Double, _ done: () -> Bool) async -> Double {
                let t = Date()
                while !done(), Date().timeIntervalSince(t) < limit { await wait(0.02) }
                return Date().timeIntervalSince(t)
            }
            func snap(_ name: String) {
                for (i, w) in NSApp.windows.filter({ $0.isVisible && $0.frame.width > 100 }).enumerated() {
                    guard let v = w.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
                    v.cacheDisplay(in: v.bounds, to: r)
                    try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(out)/\(name)-\(i).png"))
                }
            }
            func ms(_ t: Double) -> String { String(format: "%.0f ms", t * 1000) }

            print("first list after", ms(await until(10) { library.loaded && !library.shots.isEmpty }))
            c.open(keys: true, on: nil)
            await wait(1)
            snap("1-shelf")
            expect("shelf is open with the newest shot selected", c.state.reveal == 1 && library.selection == [library.results[0].id])

            let start = Date()
            _ = await until(50) { library.working == 0 && library.shots.allSatisfy { $0.text != nil && $0.named } }
            print("read and named \(library.shots.count) shots in", ms(Date().timeIntervalSince(start)))
            library.shots.forEach { print("     ", $0.displayTitle) }
            expect("every shot was named", library.shots.allSatisfy { $0.title != nil })
            await wait(0.3); snap("2-named")

            let old = library.shots[0], new = Env.testShots! + "/Screenshot 2027-01-01 at 09.00.00.png"
            try? FileManager.default.createFile(atPath: new, contents: Data(contentsOf: old.url))
            let seen = await until(5) { library.shots.contains { $0.path == new } }
            expect("new shot shows up (\(ms(seen)))", library.shots.contains { $0.path == new })
            let id = library.shots.first { $0.path == new }?.id ?? ""
            let named = await until(8) { library.shot(id)?.originalName != nil }
            expect("new file is renamed (\(ms(named))) to \(library.shot(id)?.fileName ?? "?")", library.shot(id)?.originalName != nil)
            await wait(1)
            expect("renamed shot is still listed", library.shot(id) != nil)
            library.restoreName(id); await wait()
            expect("old name comes back", library.shot(id)?.path == new && FileManager.default.fileExists(atPath: new))
            await wait(1)
            expect("and is not renamed again", library.shot(id)?.path == new)

            let word = library.shots.last!.displayTitle.split(separator: " ").first { $0.count > 3 }.map(String.init) ?? "a"
            let t = Date(); library.query = word; let took = Date().timeIntervalSince(t)
            expect("search “\(word)” finds it (\(ms(took)))", library.results.contains { $0.id == library.shots.last!.id })
            await wait(); snap("3-search")
            library.query = "zzzz nothing"; await wait(); snap("4-empty"); library.query = ""

            library.selectFirst(); library.moveSelection(1)
            expect("arrow keys move", library.selection == [library.results[1].id])
            library.copy(library.selected)
            let types = Env.pasteboard.types ?? []
            expect("copy gives both the picture and the file", types.contains(.png) && types.contains(.fileURL))
            library.copyText(library.shots.filter { !($0.text ?? "").isEmpty }.prefix(1).map { $0 })
            expect("copy text gives text", !(Env.pasteboard.string(forType: .string) ?? "").isEmpty)

            let count = library.shots.count, gone = library.selected[0]
            // `gone` is from before the pin on purpose: deleting must keep the newest details.
            library.togglePin([gone.id]); expect("pinned shots go first", library.results[0].id == gone.id)
            library.trash([gone]); await wait(0.3); snap("5-undo")
            expect("trash removes it", library.shots.count == count - 1 && !FileManager.default.fileExists(atPath: gone.path))
            library.undo(); await wait()
            let back = library.shots.first { $0.path == gone.path }
            expect("undo brings it back, still pinned and named", library.shots.count == count && back?.pinned == true && back?.title == gone.title)

            expect("and search finds it again", { library.query = gone.displayTitle; defer { library.query = "" }; return library.results.contains { $0.id == gone.id } }())
            c.showPreview(); await wait(1); snap("6-preview")
            c.close(); await wait(0.8)
            expect("shelf is gone after closing", c.state.reveal == 0 && !NSApp.windows.contains { $0.isVisible && $0.frame.width > 100 })
            settings(); await wait(0.8); snap("7-settings")
            print(failed == 0 ? "ALL OK" : "\(failed) FAILED")
            exit(failed == 0 ? 0 : 1)
        }
    }
}
