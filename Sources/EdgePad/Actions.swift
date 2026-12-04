import AppKit

enum Actions {
    static func run(_ action: Action) {
        switch action.type {
        case .none: return
        case .mute:
            toggleMicMute(uid: action.value, name: action.deviceName)
        case .plugin:
            Plugins.run(action)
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
        case .pressRelease:
            press(action); release(action)
        }
    }

    // MARK: press and hold

    /// When the press keys will have been sent (after bringing the app forward), so the
    /// release never overtakes them.
    private static var pressDone = DispatchTime.now()

    /// A Press-and-hold slot fired: a pressRelease action brings its app forward and sends
    /// (or holds down) its press keys; any other action just runs.
    static func press(_ a: Action) {
        guard a.type == .pressRelease else { run(a); return }
        let keys = a.value ?? "", holdDown = a.params?["holdDown"] == "1"
        let send = {
            guard !keys.isEmpty else { return }
            if !(holdDown ? Keys.hold(keys, down: true) : Keys.combo(keys)) { NSLog("EdgePad: can't parse keys '%@'", keys) }
        }
        var wait = 0.0
        if let id = a.with, !id.isEmpty {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                if !app.isActive { app.activate(); wait = 0.25 }
            } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                wait = 1.5                                          // let it start
            }
        }
        pressDone = .now() + wait
        if wait == 0 { send() } else { DispatchQueue.main.asyncAfter(deadline: pressDone, execute: send) }
    }

    /// The finger lifted: let go of held keys, then (after the delay) send the release keys,
    /// one combination after another.
    static func release(_ a: Action) {
        guard a.type == .pressRelease else { return }
        let start = max(pressDone + 0.05, .now())
        DispatchQueue.main.asyncAfter(deadline: start) {
            if a.params?["holdDown"] == "1", let keys = a.value { Keys.hold(keys, down: false) }
        }
        let delay = min(max(Double(a.params?["delay"] ?? "") ?? 0, 0), 10)
        let combos = (a.params?["release"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        for (i, c) in combos.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: start + delay + 0.12 * Double(i)) { Keys.combo(c) }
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
