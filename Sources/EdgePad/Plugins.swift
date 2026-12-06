import AppKit
import Foundation

/// A plugin adds actions that any gesture can run (Action kind `.plugin`, value
/// "<plugin id>/<action id>", options in `Action.params`). Nothing is built in: plugins are
/// installed from the catalog in the EdgePad repo (Settings → Plugins) or made in the editor.
/// Two are modules compiled into the app (System, Home Assistant), so installing one just
/// switches it on; every other plugin is a JSON file in ~/Library/Application Support/EdgePad/Plugins.
protocol EdgePlugin: AnyObject {
    var id: String { get }
    var name: String { get }
    var symbol: String { get }
    var category: String { get }
    var actions: [PluginAction] { get }
    /// The values a `.choice` option can take: (id stored in the config, label shown).
    func choices(for option: String) async throws -> [PluginChoice]
    /// Does the action. Returns the text for the on-screen indicator (nil: the action's name).
    @MainActor func run(_ action: String, _ params: [String: String]) async throws -> String?
}

extension EdgePlugin {
    func choices(for option: String) async throws -> [PluginChoice] { [] }
    func action(_ id: String) -> PluginAction? { actions.first { $0.id == id } }
}

struct PluginAction: Identifiable {
    let id: String
    let name: String
    let symbol: String
    var options: [PluginOption] = []
}

struct PluginOption: Identifiable {
    enum Kind { case text(placeholder: String), choice }
    let id: String
    let label: String
    let kind: Kind
}

struct PluginChoice: Identifiable, Hashable { let id: String; let label: String }

struct PluginError: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
}

enum Plugins {
    static let categories = ["AI", "Meetings", "Media", "Home", "System", "Apps", "Custom"]
    /// Compiled-in modules; shown only once installed (`Config.installedModules`).
    static let modules: [EdgePlugin] = [SystemPlugin(), HomeAssistantPlugin.shared]
    /// Set from the config by the engine.
    static var installedModules: Set<String> = []
    static var folder: URL { Config.url.deletingLastPathComponent().appendingPathComponent("Plugins", isDirectory: true) }

    /// Installed modules, then the plugin files in `folder`, by category then name. The folder
    /// is read again only when it changes (its modification time), or on `reload`.
    static var all: [EdgePlugin] {
        (modules.filter { installedModules.contains($0.id) } + files())
            .sorted { ($0.category, $0.name.lowercased()) < ($1.category, $1.name.lowercased()) }
    }

    private static var cache: (stamp: timespec, plugins: [FilePlugin])?
    private static let cacheLock = NSLock()

    static func files(reload: Bool = false) -> [FilePlugin] {
        var st = stat()
        let stamp = stat(folder.path, &st) == 0 ? st.st_mtimespec : timespec()
        cacheLock.lock(); defer { cacheLock.unlock() }
        if !reload, let c = cache, c.stamp.tv_sec == stamp.tv_sec, c.stamp.tv_nsec == stamp.tv_nsec { return c.plugins }
        let plugins = FilePlugin.loadAll(from: folder)
        cache = (stamp, plugins)
        return plugins
    }

    static func resolve(_ ref: String?) -> (EdgePlugin, PluginAction)? {
        guard let ref, let slash = ref.firstIndex(of: "/") else { return nil }
        let pid = String(ref[..<slash]), aid = String(ref[ref.index(after: slash)...])
        guard let p = all.first(where: { $0.id == pid }), let a = p.action(aid) else { return nil }
        return (p, a)
    }

    /// "Teams: Mute / Unmute"
    static func title(_ ref: String?) -> String? {
        resolve(ref).map { "\($0.0.name): \($0.1.name)" }
    }

    static func run(_ action: Action) {
        guard let (plugin, a) = resolve(action.value) else {
            NSLog("EdgePad: plugin action not found: %@", action.value ?? "nil")
            HUD.shared.show(title: "EdgePad", symbol: "puzzlepiece.extension", level: nil, detail: "Plugin not installed")
            return
        }
        Task { @MainActor in
            do {
                let detail = try await plugin.run(a.id, action.params ?? [:])
                HUD.shared.show(title: plugin.name, symbol: a.symbol, level: nil, detail: detail ?? a.name)
            } catch {
                NSLog("EdgePad: %@ / %@: %@", plugin.name, a.name, "\(error)")
                HUD.shared.show(title: plugin.name, symbol: "exclamationmark.triangle.fill", level: nil, detail: "\(error)")
            }
        }
    }

    /// "Brush Tool" → "brush-tool"
    static func slug(_ name: String, or fallback: String) -> String {
        var s = String(name.lowercased().unicodeScalars.map { CharacterSet.alphanumerics.contains($0) && $0.isASCII ? Character($0) : "-" })
        while s.contains("--") { s = s.replacingOccurrences(of: "--", with: "-") }
        s = String(s.trimmingCharacters(in: CharacterSet(charactersIn: "-")).prefix(40))
        return s.isEmpty ? fallback : s
    }

    // MARK: install / remove

    static func isInstalled(_ id: String) -> Bool {
        installedModules.contains(id) || files().contains { $0.id == id }
    }

    /// Writes a plugin file (yours alone: 0600 in a 0700 folder).
    static func save(_ m: PluginManifest) throws {
        try m.validate()
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let url = folder.appendingPathComponent(m.id + ".json")
        try enc.encode(m).write(to: url, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        _ = files(reload: true)
    }

    static func removeFile(_ id: String) {
        for p in files() where p.id == id { try? FileManager.default.removeItem(at: p.file) }
        _ = files(reload: true)
    }

    /// A free id for a new plugin named `name`.
    static func newID(for name: String) -> String {
        let base = slug(name, or: "plugin")
        var id = base, n = 2
        while modules.contains(where: { $0.id == id }) || files().contains(where: { $0.id == id }) { id = "\(base)-\(n)"; n += 1 }
        return id
    }
}

// MARK: - Plugin files

/// A plugin file. Each action presses keys (sent to the plugin's app, which is brought
/// forward for a moment, or to the app in front), opens a link, runs a Shortcut, or runs a
/// shell command (only in plugins you make; ones from the catalog can't).
///
///     { "id": "teams", "name": "Teams", "category": "Meetings", "symbol": "video.fill",
///       "apps": ["com.microsoft.teams2"],
///       "actions": [ { "id": "mute", "name": "Mute / Unmute", "keys": "cmd+shift+m" },
///                    { "id": "say", "name": "Say", "run": "say \"$EDGEPAD_TEXT\"",
///                      "options": [ { "id": "text", "label": "Text" } ] } ] }
struct PluginManifest: Codable, Equatable {
    struct Option: Codable, Equatable { var id: String; var label: String; var placeholder: String? }
    struct Act: Codable, Equatable, Identifiable {
        var id: String
        var name: String
        var symbol: String?
        var keys: String?
        var url: String?
        var shortcut: String?
        var run: String?
        var options: [Option]?
        /// keys: a system-wide shortcut, sent without bringing the plugin's app forward.
        var global: Bool?
    }
    var id: String
    var name: String
    var category: String?
    var symbol: String?
    /// Bundle ids of the app the keys go to (the first one running); none: the app in front.
    var apps: [String]?
    /// Put the previous app back after sending keys (default true).
    var restoreApp: Bool?
    var actions: [Act]

    func validate(catalog: Bool = false) throws {
        guard id.range(of: "^[a-z0-9][a-z0-9-]{0,40}$", options: .regularExpression) != nil,
              !Plugins.modules.contains(where: { $0.id == id }) else { throw PluginError("bad plugin id \(id)") }
        guard !name.isEmpty, !actions.isEmpty else { throw PluginError("a plugin needs a name and at least one action") }
        for a in actions {
            let set = [a.keys, a.url, a.shortcut, a.run].compactMap { $0?.isEmpty == false ? $0 : nil }
            guard !a.id.isEmpty, !a.name.isEmpty, set.count == 1 else { throw PluginError("\(a.name.isEmpty ? "an action" : a.name) needs exactly one thing to do") }
            if catalog && a.run != nil { throw PluginError("plugins from the catalog can't run commands") }
            if let u = a.url, !["http", "https"].contains(URL(string: u)?.scheme ?? "") && catalog { throw PluginError("catalog links must be http(s)") }
        }
    }
}

final class FilePlugin: EdgePlugin {
    let manifest: PluginManifest
    let file: URL
    var id: String { manifest.id }
    var name: String { manifest.name }
    var symbol: String { manifest.symbol ?? "puzzlepiece.extension.fill" }
    var category: String { manifest.category.flatMap { Plugins.categories.contains($0) ? $0 : nil } ?? "Custom" }
    var actions: [PluginAction] {
        manifest.actions.map { a in
            PluginAction(id: a.id, name: a.name, symbol: a.symbol ?? symbol,
                         options: (a.options ?? []).map { PluginOption(id: $0.id, label: $0.label, kind: .text(placeholder: $0.placeholder ?? "")) })
        }
    }

    init(manifest: PluginManifest, file: URL) { self.manifest = manifest; self.file = file }

    static func loadAll(from folder: URL) -> [FilePlugin] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var seen = Set<String>()
        return files.filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }.compactMap { url in
            // A plugin presses keys and may run commands, so it must be yours alone: owned by
            // you, and not changeable by other users (a file or folder others can write is ignored).
            for path in [url.path, folder.path] {
                var st = stat()
                guard lstat(path, &st) == 0, st.st_uid == getuid(), st.st_mode & (S_IWGRP | S_IWOTH) == 0,
                      (st.st_mode & S_IFMT) != S_IFLNK else {
                    NSLog("EdgePad: plugin %@ ignored: not owned by you, or writable by others", url.lastPathComponent)
                    return nil
                }
            }
            do {
                var m = try JSONDecoder().decode(PluginManifest.self, from: Data(contentsOf: url))
                if m.id.hasPrefix("script.") { m.id = String(m.id.dropFirst(7)) }
                try m.validate()
                guard seen.insert(m.id).inserted else { throw PluginError("another plugin already has the id \(m.id)") }
                return FilePlugin(manifest: m, file: url)
            } catch { NSLog("EdgePad: plugin %@ not loaded: %@", url.lastPathComponent, "\(error)"); return nil }
        }
    }

    @MainActor func run(_ action: String, _ params: [String: String]) async throws -> String? {
        guard let a = manifest.actions.first(where: { $0.id == action }) else { throw PluginError("Unknown action") }
        if let keys = a.keys, !keys.isEmpty {
            if a.global == true {
                guard Keys.combo(keys) else { throw PluginError("Can't read the keys \(keys)") }
            } else {
                try await sendKeys(keys)
            }
        } else if let u = a.url, let url = URL(string: u) {
            NSWorkspace.shared.open(url)
        } else if let s = a.shortcut, !s.isEmpty {
            Run.shortcut(s)
        } else if let cmd = a.run {
            var env: [String: String] = [:]
            for (k, v) in params { env["EDGEPAD_" + k.uppercased()] = v }
            Run.shell(cmd, env: env)
        }
        return nil
    }

    /// Keyboard shortcuts usually only work in the app in front, so the plugin's app is
    /// brought forward for a moment and the previous one put back.
    @MainActor private func sendKeys(_ keys: String) async throws {
        guard let apps = manifest.apps, !apps.isEmpty else {
            guard Keys.combo(keys) else { throw PluginError("Can't read the keys \(keys)") }
            return
        }
        guard let target = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier.map(apps.contains) ?? false }) else {
            throw PluginError("\(name) isn't running")
        }
        let previous = NSWorkspace.shared.frontmostApplication
        if previous != target {
            target.activate()
            try await Task.sleep(for: .milliseconds(250))
        }
        guard Keys.combo(keys) else { throw PluginError("Can't read the keys \(keys)") }
        if manifest.restoreApp ?? true, let previous, previous != target {
            try await Task.sleep(for: .milliseconds(200))
            previous.activate()
        }
    }
}

// MARK: - Catalog

/// The plugins offered in Settings → Plugins, from the `plugins` folder of the EdgePad repo
/// (a copy ships inside the app for when GitHub can't be reached).
enum Catalog {
    struct Entry: Codable, Identifiable, Hashable {
        let id: String
        let name: String
        let category: String
        let symbol: String
        let summary: String
        var file: String?
        var module: Bool?
    }
    private struct Index: Codable { let plugins: [Entry] }

    static let base = URL(string: "https://raw.githubusercontent.com/sbaillar/edgePad/main/plugins/")!
    static var bundled: URL? { Bundle.main.resourceURL?.appendingPathComponent("plugins", isDirectory: true) }

    /// The repo's list, or the copy in the app.
    static func entries() async -> [Entry] {
        if let data = try? await fetch("index.json"), let i = try? JSONDecoder().decode(Index.self, from: data) { return i.plugins }
        return bundledEntries()
    }

    static func bundledEntries() -> [Entry] {
        guard let url = bundled?.appendingPathComponent("index.json"), let data = try? Data(contentsOf: url),
              let i = try? JSONDecoder().decode(Index.self, from: data) else { return [] }
        return i.plugins
    }

    /// Installs a catalog plugin: switches a module on (via `enableModule`), or downloads its
    /// file (the app's own copy if offline), checks it, and saves it.
    @MainActor static func install(_ e: Entry, enableModule: (String) -> Void) async throws {
        if e.module == true { enableModule(e.id); return }
        guard let file = e.file, file.range(of: "^[a-z0-9-]+\\.json$", options: .regularExpression) != nil else {
            throw PluginError("bad catalog entry")
        }
        var data = try? await fetch(file)
        if data == nil, let local = bundled?.appendingPathComponent(file) { data = try? Data(contentsOf: local) }
        guard let data else { throw PluginError("Couldn't download \(e.name)") }
        let m = try JSONDecoder().decode(PluginManifest.self, from: data)
        guard m.id == e.id else { throw PluginError("\(file) doesn't match the catalog") }
        try m.validate(catalog: true)
        try Plugins.save(m)
    }

    /// Installs from the app's own copy without asking the network (for upgrading old settings).
    static func installBundled(_ id: String) {
        guard let e = bundledEntries().first(where: { $0.id == id }), let file = e.file,
              let url = bundled?.appendingPathComponent(file), let data = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode(PluginManifest.self, from: data), (try? m.validate(catalog: true)) != nil else { return }
        try? Plugins.save(m)
    }

    private static func fetch(_ name: String) async throws -> Data {
        var req = URLRequest(url: base.appendingPathComponent(name), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.setValue("EdgePad", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession(configuration: .ephemeral).data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200, data.count < 256_000 else { throw PluginError("download failed") }
        return data
    }

    /// Settings from older versions: Apple Home actions become plain Shortcut/app actions,
    /// and plugins that used to be built in are installed if a gesture uses them.
    static func migrate(_ cfg: inout Config) {
        var modules = Set(cfg.installedModules)
        func fix(_ a: inout Action) {
            guard a.type == .plugin, var ref = a.value else { return }
            if ref.hasPrefix("script.") { ref = String(ref.dropFirst(7)); a.value = ref }
            switch ref {
            case "applehome/shortcut": a = Action(type: .shortcut, value: a.params?["shortcut"])
            case "applehome/open": a = Action(type: .app, value: "com.apple.Home")
            default:
                let pid = String(ref.prefix { $0 != "/" })
                if Plugins.modules.contains(where: { $0.id == pid }) { modules.insert(pid) }
                else if !Plugins.files().contains(where: { $0.id == pid }) { installBundled(pid) }
            }
        }
        for kp in Config.actionPaths {
            fix(&cfg[keyPath: kp])
            // Claude dictation holds set up before they had a name.
            if cfg[keyPath: kp].type == .pressRelease, cfg[keyPath: kp].with == ClaudeApp.bundleID,
               cfg[keyPath: kp].params?["label"] == nil {
                cfg[keyPath: kp].params?["label"] = "Dictate"
            }
        }
        cfg.installedModules = Array(modules).sorted()
        // The Claude plugin follows the Claude app's current shortcuts.
        if Plugins.files().contains(where: { $0.id == "claude" }) { try? Plugins.save(ClaudeApp.plugin()) }
    }
}

// MARK: - System

final class SystemPlugin: EdgePlugin {
    let id = "system", name = "System", symbol = "desktopcomputer", category = "System"
    let actions = [
        PluginAction(id: "lock", name: "Lock Screen", symbol: "lock.fill"),
        PluginAction(id: "displayOff", name: "Turn Off Display", symbol: "display"),
        PluginAction(id: "lockDisplayOff", name: "Lock and Turn Off Display", symbol: "lock.display"),
        PluginAction(id: "sleep", name: "Sleep", symbol: "moon.zzz.fill"),
        PluginAction(id: "screenSaver", name: "Start Screen Saver", symbol: "sparkles.tv"),
        PluginAction(id: "darkMode", name: "Toggle Dark Mode", symbol: "circle.lefthalf.filled"),
        PluginAction(id: "windowLeft", name: "Window: Left Half", symbol: "rectangle.lefthalf.filled"),
        PluginAction(id: "windowRight", name: "Window: Right Half", symbol: "rectangle.righthalf.filled"),
        PluginAction(id: "windowTop", name: "Window: Top Half", symbol: "rectangle.tophalf.filled"),
        PluginAction(id: "windowBottom", name: "Window: Bottom Half", symbol: "rectangle.bottomhalf.filled"),
        PluginAction(id: "windowFill", name: "Window: Fill Screen", symbol: "rectangle.fill"),
        PluginAction(id: "windowCenter", name: "Window: Center", symbol: "rectangle.center.inset.filled"),
        PluginAction(id: "windowNextDisplay", name: "Window: Next Display", symbol: "rectangle.on.rectangle"),
    ]

    @MainActor func run(_ action: String, _ params: [String: String]) async throws -> String? {
        switch action {
        case "lock":
            lock()
        case "displayOff":
            try await pmset("displaysleepnow")
        case "lockDisplayOff":
            lock()
            try await Task.sleep(for: .milliseconds(600))
            try await pmset("displaysleepnow")
        case "sleep":
            try await pmset("sleepnow")
        case "screenSaver":
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app"))
        case "darkMode":
            // Asks once for permission to control System Events.
            var err: NSDictionary?
            NSAppleScript(source: "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode")?
                .executeAndReturnError(&err)
            if let err { throw PluginError(err[NSAppleScript.errorMessage] as? String ?? "Couldn't change the appearance") }
        case "windowLeft": try WindowMover.move(.left)
        case "windowRight": try WindowMover.move(.right)
        case "windowTop": try WindowMover.move(.top)
        case "windowBottom": try WindowMover.move(.bottom)
        case "windowFill": try WindowMover.move(.fill)
        case "windowCenter": try WindowMover.move(.center)
        case "windowNextDisplay": try WindowMover.move(.nextDisplay)
        default:
            throw PluginError("Unknown action")
        }
        return nil
    }

    /// The system's Lock Screen shortcut (Control-Command-Q).
    private func lock() { Keys.combo("ctrl+cmd+q") }

    private func pmset(_ arg: String) async throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = [arg]
        p.environment = Updater.cleanEnvironment
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw PluginError("pmset \(arg) failed") }
    }
}


// MARK: - Shortcuts

enum Shortcuts {
    /// The names from `shortcuts list`.
    static func names() throws -> [String] {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        p.arguments = ["list"]
        p.environment = Updater.cleanEnvironment.merging(["HOME": NSHomeDirectory()]) { $1 }
        p.standardOutput = out
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }
}
