import AppKit

/// The last gestures EdgePad acted on (and touches it threw away as palms or typing), for
/// Settings and the overlay. Main thread.
final class Activity: ObservableObject {
    static let shared = Activity()

    struct Entry: Identifiable {
        let id = UUID()
        let time = Date()
        let zone: String        // "Bottom left corner"
        let gesture: String     // "Tap", "Hold", "Slide"…
        let what: String        // what ran, or why it was ignored
        let ratio: Double?      // touch size ÷ your finger, once learnt
        let ignored: Bool
    }

    @Published private(set) var entries: [Entry] = []
    private let limit = 30

    /// From any thread.
    static func record(_ zone: String, _ gesture: String, _ what: String, ratio: Double? = nil, ignored: Bool = false) {
        let e = Entry(zone: zone, gesture: gesture, what: what, ratio: ratio, ignored: ignored)
        DispatchQueue.main.async {
            shared.entries.insert(e, at: 0)
            if shared.entries.count > shared.limit { shared.entries.removeLast() }
        }
    }

    func clear() { entries.removeAll() }
}

extension GestureEngine.Zone {
    var title: String {
        switch self {
        case .left: "Left edge"
        case .right: "Right edge"
        case .bottom: "Bottom strip"
        case .top: "Top strip"
        case .corner(let n): Config.cornerTitle(n)
        }
    }
}

extension Config {
    static func cornerTitle(_ name: String) -> String {
        ["topLeft": "Top left corner", "topRight": "Top right corner",
         "bottomLeft": "Bottom left corner", "bottomRight": "Bottom right corner"][name] ?? name
    }
}

extension Action {
    /// What an action does, as specifically as fits: "Teams: Mute / Unmute", "⌘⇧4".
    var summary: String {
        switch type {
        case .plugin: Plugins.title(value) ?? "Plugin (not installed)"
        case .keys: value.map(Keys.pretty) ?? type.label
        case .shortcut: value ?? type.label
        case .app: value.map(Action.appName) ?? type.label
        case .url: value.flatMap { URL(string: $0)?.host } ?? type.label
        case .pressRelease where params?["label"]?.isEmpty == false: params!["label"]!
        case .pressRelease: "Keys " + (value.map(Keys.pretty) ?? "") + (params?["release"].map { " → " + Keys.pretty($0) } ?? "")
        case .mute: deviceName.map { "Mute \($0)" } ?? type.label
        default: type.label
        }
    }

    static func appName(_ v: String) -> String {
        let url = v.hasPrefix("/") ? URL(fileURLWithPath: v) : NSWorkspace.shared.urlForApplication(withBundleIdentifier: v)
        return url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? v
    }
}

extension SlideControl {
    /// "Volume", "Brightness", or a custom control's name.
    var short: String {
        switch kind {
        case .volume: "Volume"
        case .deviceVolume: deviceName ?? "Device"
        case .brightness: "Brightness"
        case .keyboardBacklight: "Backlight"
        case .keys, .shortcut, .shell: label?.isEmpty == false ? label! : "Custom"
        case .none: ""
        }
    }
}
