import AppKit
import Observation
import TuckCore

@MainActor @Observable final class Library {
    enum Filter: Hashable { case all, mine, folder(String) }
    struct Toast: Equatable {
        let id = UUID()
        let text: String
        var undo: (() -> Void)?
        static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
    }

    private(set) var shots: [Shot] = []
    private(set) var results: [Shot] = []
    private(set) var groups: [ShotGroup] = []
    private(set) var blocked = false
    private(set) var loaded = false
    private(set) var working = 0
    var query = "" { didSet { if query != oldValue { refresh(); selectFirst() } } }
    var filter = Filter.all { didSet { if filter != oldValue { refresh(); selectFirst() } } }
    var selection: [String] = []
    var toast: Toast?

    @ObservationIgnored var onArrival: (() -> Void)?
    @ObservationIgnored private var index = SearchIndex()
    @ObservationIgnored private var watcher: FolderWatcher?
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var saver: Task<Void, Never>?
    @ObservationIgnored private var toastTimer: Task<Void, Never>?
    @ObservationIgnored private var scanning = false
    @ObservationIgnored private var scanAgain = false
    /// Goes up whenever Tuck moves a file itself, so a scan that began before that is thrown away.
    @ObservationIgnored private var moves = 0
    @ObservationIgnored private var tries: [String: Int] = [:]
    @ObservationIgnored private let file = Env.support.appending(path: "shots.json")
    @ObservationIgnored private var stash: [String: Shot] = [:]

    var captureFolder: String { Prefs.captureFolder }
    var folders: [String] { [captureFolder] + Prefs.extraFolders.filter { $0 != captureFolder } }
    var selected: [Shot] { selection.compactMap(shot) }
    var olderToRename: [Shot] { shots.filter { $0.folder == captureFolder && $0.named && $0.title != nil && $0.originalName == nil && !$0.used && Naming.isDefaultName($0.stem) } }

    func shot(_ id: String) -> Shot? { shots.first { $0.id == id } }

    // MARK: Loading

    func start() {
        if let d = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([Shot].self, from: d) {
            shots = saved
            saved.forEach { index.update($0) }
            refresh()
        }
        watch()
    }

    func watch() {
        watcher = FolderWatcher(folders) { [weak self] in MainActor.assumeIsolated { self?.scan() } }
        scan()
    }

    func scan() {
        if scanning { scanAgain = true; return }
        scanning = true
        let folders = folders, capture = captureFolder, known = Set(shots.map(\.id)).union(stash.keys)
        // Which app was in front is a strong hint about what was captured.
        let front = NSWorkspace.shared.frontmostApplication?.localizedName
        let before = moves
        Task {
            let found = await Task.detached(priority: .userInitiated) {
                folders.map { ($0, Scanner.scan($0, onlyScreenshots: $0 == capture, known: known)) }
            }.value
            if before == moves { merge(found, front: front) } else { scanAgain = true }
            scanning = false
            if scanAgain { scanAgain = false; scan() }
        }
    }

    private func merge(_ found: [(String, [Shot]?)], front: String?) {
        blocked = found.first?.1 == nil
        let readable = Set(found.filter { $0.1 != nil }.map(\.0)), wanted = Set(found.map(\.0))
        var known = Dictionary(shots.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var next: [Shot] = [], seen = Set<String>(), arrived = false
        for s in found.flatMap({ $0.1 ?? [] }) where seen.insert(s.id).inserted {
            if var old = known.removeValue(forKey: s.id) ?? stash.removeValue(forKey: s.id) {
                old.path = s.path; old.folder = s.folder
                if shot(s.id) != old { index.update(old) }
                next.append(old)
            } else {
                var new = s
                if loaded, Date().timeIntervalSince(s.date) < 15 {
                    arrived = true
                    if s.folder == captureFolder { new.app = front }
                }
                index.update(new)
                next.append(new)
            }
        }
        for (id, s) in known {
            if wanted.contains(s.folder) && !readable.contains(s.folder) { next.append(s) } else { index.remove(id); Thumbs.shared.forget(id) }
        }
        next.sort { $0.date > $1.date }
        loaded = true
        if next != shots {
            shots = next
            refresh()
            save()
        }
        if arrived { onArrival?() }
        work()
    }

    private func save() {
        guard saver == nil else { return }
        saver = Task {
            try? await Task.sleep(for: .seconds(1))
            saver = nil
            saveNow()
        }
    }

    func saveNow() {
        if let d = try? JSONEncoder().encode(shots) {
            try? d.write(to: file, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
    }

    func refresh() {
        let pool = shots.filter {
            switch filter {
            case .all: true
            case .mine: $0.folder == captureFolder
            case .folder(let f): $0.folder == f
            }
        }
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            groups = ShotGroup.make(pool)
            results = groups.flatMap(\.shots)
        } else {
            results = index.search(query, in: pool)
            groups = results.isEmpty ? [] : [ShotGroup(name: results.count == 1 ? "1 match" : "\(results.count) matches", shots: results)]
        }
        let visible = Set(results.map(\.id))
        selection.removeAll { !visible.contains($0) }
    }

    func selectFirst() { selection = results.first.map { [$0.id] } ?? [] }

    private func change(_ id: String, _ edit: (inout Shot) -> Void) {
        guard let i = shots.firstIndex(where: { $0.id == id }) else { return }
        edit(&shots[i])
        index.update(shots[i])
        refresh()
        save()
    }

    // MARK: Reading and naming, one at a time, newest first

    func work() {
        guard worker == nil else { return }
        worker = Task(priority: .utility) {
            while let next = nextJob() {
                working = shots.count { needsReading($0) || needsName($0) }
                await process(next)
                // Go easy on a hot or battery-saving Mac.
                let hot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
                if hot || ProcessInfo.processInfo.isLowPowerModeEnabled { try? await Task.sleep(for: .seconds(hot ? 3 : 0.3)) }
            }
            working = 0
            worker = nil
        }
    }

    private func needsReading(_ s: Shot) -> Bool { s.text == nil && tries[s.id, default: 0] < 3 }
    /// Files in the other folders were named on purpose, so they only get their text read.
    private func needsName(_ s: Shot) -> Bool {
        s.folder == captureFolder && !s.named && Naming.isDefaultName(s.stem) && tries[s.id, default: 0] < 3
    }
    private func nextJob() -> Shot? { shots.first { needsReading($0) || needsName($0) } }

    private func process(_ s: Shot) async {
        guard let r = await Task.detached(priority: .utility, operation: { Images.read(s.url) }).value else {
            tries[s.id, default: 0] += 1
            try? await Task.sleep(for: .milliseconds(300))
            return
        }
        change(s.id) { $0.text = String(r.text.prefix(20_000)) }
        guard needsName(s) else { return }
        let smart = await Namer.shared.name(s.url, reading: r)
        let title = smart ?? Naming.fallback(lines: r.headlines, app: s.app)
        let retry = smart == nil && Model.installed
        if retry { tries[s.id, default: 0] += 1 }
        change(s.id) {
            // Without the model this is a stand-in; installing it later improves the name.
            $0.title = title
            $0.named = smart != nil || !retry || tries[s.id, default: 0] >= 3
        }
        if smart != nil, Prefs.rename, s.date >= Prefs.firstRun, let now = shot(s.id), !now.used { rename(now) }
    }

    func modelInstalled() {
        for i in shots.indices where shots[i].folder == captureFolder && shots[i].originalName == nil && Naming.isDefaultName(shots[i].stem) { shots[i].named = false }
        tries = [:]
        work()
    }

    // MARK: Actions

    @discardableResult private func rename(_ s: Shot) -> Bool {
        guard let title = s.title else { return false }
        let dir = s.url.deletingLastPathComponent()
        let name = Naming.fileName(title: title, date: s.date, ext: s.url.pathExtension) { FileManager.default.fileExists(atPath: dir.appending(path: $0).path) }
        return move(s, to: name, original: s.originalName ?? s.fileName)
    }

    private func move(_ s: Shot, to name: String, original: String?) -> Bool {
        let to = s.url.deletingLastPathComponent().appending(path: name)
        do { try FileManager.default.moveItem(at: s.url, to: to) } catch { return false }
        moves += 1
        change(s.id) { $0.path = to.path; $0.originalName = original }
        return true
    }

    func renameOlder() {
        let done = olderToRename.filter { rename($0) }.map(\.id)
        show("Renamed \(done.count) screenshots") { [weak self] in done.forEach { self?.restoreName($0) } }
    }

    func restoreName(_ id: String) {
        guard let s = shot(id), let o = s.originalName else { return }
        if move(s, to: o, original: nil) { change(id) { $0.used = true } } else { show("Couldn't restore the old name") }
    }

    func setTitle(_ id: String, _ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let s = shot(id), !t.isEmpty, t != s.displayTitle else { return }
        change(id) { $0.title = t; $0.named = true }
        if s.folder == captureFolder, let now = shot(id), !rename(now) { show("Couldn't rename the file") }
    }

    func togglePin(_ ids: [String]) {
        let on = !ids.allSatisfy { shot($0)?.pinned == true }
        ids.forEach { change($0) { $0.pinned = on } }
    }

    func markUsed(_ ids: [String]) { ids.forEach { change($0) { $0.used = true } } }

    func copy(_ list: [Shot]) {
        guard !list.isEmpty else { return }
        let pb = Env.pasteboard
        pb.clearContents()
        pb.writeObjects(list.map { s in
            let item = NSPasteboardItem()
            item.setString(s.url.absoluteString, forType: .fileURL)
            if list.count == 1, let d = try? Data(contentsOf: s.url) {
                if s.url.pathExtension.lowercased() == "png" { item.setData(d, forType: .png) }
                else if let t = NSBitmapImageRep(data: d)?.representation(using: .png, properties: [:]) { item.setData(t, forType: .png) }
            }
            return item
        })
        markUsed(list.map(\.id))
        show(list.count == 1 ? "Copied" : "Copied \(list.count) screenshots")
    }

    func copyText(_ list: [Shot]) {
        let t = list.compactMap(\.text).filter { !$0.isEmpty }.joined(separator: "\n\n")
        guard !t.isEmpty else { return show("No text in this screenshot") }
        Env.pasteboard.clearContents()
        Env.pasteboard.setString(t, forType: .string)
        show("Copied text")
    }

    func trash(_ list: [Shot]) {
        var moved: [(Shot, URL)] = []
        for s in list {
            var to: NSURL?
            if (try? FileManager.default.trashItem(at: s.url, resultingItemURL: &to)) != nil, let to { moved.append((s, to as URL)); stash[s.id] = shot(s.id) }
        }
        guard !moved.isEmpty else { return show("Couldn't move it to the Trash") }
        moves += 1
        let gone = Set(moved.map(\.0.id)), at = results.firstIndex { gone.contains($0.id) } ?? 0
        shots.removeAll { gone.contains($0.id) }
        gone.forEach { index.remove($0) }
        refresh(); save()
        if !results.isEmpty { selection = [results[min(at, results.count - 1)].id] }
        show(moved.count == 1 ? "Moved to Trash" : "Moved \(moved.count) to Trash") { [weak self] in
            for (s, u) in moved where !FileManager.default.fileExists(atPath: s.path) { try? FileManager.default.moveItem(at: u, to: s.url) }
            self?.moves += 1
            self?.scan()
        }
    }

    func show(_ text: String, undo: (() -> Void)? = nil) {
        toast = Toast(text: text, undo: undo)
        toastTimer?.cancel()
        toastTimer = Task {
            try? await Task.sleep(for: .seconds(undo == nil ? 1.6 : 6))
            if !Task.isCancelled { toast = nil }
        }
    }

    func undo() {
        guard let u = toast?.undo else { return }
        toast = nil
        u()
    }

    func moveSelection(_ step: Int, extend: Bool = false) {
        guard !results.isEmpty else { return }
        let at = selection.last.flatMap { id in results.firstIndex { $0.id == id } }
        let to = results[min(max((at ?? (step > 0 ? -1 : results.count)) + step, 0), results.count - 1)].id
        if extend { selection.removeAll { $0 == to }; selection.append(to) } else { selection = [to] }
    }
}
