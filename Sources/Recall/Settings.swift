import ServiceManagement
import SwiftUI
import RecallCore

struct SettingsView: View {
    let library: Library
    let changed: () -> Bool
    @Bindable private var model = ModelStore.shared
    @AppStorage("edge", store: Prefs.store) private var edge = true
    @AppStorage("rename", store: Prefs.store) private var rename = true
    @AppStorage("shortcut", store: Prefs.store) private var shortcut = 0
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var problem: String?
    @State private var folders = Prefs.extraFolders
    @State private var askOlder = false

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    if let p = model.progress {
                        HStack { ProgressView(value: p).frame(width: 110); Button("Cancel") { model.cancel() } }
                    } else if model.installed {
                        Label(library.working > 0 ? "Working, \(library.working) left" : "On", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Download (322 MB)") { model.download() }.buttonStyle(.borderedProminent)
                    }
                } label: {
                    Text("Smart names")
                    Text(model.problem ?? "A small AI model names each screenshot. It runs on this Mac and nothing is uploaded.")
                }
                Toggle(isOn: $rename) {
                    Text("Rename new screenshot files")
                    Text("Off: smart names only show inside Recall.")
                }
                if !library.olderToRename.isEmpty {
                    LabeledContent("Older screenshots") {
                        Button("Rename \(library.olderToRename.count) files…") { askOlder = true }
                    }
                }
            }
            Section("Opening") {
                Picker("Shortcut", selection: $shortcut) { ForEach(Prefs.shortcuts.indices, id: \.self) { Text(Prefs.shortcuts[$0].label).tag($0) } }
                Toggle("Open from the right edge of the screen", isOn: $edge)
                Toggle("Open Recall at login", isOn: Binding(get: { login }, set: setLogin))
                if let problem { Text(problem).foregroundStyle(.red) }
            }
            Section("Folders") {
                LabeledContent("Screenshots", value: (library.captureFolder as NSString).abbreviatingWithTildeInPath)
                ForEach(folders, id: \.self) { f in
                    LabeledContent((f as NSString).abbreviatingWithTildeInPath) { Button("Remove") { set(folders.filter { $0 != f }) } }
                }
                Button("Add folder…", action: add)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 520)
        .onChange(of: edge) { _ = changed() }
        .onChange(of: shortcut) { problem = changed() ? nil : "Another app already uses that shortcut." }
        .confirmationDialog("Rename \(library.olderToRename.count) older screenshot files?", isPresented: $askOlder) {
            Button("Rename") { library.renameOlder() }
        } message: { Text("You can restore any original name by right-clicking a screenshot in Recall.") }
    }

    private func set(_ f: [String]) { folders = f; Prefs.extraFolders = f; library.filter = .all; library.watch() }

    private func add() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false
        p.prompt = "Add"
        if p.runModal() == .OK, let u = p.url, !library.folders.contains(u.path) { set(folders + [u.path]) }
    }

    private func setLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; problem = nil } catch { problem = error.localizedDescription }
        login = SMAppService.mainApp.status == .enabled
    }
}
