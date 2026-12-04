import AppKit

enum Actions {
    static func run(_ action: Action) {
        switch action.type {
        case .none: return
        case .mute:
            toggleMicMute(uid: action.value, name: action.deviceName)
        case .meeting:
            if let c = action.value.flatMap(Meetings.Command.init(rawValue:)) { Meetings.run(c, app: action.with) }
        case .playPause: Keys.press(.play)
        case .next: Keys.press(.next)
        case .previous: Keys.press(.previous)
        case .keys:
            if !Keys.combo(action.value ?? "") { NSLog("EdgePad: can't parse keys '%@'", action.value ?? "") }
        case .shortcut:
            if let name = action.value, !name.isEmpty { Run.shortcut(name) }
        case .shell:
            if let cmd = action.value, !cmd.isEmpty { Run.shell(cmd) }
        case .url:
            guard let s = action.value, let url = URL(string: s) else { return }
            if let with = action.with, !with.isEmpty, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: with) {
                NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            } else {
                NSWorkspace.shared.open(url)
            }
        case .app:
            if let v = action.value, !v.isEmpty { toggleApp(v) }
        }
    }

    /// Mutes or unmutes a microphone: the one with this UID, or the current input if nil.
    private static func toggleMicMute(uid: String?, name: String?) {
        let mic = uid.flatMap { u in Audio.inputDevices().first { $0.uid == u } } ?? (uid == nil ? Audio.defaultInput() : nil)
        guard let mic else {
            NSLog("EdgePad: mute: microphone %@ not connected", uid ?? "default")
            HUD.shared.show(title: name ?? "Microphone", symbol: "mic.slash", level: nil, detail: "Not connected")
            return
        }
        guard let muted = Audio.isMuted(mic.id, input: true) else {
            NSLog("EdgePad: mute: %@ has no settable mute", mic.name)
            HUD.shared.show(title: mic.name, symbol: "mic.slash", level: nil, detail: "Can't be muted")
            return
        }
        Audio.setMuted(mic.id, !muted, input: true)
        NSLog("EdgePad: mute: %@ %@ -> %@", mic.name, muted ? "muted" : "live", Audio.isMuted(mic.id, input: true) == true ? "muted" : "live")
        HUD.shared.show(title: mic.name, symbol: muted ? "mic.fill" : "mic.slash.fill", level: nil, detail: muted ? "Unmuted" : "Muted")
    }

    /// Open the app, or hide it if it is already frontmost (double-tap again to dismiss).
    private static func toggleApp(_ idOrPath: String) {
        let ws = NSWorkspace.shared
        let appURL = idOrPath.hasPrefix("/") ? URL(fileURLWithPath: idOrPath)
                                             : ws.urlForApplication(withBundleIdentifier: idOrPath)
        guard let appURL else { NSLog("EdgePad: app not found: %@", idOrPath); return }
        let bundleID = Bundle(url: appURL)?.bundleIdentifier
        if let front = ws.frontmostApplication, front.bundleIdentifier == bundleID {
            front.hide()
            return
        }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        ws.openApplication(at: appURL, configuration: cfg)
    }
}
