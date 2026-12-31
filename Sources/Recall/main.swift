import AppKit
import ServiceManagement
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let library = Library()
    private let hotKey = HotKey()
    private var controller: Controller!
    private var status: NSStatusItem!
    private var settings: NSWindow?

    func applicationDidFinishLaunching(_ n: Notification) {
        Prefs.setUp()
        NSApp.mainMenu = editMenu()
        controller = Controller(library)
        controller.state.openSettings = { [weak self] in self?.showSettings() }
        hotKey.onPress = { [weak self] in self?.controller.toggle() }
        hotKey.register(Prefs.shortcut)

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "rectangle.righthalf.inset.filled", accessibilityDescription: "Recall")
        status.button?.target = self
        status.button?.action = #selector(clicked)
        status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        ModelStore.shared.onInstalled = { [weak self] in self?.library.modelInstalled() }
        library.start()

        startAtLoginOnce()
        if Env.testHome == nil, !Prefs.store.bool(forKey: "welcomed") {
            Prefs.store.set(true, forKey: "welcomed")
            if !ModelStore.shared.installed { showSettings() }
            controller.open(keys: false, on: nil)
        }
        if let i = CommandLine.arguments.firstIndex(of: "--check"), i + 1 < CommandLine.arguments.count {
            Check.run(library, controller, out: CommandLine.arguments[i + 1]) { [weak self] in self?.showSettings() }
        }
        if CommandLine.arguments.contains("--open") { controller.open(keys: true, on: nil) }
    }

    /// Runs once, so turning it off in Settings sticks. A copy outside Applications may be moved or deleted.
    private func startAtLoginOnce() {
        guard Env.testHome == nil, !Prefs.store.bool(forKey: "loginSet"), Bundle.main.bundlePath.contains("/Applications/") else { return }
        try? SMAppService.mainApp.register()
        if SMAppService.mainApp.status == .enabled { Prefs.store.set(true, forKey: "loginSet") }
    }

    func applicationWillTerminate(_ n: Notification) { library.saveNow() }

    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { controller.open(keys: true, on: nil); return false }

    @objc private func clicked() {
        guard NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true else { return controller.toggle() }
        let m = NSMenu()
        m.addItem(ActionItem("Open Recall  \(Prefs.shortcut.label)") { [weak self] in self?.controller.open(keys: true, on: nil) })
        m.addItem(ActionItem("Settings…") { [weak self] in self?.showSettings() })
        m.addItem(.separator())
        m.addItem(ActionItem("Quit Recall") { NSApp.terminate(nil) })
        m.delegate = self
        status.menu = m
        status.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) { status.menu = nil }

    private func showSettings() {
        if settings == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(library: library) { [weak self] in
                self?.controller.placeGrips()
                return self?.hotKey.register(Prefs.shortcut) ?? true
            }))
            w.title = "Recall Settings"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            settings = w
        }
        controller.close()
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    /// Never shown, but text fields need it for paste, select all and undo.
    private func editMenu() -> NSMenu {
        let main = NSMenu(), item = NSMenuItem(), edit = NSMenu(title: "Edit")
        for (t, s, k) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(NSMenuItem(title: t, action: Selector(s), keyEquivalent: k))
        }
        edit.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        item.submenu = edit
        main.addItem(item)
        return main
    }
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
