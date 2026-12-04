import AppKit
import SwiftUI

/// Keystrokes people reach for, offered next to every key recorder.
enum CommonKeys {
    struct Key { let name: String; let keys: String; let symbol: String }
    static let groups: [(String, [Key])] = [
        ("Editing", [
            Key(name: "Copy", keys: "cmd+c", symbol: "doc.on.doc"),
            Key(name: "Paste", keys: "cmd+v", symbol: "doc.on.clipboard"),
            Key(name: "Cut", keys: "cmd+x", symbol: "scissors"),
            Key(name: "Undo", keys: "cmd+z", symbol: "arrow.uturn.backward"),
            Key(name: "Redo", keys: "cmd+shift+z", symbol: "arrow.uturn.forward"),
            Key(name: "Select All", keys: "cmd+a", symbol: "checkmark.square"),
            Key(name: "Find", keys: "cmd+f", symbol: "magnifyingglass"),
            Key(name: "Save", keys: "cmd+s", symbol: "square.and.arrow.down"),
            Key(name: "Return", keys: "return", symbol: "return"),
            Key(name: "Escape", keys: "escape", symbol: "escape"),
        ]),
        ("Windows & Tabs", [
            Key(name: "New Window", keys: "cmd+n", symbol: "macwindow.badge.plus"),
            Key(name: "Close Window", keys: "cmd+w", symbol: "xmark.square"),
            Key(name: "New Tab", keys: "cmd+t", symbol: "plus.square"),
            Key(name: "Reopen Tab", keys: "cmd+shift+t", symbol: "arrow.uturn.backward.square"),
            Key(name: "Next Tab", keys: "ctrl+tab", symbol: "arrow.right.square"),
            Key(name: "Previous Tab", keys: "ctrl+shift+tab", symbol: "arrow.left.square"),
            Key(name: "Minimize", keys: "cmd+m", symbol: "minus.square"),
            Key(name: "Hide App", keys: "cmd+h", symbol: "eye.slash"),
            Key(name: "Quit App", keys: "cmd+q", symbol: "power"),
            Key(name: "Full Screen", keys: "fn+f", symbol: "arrow.up.left.and.arrow.down.right"),
        ]),
        ("System", [
            Key(name: "Spotlight", keys: "cmd+space", symbol: "magnifyingglass"),
            Key(name: "Mission Control", keys: "ctrl+up", symbol: "rectangle.3.group"),
            Key(name: "App Windows", keys: "ctrl+down", symbol: "rectangle.stack"),
            Key(name: "Desktop Left", keys: "ctrl+left", symbol: "arrow.left.to.line"),
            Key(name: "Desktop Right", keys: "ctrl+right", symbol: "arrow.right.to.line"),
            Key(name: "Emoji & Symbols", keys: "ctrl+cmd+space", symbol: "face.smiling"),
            Key(name: "Screenshot Area", keys: "cmd+shift+4", symbol: "crop"),
            Key(name: "Screenshot Toolbar", keys: "cmd+shift+5", symbol: "camera.viewfinder"),
            Key(name: "Lock Screen", keys: "ctrl+cmd+q", symbol: "lock.fill"),
            Key(name: "Dictation (hold fn)", keys: "fn", symbol: "mic.fill"),
        ]),
    ]
}

// MARK: - Plugins tab

struct PluginsTab: View {
    @ObservedObject var model: SettingsModel
    @State private var catalog: [Catalog.Entry] = Catalog.bundledEntries()
    @State private var busy: String?
    @State private var error: String?
    @State private var editing: PluginManifest?
    @State private var version = 0                     // bumped to re-read the installed list

    @State private var url = HomeAssistantPlugin.shared.url
    @State private var token = HomeAssistantPlugin.shared.token
    @State private var haStatus: String?

    var body: some View {
        let _ = version
        let installed = Plugins.all
        Form {
            Section {
                if installed.isEmpty {
                    Text("Nothing installed yet. Add plugins from the list below, or make your own.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(installed, id: \.id) { p in
                    HStack {
                        row(name: p.name, symbol: p.symbol, detail: p.category + " · " + p.actions.map(\.name).joined(separator: " · "))
                        Spacer()
                        if let f = p as? FilePlugin {
                            Button("Edit") { editing = f.manifest }
                        }
                        Button("Remove", role: .destructive) { remove(p) }
                    }
                }
                HStack {
                    Button("New Plugin…") {
                        editing = PluginManifest(id: "", name: "", category: "Custom", symbol: "puzzlepiece.extension.fill",
                                                 actions: [PluginManifest.Act(id: "a1", name: "")])
                    }
                    Spacer()
                    Button("Open Plugins Folder") {
                        try? FileManager.default.createDirectory(at: Plugins.folder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(Plugins.folder)
                    }
                    Button("Reload") { _ = Plugins.files(reload: true); version += 1 }
                }
            } header: { Text("Installed") } footer: {
                Text("Installed plugins appear by name in every action menu (Strips & Corners).")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if model.config.installedModules.contains("homeassistant") { homeAssistant }

            ForEach(Plugins.categories, id: \.self) { cat in
                let entries = catalog.filter { $0.category == cat && !Plugins.isInstalled($0.id) }
                if !entries.isEmpty {
                    Section(cat) {
                        ForEach(entries) { e in
                            HStack {
                                row(name: e.name, symbol: e.symbol, detail: e.summary)
                                Spacer()
                                if busy == e.id { ProgressView().controlSize(.small) }
                                else { Button("Install") { Task { await install(e) } } }
                            }
                        }
                    }
                }
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .formStyle(.grouped)
        .task { catalog = await Catalog.entries() }
        .sheet(item: $editing) { m in
            PluginEditor(manifest: m, isNew: m.id.isEmpty) { saved in
                editing = nil
                if saved { version += 1 }
            }
        }
    }

    private func row(name: String, symbol: String, detail: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        } icon: { Image(systemName: symbol) }
    }

    private var homeAssistant: some View {
        Section("Home Assistant") {
            TextField("Address", text: $url, prompt: Text("http://homeassistant.local:8123"))
            SecureField("Access token", text: $token, prompt: Text("Long-lived access token"))
            HStack {
                Button("Save and Test") { Task { await testHA() } }
                if let haStatus { Text(haStatus).font(.caption).foregroundStyle(haStatus.hasPrefix("Connected") ? .green : .red) }
            }
            Text("Make a token in Home Assistant under your profile → Security → Long-lived access tokens. The token is kept in your keychain.")
                .font(.caption).foregroundStyle(.secondary)
            if url.lowercased().hasPrefix("http://") {
                Text("This address isn't encrypted: the token travels in the clear on your network. Use https if Home Assistant has it.")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private func install(_ e: Catalog.Entry) async {
        busy = e.id; error = nil
        do {
            try await Catalog.install(e) { id in
                if !model.config.installedModules.contains(id) { model.config.installedModules.append(id) }
                Plugins.installedModules = Set(model.config.installedModules)
            }
        } catch { self.error = "\(e.name): \(error)" }
        busy = nil
        version += 1
    }

    private func remove(_ p: EdgePlugin) {
        if Plugins.modules.contains(where: { $0.id == p.id }) {
            model.config.installedModules.removeAll { $0 == p.id }
            Plugins.installedModules = Set(model.config.installedModules)
        } else {
            Plugins.removeFile(p.id)
        }
        version += 1
    }

    private func testHA() async {
        HomeAssistantPlugin.shared.url = url
        HomeAssistantPlugin.shared.token = token
        haStatus = "Testing…"
        do { haStatus = try await HomeAssistantPlugin.shared.test() }
        catch { haStatus = "\(error)" }
    }
}

extension PluginManifest: Identifiable {}

// MARK: - Editor

/// Make or change a plugin without writing JSON: a name, optionally the app its keys go
/// to, and a list of actions, each a keystroke, link, Shortcut or command.
private struct PluginEditor: View {
    @State var manifest: PluginManifest
    let isNew: Bool
    let done: (Bool) -> Void
    @State private var error: String?

    private enum Kind: String, CaseIterable { case keys = "Keys", url = "Link", shortcut = "Shortcut", run = "Command" }
    private static let symbols = ["puzzlepiece.extension.fill", "star.fill", "bolt.fill", "keyboard", "video.fill", "music.note",
                                  "house.fill", "lightbulb.fill", "terminal.fill", "globe", "paintbrush.fill", "gamecontroller.fill",
                                  "doc.text.fill", "mic.fill", "camera.fill", "hammer.fill"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $manifest.name, prompt: Text("e.g. Photoshop"))
                    Picker("Category", selection: Binding(get: { manifest.category ?? "Custom" }, set: { manifest.category = $0 })) {
                        ForEach(Plugins.categories, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("Icon", selection: Binding(get: { manifest.symbol ?? Self.symbols[0] }, set: { manifest.symbol = $0 })) {
                        ForEach(Self.symbols, id: \.self) { Image(systemName: $0).tag($0) }
                    }
                    LabeledContent("Send keys to") {
                        HStack {
                            Text(appName).foregroundStyle(manifest.apps?.isEmpty == false ? .primary : .secondary)
                            Button("Choose…") { chooseApp() }
                            if manifest.apps?.isEmpty == false {
                                Button { manifest.apps = nil } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless)
                            }
                        }
                    }
                } footer: {
                    Text("With an app chosen, it's brought forward for a moment to receive the keys, then the app you were in comes back.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach($manifest.actions) { $a in
                    Section {
                        HStack {
                            TextField("Action name", text: $a.name, prompt: Text("e.g. Brush Tool"))
                            Button(role: .destructive) { manifest.actions.removeAll { $0.id == a.id } } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless).disabled(manifest.actions.count == 1)
                        }
                        Picker("Does", selection: Binding(get: { kind(a) }, set: { setKind(&a, $0) })) {
                            ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        switch kind(a) {
                        case .keys:
                            KeyRecorder(title: "Keys", value: Binding(get: { a.keys ?? "" }, set: { a.keys = $0 }),
                                        modifiersAlone: true) { k in
                                if a.name.isEmpty { a.name = k.name }
                                if a.symbol == nil { a.symbol = k.symbol }
                            }
                        case .url:
                            TextField("Link", text: Binding(get: { a.url ?? "" }, set: { a.url = $0 }), prompt: Text("https://…"))
                        case .shortcut:
                            TextField("Shortcut name", text: Binding(get: { a.shortcut ?? "" }, set: { a.shortcut = $0 }))
                        case .run:
                            TextField("Command", text: Binding(get: { a.run ?? "" }, set: { a.run = $0 }), prompt: Text("open -a Terminal"))
                                .font(.system(.body, design: .monospaced))
                        }
                    }
                }
                Section {
                    Button("Add Action") {
                        var n = manifest.actions.count + 1
                        while manifest.actions.contains(where: { $0.id == "a\(n)" }) { n += 1 }
                        manifest.actions.append(PluginManifest.Act(id: "a\(n)", name: ""))
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                if let error { Text(error).font(.caption).foregroundStyle(.red).lineLimit(2) }
                Spacer()
                Button("Cancel") { done(false) }.keyboardShortcut(.cancelAction)
                Button(isNew ? "Create" : "Save") { save() }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 520, height: 560)
    }

    private var appName: String {
        guard let id = manifest.apps?.first, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
            return manifest.apps?.first ?? "The app in front"
        }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    private func kind(_ a: PluginManifest.Act) -> Kind {
        a.url != nil ? .url : a.shortcut != nil ? .shortcut : a.run != nil ? .run : .keys
    }

    private func setKind(_ a: inout PluginManifest.Act, _ k: Kind) {
        guard k != kind(a) else { return }
        a.keys = k == .keys ? "" : nil
        a.url = k == .url ? "" : nil
        a.shortcut = k == .shortcut ? "" : nil
        a.run = k == .run ? "" : nil
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
        manifest.apps = [id]
        if manifest.name.isEmpty { manifest.name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "") }
    }

    private func save() {
        var m = manifest
        m.name = m.name.trimmingCharacters(in: .whitespaces)
        if isNew { m.id = Plugins.newID(for: m.name) }
        for i in m.actions.indices {
            m.actions[i].name = m.actions[i].name.trimmingCharacters(in: .whitespaces)
            if m.actions[i].keys == "" { m.actions[i].keys = nil }
            if let k = m.actions[i].keys, !Keys.isValid(k) { error = "\(m.actions[i].name): can't read the keys \(k)"; return }
        }
        // Stable action ids from the names, so gestures keep pointing at them.
        var used = Set<String>()
        for i in m.actions.indices where m.actions[i].id.range(of: "^a[0-9]+$", options: .regularExpression) != nil {
            var id = Plugins.slug(m.actions[i].name, or: "action"), n = 2
            let base = id
            while used.contains(id) || m.actions.contains(where: { $0.id == id }) { id = "\(base)-\(n)"; n += 1 }
            m.actions[i].id = id
            used.insert(id)
        }
        do { try Plugins.save(m); done(true) }
        catch { self.error = "\(error)" }
    }
}
