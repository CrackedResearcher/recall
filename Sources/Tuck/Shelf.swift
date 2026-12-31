import AppKit
import SwiftUI
import TuckCore

@MainActor @Observable final class ShelfState {
    /// 0 is tucked away, 1 is fully out.
    var reveal = 0.0
    var editing: String?
    var focus = 0
    var preview = false
    @ObservationIgnored var close: () -> Void = {}
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored var dragging: (Bool, Bool) -> Void = { _, _ in }
    @ObservationIgnored var takeKeys: () -> Void = {}
}

enum Metrics {
    static let width = 336.0
    static let inset = 12.0
}

struct ShelfView: View {
    @Bindable var library: Library
    @Bindable var state: ShelfState
    @FocusState private var searching: Bool
    @State private var scrolled = false

    var body: some View {
        VStack(spacing: 0) {
            header
            if library.groups.isEmpty { empty } else { list }
        }
        .frame(width: Metrics.width)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .bottom) { toast }
        .clipShape(.rect(cornerRadius: 26))
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
        .padding(Metrics.inset)
        .offset(x: (1 - state.reveal) * (Metrics.width + Metrics.inset * 2 + 20))
        .onChange(of: state.focus) { searching = true }
    }

    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search names and text", text: $library.query)
                        .textFieldStyle(.plain)
                        .focused($searching)
                    if !library.query.isEmpty {
                        Button { library.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary).help("Clear search").accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 11).frame(height: 34)
                .background(.primary.opacity(0.07), in: .capsule)
                Button { state.openSettings() } label: { Image(systemName: "gearshape").frame(width: 34, height: 34).contentShape(.circle) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Settings").accessibilityLabel("Settings")
            }
            .font(.system(size: 13.5))
            if !Prefs.extraFolders.isEmpty {
                HStack(spacing: 6) {
                    chip("All", .all)
                    chip("Mine", .mine)
                    ForEach(Prefs.extraFolders.prefix(3), id: \.self) { chip(folderName($0), .folder($0)) }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.init(top: 12, leading: 12, bottom: 10, trailing: 10))
        .overlay(alignment: .bottom) { Divider().opacity(scrolled ? 1 : 0) }
    }

    private func folderName(_ f: String) -> String {
        let n = (f as NSString).lastPathComponent
        return n == "claude-shots" ? "Claude" : Naming.pretty(n)
    }

    private func chip(_ name: String, _ f: Library.Filter) -> some View {
        let on = library.filter == f
        return Button { library.filter = f } label: {
            Text(name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                .padding(.horizontal, 11).frame(height: 25)
                .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background(on ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary.opacity(0.07)), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(library.groups) { g in
                        Section {
                            ForEach(g.shots) { Card(shot: $0, library: library, state: state).id($0.id) }
                        } header: {
                            Text(g.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 4).padding(.bottom, -6)
                        }
                    }
                }
                .padding(.init(top: 4, leading: 12, bottom: 16, trailing: 12))
            }
            .scrollIndicators(.never)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 4 } action: { scrolled = $1 }
            .onChange(of: library.selection.last) { _, id in if let id, state.reveal == 1 { withAnimation(.snappy(duration: 0.2)) { proxy.scrollTo(id) } } }
            .onChange(of: library.query) { if let id = library.results.first?.id { proxy.scrollTo(id, anchor: .top) } }
        }
    }

    @ViewBuilder private var empty: some View {
        VStack(spacing: 8) {
            Spacer()
            if library.blocked {
                Image(systemName: "folder.badge.questionmark").font(.system(size: 30)).foregroundStyle(.secondary)
                Text("Tuck can't see your screenshots").font(.headline)
                Text("Allow access to the folder where macOS saves them.").foregroundStyle(.secondary)
                Button("Open Privacy settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!) }
                    .buttonStyle(.glassProminent).padding(.top, 6)
            } else if !library.query.isEmpty {
                Image(systemName: "magnifyingglass").font(.system(size: 28)).foregroundStyle(.secondary)
                Text("Nothing matches “\(library.query)”").font(.headline)
                Text(library.working > 0 ? "Still reading \(library.working) screenshots, so more may show up." : "Try fewer words, or a day like “yesterday”.").foregroundStyle(.secondary)
            } else if library.loaded {
                Image(systemName: "camera.viewfinder").font(.system(size: 30)).foregroundStyle(.secondary)
                Text("No screenshots yet").font(.headline)
                Text("Press ⇧⌘4 to take one. It lands here right away.").foregroundStyle(.secondary)
            }
            Spacer()
        }
        .font(.system(size: 13)).multilineTextAlignment(.center).padding(.horizontal, 28).frame(maxWidth: .infinity)
    }

    @ViewBuilder private var toast: some View {
        if let t = library.toast {
            HStack(spacing: 12) {
                Text(t.text)
                if t.undo != nil { Button("Undo") { library.undo() }.buttonStyle(.plain).foregroundStyle(Color.accentColor).fontWeight(.semibold) }
            }
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 16).frame(height: 36)
            .background(.regularMaterial, in: .capsule)
            .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
            .padding(.bottom, 16)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(t.id)
        }
    }
}

struct Card: View {
    let shot: Shot
    let library: Library
    let state: ShelfState
    @State private var image: CGImage?
    @State private var hover = false
    @State private var draft = ""
    @FocusState private var renaming: Bool

    private var isSelected: Bool { library.selection.contains(shot.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 13).fill(.primary.opacity(0.06))
                if let image {
                    Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: Metrics.width - 24, height: height, alignment: .top)
                        .transition(.opacity)
                }
            }
            .frame(height: height)
            .clipShape(.rect(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary.opacity(0.1)), lineWidth: isSelected ? 2.5 : 1))
            .overlay { DragSurface(shot: shot, library: library, state: state) }
            .overlay(alignment: .topTrailing) { if hover { actions } }
            .overlay(alignment: .topLeading) {
                if shot.pinned {
                    Image(systemName: "pin.fill").font(.system(size: 10)).padding(6).background(.regularMaterial, in: .circle).padding(8).allowsHitTesting(false)
                }
            }
            label
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .task(id: shot.id) {
            if let c = Thumbs.shared.cached(shot.id) { image = c; return }
            let i = await Thumbs.shared.get(shot.id, shot.url)
            withAnimation(.easeOut(duration: 0.15)) { image = i }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(shot.displayTitle)
    }

    private var height: Double {
        let w = Metrics.width - 24
        guard let i = image ?? Thumbs.shared.cached(shot.id) else { return 180 }
        return min(max(w * Double(i.height) / Double(i.width), 64), 230)
    }

    @ViewBuilder private var label: some View {
        VStack(alignment: .leading, spacing: 2) {
            if state.editing == shot.id {
                TextField("Name", text: $draft)
                    .textFieldStyle(.plain).focused($renaming)
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(.primary.opacity(0.08), in: .rect(cornerRadius: 6))
                    .onSubmit { library.setTitle(shot.id, draft); state.editing = nil }
                    .onAppear { draft = shot.displayTitle; DispatchQueue.main.async { renaming = true } }
            } else {
                Text(shot.displayTitle).font(.system(size: 13, weight: .medium)).lineLimit(2)
                    .contentTransition(.opacity).animation(.easeOut(duration: 0.25), value: shot.displayTitle)
            }
            Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.horizontal, 4)
    }

    private var detail: String {
        let age = Date().timeIntervalSince(shot.date)
        let when = age < 60 ? "Just now" : age < 86400 ? shot.date.formatted(.relative(presentation: .named)) : shot.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
        guard shot.folder != library.captureFolder else { return [when, shot.app].compactMap { $0 }.joined(separator: " · ") }
        return when + " · " + (shot.url.deletingLastPathComponent().lastPathComponent)
    }

    private var actions: some View {
        HStack(spacing: 2) {
            button("doc.on.doc", "Copy") { library.copy([shot]) }
            button("text.viewfinder", "Copy text") { library.copyText([shot]) }
            button(shot.pinned ? "pin.slash" : "pin", shot.pinned ? "Unpin" : "Pin") { withAnimation(.snappy) { library.togglePin([shot.id]) } }
            button("trash", "Move to Trash") { withAnimation(.snappy) { library.trash([shot]) } }
        }
        .padding(3)
        .background(.regularMaterial, in: .capsule)
        .shadow(color: .black.opacity(0.15), radius: 5, y: 1)
        .padding(7)
        .transition(.opacity)
    }

    private func button(_ icon: String, _ name: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: icon).font(.system(size: 12, weight: .medium)).frame(width: 27, height: 25).contentShape(.rect) }
            .buttonStyle(.plain).help(name).accessibilityLabel(name)
    }
}

/// Handles clicks, the right-click menu and dragging real files out to other apps.
struct DragSurface: NSViewRepresentable {
    let shot: Shot
    let library: Library
    let state: ShelfState

    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ v: Surface, context: Context) { v.shot = shot; v.library = library; v.state = state }

    final class Surface: NSView, NSDraggingSource {
        var shot: Shot!
        weak var library: Library!
        weak var state: ShelfState!
        private var down: NSEvent?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }

        override func mouseDown(with e: NSEvent) {
            down = e
            if e.modifierFlags.contains(.command) {
                if library.selection.contains(shot.id) { library.selection.removeAll { $0 == shot.id } } else { library.selection.append(shot.id) }
            } else if e.modifierFlags.contains(.shift), let from = library.selection.last.flatMap({ id in library.results.firstIndex { $0.id == id } }),
                      let to = library.results.firstIndex(where: { $0.id == shot.id }) {
                let range = library.results[min(from, to)...max(from, to)].map(\.id)
                library.selection = range.filter { $0 != shot.id } + [shot.id]
            } else if !library.selection.contains(shot.id) {
                library.selection = [shot.id]
            }
            state.takeKeys()
        }

        override func mouseUp(with e: NSEvent) {
            defer { down = nil }
            guard down != nil else { return }
            if e.clickCount == 2 { NSWorkspace.shared.open(shot.url) }
            else if e.modifierFlags.isDisjoint(with: [.command, .shift]) { library.selection = [shot.id] }
        }

        override func mouseDragged(with e: NSEvent) {
            guard let start = down, hypot(e.locationInWindow.x - start.locationInWindow.x, e.locationInWindow.y - start.locationInWindow.y) > 4 else { return }
            down = nil
            let list = library.selection.contains(shot.id) ? library.selected : [shot!]
            let at = convert(start.locationInWindow, from: nil)
            let items = list.enumerated().map { i, s in
                let item = NSDraggingItem(pasteboardWriter: s.url as NSURL)
                let c = Thumbs.shared.cached(s.id)
                let ratio = c.map { Double($0.height) / Double($0.width) } ?? 0.6
                let w = min(150, 150 / max(ratio, 0.01)), h = w * ratio, shift = Double(min(i, 4)) * 7
                item.setDraggingFrame(NSRect(x: at.x - w / 2 + shift, y: at.y - h / 2 - shift, width: w, height: h),
                                      contents: c.map { NSImage(cgImage: $0, size: NSSize(width: w, height: h)) })
                return item
            }
            library.markUsed(list.map(\.id))
            state.dragging(true, false)
            beginDraggingSession(with: items, event: start, source: self).animatesToStartingPositionsOnCancelOrFail = true
        }

        // Always a copy: dropping in Finder must never move the original away.
        func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { context == .outsideApplication ? .copy : [] }
        func draggingSession(_ s: NSDraggingSession, endedAt p: NSPoint, operation: NSDragOperation) { state.dragging(false, operation != []) }

        override func menu(for event: NSEvent) -> NSMenu? {
            if !library.selection.contains(shot.id) { library.selection = [shot.id] }
            let list = library.selected, one = list.count == 1, m = NSMenu()
            func add(_ t: String, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command, _ act: @escaping () -> Void) {
                let i = ActionItem(t, act); i.keyEquivalent = key; i.keyEquivalentModifierMask = mods; m.addItem(i)
            }
            add(one ? "Copy" : "Copy \(list.count) screenshots", "c") { [library] in library!.copy(list) }
            add("Copy text", "c", [.command, .shift]) { [library] in library!.copyText(list) }
            if one { add("Copy file path") { [library] in
                NSPasteboard.general.clearContents(); NSPasteboard.general.setString(list[0].path, forType: .string)
                library!.markUsed([list[0].id]); library!.show("Copied path")
            } }
            m.addItem(.separator())
            if one {
                add("Open") { NSWorkspace.shared.open(list[0].url) }
                add("Rename…") { [state] in state!.takeKeys(); state!.editing = list[0].id }
                if list[0].originalName != nil { add("Restore original file name") { [library] in library!.restoreName(list[0].id) } }
            }
            add("Show in Finder", "r") { NSWorkspace.shared.activateFileViewerSelecting(list.map(\.url)) }
            add(list.allSatisfy(\.pinned) ? "Unpin" : "Pin", "p") { [library] in library!.togglePin(list.map(\.id)) }
            m.addItem(.separator())
            add("Move to Trash", "\u{8}") { [library] in library!.trash(list) }
            return m
        }
    }
}

final class ActionItem: NSMenuItem {
    private let act: () -> Void
    init(_ title: String, _ act: @escaping () -> Void) {
        self.act = act
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { act() }
}
