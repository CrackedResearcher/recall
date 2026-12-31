import AppKit
import Carbon.HIToolbox

/// TUCK_HOME and TUCK_SHOTS point the app at a throwaway folder, so checks never touch real screenshots or settings.
enum Env {
    static let testHome = ProcessInfo.processInfo.environment["TUCK_HOME"]
    static let testShots = ProcessInfo.processInfo.environment["TUCK_SHOTS"]

    static let pasteboard = testHome == nil ? NSPasteboard.general : NSPasteboard(name: .init("tuck-check"))

    static let support: URL = folder(testHome.map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "Tuck"))
    static let thumbs: URL = folder(testHome != nil ? support.appending(path: "Thumbs")
        : FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "Tuck"))
    static let models: URL = folder(ProcessInfo.processInfo.environment["TUCK_MODELS"].map { URL(fileURLWithPath: $0) } ?? support.appending(path: "Models"))

    private static func folder(_ u: URL) -> URL {
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
}

enum Prefs {
    static let store: UserDefaults = Env.testHome == nil ? .standard : UserDefaults(suiteName: "tuck-check")!

    static func setUp() {
        if Env.testHome != nil { store.removePersistentDomain(forName: "tuck-check") }
        let claude = NSHomeDirectory() + "/claude-shots"
        let extras = Env.testHome == nil && FileManager.default.fileExists(atPath: claude) ? [claude] : []
        store.register(defaults: ["edge": true, "rename": true, "shortcut": 0, "extraFolders": extras])
        if store.object(forKey: "firstRun") == nil { store.set(Date(), forKey: "firstRun") }
    }

    static var edge: Bool { store.bool(forKey: "edge") }
    static var rename: Bool { store.bool(forKey: "rename") }
    static var firstRun: Date { store.object(forKey: "firstRun") as? Date ?? .distantFuture }
    static var extraFolders: [String] {
        get { store.stringArray(forKey: "extraFolders") ?? [] }
        set { store.set(newValue, forKey: "extraFolders") }
    }

    /// Where macOS saves screenshots.
    static var captureFolder: String {
        if let t = Env.testShots { return t }
        let set = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
        return set.map { ($0 as NSString).expandingTildeInPath } ?? NSHomeDirectory() + "/Desktop"
    }

    struct Shortcut { let label: String, code: Int, mods: Int }
    static let shortcuts = [
        Shortcut(label: "⌥S", code: kVK_ANSI_S, mods: optionKey),
        Shortcut(label: "⌃⌥S", code: kVK_ANSI_S, mods: optionKey | controlKey),
        Shortcut(label: "⌃⇧S", code: kVK_ANSI_S, mods: shiftKey | controlKey),
        Shortcut(label: "⌥`", code: kVK_ANSI_Grave, mods: optionKey),
    ]
    static var shortcut: Shortcut { shortcuts[min(max(store.integer(forKey: "shortcut"), 0), shortcuts.count - 1)] }
}

/// One global shortcut. Needs no permission.
final class HotKey {
    var onPress: (() -> Void)?
    private var ref: EventHotKeyRef?

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, me in
            Unmanaged<HotKey>.fromOpaque(me!).takeUnretainedValue().onPress?()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    @discardableResult func register(_ s: Prefs.Shortcut) -> Bool {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        return RegisterEventHotKey(UInt32(s.code), UInt32(s.mods), EventHotKeyID(signature: 0x5455_434B, id: 1), GetApplicationEventTarget(), 0, &ref) == noErr
    }
}
