import AppKit

/// Call controls for meeting apps: sends the app's own keyboard shortcut. The shortcuts only
/// work while the app is frontmost, so the app is brought forward for a moment and the
/// previous app is put back.
enum Meetings {
    enum Command: String, Codable, CaseIterable, Identifiable {
        case mute, video, hangUp, acceptVideo, acceptAudio, decline, raiseHand, shareScreen
        var id: String { rawValue }
        var label: String {
            switch self {
            case .mute: "Mute / Unmute"
            case .video: "Camera On / Off"
            case .hangUp: "Hang Up / Leave"
            case .acceptVideo: "Accept Call with Video"
            case .acceptAudio: "Accept Call (Audio)"
            case .decline: "Decline Call"
            case .raiseHand: "Raise / Lower Hand"
            case .shareScreen: "Share Screen"
            }
        }
        var symbol: String {
            switch self {
            case .mute: "mic.slash.fill"
            case .video: "video.slash.fill"
            case .hangUp, .decline: "phone.down.fill"
            case .acceptVideo: "video.fill"
            case .acceptAudio: "phone.fill"
            case .raiseHand: "hand.raised.fill"
            case .shareScreen: "rectangle.on.rectangle"
            }
        }
    }

    struct App: Identifiable {
        let id: String              // stored in Action.with
        let name: String
        let bundleIDs: [String]
        let keys: [Command: String]
    }

    // Default shortcuts from each vendor's help pages (Microsoft "Keyboard shortcuts for
    // Microsoft Teams", Slack "Slack keyboard shortcuts", Zoom hot keys). Zoom's can be changed
    // in its settings; Zoom's leave (⌘W) asks to confirm.
    static let apps: [App] = [
        App(id: "teams", name: "Microsoft Teams", bundleIDs: ["com.microsoft.teams2", "com.microsoft.teams"], keys: [
            .mute: "cmd+shift+m", .video: "cmd+shift+o", .hangUp: "cmd+shift+h",
            .acceptVideo: "cmd+shift+v", .acceptAudio: "cmd+shift+a", .decline: "cmd+shift+d",
            .raiseHand: "cmd+shift+k",
        ]),
        App(id: "zoom", name: "Zoom", bundleIDs: ["us.zoom.xos"], keys: [
            .mute: "cmd+shift+a", .video: "cmd+shift+v", .hangUp: "cmd+w",
            .raiseHand: "option+y", .shareScreen: "cmd+shift+s",
        ]),
        App(id: "slack", name: "Slack (huddles)", bundleIDs: ["com.tinyspeck.slackmacgap"], keys: [
            .mute: "cmd+shift+space", .hangUp: "cmd+shift+h",
        ]),
    ]

    /// "auto" (or nil): the frontmost meeting app, else the first one running that has the command.
    static func run(_ command: Command, app appID: String?) {
        guard let (app, target) = resolve(command, appID) else {
            HUD.shared.show(title: command.label, symbol: command.symbol, level: nil, detail: "No meeting app running")
            return
        }
        guard let keys = app.keys[command] else {
            HUD.shared.show(title: app.name, symbol: command.symbol, level: nil, detail: "Not available in \(app.name)")
            return
        }
        let ws = NSWorkspace.shared
        let previous = ws.frontmostApplication
        let send = {
            Keys.combo(keys)
            HUD.shared.show(title: app.name, symbol: command.symbol, level: nil, detail: command.label)
            if let previous, previous != target {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { previous.activate() }
            }
        }
        if previous == target {
            send()
        } else {
            target.activate()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: send)
        }
    }

    private static func resolve(_ command: Command, _ appID: String?) -> (App, NSRunningApplication)? {
        func running(_ app: App) -> NSRunningApplication? {
            NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier.map(app.bundleIDs.contains) ?? false }
        }
        if let appID, appID != "auto" {
            guard let app = apps.first(where: { $0.id == appID }), let r = running(app) else { return nil }
            return (app, r)
        }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if let app = apps.first(where: { front.map($0.bundleIDs.contains) ?? false }), app.keys[command] != nil,
           let r = running(app) { return (app, r) }
        for app in apps where app.keys[command] != nil {
            if let r = running(app) { return (app, r) }
        }
        return nil
    }
}
