import AppKit
import Foundation

/// A plugin adds actions that any gesture can run (Action kind `.plugin`, value
/// "<plugin id>/<action id>", options in `Action.params`). Built-in plugins live in this
/// folder; script plugins are JSON files in ~/Library/Application Support/EdgePad/Plugins.
protocol EdgePlugin: AnyObject {
    var id: String { get }
    var name: String { get }
    var symbol: String { get }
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
    static let builtIn: [EdgePlugin] = [SystemPlugin(), HomeAssistantPlugin.shared, AppleHomePlugin()]
        + Meetings.apps.map(MeetingPlugin.init)
    static var folder: URL { Config.url.deletingLastPathComponent().appendingPathComponent("Plugins", isDirectory: true) }

    /// Built-in plugins, then the script plugins in `folder`. The folder is read again only when
    /// it changes (its modification time, which moves when a file is added, removed or saved by
    /// an editor), or on Settings → Plugins → Reload.
    static var all: [EdgePlugin] { builtIn + scripts() }
    /// Plugins switched off in Settings → Plugins: hidden from the action lists and not run.
    static var disabled: Set<String> = []
    static var enabled: [EdgePlugin] { all.filter { !disabled.contains($0.id) } }

    private static var cache: (stamp: timespec, plugins: [ScriptPlugin])?
    private static let cacheLock = NSLock()

    static func scripts(reload: Bool = false) -> [ScriptPlugin] {
        var st = stat()
        let stamp = stat(folder.path, &st) == 0 ? st.st_mtimespec : timespec()
        cacheLock.lock(); defer { cacheLock.unlock() }
        if !reload, let c = cache, c.stamp.tv_sec == stamp.tv_sec, c.stamp.tv_nsec == stamp.tv_nsec { return c.plugins }
        let plugins = ScriptPlugin.loadAll(from: folder)
        cache = (stamp, plugins)
        return plugins
    }

    static func resolve(_ ref: String?) -> (EdgePlugin, PluginAction)? {
        guard let ref, let slash = ref.firstIndex(of: "/") else { return nil }
        let pid = String(ref[..<slash]), aid = String(ref[ref.index(after: slash)...])
        guard let p = all.first(where: { $0.id == pid }), let a = p.action(aid) else { return nil }
        return (p, a)
    }

    static func run(_ action: Action) {
        guard let (plugin, a) = resolve(action.value) else {
            NSLog("EdgePad: plugin action not found: %@", action.value ?? "nil")
            return
        }
        guard !disabled.contains(plugin.id) else {
            HUD.shared.show(title: plugin.name, symbol: "puzzlepiece.extension", level: nil, detail: "Plugin is switched off")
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
}

// MARK: - System

final class SystemPlugin: EdgePlugin {
    let id = "system", name = "System", symbol = "desktopcomputer"
    let actions = [
        PluginAction(id: "lock", name: "Lock Screen", symbol: "lock.fill"),
        PluginAction(id: "displayOff", name: "Turn Off Display", symbol: "display"),
        PluginAction(id: "lockDisplayOff", name: "Lock and Turn Off Display", symbol: "lock.display"),
        PluginAction(id: "sleep", name: "Sleep", symbol: "moon.zzz.fill"),
        PluginAction(id: "screenSaver", name: "Start Screen Saver", symbol: "sparkles.tv"),
        PluginAction(id: "darkMode", name: "Toggle Dark Mode", symbol: "circle.lefthalf.filled"),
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

// MARK: - Apple Home

/// Apple only lets iPhone, iPad and Catalyst apps use HomeKit, so a Mac menu-bar app can't
/// talk to Home directly. Shortcuts can: make a Shortcut with a Home action ("Office Light
/// Off") and run it from here.
final class AppleHomePlugin: EdgePlugin {
    let id = "applehome", name = "Apple Home", symbol = "house.fill"
    let actions = [
        PluginAction(id: "shortcut", name: "Run Home Shortcut", symbol: "house.fill",
                     options: [PluginOption(id: "shortcut", label: "Shortcut", kind: .choice)]),
        PluginAction(id: "open", name: "Open Home App", symbol: "house"),
    ]

    func choices(for option: String) async throws -> [PluginChoice] {
        try Self.shortcutNames().map { PluginChoice(id: $0, label: $0) }
    }

    /// The names from `shortcuts list`.
    static func shortcutNames() throws -> [String] {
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

    @MainActor func run(_ action: String, _ params: [String: String]) async throws -> String? {
        switch action {
        case "shortcut":
            guard let name = params["shortcut"], !name.isEmpty else { throw PluginError("Choose a Shortcut") }
            Run.shortcut(name)
            return name
        case "open":
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Home.app"))
            return nil
        default:
            throw PluginError("Unknown action")
        }
    }
}

// MARK: - Script plugins

/// A JSON file in the Plugins folder:
///
///     { "id": "sonos", "name": "Sonos", "symbol": "hifispeaker.fill",
///       "actions": [ { "id": "pause", "name": "Pause", "run": "curl -s http://sonos.local/pause" },
///                    { "id": "say", "name": "Say", "run": "say \"$EDGEPAD_TEXT\"",
///                      "options": [ { "id": "text", "label": "Text" } ] } ] }
///
/// `run` goes to zsh; each option arrives as $EDGEPAD_<ID> (upper-cased).
final class ScriptPlugin: EdgePlugin {
    struct Manifest: Decodable {
        struct Option: Decodable { let id: String; let label: String; let placeholder: String? }
        struct Act: Decodable { let id: String; let name: String; let symbol: String?; let run: String; let options: [Option]? }
        let id: String
        let name: String
        let symbol: String?
        let actions: [Act]
    }

    let manifest: Manifest
    let file: URL
    var id: String { "script." + manifest.id }
    var name: String { manifest.name }
    var symbol: String { manifest.symbol ?? "puzzlepiece.extension.fill" }
    var actions: [PluginAction] {
        manifest.actions.map { a in
            PluginAction(id: a.id, name: a.name, symbol: a.symbol ?? symbol,
                         options: (a.options ?? []).map { PluginOption(id: $0.id, label: $0.label, kind: .text(placeholder: $0.placeholder ?? "")) })
        }
    }

    init(manifest: Manifest, file: URL) { self.manifest = manifest; self.file = file }

    static func loadAll(from folder: URL) -> [ScriptPlugin] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }.compactMap { url in
            // A plugin runs commands, so it must be yours alone: owned by you, and not
            // changeable by other users (a file or folder others can write is ignored).
            for path in [url.path, folder.path] {
                var st = stat()
                guard lstat(path, &st) == 0, st.st_uid == getuid(), st.st_mode & (S_IWGRP | S_IWOTH) == 0,
                      (st.st_mode & S_IFMT) != S_IFLNK else {
                    NSLog("EdgePad: plugin %@ ignored: not owned by you, or writable by others", url.lastPathComponent)
                    return nil
                }
            }
            do { return ScriptPlugin(manifest: try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: url)), file: url) }
            catch { NSLog("EdgePad: plugin %@ not loaded: %@", url.lastPathComponent, "\(error)"); return nil }
        }
    }

    @MainActor func run(_ action: String, _ params: [String: String]) async throws -> String? {
        guard let a = manifest.actions.first(where: { $0.id == action }) else { throw PluginError("Unknown action") }
        var env: [String: String] = [:]
        for (k, v) in params { env["EDGEPAD_" + k.uppercased()] = v }
        Run.shell(a.run, env: env)
        return nil
    }
}
