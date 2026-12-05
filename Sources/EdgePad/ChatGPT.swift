import AppKit

/// The ChatGPT desktop app: a ready-made corner built on the catalog's ChatGPT plugin, which
/// uses the app's default shortcuts.
enum ChatGPTApp {
    /// The current app, then the older ChatGPT-only app.
    static let bundleIDs = ["com.openai.codex", "com.openai.chat"]
    static var bundleID: String {
        bundleIDs.first { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil } ?? bundleIDs[0]
    }

    /// Sets up a corner for ChatGPT: tap opens the Mini window, double-tap a new chat, and press
    /// and hold dictates into ChatGPT, then stops and sends with Return when you lift.
    static func applyCorner(_ corner: String, to cfg: inout Config) throws {
        if !Plugins.isInstalled("chatgpt") { Catalog.installBundled("chatgpt") }
        guard Plugins.isInstalled("chatgpt") else { throw PluginError("The ChatGPT plugin couldn't be installed") }
        var hold = Action(type: .pressRelease, value: "cmd+shift+d", with: bundleID)
        hold.params = ["release": "cmd+shift+d, wait 1, return", "label": "Dictate"]
        let p = Config.cornerPaths(corner)
        cfg[keyPath: p.tap] = Action(type: .plugin, value: "chatgpt/mini")
        cfg[keyPath: p.double] = Action(type: .plugin, value: "chatgpt/newChat")
        cfg[keyPath: p.hold] = hold
    }
}
