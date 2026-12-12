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
        var at: CGPoint? = nil  // where on the pad it landed, 0…1, y up
    }

    @Published private(set) var entries: [Entry] = []
    private let limit = 30

    /// From any thread.
    static func record(_ zone: String, _ gesture: String, _ what: String, ratio: Double? = nil, ignored: Bool = false, at: CGPoint? = nil) {
        let e = Entry(zone: zone, gesture: gesture, what: what, ratio: ratio, ignored: ignored, at: at)
        DispatchQueue.main.async {
            shared.entries.insert(e, at: 0)
            if shared.entries.count > shared.limit { shared.entries.removeLast() }
            shared.remember(e)
        }
    }

    // MARK: kept across launches: the touch map and how often each gesture runs

    /// A touch on the map: where it landed, its size against your finger, and whether it ran.
    struct Point: Codable, Equatable { var x, y: Double; var ratio: Double?; var ignored: Bool }
    @Published private(set) var points: [Point] = (try? JSONDecoder().decode([Point].self,
        from: UserDefaults.standard.data(forKey: "touchMap") ?? Data())) ?? []
    /// Runs per gesture, keyed "Zone · Gesture" ("Bottom left corner · Tap").
    @Published private(set) var usage: [String: Int] = UserDefaults.standard.dictionary(forKey: "usage") as? [String: Int] ?? [:]
    private let pointLimit = 400

    private func remember(_ e: Entry) {
        if let at = e.at {
            points.append(Point(x: at.x, y: at.y, ratio: e.ratio, ignored: e.ignored))
            if points.count > pointLimit { points.removeFirst(points.count - pointLimit) }
            UserDefaults.standard.set(try? JSONEncoder().encode(points), forKey: "touchMap")
        }
        if !e.ignored {
            usage[Activity.key(e.zone, e.gesture), default: 0] += 1
            UserDefaults.standard.set(usage, forKey: "usage")
        }
    }

    static func key(_ zone: String, _ gesture: String) -> String { "\(zone) · \(gesture)" }

    func clearMap() { points = []; UserDefaults.standard.removeObject(forKey: "touchMap") }
    func clearUsage() { usage = [:]; UserDefaults.standard.removeObject(forKey: "usage") }

    /// A palm size limit that still lets every finger touch through with room to spare, if
    /// it's meaningfully lower than `current` (so more palms are caught). Needs 10 touches.
    func suggestedPalmLimit(current: Double) -> (limit: Double, fingers: Double)? {
        let fingers = points.filter { !$0.ignored }.compactMap(\.ratio).sorted()
        guard fingers.count >= 10 else { return nil }
        let high = fingers[Int(Double(fingers.count - 1) * 0.95)]
        let limit = max(1.2, (high * 1.2 * 10).rounded(.up) / 10)
        return limit <= current - 0.15 ? (limit, high) : nil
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

extension Config {
    /// Every gesture these settings use, named as Activity records them ("Right edge · Slide"),
    /// for the usage list's "not used yet".
    var gestureNames: [String] {
        var names: [String] = []
        func add(_ zone: String, _ gesture: String, _ a: Action) { if a.type != .none { names.append(Activity.key(zone, gesture)) } }
        for left in [false, true] {
            let zone = left ? "Left edge" : "Right edge"
            if (left ? leftEdge : rightEdge).kind != .none { names.append(Activity.key(zone, "Slide")) }
            add(zone, "Flick up", left ? leftFlickUp : rightFlickUp)
            add(zone, "Flick down", left ? leftFlickDown : rightFlickDown)
        }
        for top in [false, true] where top ? topStrip : mediaStrip {
            let zone = top ? "Top strip" : "Bottom strip"
            if (top ? topSlide : bottomSlide).kind != .none { names.append(Activity.key(zone, "Slide")) }
            else {
                add(zone, "Swipe left", top ? topSwipeLeft : swipeLeft)
                add(zone, "Swipe right", top ? topSwipeRight : swipeRight)
            }
            add(zone, "Tap", top ? topTap : tap)
            add(zone, "Hold", top ? topHold : bottomHold)
        }
        for c in Config.corners {
            let p = Config.cornerPaths(c), zone = Config.cornerTitle(c)
            add(zone, "Tap", self[keyPath: p.tap]); add(zone, "Double-tap", self[keyPath: p.double])
            add(zone, "Hold", self[keyPath: p.hold]); add(zone, "Drag in", self[keyPath: p.drag])
        }
        add("3 fingers", "Tap", threeFingerTap); add("3 fingers", "Double-tap", threeFingerDoubleTap)
        add("4 fingers", "Tap", fourFingerTap); add("4 fingers", "Double-tap", fourFingerDoubleTap)
        return names
    }
}
