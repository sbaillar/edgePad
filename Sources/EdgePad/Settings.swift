import AppKit
import ServiceManagement
import SwiftUI

final class SettingsModel: ObservableObject {
    @Published var config: Config { didSet { if config != oldValue { onChange?(config) } } }
    @Published var touch: CGPoint?
    @Published var aspect: Double = 1.6
    @Published var devices: [Audio.Device] = []
    @Published var inputs: [Audio.Device] = []
    @Published var shortcuts: [String] = []
    @Published var accessibility = AXIsProcessTrusted()
    @Published var openAtLogin = SMAppService.mainApp.status == .enabled
    var onChange: ((Config) -> Void)?

    init(config: Config) { self.config = config }

    func refresh() {
        devices = Audio.outputDevices()
        inputs = Audio.inputDevices()
        accessibility = AXIsProcessTrusted()
        openAtLogin = SMAppService.mainApp.status == .enabled
        DispatchQueue.global().async {
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            p.arguments = ["list"]
            p.standardOutput = pipe
            try? p.run()
            let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let names = out.split(separator: "\n").map(String.init).filter { !$0.isEmpty }.sorted()
            DispatchQueue.main.async { self.shortcuts = names }
        }
    }

    func setOpenAtLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { NSLog("EdgePad: login item: %@", "\(error)") }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @AppStorage("settingsTab") private var tab = "zones"     // reopens on the last tab

    var body: some View {
        TabView(selection: $tab) {
            ZonesTab(model: model).tabItem { Label("Zones", systemImage: "rectangle.dashed") }.tag("zones")
            EdgesTab(model: model).tabItem { Label("Edges", systemImage: "arrow.up.and.down") }.tag("edges")
            StripTab(model: model).tabItem { Label("Strip & Corners", systemImage: "hand.tap") }.tag("strip")
            GeneralTab(model: model).tabItem { Label("General", systemImage: "gearshape") }.tag("general")
        }
        .padding(12)
        .frame(width: 640, height: 600)
        .onAppear { model.refresh() }
    }
}

// MARK: Zones

private struct ZonesTab: View {
    @ObservedObject var model: SettingsModel
    var body: some View {
        VStack(spacing: 10) {
            TrackpadDiagram(config: model.config, touch: model.touch, aspect: model.aspect)
                .frame(height: 250)
            Text("Touch your trackpad to see which zone a finger lands in.")
                .font(.caption).foregroundStyle(.secondary)
            Form {
                Section("Zone sizes") {
                    zoneSlider("Left edge width", $model.config.leftWidth, color: .blue)
                    zoneSlider("Right edge width", $model.config.rightWidth, color: .green)
                    zoneSlider("Bottom strip height", $model.config.bottomHeight, color: .orange)
                    zoneSlider("Corner size", $model.config.cornerSize, color: .purple)
                    Toggle("Edge slides only start in the bottom quarter", isOn: $model.config.bottomQuarterOnly)
                }
                Section("Feel") {
                    LabeledContent("Sensitivity") {
                        HStack {
                            Slider(value: $model.config.sensitivity, in: 0.25...4)
                            Text(String(format: "%.2g×", model.config.sensitivity)).monospacedDigit().frame(width: 44, alignment: .trailing)
                        }
                    }
                    Picker("Only when holding", selection: $model.config.requireModifier) {
                        Text("No key needed").tag(String?.none)
                        ForEach(["fn", "ctrl", "option", "cmd", "shift"], id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    Button("Reset Sizes") {
                        let d = Config()
                        model.config.leftWidth = d.leftWidth; model.config.rightWidth = d.rightWidth
                        model.config.bottomHeight = d.bottomHeight; model.config.cornerSize = d.cornerSize
                    }
                }
            }
            .formStyle(.grouped)
        }
    }

    private func zoneSlider(_ title: String, _ value: Binding<Double>, color: Color) -> some View {
        LabeledContent {
            HStack {
                Slider(value: value, in: Config.zoneRange)
                Text("\(Int((value.wrappedValue * 100).rounded()))%").monospacedDigit().frame(width: 44, alignment: .trailing)
            }
        } label: {
            HStack(spacing: 6) { Circle().fill(color).frame(width: 9, height: 9); Text(title) }
        }
    }
}

/// The trackpad drawn to scale with its zones, plus the live finger position.
struct TrackpadDiagram: View {
    let config: Config
    let touch: CGPoint?
    let aspect: Double

    var body: some View {
        GeometryReader { geo in
            let size = fit(geo.size)
            let W = size.width, H = size.height
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 14).fill(Color.secondary.opacity(0.12))
                let sideBottom = config.mediaStrip ? config.bottomHeight : 0
                let sideTop = config.bottomQuarterOnly ? max(0.25, sideBottom) : 1.0
                if config.leftEdge.kind != .none {
                    zone(.blue, x: 0, y: sideBottom, w: config.leftWidth, h: sideTop - sideBottom, W: W, H: H,
                         label: short(config.leftEdge))
                }
                if config.rightEdge.kind != .none {
                    zone(.green, x: 1 - config.rightWidth, y: sideBottom, w: config.rightWidth, h: sideTop - sideBottom,
                         W: W, H: H, label: short(config.rightEdge))
                }
                if config.mediaStrip {
                    zone(.orange, x: 0, y: 0, w: 1, h: config.bottomHeight, W: W, H: H, label: "Media strip")
                }
                let ch = config.cornerSize * aspect
                if let label = cornerLabel(tap: config.topLeftTap, double: config.topLeft) {
                    zone(.purple, x: 0, y: 1 - ch, w: config.cornerSize, h: ch, W: W, H: H, label: label)
                }
                if let label = cornerLabel(tap: config.topRightTap, double: config.topRight) {
                    zone(.purple, x: 1 - config.cornerSize, y: 1 - ch, w: config.cornerSize, h: ch, W: W, H: H, label: label)
                }
                if let t = touch {
                    let z = GestureEngine.zone(config, nx: t.x, ny: t.y, aspect: aspect)
                    Circle().fill(color(z)).overlay(Circle().stroke(.white, lineWidth: 2))
                        .frame(width: 22, height: 22).shadow(radius: 3)
                        .position(x: t.x * W, y: (1 - t.y) * H)
                }
            }
            .frame(width: W, height: H)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.secondary.opacity(0.4)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func fit(_ s: CGSize) -> CGSize {
        let w = min(s.width, s.height * aspect)
        return CGSize(width: w, height: w / aspect)
    }

    // x, y, w, h in normalized pad coordinates (y up from the bottom).
    private func zone(_ c: Color, x: Double, y: Double, w: Double, h: Double, W: Double, H: Double, label: String) -> some View {
        let zw = max(w * W, 1), zh = max(h * H, 1), tall = zh > zw * 1.5
        // Tall side strips get their label running up the strip, so words aren't broken.
        return Rectangle().fill(c.opacity(0.35))
            .overlay(Text(label).font(.system(size: 10, weight: .medium)).multilineTextAlignment(.center)
                .lineLimit(tall ? 1 : 2).minimumScaleFactor(0.6)
                .frame(width: (tall ? zh : zw) - 4)
                .rotationEffect(.degrees(tall ? -90 : 0))
                .fixedSize(horizontal: tall, vertical: false))
            .frame(width: zw, height: zh)
            .offset(x: x * W, y: (1 - y - h) * H)
    }

    private func cornerLabel(tap: Action, double: Action) -> String? {
        switch (tap.type != .none, double.type != .none) {
        case (true, true): "1× \(tap.type.label)\n2× \(double.type.label)"
        case (true, false): tap.type.label
        case (false, true): "2× \(double.type.label)"
        case (false, false): nil
        }
    }

    private func short(_ c: SlideControl) -> String {
        switch c.kind {
        case .volume: "Volume"
        case .deviceVolume: c.deviceName ?? "Device"
        case .brightness: "Brightness"
        case .keyboardBacklight: "Backlight"
        case .keys, .shortcut, .shell: c.label?.isEmpty == false ? c.label! : "Custom"
        case .none: ""
        }
    }

    private func color(_ z: GestureEngine.Zone?) -> Color {
        switch z {
        case .left: .blue
        case .right: .green
        case .bottom: .orange
        case .corner: .purple
        case nil: .gray
        }
    }
}

// MARK: Edges

private struct EdgesTab: View {
    @ObservedObject var model: SettingsModel
    var body: some View {
        Form {
            Section("Right edge — slide up / down") { SlideControlEditor(control: $model.config.rightEdge, model: model) }
            Section("Left edge — slide up / down") { SlideControlEditor(control: $model.config.leftEdge, model: model) }
            Section {
                Button("Swap Left and Right") { swap(&model.config.leftEdge, &model.config.rightEdge) }
                Text("Hold Shift+Option while sliding for finer steps.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct SlideControlEditor: View {
    @Binding var control: SlideControl
    @ObservedObject var model: SettingsModel

    var body: some View {
        Picker("Controls", selection: $control.kind) {
            ForEach(SlideControl.Kind.allCases) { Text($0.label).tag($0) }
        }
        if control.kind == .volume || control.kind == .deviceVolume {
            Picker("Step", selection: Binding(get: { control.stepPercent }, set: { control.step = $0 })) {
                ForEach(SlideControl.stepChoices, id: \.self) { Text("\($0)%").tag($0) }
            }
            .pickerStyle(.segmented)
        }
        switch control.kind {
        case .deviceVolume:
            HStack {
                Picker("Device", selection: Binding(
                    get: { control.deviceUID ?? "" },
                    set: { uid in
                        control.deviceUID = uid
                        control.deviceName = model.devices.first { $0.uid == uid }?.name
                    })) {
                    if control.deviceUID == nil { Text("Choose…").tag("") }
                    if let uid = control.deviceUID, !model.devices.contains(where: { $0.uid == uid }) {
                        Text("\(control.deviceName ?? uid) (not connected)").tag(uid)
                    }
                    ForEach(model.devices) { Text($0.name).tag($0.uid) }
                }
                Button { model.refresh() } label: { Image(systemName: "arrow.clockwise") }.help("Refresh devices")
            }
            Text("Always adjusts this device, whatever the current output is.").font(.caption).foregroundStyle(.secondary)
        case .keys:
            TextField("Name on screen", text: $control.label.orEmpty, prompt: Text("e.g. Zoom"))
            KeyRecorder(title: "Slide up", value: $control.up.orEmpty)
            KeyRecorder(title: "Slide down", value: $control.down.orEmpty)
        case .shortcut:
            TextField("Name on screen", text: $control.label.orEmpty, prompt: Text("e.g. Lights"))
            ShortcutPicker(title: "Slide up", value: $control.up.orEmpty, names: model.shortcuts)
            ShortcutPicker(title: "Slide down", value: $control.down.orEmpty, names: model.shortcuts)
        case .shell:
            TextField("Name on screen", text: $control.label.orEmpty, prompt: Text("e.g. Spotify"))
            TextField("Slide up", text: $control.up.orEmpty,
                      prompt: Text("osascript -e 'tell application \"Spotify\" to set sound volume to (sound volume + 5)'"))
                .font(.system(.body, design: .monospaced))
            TextField("Slide down", text: $control.down.orEmpty,
                      prompt: Text("osascript -e 'tell application \"Spotify\" to set sound volume to (sound volume - 5)'"))
                .font(.system(.body, design: .monospaced))
            Text("Runs with zsh once per step. $EDGEPAD_DIRECTION is up or down; $EDGEPAD_FINE is 1 with Shift+Option.")
                .font(.caption).foregroundStyle(.secondary)
        case .brightness:
            Text("Built-in displays only.").font(.caption).foregroundStyle(.secondary)
        default:
            EmptyView()
        }
    }
}

// MARK: Strip & corners

private struct StripTab: View {
    @ObservedObject var model: SettingsModel
    var body: some View {
        Form {
            Section("Bottom strip") {
                Toggle("Enabled", isOn: $model.config.mediaStrip)
                ActionEditor(title: "Swipe left", action: $model.config.swipeLeft, model: model)
                ActionEditor(title: "Swipe right", action: $model.config.swipeRight, model: model)
                ActionEditor(title: "Tap", action: $model.config.tap, model: model)
            }
            Section("Top left corner") {
                ActionEditor(title: "Tap", action: $model.config.topLeftTap, model: model)
                ActionEditor(title: "Double-tap", action: $model.config.topLeft, model: model)
            }
            Section("Top right corner") {
                ActionEditor(title: "Tap", action: $model.config.topRightTap, model: model)
                ActionEditor(title: "Double-tap", action: $model.config.topRight, model: model)
                Text("With both set, a single tap waits 0.4 s to be sure it isn't a double-tap. A corner with both set to Nothing behaves like normal trackpad.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct ActionEditor: View {
    let title: String
    @Binding var action: Action
    @ObservedObject var model: SettingsModel

    var body: some View {
        Picker(title, selection: Binding(
            get: { action.type },
            set: { if $0 != action.type { action = Action(type: $0) } })) {
            ForEach(Action.Kind.allCases) { Text($0.label).tag($0) }
        }
        switch action.type {
        case .app:
            LabeledContent("App") {
                HStack {
                    Text(appName(action.value)).foregroundStyle(action.value == nil ? .secondary : .primary)
                    Button("Choose…") { chooseApp() }
                }
            }
        case .url:
            TextField("Link", text: $action.value.orEmpty, prompt: Text("https://example.com"))
        case .keys:
            KeyRecorder(title: "Shortcut", value: $action.value.orEmpty)
        case .shortcut:
            ShortcutPicker(title: "Shortcut", value: $action.value.orEmpty, names: model.shortcuts)
        case .shell:
            TextField("Command", text: $action.value.orEmpty, prompt: Text("open -a Terminal"))
                .font(.system(.body, design: .monospaced))
        case .meeting:
            Picker("App", selection: Binding(get: { action.with ?? "auto" }, set: { action.with = $0 })) {
                Text("Whichever is in front or running").tag("auto")
                ForEach(Meetings.apps) { Text($0.name).tag($0.id) }
            }
            Picker("Does", selection: Binding(get: { action.value ?? "" }, set: { action.value = $0 })) {
                if action.value == nil { Text("Choose…").tag("") }
                ForEach(Meetings.Command.allCases) { Text($0.label).tag($0.rawValue) }
            }
            if !meetingKeys.isEmpty { Text(meetingKeys).font(.caption).foregroundStyle(.secondary) }
        case .mute:
            HStack {
                Picker("Microphone", selection: Binding(
                    get: { action.value ?? "" },
                    set: { uid in
                        action.value = uid.isEmpty ? nil : uid
                        action.deviceName = model.inputs.first { $0.uid == uid }?.name
                    })) {
                    Text("Current input (Sound settings)").tag("")
                    if let uid = action.value, !model.inputs.contains(where: { $0.uid == uid }) {
                        Text("\(action.deviceName ?? uid) (not connected)").tag(uid)
                    }
                    ForEach(model.inputs) { Text($0.name).tag($0.uid) }
                }
                Button { model.refresh() } label: { Image(systemName: "arrow.clockwise") }.help("Refresh devices")
            }
        default:
            EmptyView()
        }
    }

    /// Which shortcut each app gets for the chosen command.
    private var meetingKeys: String {
        guard let c = action.value.flatMap(Meetings.Command.init(rawValue:)) else { return "" }
        let apps = Meetings.apps.filter { action.with == nil || action.with == "auto" || $0.id == action.with }
        return apps.map { "\($0.name): \($0.keys[c] ?? "not available")" }.joined(separator: " · ")
    }

    private func appName(_ v: String?) -> String {
        guard let v, !v.isEmpty else { return "None" }
        let url = v.hasPrefix("/") ? URL(fileURLWithPath: v) : NSWorkspace.shared.urlForApplication(withBundleIdentifier: v)
        return url.map { FileManager.default.displayName(atPath: $0.path) } ?? v
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        action.value = Bundle(url: url)?.bundleIdentifier ?? url.path
    }
}

private struct ShortcutPicker: View {
    let title: String
    @Binding var value: String
    let names: [String]
    var body: some View {
        Picker(title, selection: $value) {
            Text("Choose…").tag("")
            if !value.isEmpty && !names.contains(value) { Text(value).tag(value) }
            ForEach(names, id: \.self) { Text($0).tag($0) }
        }
    }
}

/// Click, then press a key combination. Esc cancels.
private struct KeyRecorder: View {
    let title: String
    @Binding var value: String
    @State private var monitor: Any?

    var body: some View {
        LabeledContent(title) {
            HStack {
                Button(monitor != nil ? "Press keys…" : (value.isEmpty ? "Record Shortcut" : pretty(value))) {
                    monitor == nil ? start() : stop()
                }
                .frame(minWidth: 140)
                if !value.isEmpty && monitor == nil {
                    Button { value = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless)
                }
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
            if e.keyCode == 53 && mods.isEmpty { stop(); return nil }      // Esc alone cancels
            if let s = Keys.spec(keyCode: e.keyCode, flags: mods) { value = s; stop() }
            return nil
        }
    }

    private func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
    }

    private func pretty(_ s: String) -> String {
        let sym = ["cmd": "⌘", "ctrl": "⌃", "option": "⌥", "shift": "⇧", "fn": "fn ",
                   "return": "↩", "escape": "⎋", "space": "Space", "tab": "⇥", "delete": "⌫",
                   "left": "←", "right": "→", "up": "↑", "down": "↓"]
        return s.split(separator: "+").map { sym[String($0)] ?? $0.uppercased() }.joined()
    }
}

// MARK: General

private struct GeneralTab: View {
    @ObservedObject var model: SettingsModel
    var body: some View {
        Form {
            Section {
                Toggle("Gestures on", isOn: $model.config.enabled)
                Toggle("Haptic feedback", isOn: $model.config.haptics)
                Toggle("Open at login", isOn: Binding(get: { model.openAtLogin }, set: { model.setOpenAtLogin($0) }))
            }
            Section("Updates") {
                Toggle("Install updates automatically", isOn: $model.config.autoUpdate)
                LabeledContent("Version \(Updater.shared.currentVersion)") {
                    Button("Check Now") { Updater.shared.check(manual: true) }
                }
            }
            Section("Permissions") {
                LabeledContent("Accessibility") {
                    if model.accessibility {
                        Label("Granted", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Grant Access…") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    }
                }
            }
            Section("About") {
                LabeledContent("Settings are saved to") {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Config.url]) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

extension Binding where Value == String? {
    var orEmpty: Binding<String> {
        Binding<String>(get: { wrappedValue ?? "" }, set: { wrappedValue = $0.isEmpty ? nil : $0 })
    }
}
