import AppKit
import Carbon.HIToolbox
import SwiftUI
import TuckCore

/// Takes keys without pulling you out of the app you are working in.
final class FloatingPanel: NSPanel {
    var keys: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { true }

    init(level: NSWindow.Level) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.level = level
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        hidesOnDeactivate = false; isReleasedWhenClosed = false; animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    override func sendEvent(_ e: NSEvent) {
        if e.type == .keyDown, keys?(e) == true { return }
        super.sendEvent(e)
    }
}

final class FirstClickHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor final class Controller {
    let library: Library
    let state = ShelfState()
    private let shelf = FloatingPanel(level: .statusBar)
    private let preview = FloatingPanel(level: .statusBar)
    private var grips: [Grip] = []
    private var leaveTimer: Timer?
    private var clickMonitor: Any?
    private var outsideSince: Date?
    private var isOpen = false
    private var draggingOut = false
    private var closing: Task<Void, Never>?

    init(_ library: Library) {
        self.library = library
        shelf.contentView = FirstClickHost(rootView: ShelfView(library: library, state: state))
        shelf.keys = { [weak self] in self?.handle($0) ?? false }
        preview.contentView = FirstClickHost(rootView: PreviewView(library: library, state: state))
        state.close = { [weak self] in self?.close() }
        state.takeKeys = { [weak self] in self?.takeKeys() }
        state.dragging = { [weak self] on, dropped in self?.dragging(on, dropped) }
        library.onArrival = { [weak self] in self?.grips.forEach { $0.pulse() } }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.placeGrips() }
        }
        placeGrips()
    }

    // MARK: Edge handle

    func placeGrips() {
        grips.forEach { $0.orderOut(nil) }
        grips = Prefs.edge ? NSScreen.screens.map { Grip($0, self) } : []
        grips.forEach { $0.orderFrontRegardless() }
    }

    func pull(_ distance: Double, on screen: NSScreen) {
        prepare(screen)
        state.reveal = min(max(distance / Metrics.width, 0), 1)
    }

    func letGo(open: Bool) { if open { finishOpening(keys: false) } else { close() } }

    // MARK: Opening and closing

    func toggle() { isOpen ? close() : open(keys: true, on: nil) }

    func open(keys: Bool, on screen: NSScreen?) {
        prepare(screen ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main!)
        finishOpening(keys: keys)
    }

    private func prepare(_ screen: NSScreen) {
        closing?.cancel()
        guard !shelf.isVisible || shelf.alphaValue == 0 || shelf.screen != screen else { return }
        library.refresh()
        if library.selection.isEmpty { library.selectFirst() }
        let f = screen.visibleFrame, w = Metrics.width + Metrics.inset * 2
        shelf.setFrame(NSRect(x: screen.frame.maxX - w, y: f.minY, width: w, height: f.height), display: true)
        shelf.ignoresMouseEvents = false
        shelf.orderFrontRegardless()
        grips.forEach { $0.alphaValue = 0 }
    }

    private func finishOpening(keys: Bool) {
        isOpen = true
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { state.reveal = 1 }
        if keys { takeKeys() }
        outsideSince = nil
        // This only ticks while the shelf is open.
        leaveTimer?.invalidate()
        leaveTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.checkLeave() } }
        if clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            }
        }
    }

    private func takeKeys() {
        guard !shelf.isKeyWindow else { return }
        shelf.makeKey()
        state.focus += 1
    }

    private func checkLeave() {
        // With the keyboard in use, only Esc, a click elsewhere or the shortcut closes it.
        guard isOpen, !draggingOut, !shelf.isKeyWindow, NSEvent.pressedMouseButtons == 0 else { outsideSince = nil; return }
        if shelf.frame.insetBy(dx: -8, dy: 0).contains(NSEvent.mouseLocation) { outsideSince = nil; return }
        if let t = outsideSince { if Date().timeIntervalSince(t) > 0.45 { close() } } else { outsideSince = Date() }
    }

    func close() {
        isOpen = false
        leaveTimer?.invalidate(); leaveTimer = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        setPreview(false)
        state.editing = nil
        if shelf.isKeyWindow { shelf.resignKey() }
        shelf.ignoresMouseEvents = true
        withAnimation(.spring(response: 0.26, dampingFraction: 1)) { state.reveal = 0 }
        closing?.cancel()
        closing = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, !draggingOut else { return }
            shelf.orderOut(nil)
            library.query = ""
            grips.forEach { $0.alphaValue = 1 }
        }
    }

    /// The shelf gets out of the way during a drag, so you can drop on what is behind it.
    private func dragging(_ on: Bool, _ dropped: Bool) {
        draggingOut = on
        if on {
            setPreview(false)
            shelf.ignoresMouseEvents = true
            withAnimation(.spring(response: 0.3, dampingFraction: 1)) { state.reveal = 0 }
        } else if dropped {
            close()
        } else {
            shelf.ignoresMouseEvents = false
            finishOpening(keys: false)
        }
    }

    // MARK: Preview

    func showPreview() { setPreview(true) }

    private func setPreview(_ on: Bool) {
        guard on != state.preview else { return }
        if on {
            guard let screen = shelf.screen else { return }
            let f = screen.visibleFrame
            preview.setFrame(NSRect(x: f.minX, y: f.minY, width: shelf.frame.minX - f.minX, height: f.height), display: true)
            preview.ignoresMouseEvents = true
            preview.orderFrontRegardless()
        }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.9)) { state.preview = on }
        if !on { Task { try? await Task.sleep(for: .milliseconds(280)); if !state.preview { preview.orderOut(nil) } } }
    }

    // MARK: Keyboard

    private func handle(_ e: NSEvent) -> Bool {
        let mods = e.modifierFlags.intersection([.command, .shift, .option, .control]), code = Int(e.keyCode)
        if state.editing != nil {
            if code == kVK_Escape { state.editing = nil; state.focus += 1; return true }
            return false
        }
        // An input method that is mid-word needs these keys itself.
        if let t = shelf.firstResponder as? NSTextView, t.hasMarkedText() { return false }
        let list = library.selected
        switch (code, mods) {
        case (kVK_Escape, _):
            if state.preview { setPreview(false) } else if !library.query.isEmpty { library.query = "" } else { close() }
        case (kVK_DownArrow, []): library.moveSelection(1)
        case (kVK_UpArrow, []): library.moveSelection(-1)
        case (kVK_DownArrow, .shift): library.moveSelection(1, extend: true)
        case (kVK_UpArrow, .shift): library.moveSelection(-1, extend: true)
        case (kVK_Return, []), (kVK_ANSI_KeypadEnter, []):
            guard !list.isEmpty else { return true }
            library.copy(list); close()
        case (kVK_Return, .command): list.forEach { NSWorkspace.shared.open($0.url) }; close()
        case (kVK_Space, []) where library.query.isEmpty || state.preview: setPreview(!state.preview && !list.isEmpty)
        case (kVK_ANSI_Y, .command): setPreview(!state.preview && !list.isEmpty)
        case (kVK_ANSI_C, .command): library.copy(list)
        case (kVK_ANSI_C, [.command, .shift]): library.copyText(list)
        case (kVK_ANSI_P, .command): withAnimation(.snappy) { library.togglePin(list.map(\.id)) }
        case (kVK_ANSI_R, .command): NSWorkspace.shared.activateFileViewerSelecting(list.map(\.url))
        case (kVK_ANSI_Z, .command) where library.toast?.undo != nil: withAnimation(.snappy) { library.undo() }
        case (kVK_ANSI_Comma, .command): state.openSettings()
        case (kVK_Delete, .command) where library.query.isEmpty: withAnimation(.snappy) { library.trash(list) }
        default: return false
        }
        return true
    }
}

/// A slim pill on the screen edge. Push into it to open, or drag it out by hand.
final class Grip: NSPanel {
    private let pill = CALayer()
    private unowned let owner: Controller
    private let home: NSScreen
    private var dwell: Task<Void, Never>?
    private var start: NSPoint?
    private var last: (x: Double, t: TimeInterval) = (0, 0)
    private var speed = 0.0

    init(_ screen: NSScreen, _ owner: Controller) {
        self.owner = owner; home = screen
        let h = 170.0
        super.init(contentRect: NSRect(x: screen.frame.maxX - 9, y: screen.visibleFrame.midY - h / 2, width: 9, height: h),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar; isOpaque = false; hasShadow = false; hidesOnDeactivate = false; isReleasedWhenClosed = false
        // Barely visible instead of clear, so the whole strip reacts to the mouse.
        backgroundColor = NSColor(white: 0.5, alpha: 0.01)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let v = Strip(frame: NSRect(x: 0, y: 0, width: 9, height: h))
        v.grip = self; v.wantsLayer = true
        pill.frame = CGRect(x: 3, y: h / 2 - 32, width: 4, height: 64)
        pill.cornerRadius = 2
        pill.backgroundColor = NSColor(white: 0.55, alpha: 0.65).cgColor
        pill.borderColor = NSColor(white: 1, alpha: 0.35).cgColor; pill.borderWidth = 0.5
        v.layer?.addSublayer(pill)
        v.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: v))
        v.setAccessibilityElement(true); v.setAccessibilityRole(.button); v.setAccessibilityLabel("Open Tuck")
        contentView = v
    }

    func pulse() {
        let a = CAKeyframeAnimation(keyPath: "transform.scale"), c = CAKeyframeAnimation(keyPath: "backgroundColor")
        a.values = [1, 1.5, 1]; c.values = [pill.backgroundColor!, NSColor.controlAccentColor.cgColor, pill.backgroundColor!]
        for x in [a, c] { x.duration = 0.9; x.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)] }
        pill.add(a, forKey: "a"); pill.add(c, forKey: "c")
    }

    fileprivate func entered() {
        guard NSEvent.pressedMouseButtons == 0, alphaValue > 0 else { return }
        dwell = Task {
            try? await Task.sleep(for: .milliseconds(140))
            if !Task.isCancelled, start == nil { owner.open(keys: false, on: home) }
        }
    }
    fileprivate func exited() { dwell?.cancel() }

    fileprivate func down() { dwell?.cancel(); start = NSEvent.mouseLocation; last = (start!.x, ProcessInfo.processInfo.systemUptime); speed = 0 }
    fileprivate func dragged() {
        guard let start else { return }
        let x = NSEvent.mouseLocation.x, t = ProcessInfo.processInfo.systemUptime
        if t > last.t { speed = (last.x - x) / (t - last.t) }
        last = (x, t)
        owner.pull(start.x - x, on: home)
    }
    fileprivate func up() {
        guard let s = start else { return }
        start = nil
        let moved = s.x - NSEvent.mouseLocation.x
        owner.letGo(open: moved < 4 || speed > 300 || (moved > Metrics.width * 0.3 && speed > -300))
    }

    private final class Strip: NSView {
        weak var grip: Grip?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseEntered(with e: NSEvent) { grip?.entered() }
        override func mouseExited(with e: NSEvent) { grip?.exited() }
        override func mouseDown(with e: NSEvent) { grip?.down() }
        override func mouseDragged(with e: NSEvent) { grip?.dragged() }
        override func mouseUp(with e: NSEvent) { grip?.up() }
        override func accessibilityPerformPress() -> Bool { grip?.owner.open(keys: true, on: nil); return true }
    }
}

struct PreviewView: View {
    let library: Library
    let state: ShelfState
    @State private var image: CGImage?
    private var shot: Shot? { library.selected.last }

    var body: some View {
        ZStack {
            if state.preview, let shot {
                VStack(spacing: 10) {
                    if let i = image ?? Thumbs.shared.cached(shot.id) {
                        Image(decorative: i, scale: 2).resizable().aspectRatio(contentMode: .fit).clipShape(.rect(cornerRadius: 12))
                    }
                    Text(shot.displayTitle).font(.system(size: 13, weight: .medium)).lineLimit(1)
                }
                .padding(12)
                .glassEffect(.regular, in: .rect(cornerRadius: 22))
                .padding(36)
                .transition(.scale(scale: 0.96, anchor: .trailing).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: state.preview ? shot?.id : nil) {
            image = nil
            guard state.preview, let shot else { return }
            let url = shot.url
            let full = await Task.detached(priority: .userInitiated) { Images.load(url, maxPixels: 2800) }.value
            if !Task.isCancelled { image = full }
        }
    }
}
