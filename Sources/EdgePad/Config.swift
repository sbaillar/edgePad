import Foundation

/// A one-shot action: bottom-strip swipes/tap and top-corner double-taps.
struct Action: Codable, Equatable, Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case none, plugin, mute, playPause, next, previous, app, url, keys, shortcut, shell
        var id: String { rawValue }
        var label: String {
            switch self {
            case .none: "Nothing"
            case .plugin: "Plugin (System, Home, …)"
            case .mute: "Mute Microphone"
            case .playPause: "Play / Pause"
            case .next: "Next Track"
            case .previous: "Previous Track"
            case .app: "Open App"
            case .url: "Open Link"
            case .keys: "Keyboard Shortcut"
            case .shortcut: "Run Shortcut"
            case .shell: "Shell Command"
            }
        }
    }
    var type: Kind
    /// mute: microphone UID (empty = current input) · plugin: "<plugin>/<action>" · app: bundle id or .app path · url: URL · keys: "cmd+shift+4" · shortcut: name · shell: command
    var value: String?
    /// url: bundle id of the browser/app to open it with
    var with: String?
    /// mute only: name of the microphone in `value`, shown when it isn't connected
    var deviceName: String?
    /// plugin: the action's options (value is "<plugin>/<action>")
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
}

struct Config: Codable, Equatable {
    var enabled = true
    // Zone sizes as fractions of the trackpad's width (sides, corners) or height (bottom).
    var leftWidth = 0.10
    var rightWidth = 0.10
    var bottomHeight = 0.10
    var cornerSize = 0.15
    var sensitivity = 1.0
    var bottomQuarterOnly = false
    var requireModifier: String? = nil
    var haptics = true                 // volume / brightness steps
    var hapticMedia = true             // play/pause, next, previous, mute
    var hapticActions = false          // plugins and other actions
    var autoUpdate = true
    var rightEdge = SlideControl.volume
    var leftEdge = SlideControl.brightness
    var mediaStrip = true
    var swipeLeft = Action(type: .previous)
    var swipeRight = Action(type: .next)
    var tap = Action(type: .playPause)
    // Corners: topLeft/topRight are the double-tap actions (their original keys), *Tap the single tap.
    var topLeft = Action(type: .mute)
    var topRight = Action.none
    var topLeftTap = Action.none
    var topRightTap = Action.none
    // Taps with several fingers anywhere on the pad (two-finger taps are macOS's right-click).
    var threeFingerTap = Action.none
    var threeFingerDoubleTap = Action.none
    var fourFingerTap = Action.none
    var fourFingerDoubleTap = Action.none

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
        cornerSize = Config.clampZone(get(.cornerSize, d.cornerSize))
        sensitivity = min(max(get(.sensitivity, d.sensitivity), 0.25), 4)
        bottomQuarterOnly = get(.bottomQuarterOnly, d.bottomQuarterOnly)
        requireModifier = get(.requireModifier, d.requireModifier)
        haptics = get(.haptics, d.haptics)
        hapticMedia = get(.hapticMedia, d.hapticMedia)
        hapticActions = get(.hapticActions, d.hapticActions)
        autoUpdate = get(.autoUpdate, d.autoUpdate)
        rightEdge = get(.rightEdge, d.rightEdge)
        leftEdge = get(.leftEdge, d.leftEdge)
        mediaStrip = get(.mediaStrip, d.mediaStrip)
        swipeLeft = get(.swipeLeft, d.swipeLeft)
        swipeRight = get(.swipeRight, d.swipeRight)
        tap = get(.tap, d.tap)
        topLeft = get(.topLeft, d.topLeft)
        topRight = get(.topRight, d.topRight)
        topLeftTap = get(.topLeftTap, d.topLeftTap)
        topRightTap = get(.topRightTap, d.topRightTap)
        threeFingerTap = get(.threeFingerTap, d.threeFingerTap)
        threeFingerDoubleTap = get(.threeFingerDoubleTap, d.threeFingerDoubleTap)
        fourFingerTap = get(.fourFingerTap, d.fourFingerTap)
        fourFingerDoubleTap = get(.fourFingerDoubleTap, d.fourFingerDoubleTap)
    }

    static let zoneRange = 0.03...0.35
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
