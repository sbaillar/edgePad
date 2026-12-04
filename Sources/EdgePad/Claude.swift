import Foundation

/// The Claude desktop app: a plugin made from its current keyboard settings, and a ready-made
/// corner. Only the three shortcut preferences are read from Claude's settings file.
enum ClaudeApp {
    static let bundleID = "com.anthropic.claudefordesktop"
    static var settingsFile: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")
    }

    struct Shortcuts {
        /// Quick Entry, anywhere (Claude's default: double-tap Option). nil: switched off.
        var quickEntry: String? = "option, option"
        /// Voice Quick Entry, anywhere (off unless set).
        var voice: String?
        /// Dictation in Claude's window (default ⌘D). nil: switched off.
        var dictation: String? = "cmd+d"
    }

    /// Claude's shortcuts as set on this Mac (defaults if the settings can't be read).
    static func shortcuts() -> Shortcuts {
        var s = Shortcuts()
        guard let data = try? Data(contentsOf: settingsFile),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let prefs = json["preferences"] as? [String: Any] else { return s }
        /// "off" → nil, a named default → `named`, {accelerator} → converted.
        func read(_ key: String, named: [String: String?]) -> String?? {
            switch prefs[key] {
            case let name as String: return named[name] ?? .some(nil)
            case let obj as [String: Any]: return .some((obj["accelerator"] as? String).flatMap(Keys.fromAccelerator))
            default: return nil                                             // not set: keep the default
            }
        }
        if let v = read("quickEntryShortcut", named: ["double-tap-option": "option, option", "off": nil]) { s.quickEntry = v }
        // Caps Lock voice shortcuts can't be pressed for you, so they count as off.
        if let v = read("quickEntryDictationShortcut", named: ["off": nil]) { s.voice = v }
        if let v = read("dictationShortcut", named: ["default": "cmd+d", "off": nil]) { s.dictation = v }
        return s
    }

    /// The Claude plugin, with this Mac's shortcuts. Keys go to Claude (brought forward and left
    /// in front), except the Quick Entry ones, which work anywhere.
    static func plugin(_ s: Shortcuts = shortcuts()) -> PluginManifest {
        typealias Act = PluginManifest.Act
        var acts: [Act] = []
        if let k = s.quickEntry { acts.append(Act(id: "quickEntry", name: "Quick Entry", symbol: "sparkles", keys: k, global: true)) }
        if let k = s.voice { acts.append(Act(id: "voice", name: "Voice Quick Entry", symbol: "waveform", keys: k, global: true)) }
        acts.append(Act(id: "newChat", name: "New Chat", symbol: "square.and.pencil", keys: "cmd+n"))
        if let k = s.dictation { acts.append(Act(id: "dictation", name: "Dictation", symbol: "mic.fill", keys: k)) }
        acts += [
            Act(id: "commands", name: "Search & Commands", symbol: "magnifyingglass", keys: "cmd+k"),
            Act(id: "sidebar", name: "Toggle Sidebar", symbol: "sidebar.left", keys: "cmd+b"),
        ]
        return PluginManifest(id: "claude", name: "Claude", category: "AI", symbol: "sparkles",
                              apps: [bundleID], restoreApp: false, actions: acts)
    }

    /// Sets up a corner for Claude: tap opens Quick Entry, double-tap a new chat, and press and
    /// hold dictates into Claude, then sends with Return when you lift.
    static func applyCorner(_ corner: String, to cfg: inout Config) throws {
        let s = shortcuts()
        try Plugins.save(plugin(s))
        let tap = s.quickEntry != nil ? Action(type: .plugin, value: "claude/quickEntry") : Action.none
        let double = Action(type: .plugin, value: "claude/newChat")
        var hold = Action.none
        if let d = s.dictation {
            hold = Action(type: .pressRelease, value: d, with: bundleID)
            hold.params = ["release": "return", "delay": "0.5"]
        }
        if corner == "topLeft" { cfg.topLeftTap = tap; cfg.topLeft = double; cfg.topLeftHold = hold }
        else { cfg.topRightTap = tap; cfg.topRight = double; cfg.topRightHold = hold }
    }
}
