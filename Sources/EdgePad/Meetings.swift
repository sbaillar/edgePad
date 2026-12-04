import AppKit

/// Call controls for meeting apps (one plugin each): sends the app's own keyboard shortcut. The shortcuts only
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
        let id: String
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

    static func run(_ command: Command, in app: App) throws {
        guard let target = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier.map(app.bundleIDs.contains) ?? false }) else {
            throw PluginError("\(app.name) isn't running")
        }
        guard let keys = app.keys[command] else { throw PluginError("Not available in \(app.name)") }
        let previous = NSWorkspace.shared.frontmostApplication
        let send = {
            Keys.combo(keys)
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
}

/// Teams, Zoom or Slack as a plugin: one action per shortcut the app has.
final class MeetingPlugin: EdgePlugin {
    let app: Meetings.App
    init(_ app: Meetings.App) { self.app = app }
    var id: String { app.id }
    var name: String { app.name }
    var symbol: String { "video.fill" }
    var actions: [PluginAction] {
        Meetings.Command.allCases.compactMap { c in
            app.keys[c].map { PluginAction(id: c.rawValue, name: "\(c.label)  (\(Keys.pretty($0)))", symbol: c.symbol) }
        }
    }

    @MainActor func run(_ action: String, _ params: [String: String]) async throws -> String? {
        guard let c = Meetings.Command(rawValue: action) else { throw PluginError("Unknown action") }
        try Meetings.run(c, in: app)
        return c.label
    }
}
