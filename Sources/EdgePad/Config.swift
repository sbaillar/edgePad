import Foundation

/// A one-shot action: bottom-strip swipes/tap and top-corner double-taps.
struct Action: Codable, Equatable, Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case none, plugin, mute, playPause, next, previous, app, url, keys, shortcut, shell, pressRelease
        var id: String { rawValue }
        /// The kinds offered for an ordinary slot (Press-and-hold slots add `pressRelease`;
        /// plugin actions are listed by plugin).
        static let oneShot: [Kind] = [.none, .mute, .playPause, .next, .previous, .app, .url, .keys, .shortcut, .shell]
        var label: String {
            switch self {
            case .none: "Nothing"
            case .plugin: "Plugin"
            case .mute: "Mute Microphone"
            case .playPause: "Play / Pause"
            case .next: "Next Track"
            case .previous: "Previous Track"
            case .app: "Open App"
            case .url: "Open Link"
            case .keys: "Keyboard Shortcut"
            case .shortcut: "Run Shortcut"
            case .shell: "Shell Command"
            case .pressRelease: "Keys on Press and Release (dictation)"
            }
        }
    }
    var type: Kind
    /// mute: microphone UID (empty = current input) · plugin: "<plugin>/<action>" · app: bundle id or .app path · url: URL · keys: "cmd+shift+4" · shortcut: name · shell: command · pressRelease: keys sent on press
    var value: String?
    /// url: bundle id of the browser/app to open it with · pressRelease: app brought forward first (optional)
    var with: String?
    /// mute only: name of the microphone in `value`, shown when it isn't connected
    var deviceName: String?
    /// plugin: the action's options (value is "<plugin>/<action>") · pressRelease: "release"
    /// (keys sent on lift, comma-separated for several), "delay" (seconds before them),
    /// "holdDown" ("1": keep the press keys held down until the lift)
    var params: [String: String]?

    static let none = Action(type: .none)

    init(type: Kind, value: String? = nil, with: String? = nil) {
        self.type = type; self.value = value; self.with = with
    }

    // An unknown kind reads as Nothing; the old "meeting" kind (app in `with`, command in
    // `value`) becomes the matching meeting plugin's action.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try c.decodeIfPresent(String.self, forKey: .type) ?? "none"
        value = try c.decodeIfPresent(String.self, forKey: .value)
        with = try c.decodeIfPresent(String.self, forKey: .with)
        deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName)
        params = try c.decodeIfPresent([String: String].self, forKey: .params)
        if raw == "meeting" {
            let app = with.flatMap { $0 == "auto" ? nil : $0 } ?? "teams"
            type = value == nil ? .none : .plugin
            value = value.map { "\(app)/\($0)" }
            with = nil
        } else {
            type = Kind(rawValue: raw) ?? .none
        }
    }
}

/// What sliding along a side edge controls.
struct SlideControl: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case volume, deviceVolume, brightness, keyboardBacklight, keys, shortcut, shell, none
        var id: String { rawValue }
        var label: String {
            switch self {
            case .volume: "Volume (current output)"
            case .deviceVolume: "Volume of a specific device"
            case .brightness: "Display Brightness"
            case .keyboardBacklight: "Keyboard Backlight"
            case .keys: "Custom: Keyboard Shortcuts"
            case .shortcut: "Custom: Shortcuts"
            case .shell: "Custom: Shell Commands"
            case .none: "Nothing"
            }
        }
        var isCustom: Bool { [.keys, .shortcut, .shell].contains(self) }
    }
    var kind: Kind
    /// deviceVolume: CoreAudio device UID
    var deviceUID: String?
    var deviceName: String?
    /// plugin: the action's options (value is "<plugin>/<action>")
    var params: [String: String]?
    /// custom kinds: what one step up / down runs
    var up: String?
    var down: String?
    /// custom kinds: name shown in the on-screen indicator
    var label: String?
    /// volume kinds: percent per step (1, 2, 5 or 10)
    var step: Int?

    static let stepChoices = [1, 2, 5, 10]
    var stepPercent: Int { step.flatMap { Self.stepChoices.contains($0) ? $0 : nil } ?? 5 }

    static let volume = SlideControl(kind: .volume)
    static let brightness = SlideControl(kind: .brightness)
    static let off = SlideControl(kind: .none)
}

/// Gestures that do something else while one app is in front.
struct AppProfile: Codable, Equatable, Identifiable {
    var bundleID: String
    var name: String
    /// Gestures off entirely while this app is in front.
    var pause = false
    /// Replacement actions, by slot (`Config.slots` key).
    var actions: [String: Action] = [:]
    /// Replacement slides for the side edges and strips, by `Config.slideSlots` key.
    var slides: [String: SlideControl] = [:]
    var id: String { bundleID }

    init(bundleID: String, name: String) { self.bundleID = bundleID; self.name = name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bundleID = try c.decode(String.self, forKey: .bundleID)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? bundleID
        pause = (try? c.decodeIfPresent(Bool.self, forKey: .pause)) ?? false
        actions = (try? c.decodeIfPresent([String: Action].self, forKey: .actions)) ?? [:]
        slides = (try? c.decodeIfPresent([String: SlideControl].self, forKey: .slides)) ?? [:]
    }

    /// Whether this app gives the strip with these action slots (and slide slot) a gesture.
    func uses(_ keys: [String], slide: String) -> Bool {
        keys.contains { (actions[$0]?.type ?? .none) != .none } || (slides[slide].map { $0.kind != .none } ?? false)
    }
}

struct Config: Codable, Equatable {
    var enabled = true
    // Zone sizes as fractions of the trackpad's width (sides, corners) or height (bottom).
    var leftWidth = 0.10
    var rightWidth = 0.10
    var bottomHeight = 0.10
    var bottomWidth = 1.0                 // fraction of the bottom edge the strip covers, centred
    var topHeight = 0.08
    var topWidth = 1.0                    // fraction of the top edge the strip covers, centred
    var cornerSize = 0.15
    var sensitivity = 1.0
    // Palm rejection.
    var typingPause = 1.0              // seconds after a key press before a touch can start a gesture
    var palmLimit = 1.6                // a touch this many times your finger size is a palm
    var holdDelay = 0.5                // seconds of keeping still before press and hold fires
    var bottomQuarterOnly = false
    var requireModifier: String? = nil
    var haptics = true                 // volume / brightness steps
    var hapticMedia = true             // play/pause, next, previous, mute
    var hapticActions = false          // plugins and other actions
    var hapticStrength = 6             // 1...10
    var installedModules: [String] = [] // compiled-in plugins switched on (system, homeassistant)
    var autoUpdate = true
    var rightEdge = SlideControl.volume
    var leftEdge = SlideControl.brightness
    // The bottom strip everywhere. Off: only in apps and websites that give it gestures.
    var mediaStrip = false
    var swipeLeft = Action(type: .previous)
    var swipeRight = Action(type: .next)
    var tap = Action(type: .playPause)
    var bottomHold = Action.none
    // Top strip, between the corners: off until switched on.
    var topStrip = false
    var topSwipeLeft = Action.none
    var topSwipeRight = Action.none
    var topTap = Action.none
    var topHold = Action.none
    // Corners: topLeft/topRight are the double-tap actions (their original keys), *Tap the single tap.
    var topLeft = Action(type: .mute)
    var topRight = Action.none
    var topLeftTap = Action.none
    var topRightTap = Action.none
    var topLeftHold = Action.none
    var topRightHold = Action.none
    // Bottom corners, same pattern: bottomLeft/bottomRight double-tap, *Tap single, *Hold press and hold.
    var bottomLeft = Action.none
    var bottomRight = Action.none
    var bottomLeftTap = Action.none
    var bottomRightTap = Action.none
    var bottomLeftHold = Action.none
    var bottomRightHold = Action.none
    // Taps with several fingers anywhere on the pad (two-finger taps are macOS's right-click).
    var threeFingerTap = Action.none
    var threeFingerDoubleTap = Action.none
    var fourFingerTap = Action.none
    var fourFingerDoubleTap = Action.none
    // A quick flick along a side edge (a slow slide still steps its control).
    var leftFlickUp = Action.none
    var leftFlickDown = Action.none
    var rightFlickUp = Action.none
    var rightFlickDown = Action.none
    // Dragging in from a corner towards the middle.
    var topLeftDrag = Action.none
    var topRightDrag = Action.none
    var bottomLeftDrag = Action.none
    var bottomRightDrag = Action.none
    /// A sound with each step and action, for trackpads without haptics (or as well).
    var sound = false
    // Sliding along a strip: Nothing keeps the swipes; anything else steps like a side edge.
    var bottomSlide = SlideControl.off
    var topSlide = SlideControl.off
    // Per-app gestures and pausing.
    var profiles: [AppProfile] = []
    var pauseFullScreen = false
    /// Settings saved before the bottom strip became apps-only by default (0.14) are moved over
    /// once: the strip goes off everywhere, and stays wherever an app or website uses it.
    var stripAppsOnly = true

    init() {}

    // Every key is optional in the file; missing ones keep their defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        func get<T: Decodable>(_ k: CodingKeys, _ def: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? def }
        enabled = get(.enabled, d.enabled)
        leftWidth = Config.clampZone(get(.leftWidth, d.leftWidth))
        rightWidth = Config.clampZone(get(.rightWidth, d.rightWidth))
        bottomHeight = Config.clampZone(get(.bottomHeight, d.bottomHeight))
        bottomWidth = min(max(get(.bottomWidth, d.bottomWidth), Config.widthRange.lowerBound), 1)
        topHeight = Config.clampZone(get(.topHeight, d.topHeight))
        topWidth = min(max(get(.topWidth, d.topWidth), Config.widthRange.lowerBound), 1)
        cornerSize = Config.clampZone(get(.cornerSize, d.cornerSize))
        sensitivity = min(max(get(.sensitivity, d.sensitivity), 0.25), 4)
        typingPause = min(max(get(.typingPause, d.typingPause), 0.25), 3)
        palmLimit = min(max(get(.palmLimit, d.palmLimit), 1.2), 3)
        holdDelay = min(max(get(.holdDelay, d.holdDelay), 0.35), 1.5)
        bottomQuarterOnly = get(.bottomQuarterOnly, d.bottomQuarterOnly)
        requireModifier = get(.requireModifier, d.requireModifier)
        haptics = get(.haptics, d.haptics)
        hapticMedia = get(.hapticMedia, d.hapticMedia)
        hapticActions = get(.hapticActions, d.hapticActions)
        hapticStrength = min(max(get(.hapticStrength, d.hapticStrength), 1), 10)
        installedModules = get(.installedModules, d.installedModules)
        autoUpdate = get(.autoUpdate, d.autoUpdate)
        rightEdge = get(.rightEdge, d.rightEdge)
        leftEdge = get(.leftEdge, d.leftEdge)
        mediaStrip = get(.mediaStrip, d.mediaStrip)
        swipeLeft = get(.swipeLeft, d.swipeLeft)
        swipeRight = get(.swipeRight, d.swipeRight)
        tap = get(.tap, d.tap)
        bottomHold = get(.bottomHold, d.bottomHold)
        topStrip = get(.topStrip, d.topStrip)
        topSwipeLeft = get(.topSwipeLeft, d.topSwipeLeft)
        topSwipeRight = get(.topSwipeRight, d.topSwipeRight)
        topTap = get(.topTap, d.topTap)
        topHold = get(.topHold, d.topHold)
        topLeft = get(.topLeft, d.topLeft)
        topRight = get(.topRight, d.topRight)
        topLeftTap = get(.topLeftTap, d.topLeftTap)
        topRightTap = get(.topRightTap, d.topRightTap)
        topLeftHold = get(.topLeftHold, d.topLeftHold)
        topRightHold = get(.topRightHold, d.topRightHold)
        bottomLeft = get(.bottomLeft, d.bottomLeft)
        bottomRight = get(.bottomRight, d.bottomRight)
        bottomLeftTap = get(.bottomLeftTap, d.bottomLeftTap)
        bottomRightTap = get(.bottomRightTap, d.bottomRightTap)
        bottomLeftHold = get(.bottomLeftHold, d.bottomLeftHold)
        bottomRightHold = get(.bottomRightHold, d.bottomRightHold)
        threeFingerTap = get(.threeFingerTap, d.threeFingerTap)
        threeFingerDoubleTap = get(.threeFingerDoubleTap, d.threeFingerDoubleTap)
        fourFingerTap = get(.fourFingerTap, d.fourFingerTap)
        fourFingerDoubleTap = get(.fourFingerDoubleTap, d.fourFingerDoubleTap)
        leftFlickUp = get(.leftFlickUp, d.leftFlickUp)
        leftFlickDown = get(.leftFlickDown, d.leftFlickDown)
        rightFlickUp = get(.rightFlickUp, d.rightFlickUp)
        rightFlickDown = get(.rightFlickDown, d.rightFlickDown)
        topLeftDrag = get(.topLeftDrag, d.topLeftDrag)
        topRightDrag = get(.topRightDrag, d.topRightDrag)
        bottomLeftDrag = get(.bottomLeftDrag, d.bottomLeftDrag)
        bottomRightDrag = get(.bottomRightDrag, d.bottomRightDrag)
        sound = get(.sound, d.sound)
        bottomSlide = get(.bottomSlide, d.bottomSlide)
        topSlide = get(.topSlide, d.topSlide)
        profiles = get(.profiles, d.profiles)
        pauseFullScreen = get(.pauseFullScreen, d.pauseFullScreen)
        if !get(.stripAppsOnly, false) { mediaStrip = false }
    }

    /// Every action slot by name, with what it's called in Settings.
    static let slots: [(key: String, title: String, path: WritableKeyPath<Config, Action>)] = [
        ("swipeLeft", "Bottom strip: swipe left", \.swipeLeft), ("swipeRight", "Bottom strip: swipe right", \.swipeRight),
        ("tap", "Bottom strip: tap", \.tap), ("bottomHold", "Bottom strip: press and hold", \.bottomHold),
        ("topSwipeLeft", "Top strip: swipe left", \.topSwipeLeft), ("topSwipeRight", "Top strip: swipe right", \.topSwipeRight),
        ("topTap", "Top strip: tap", \.topTap), ("topHold", "Top strip: press and hold", \.topHold),
        ("topLeftTap", "Top left: tap", \.topLeftTap), ("topLeft", "Top left: double-tap", \.topLeft), ("topLeftHold", "Top left: press and hold", \.topLeftHold),
        ("topRightTap", "Top right: tap", \.topRightTap), ("topRight", "Top right: double-tap", \.topRight), ("topRightHold", "Top right: press and hold", \.topRightHold),
        ("bottomLeftTap", "Bottom left: tap", \.bottomLeftTap), ("bottomLeft", "Bottom left: double-tap", \.bottomLeft), ("bottomLeftHold", "Bottom left: press and hold", \.bottomLeftHold),
        ("bottomRightTap", "Bottom right: tap", \.bottomRightTap), ("bottomRight", "Bottom right: double-tap", \.bottomRight), ("bottomRightHold", "Bottom right: press and hold", \.bottomRightHold),
        ("threeFingerTap", "Three-finger tap", \.threeFingerTap), ("threeFingerDoubleTap", "Three-finger double-tap", \.threeFingerDoubleTap),
        ("fourFingerTap", "Four-finger tap", \.fourFingerTap), ("fourFingerDoubleTap", "Four-finger double-tap", \.fourFingerDoubleTap),
        ("rightFlickUp", "Right edge: flick up", \.rightFlickUp), ("rightFlickDown", "Right edge: flick down", \.rightFlickDown),
        ("leftFlickUp", "Left edge: flick up", \.leftFlickUp), ("leftFlickDown", "Left edge: flick down", \.leftFlickDown),
        ("topLeftDrag", "Top left: drag in", \.topLeftDrag), ("topRightDrag", "Top right: drag in", \.topRightDrag),
        ("bottomLeftDrag", "Bottom left: drag in", \.bottomLeftDrag), ("bottomRightDrag", "Bottom right: drag in", \.bottomRightDrag),
    ]

    /// The slides an app or website can change, by name.
    static let slideSlots: [(key: String, title: String, path: WritableKeyPath<Config, SlideControl>)] = [
        ("rightEdge", "Right edge: slide", \.rightEdge), ("leftEdge", "Left edge: slide", \.leftEdge),
        ("bottomSlide", "Bottom strip: slide along it", \.bottomSlide), ("topSlide", "Top strip: slide along it", \.topSlide),
    ]

    static let bottomStripKeys = ["swipeLeft", "swipeRight", "tap", "bottomHold"]
    static let topStripKeys = ["topSwipeLeft", "topSwipeRight", "topTap", "topHold"]

    /// The config with an app's gestures in place of the usual ones (or paused). A strip the
    /// app gives a gesture is switched on while it's in front; if the strip is off everywhere
    /// else, only the app's gestures run on it (the usual tap doesn't sneak in). The app's
    /// swipes take over from sliding along it, unless it sets its own slide.
    func applying(_ p: AppProfile) -> Config {
        var c = self
        func clear(_ keys: [String]) { for s in Config.slots where keys.contains(s.key) { c[keyPath: s.path] = .none } }
        func swipes(_ keys: [String]) -> Bool { keys.contains { (p.actions[$0]?.type ?? .none) != .none } }
        if p.uses(Config.bottomStripKeys, slide: "bottomSlide") && !c.mediaStrip { clear(Config.bottomStripKeys); c.bottomSlide = .off; c.mediaStrip = true }
        if p.uses(Config.topStripKeys, slide: "topSlide") && !c.topStrip { clear(Config.topStripKeys); c.topSlide = .off; c.topStrip = true }
        for s in Config.slots { if let a = p.actions[s.key] { c[keyPath: s.path] = a } }
        if swipes(["swipeLeft", "swipeRight"]) { c.bottomSlide = .off }
        if swipes(["topSwipeLeft", "topSwipeRight"]) { c.topSlide = .off }
        for s in Config.slideSlots { if let v = p.slides[s.key] { c[keyPath: s.path] = v } }
        if p.pause { c.enabled = false }
        return c
    }

    /// Names of the apps and websites with gestures on a strip (`Config.bottomStripKeys` or
    /// `topStripKeys`), counting a slide along it.
    func profilesUsing(_ keys: [String]) -> [String] {
        let slide = keys == Config.topStripKeys ? "topSlide" : "bottomSlide"
        return profiles.filter { $0.uses(keys, slide: slide) }.map(\.name)
    }

    /// A side edge is a zone if it slides something or has a flick.
    func edgeUsed(left: Bool) -> Bool {
        (left ? leftEdge : rightEdge).kind != .none
            || [left ? leftFlickUp : rightFlickUp, left ? leftFlickDown : rightFlickDown].contains { $0.type != .none }
    }

    func profile(for bundleID: String?) -> AppProfile? {
        bundleID.flatMap { id in profiles.first { $0.bundleID == id } }
    }

    static let zoneRange = 0.03...0.35
    static let widthRange = 0.2...1.0

    /// Every action slot, for migrations and lookups.
    static let actionPaths: [WritableKeyPath<Config, Action>] = [
        \.swipeLeft, \.swipeRight, \.tap, \.bottomHold, \.topSwipeLeft, \.topSwipeRight, \.topTap, \.topHold,
        \.topLeft, \.topRight, \.topLeftTap, \.topRightTap, \.topLeftHold, \.topRightHold,
        \.bottomLeft, \.bottomRight, \.bottomLeftTap, \.bottomRightTap, \.bottomLeftHold, \.bottomRightHold,
        \.threeFingerTap, \.threeFingerDoubleTap, \.fourFingerTap, \.fourFingerDoubleTap,
        \.rightFlickUp, \.rightFlickDown, \.leftFlickUp, \.leftFlickDown,
        \.topLeftDrag, \.topRightDrag, \.bottomLeftDrag, \.bottomRightDrag,
    ]
    static let corners = ["topLeft", "topRight", "bottomLeft", "bottomRight"]

    /// A corner's tap, double-tap and press-and-hold slots, by name ("topLeft", "bottomRight", …).
    static func cornerPaths(_ name: String) -> (tap: WritableKeyPath<Config, Action>,
                                                double: WritableKeyPath<Config, Action>,
                                                hold: WritableKeyPath<Config, Action>,
                                                drag: WritableKeyPath<Config, Action>) {
        switch name {
        case "topLeft": (\.topLeftTap, \.topLeft, \.topLeftHold, \.topLeftDrag)
        case "topRight": (\.topRightTap, \.topRight, \.topRightHold, \.topRightDrag)
        case "bottomLeft": (\.bottomLeftTap, \.bottomLeft, \.bottomLeftHold, \.bottomLeftDrag)
        default: (\.bottomRightTap, \.bottomRight, \.bottomRightHold, \.bottomRightDrag)
        }
    }

    /// Whether any of a corner's gestures is set; an unset corner is ordinary trackpad.
    func cornerUsed(_ name: String) -> Bool {
        let p = Config.cornerPaths(name)
        return [self[keyPath: p.tap], self[keyPath: p.double], self[keyPath: p.hold], self[keyPath: p.drag]].contains { $0.type != .none }
    }

    static func clampZone(_ v: Double) -> Double { min(max(v, zoneRange.lowerBound), zoneRange.upperBound) }

    static let url: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("EdgePad", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return dir.appendingPathComponent("config.json")
    }()

    /// Settings and plugins are yours alone: nobody else on the Mac reads or changes them.
    static func protectFiles() {
        let fm = FileManager.default, dir = url.deletingLastPathComponent()
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func load() -> Config {
        protectFiles()
        guard let data = try? Data(contentsOf: url),
              let c = try? JSONDecoder().decode(Config.self, from: data) else { return Config() }
        return c
    }

    func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(self).write(to: Config.url, options: .atomic)
        Config.protectFiles()
    }
}
