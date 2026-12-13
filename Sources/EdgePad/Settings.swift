import AppKit
import ServiceManagement
import SwiftUI

final class LiveTouch: ObservableObject {
    @Published var touch: CGPoint?
    @Published var aspect: Double = 1.6
    @Published var size: Double?       // the latest touch's size (largest while it was down)
    @Published var finger: Double?     // your usual finger, once learnt
}

private struct LiveDiagram: View {
    let config: Config
    @ObservedObject var live: LiveTouch
    @ObservedObject var activity: Activity = .shared
    var selected: String?
    var showMap = false
    var onSelect: ((CGPoint, Double) -> Void)?
    var body: some View {
        TrackpadDiagram(config: config, touch: live.touch, aspect: live.aspect, selected: selected, showOff: true,
                        stripApps: config.profilesUsing(Config.bottomStripKeys), points: showMap ? activity.points : [],
                        onSelect: { onSelect?($0, live.aspect) })
    }
}

final class SettingsModel: ObservableObject {
    @Published var config: Config { didSet { if config != oldValue { onChange?(config) } } }
    /// What's in effect right now: `config` with the front app's gestures, or paused.
    @Published var effective = Config()
    /// The live finger for the Zones diagram: its own object, so 30 updates a second redraw
    /// only the diagram, not every tab.
    let live = LiveTouch()
    /// The App feeds `live` only while this is true (Gestures or Feel tab on screen).
    var onLiveActive: ((Bool) -> Void)?
    @Published var devices: [Audio.Device] = []
    @Published var inputs: [Audio.Device] = []
    @Published var shortcuts: [String] = []
    @Published var accessibility = AXIsProcessTrusted()
    @Published var openAtLogin = SMAppService.mainApp.status == .enabled
    var onChange: ((Config) -> Void)?

    init(config: Config) { self.config = config; effective = config }

    /// Tabs showing the live finger (Gestures, Feel) say when they appear and disappear.
    private var liveViewers = 0
    func liveViewer(_ on: Bool) {
        liveViewers = max(0, liveViewers + (on ? 1 : -1))
        onLiveActive?(liveViewers > 0)
    }

    func refresh() {
        devices = Audio.outputDevices()
        inputs = Audio.inputDevices()
        accessibility = AXIsProcessTrusted()
        openAtLogin = SMAppService.mainApp.status == .enabled
        DispatchQueue.global().async {
            let names = ((try? Shortcuts.names()) ?? []).sorted()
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
    @AppStorage("settingsTab") private var tab = "gestures"     // reopens on the last tab
    static let tabs = ["gestures", "apps", "plugins", "feel", "general"]

    var body: some View {
        TabView(selection: $tab) {
            GesturesTab(model: model).tabItem { Label("Gestures", systemImage: "rectangle.and.hand.point.up.left") }.tag("gestures")
            AppsTab(model: model).tabItem { Label("Apps & Websites", systemImage: "app.badge") }.tag("apps")
            PluginsTab(model: model).tabItem { Label("Plugins", systemImage: "puzzlepiece.extension") }.tag("plugins")
            FeelTab(model: model).tabItem { Label("Feel", systemImage: "hand.raised") }.tag("feel")
            GeneralTab(model: model).tabItem { Label("General", systemImage: "gearshape") }.tag("general")
        }
        .padding(12)
        .frame(width: 700, height: 680)
        .onAppear {
            if !Self.tabs.contains(tab) { tab = "gestures" }        // a tab from before 0.14
            model.refresh()
        }
    }
}

// MARK: Gestures

/// The trackpad, and what each part of it does: click a zone in the picture (or pick it
/// below) to set its gestures and its size.
struct GesturesTab: View {
    @ObservedObject var model: SettingsModel
    @AppStorage("gesturesArea") private var area = "edges"
    @AppStorage("showTouchMap") private var showMap = false
    @AppStorage("settingsTab") private var tab = "gestures"

    static let areas = [("edges", "Side Edges"), ("bottom", "Bottom Strip"), ("top", "Top Strip"),
                        ("corners", "Corners"), ("fingers", "Several Fingers")]

    var body: some View {
        VStack(spacing: 8) {
            LiveDiagram(config: model.config, live: model.live, selected: area, showMap: showMap) { p, aspect in
                area = Self.area(at: p, model.config, aspect: aspect)
            }
            .frame(height: 200)
            .onAppear { model.liveViewer(true) }
            .onDisappear { model.liveViewer(false) }
            Picker("", selection: $area) {
                ForEach(Self.areas, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            HStack {
                Text("Click a zone to change it. Touch your trackpad to see which zone a finger lands in.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Toggle("Touch map", isOn: $showMap).toggleStyle(.checkbox).font(.caption)
                    .help("Dots where your recent gestures started (green) and where touches were ignored as palms or typing (orange)")
            }
            .padding(.horizontal, 20)
            Form {
                switch area {
                case "bottom": bottom
                case "top": top
                case "corners": corners
                case "fingers": fingers
                default: edges
                }
            }
            .formStyle(.grouped)
        }
    }

    /// Which part of the pad a click in the picture is on (the middle: taps with several fingers).
    static func area(at p: CGPoint, _ c: Config, aspect: Double) -> String {
        let ch = c.cornerSize * aspect
        if (p.x < c.cornerSize || p.x > 1 - c.cornerSize) && (p.y < ch || p.y > 1 - ch) { return "corners" }
        if p.y < c.bottomHeight && abs(p.x - 0.5) <= c.bottomWidth / 2 { return "bottom" }
        if p.y > 1 - c.topHeight && abs(p.x - 0.5) <= c.topWidth / 2 { return "top" }
        if p.x < c.leftWidth || p.x > 1 - c.rightWidth { return "edges" }
        return "fingers"
    }

    @ViewBuilder private var edges: some View {
        Section("Right edge: slide up and down") {
            SlideControlEditor(control: $model.config.rightEdge, model: model)
            ActionEditor(title: "Flick up", action: $model.config.rightFlickUp, model: model)
            ActionEditor(title: "Flick down", action: $model.config.rightFlickDown, model: model)
            if model.config.edgeUsed(left: false) { zoneSlider("Width", $model.config.rightWidth) }
        }
        Section("Left edge: slide up and down") {
            SlideControlEditor(control: $model.config.leftEdge, model: model)
            ActionEditor(title: "Flick up", action: $model.config.leftFlickUp, model: model)
            ActionEditor(title: "Flick down", action: $model.config.leftFlickDown, model: model)
            if model.config.edgeUsed(left: true) { zoneSlider("Width", $model.config.leftWidth) }
        }
        Section {
            Toggle("Slides only start in the bottom quarter", isOn: $model.config.bottomQuarterOnly)
            Button("Swap Left and Right") { swap(&model.config.leftEdge, &model.config.rightEdge) }
        } footer: {
            Text("A flick is a quick stroke of a centimetre or so, lifted at once; slower slides still step. With a flick set, an edge waits a fifth of a second before it starts stepping. Hold Shift+Option while sliding for finer steps.").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var bottom: some View {
        let apps = model.config.profilesUsing(Config.bottomStripKeys)
        Section {
            Picker("Use it", selection: $model.config.mediaStrip) {
                Text("Only in apps and websites set up for it").tag(false)
                Text("Everywhere").tag(true)
            }
            if model.config.mediaStrip {
                SlideControlEditor(control: $model.config.bottomSlide, model: model, horizontal: true)
                if model.config.bottomSlide.kind == .none {
                    ActionEditor(title: "Swipe left", action: $model.config.swipeLeft, model: model)
                    ActionEditor(title: "Swipe right", action: $model.config.swipeRight, model: model)
                }
                ActionEditor(title: "Tap", action: $model.config.tap, model: model)
                ActionEditor(title: "Press and hold", action: $model.config.bottomHold, model: model, hold: true)
            } else {
                LabeledContent("On in") {
                    Text(apps.isEmpty ? "No apps yet: the bottom of the pad works as usual" : apps.joined(separator: ", "))
                        .foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                }
            }
            if model.config.mediaStrip || !apps.isEmpty {
                zoneSlider("Height", $model.config.bottomHeight)
                zoneSlider("Width", $model.config.bottomWidth, range: Config.widthRange)
            }
        } header: { Text("Bottom strip") } footer: {
            Text(model.config.mediaStrip
                 ? "Apps and websites with their own bottom-strip gestures (Apps & Websites tab) use those instead while they're in front."
                 : "The strip turns on only while an app or website with bottom-strip gestures is in front, and does only what's set for it there.")
                .font(.caption).foregroundStyle(.secondary)
        }
        if !model.config.mediaStrip {
            Section("Quick set-up") {
                ForEach(Preset.all.filter { $0.usesBottomStrip && $0.available }) { PresetRow(model: model, preset: $0) }
                LabeledContent("Another app or website") { Button("Apps & Websites…") { tab = "apps" } }
            }
        }
    }

    @ViewBuilder private var top: some View {
        Section {
            Toggle("Use it everywhere", isOn: $model.config.topStrip)
            StripAppsNote(model: model, keys: Config.topStripKeys)
            if model.config.topStrip {
                SlideControlEditor(control: $model.config.topSlide, model: model, horizontal: true)
                if model.config.topSlide.kind == .none {
                    ActionEditor(title: "Swipe left", action: $model.config.topSwipeLeft, model: model)
                    ActionEditor(title: "Swipe right", action: $model.config.topSwipeRight, model: model)
                }
                ActionEditor(title: "Tap", action: $model.config.topTap, model: model)
                ActionEditor(title: "Press and hold", action: $model.config.topHold, model: model, hold: true)
                zoneSlider("Height", $model.config.topHeight)
                zoneSlider("Width", $model.config.topWidth, range: Config.widthRange)
            }
        } header: { Text("Top strip: between the top corners") }
    }

    @ViewBuilder private var corners: some View {
        Section {
            zoneSlider("Size", $model.config.cornerSize)
            aiCornerRow("Claude corner") { try ClaudeApp.applyCorner($0, to: &$1) }
            aiCornerRow("ChatGPT corner") { try ChatGPTApp.applyCorner($0, to: &$1) }
        } header: { Text("Corners") } footer: {
            Text("Claude and ChatGPT corners: tap to ask from any app, double-tap for a new chat, press and hold to dictate (lift to send). Claude's use the shortcuts set in the Claude app; ChatGPT's use its default shortcuts. Replaces that corner's actions.")
                .font(.caption).foregroundStyle(.secondary)
        }
        ForEach(Config.corners, id: \.self) { name in
            let p = Config.cornerPaths(name)
            Section {
                ActionEditor(title: "Tap", action: $model.config[dynamicMember: p.tap], model: model)
                ActionEditor(title: "Double-tap", action: $model.config[dynamicMember: p.double], model: model)
                ActionEditor(title: "Press and hold", action: $model.config[dynamicMember: p.hold], model: model, hold: true)
                ActionEditor(title: "Drag in", action: $model.config[dynamicMember: p.drag], model: model)
            } header: {
                Text(Config.cornerTitle(name))
            } footer: {
                if name == Config.corners.last {
                    Text("With a tap and a double-tap set, a single tap waits 0.4 s to be sure it isn't a double-tap. Press and hold starts once you've kept still for the Press and hold delay (Feel tab) and ends when you lift. Drag in: start in the corner and drag a centimetre towards the middle (e.g. a window action from the System plugin). A corner with everything set to Nothing works as normal trackpad. Bottom corners take over from the bottom strip and side edges where they overlap.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var fingers: some View {
        Section {
            ActionEditor(title: "Three-finger tap", action: $model.config.threeFingerTap, model: model)
            ActionEditor(title: "Three-finger double-tap", action: $model.config.threeFingerDoubleTap, model: model)
            ActionEditor(title: "Four-finger tap", action: $model.config.fourFingerTap, model: model)
            ActionEditor(title: "Four-finger double-tap", action: $model.config.fourFingerDoubleTap, model: model)
        } header: { Text("Taps with several fingers, anywhere on the trackpad") } footer: {
            Text("Two-finger taps are macOS's right-click, so they're left alone. If Trackpad settings use a three-finger tap for Look Up, both will happen.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func aiCornerRow(_ title: String, apply: @escaping (String, inout Config) throws -> Void) -> some View {
        HStack {
            Text(title)
            Spacer()
            Menu("Set Up…") {
                ForEach(Config.corners, id: \.self) { c in
                    Button(Config.cornerTitle(c).replacingOccurrences(of: " corner", with: "").capitalized + " Corner") {
                        do { try apply(c, &model.config) }
                        catch {
                            let a = NSAlert(); a.messageText = "Couldn't set up the \(title)"; a.informativeText = "\(error)"; a.runModal()
                        }
                    }
                }
            }
            .fixedSize()
        }
    }
}

/// A zone's size as a percentage of the pad.
private func zoneSlider(_ title: String, _ value: Binding<Double>, range: ClosedRange<Double> = Config.zoneRange) -> some View {
    LabeledContent(title) {
        HStack {
            Slider(value: value, in: range)
            Text("\(Int((value.wrappedValue * 100).rounded()))%").monospacedDigit().frame(width: 44, alignment: .trailing)
        }
    }
}

// MARK: Feel

/// How gestures respond: sensitivity, palms, haptics, and what recently ran.
private struct FeelTab: View {
    @ObservedObject var model: SettingsModel
    var body: some View {
        Form {
            Section("Gestures") {
                LabeledContent("Sensitivity") {
                    HStack {
                        Slider(value: $model.config.sensitivity, in: 0.25...4)
                        Text(String(format: "%.2g×", model.config.sensitivity)).monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
                LabeledContent("Press and hold after") {
                    HStack {
                        Slider(value: $model.config.holdDelay, in: 0.35...1.5, step: 0.05)
                        Text(String(format: "%.2f s", model.config.holdDelay)).monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
                Picker("Only when holding", selection: $model.config.requireModifier) {
                    Text("No key needed").tag(String?.none)
                    ForEach(["fn", "ctrl", "option", "cmd", "shift"], id: \.self) { Text($0).tag(String?.some($0)) }
                }
                Button("Reset Zone Sizes") {
                    let d = Config()
                    model.config.leftWidth = d.leftWidth; model.config.rightWidth = d.rightWidth
                    model.config.bottomHeight = d.bottomHeight; model.config.cornerSize = d.cornerSize
                    model.config.bottomWidth = d.bottomWidth; model.config.topHeight = d.topHeight
                    model.config.topWidth = d.topWidth
                }
            }
            PalmSection(config: $model.config, live: model.live)
            HapticSection(model: model)
            RecentSection(activity: .shared)
            UsageSection(activity: .shared, config: model.config)
        }
        .formStyle(.grouped)
        .onAppear { model.liveViewer(true) }
        .onDisappear { model.liveViewer(false) }
    }
}

private struct HapticSection: View {
    @ObservedObject var model: SettingsModel
    var body: some View {
        Section {
            Toggle("Volume and brightness steps", isOn: $model.config.haptics)
            Toggle("Media: play/pause, next, previous, mute", isOn: $model.config.hapticMedia)
            Toggle("Plugins and other actions", isOn: $model.config.hapticActions)
            LabeledContent("Strength") {
                HStack {
                    Slider(value: Binding(get: { Double(model.config.hapticStrength) },
                                          set: { model.config.hapticStrength = Int($0.rounded()) }),
                           in: 1...10, step: 1)
                    Text("\(model.config.hapticStrength)").monospacedDigit().frame(width: 24, alignment: .trailing)
                }
            }
            .onChange(of: model.config.hapticStrength) { _, level in Haptics.tick(nil, strength: level) }
            Toggle("Play a sound with each step and action", isOn: $model.config.sound)
                .onChange(of: model.config.sound) { _, on in if on { Sounds.play("Pop", volume: 0.5) } }
        } header: { Text("Feedback") } footer: {
            Text("Haptics need a Force Touch trackpad and are only felt while a finger is on the pad: drag the Strength slider with the trackpad to feel each level. The sound works with any trackpad.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// The trackpad drawn to scale with its zones, plus the live finger position.
struct TrackpadDiagram: View {
    let config: Config
    let touch: CGPoint?
    let aspect: Double
    /// Settings only: the part being edited ("edges", "bottom", "top", "corners", "fingers")
    /// is outlined, zones that are off are drawn dashed, and a click reports where (0…1, y up).
    var selected: String?
    var showOff = false
    var stripApps: [String] = []
    /// The touch map: where gestures started (green) and touches were ignored (orange).
    var points: [Activity.Point] = []
    var onSelect: ((CGPoint) -> Void)?

    var body: some View {
        GeometryReader { geo in
            let size = fit(geo.size)
            let W = size.width, H = size.height
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 14).fill(Color.secondary.opacity(0.12))
                if selected == "fingers" {
                    RoundedRectangle(cornerRadius: 14).stroke(Color.accentColor, lineWidth: 3)
                    Text("Taps with several fingers, anywhere").font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary).frame(width: W, height: H)
                }
                // The bottom strip (centred, bottomWidth wide) cuts into a side edge only where they overlap.
                let stripX = (1 - config.bottomWidth) / 2
                let leftBottom = config.mediaStrip && stripX < config.leftWidth ? config.bottomHeight : 0
                let rightBottom = config.mediaStrip && stripX < config.rightWidth ? config.bottomHeight : 0
                let top = config.topStrip ? 1 - config.topHeight : 1.0
                let leftTop = config.bottomQuarterOnly ? max(0.25, leftBottom) : top
                let rightTop = config.bottomQuarterOnly ? max(0.25, rightBottom) : top
                if config.edgeUsed(left: true) || showOff {
                    zone(.blue, x: 0, y: leftBottom, w: config.leftWidth, h: leftTop - leftBottom, W: W, H: H,
                         label: edgeLabel(left: true), area: "edges", off: !config.edgeUsed(left: true))
                }
                if config.edgeUsed(left: false) || showOff {
                    zone(.green, x: 1 - config.rightWidth, y: rightBottom, w: config.rightWidth, h: rightTop - rightBottom,
                         W: W, H: H, label: edgeLabel(left: false), area: "edges", off: !config.edgeUsed(left: false))
                }
                if config.mediaStrip {
                    zone(.orange, x: stripX, y: 0, w: config.bottomWidth, h: config.bottomHeight, W: W, H: H,
                         label: stripLabel(config.swipeLeft, config.swipeRight, config.tap, config.bottomHold), area: "bottom")
                } else if showOff {
                    zone(.orange, x: stripX, y: 0, w: config.bottomWidth, h: config.bottomHeight, W: W, H: H,
                         label: stripApps.isEmpty ? "Bottom strip: off" : "Only in " + stripApps.joined(separator: ", "), area: "bottom", off: true)
                }
                if config.topStrip {
                    zone(.teal, x: (1 - config.topWidth) / 2, y: 1 - config.topHeight, w: config.topWidth, h: config.topHeight,
                         W: W, H: H, label: stripLabel(config.topSwipeLeft, config.topSwipeRight, config.topTap, config.topHold), area: "top")
                } else if showOff {
                    zone(.teal, x: (1 - config.topWidth) / 2, y: 1 - config.topHeight, w: config.topWidth, h: config.topHeight,
                         W: W, H: H, label: "Top strip: off", area: "top", off: true)
                }
                let ch = config.cornerSize * aspect
                ForEach(Config.corners, id: \.self) { name in
                    let p = Config.cornerPaths(name)
                    let label = cornerLabel(tap: config[keyPath: p.tap], double: config[keyPath: p.double], hold: config[keyPath: p.hold],
                                            drag: config[keyPath: p.drag])
                    if label != nil || showOff {
                        zone(.purple, x: name.hasSuffix("Left") ? 0 : 1 - config.cornerSize, y: name.hasPrefix("top") ? 1 - ch : 0,
                             w: config.cornerSize, h: ch, W: W, H: H, label: label ?? "", area: "corners", off: label == nil)
                    }
                }
                ForEach(Array(points.enumerated()), id: \.offset) { _, p in
                    Circle().fill((p.ignored ? Color.orange : .green).opacity(0.55)).frame(width: 6, height: 6)
                        .position(x: p.x * W, y: (1 - p.y) * H)
                }
                if let t = touch {
                    let z = GestureEngine.zone(config, nx: t.x, ny: t.y, aspect: aspect)
                    Circle().fill(color(z)).overlay(Circle().stroke(.white, lineWidth: 2))
                        .frame(width: 22, height: 22).shadow(radius: 3)
                        .position(x: t.x * W, y: (1 - t.y) * H)
                }
            }
            .frame(width: W, height: H)
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { p in onSelect?(CGPoint(x: p.x / W, y: 1 - p.y / H)) }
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
    private func zone(_ c: Color, x: Double, y: Double, w: Double, h: Double, W: Double, H: Double, label: String,
                      area: String = "", off: Bool = false) -> some View {
        let zw = max(w * W, 1), zh = max(h * H, 1), tall = zh > zw * 1.5
        // Tall side strips get their label running up the strip, so words aren't broken.
        return Rectangle().fill(c.opacity(off ? 0.06 : 0.35))
            .overlay(Rectangle().strokeBorder(c.opacity(off ? 0.6 : 0), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            .overlay(Rectangle().strokeBorder(Color.accentColor, lineWidth: selected == area ? 2.5 : 0))
            .overlay(Text(label).font(.system(size: 10, weight: .medium)).multilineTextAlignment(.center)
                .foregroundStyle(off ? .secondary : .primary)
                .lineLimit(tall ? 1 : 5).minimumScaleFactor(0.45)
                .frame(width: (tall ? zh : zw) - 4)
                .rotationEffect(.degrees(tall ? -90 : 0))
                .fixedSize(horizontal: tall, vertical: false))
            .frame(width: zw, height: zh)
            .offset(x: x * W, y: (1 - y - h) * H)
    }

    /// Short lines for a small box. When the actions come from one plugin, its name heads the
    /// box once ("Claude / Tap: Ask / 2×: New Chat / Hold: Dictate").
    private func edgeLabel(left: Bool) -> String {
        let edge = left ? config.leftEdge : config.rightEdge
        let flicks = [left ? config.leftFlickUp : config.rightFlickUp, left ? config.leftFlickDown : config.rightFlickDown]
            .contains { $0.type != .none }
        if edge.kind == .none { return flicks ? "Flicks" : "Off" }
        return short(edge) + (flicks ? " · flicks" : "")
    }

    private func cornerLabel(tap: Action, double: Action, hold: Action, drag: Action = .none) -> String? {
        let lines = [("Tap", tap), ("2×", double), ("Hold", hold), ("In", drag)].filter { $0.1.type != .none }
        if lines.isEmpty { return nil }
        let owners = Set(lines.compactMap { $0.1.type == .plugin ? Plugins.resolve($0.1.value)?.0.name : nil })
        let owner = owners.count == 1 ? owners.first : nil
        let body = lines.map { line in
            let what = owner != nil && line.1.type == .plugin ? Plugins.resolve(line.1.value)?.1.name ?? "" : describe(line.1)
            return lines.count == 1 && line.0 == "Tap" ? what : "\(line.0): \(what)"
        }
        return ((owner.map { [$0] } ?? []) + body).joined(separator: "\n")
    }

    /// "← Previous Track · Next Track →  Tap: Play / Pause  Hold: …", only the set ones.
    private func stripLabel(_ left: Action, _ right: Action, _ tap: Action, _ hold: Action) -> String {
        let swipes = [left.type != .none ? "← " + describe(left) : nil, right.type != .none ? describe(right) + " →" : nil]
            .compactMap { $0 }.joined(separator: " · ")
        return [swipes.isEmpty ? nil : swipes,
                tap.type != .none ? "Tap: " + describe(tap) : nil,
                hold.type != .none ? "Hold: " + describe(hold) : nil].compactMap { $0 }.joined(separator: "\n")
    }

    private func describe(_ a: Action) -> String { a.summary }
    private func short(_ c: SlideControl) -> String { c.short }

    private func color(_ z: GestureEngine.Zone?) -> Color {
        switch z {
        case .left: .blue
        case .right: .green
        case .bottom: .orange
        case .top: .teal
        case .corner: .purple
        case nil: .gray
        }
    }
}

struct SlideControlEditor: View {
    @Binding var control: SlideControl
    @ObservedObject var model: SettingsModel
    /// A strip: slides left and right, and Nothing means "swipes" instead.
    var horizontal = false

    var body: some View {
        Picker(horizontal ? "Sliding along it" : "Controls", selection: $control.kind) {
            ForEach(SlideControl.Kind.allCases) {
                Text(horizontal && $0 == .none ? "Swipes (one action each way)" : $0.label).tag($0)
            }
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
            KeyRecorder(title: horizontal ? "Slide right" : "Slide up", value: $control.up.orEmpty)
            KeyRecorder(title: horizontal ? "Slide left" : "Slide down", value: $control.down.orEmpty)
            if horizontal {
                Button("Browser Tabs (⌃⇥ / ⌃⇧⇥)") { control.label = "Tabs"; control.up = "ctrl+tab"; control.down = "ctrl+shift+tab" }
            }
        case .shortcut:
            TextField("Name on screen", text: $control.label.orEmpty, prompt: Text("e.g. Lights"))
            ShortcutPicker(title: horizontal ? "Slide right" : "Slide up", value: $control.up.orEmpty, names: model.shortcuts)
            ShortcutPicker(title: horizontal ? "Slide left" : "Slide down", value: $control.down.orEmpty, names: model.shortcuts)
        case .shell:
            TextField("Name on screen", text: $control.label.orEmpty, prompt: Text("e.g. Spotify"))
            TextField(horizontal ? "Slide right" : "Slide up", text: $control.up.orEmpty,
                      prompt: Text("osascript -e 'tell application \"Spotify\" to set sound volume to (sound volume + 5)'"))
                .font(.system(.body, design: .monospaced))
            TextField(horizontal ? "Slide left" : "Slide down", text: $control.down.orEmpty,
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

// MARK: Strips

/// Apps and websites with their own gestures on a strip, which switch it on while in front.
private struct StripAppsNote: View {
    @ObservedObject var model: SettingsModel
    let keys: [String]
    var body: some View {
        let names = model.config.profilesUsing(keys)
        if !names.isEmpty {
            Text("Also on in \(names.joined(separator: ", ")), with the gestures set for \(names.count == 1 ? "it" : "them") under Apps & Websites.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// What a gesture does: the basic actions, then every switched-on plugin's actions listed
/// under the plugin's name, all in one menu.
struct ActionEditor: View {
    let title: String
    @Binding var action: Action
    @ObservedObject var model: SettingsModel
    /// A Press-and-hold slot: also offers Keys on Press and Release.
    var hold = false

    var body: some View {
        Picker(title, selection: Binding(
            get: { action.type == .plugin ? "plugin:" + (action.value ?? "") : action.type.rawValue },
            set: { tag in
                if tag.hasPrefix("plugin:") {
                    let ref = String(tag.dropFirst(7))
                    if action.type != .plugin || action.value != ref { action = Action(type: .plugin, value: ref) }
                } else if let k = Action.Kind(rawValue: tag), k != action.type {
                    action = Action(type: k)
                }
            })) {
            ForEach(Action.Kind.oneShot + (hold ? [.pressRelease] : [])) { Text($0.label).tag($0.rawValue) }
            if action.type == .plugin, let ref = action.value, Plugins.resolve(ref) == nil {
                Text("\(ref) (plugin not installed)").tag("plugin:" + ref)
            }
            ForEach(Plugins.all, id: \.id) { p in
                Section(p.name) {
                    ForEach(p.actions) { a in Text(a.name).tag("plugin:\(p.id)/\(a.id)") }
                }
            }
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
            Text("For Apple Home: make a Shortcut with a Home action (\"Office Light Off\") and pick it here.")
                .font(.caption).foregroundStyle(.secondary)
        case .shell:
            TextField("Command", text: $action.value.orEmpty, prompt: Text("open -a Terminal"))
                .font(.system(.body, design: .monospaced))
        case .pressRelease:
            LabeledContent("Bring forward app") {
                HStack {
                    Text(action.with.map { appName($0) } ?? "None (the app in front)")
                        .foregroundStyle(action.with == nil ? .secondary : .primary)
                    Button("Choose…") { if let id = pickApp() { action.with = id } }
                    if action.with != nil {
                        Button { action.with = nil } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless)
                    }
                }
            }
            KeyRecorder(title: "On press", value: $action.value.orEmpty, modifiersAlone: true)
            Toggle("Keep these keys held down until you lift", isOn: param("holdDown", on: "1"))
            KeyRecorder(title: "On release", value: param("release"), modifiersAlone: true, append: true)
            Stepper(value: Binding(get: { Double(action.params?["delay"] ?? "") ?? 0 },
                                   set: { setParam("delay", $0 == 0 ? "" : String(format: "%.1f", $0)) }),
                    in: 0...5, step: 0.1) {
                Text("Wait before release keys: \(action.params?["delay"] ?? "0") s")
            }
            Text("For dictation: press sends the dictation key (or holds it, for push-to-talk apps); lifting lets go, waits for the text to land, then sends the release keys — e.g. Return to send.")
                .font(.caption).foregroundStyle(.secondary)
        case .plugin:
            if let (plugin, a) = Plugins.resolve(action.value) {
                ForEach(a.options) { option in
                    PluginOptionEditor(plugin: plugin, option: option, value: Binding(
                        get: { action.params?[option.id] ?? "" },
                        set: { v in var p = action.params ?? [:]; p[option.id] = v.isEmpty ? nil : v; action.params = p.isEmpty ? nil : p }))
                }
            }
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

    private func appName(_ v: String?) -> String {
        guard let v, !v.isEmpty else { return "None" }
        let url = v.hasPrefix("/") ? URL(fileURLWithPath: v) : NSWorkspace.shared.urlForApplication(withBundleIdentifier: v)
        return url.map { FileManager.default.displayName(atPath: $0.path) } ?? v
    }

    private func chooseApp() {
        if let id = pickApp() { action.value = id }
    }

    private func pickApp() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return Bundle(url: url)?.bundleIdentifier ?? url.path
    }

    private func param(_ key: String) -> Binding<String> {
        Binding(get: { action.params?[key] ?? "" }, set: { setParam(key, $0) })
    }

    private func param(_ key: String, on: String) -> Binding<Bool> {
        Binding(get: { action.params?[key] == on }, set: { setParam(key, $0 ? on : "") })
    }

    private func setParam(_ key: String, _ v: String) {
        var p = action.params ?? [:]
        p[key] = v.isEmpty ? nil : v
        action.params = p.isEmpty ? nil : p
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
struct KeyRecorder: View {
    let title: String
    @Binding var value: String
    /// Also accept modifiers pressed and let go alone ("fn", "ctrl+option").
    var modifiersAlone = false
    /// Each recording adds to the list ("ctrl+option+d, return") instead of replacing it.
    var append = false
    /// Offer a menu of common keystrokes; `onPick` hears which one (to name an action).
    var common = true
    var onPick: ((CommonKeys.Key) -> Void)? = nil
    @State private var monitor: Any?
    @State private var peak: NSEvent.ModifierFlags = []
    @State private var adding = false

    var body: some View {
        LabeledContent(title) {
            HStack {
                Button(monitor != nil ? "Press keys…" : (value.isEmpty ? "Record Keys" : pretty(value))) {
                    monitor == nil ? start(adding: false) : stop()
                }
                .frame(minWidth: 140)
                if append && !value.isEmpty && monitor == nil {
                    Button { start(adding: true) } label: { Image(systemName: "plus.circle") }.buttonStyle(.borderless).help("Add another key after these")
                }
                if !value.isEmpty && monitor == nil {
                    Button { value = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless)
                }
                if common && monitor == nil {
                    Menu {
                        ForEach(CommonKeys.groups, id: \.0) { group in
                            Section(group.0) {
                                ForEach(group.1, id: \.keys) { k in
                                    Button("\(k.name)   \(Keys.pretty(k.keys))") { value = k.keys; onPick?(k) }
                                }
                            }
                        }
                    } label: { Image(systemName: "list.bullet") }
                    .menuStyle(.borderlessButton).fixedSize().help("Common keystrokes")
                }
            }
        }
        .onDisappear { stop() }
    }

    private func pretty(_ v: String) -> String {
        v.split(separator: ",").map { Keys.pretty($0.trimmingCharacters(in: .whitespaces)) }.joined(separator: ", then ")
    }

    private func record(_ s: String) {
        value = adding && !value.isEmpty ? value + ", " + s : s
        stop()
    }

    private func start(adding: Bool) {
        self.adding = adding
        peak = []
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { e in
            if e.type == .flagsChanged {
                guard modifiersAlone else { return nil }
                let m = e.modifierFlags.intersection([.command, .option, .control, .shift, .function])
                if m.isEmpty { if let s = Keys.spec(modifiers: peak) { record(s) } } else { peak.formUnion(m) }
                return nil
            }
            peak = []                                                   // a key came: not modifiers alone
            let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
            if e.keyCode == 53 && mods.isEmpty { stop(); return nil }      // Esc alone cancels
            if let s = Keys.spec(keyCode: e.keyCode, flags: mods) { record(s) }
            return nil
        }
    }

    private func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
    }
}

// MARK: Plugins

/// One option of a plugin action: free text, or a list loaded from the plugin.
private struct PluginOptionEditor: View {
    let plugin: EdgePlugin
    let option: PluginOption
    @Binding var value: String
    @State private var choices: [PluginChoice] = []
    @State private var error: String?

    var body: some View {
        switch option.kind {
        case .text(let placeholder):
            TextField(option.label, text: $value, prompt: Text(placeholder))
        case .choice:
            HStack {
                Picker(option.label, selection: $value) {
                    if value.isEmpty { Text("Choose…").tag("") }
                    if !value.isEmpty && !choices.contains(where: { $0.id == value }) { Text(value).tag(value) }
                    ForEach(choices) { Text($0.label).tag($0.id) }
                }
                Button { Task { await load() } } label: { Image(systemName: "arrow.clockwise") }.help("Reload")
            }
            .task(id: plugin.id + option.id) { await load() }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        }
    }

    private func load() async {
        do { choices = try await plugin.choices(for: option.id); error = nil }
        catch { self.error = "\(error)" }
    }
}

// MARK: General

/// Version, Check Now, and what the check found: a spinner while it runs, then "up to date"
/// or the new version.
private struct UpdateRow: View {
    @ObservedObject var updater: Updater
    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                switch updater.status {
                case .checking, .installing:
                    ProgressView().controlSize(.small)
                case .upToDate:
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        .transition(.scale.combined(with: .opacity))
                case .available:
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(.blue)
                case .failed:
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                case .idle:
                    EmptyView()
                }
                Button("Check Now") { updater.check(manual: true, inline: true) }
                    .disabled(updater.status == .checking || updater.status == .installing)
            }
        } label: {
            Text("Version \(updater.currentVersion)")
            if let line = statusLine { Text(line).contentTransition(.opacity) }
        }
        .animation(.spring(duration: 0.35), value: updater.status)
    }

    private var statusLine: String? {
        switch updater.status {
        case .idle: nil
        case .checking: "Checking for a newer version…"
        case .upToDate: "You're up to date: \(updater.currentVersion) is the latest version."
        case .available(let v): "Version \(v) is available."
        case .installing: "Downloading and installing…"
        case .failed(let e): "Couldn't check: \(e)"
        }
    }
}

private struct GeneralTab: View {
    @ObservedObject var model: SettingsModel
    var body: some View {
        Form {
            Section {
                Toggle("Gestures on", isOn: $model.config.enabled)
                Toggle("Open at login", isOn: Binding(get: { model.openAtLogin }, set: { model.setOpenAtLogin($0) }))
                LabeledContent("Pause or resume gestures") { Text("⌃⌥⌘P").foregroundStyle(.secondary) }
            }
            OverlaySection(overlay: .shared)
            Section("Updates") {
                Toggle("Install updates automatically", isOn: $model.config.autoUpdate)
                UpdateRow(updater: Updater.shared)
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
                LabeledContent("Back up or move to another Mac") {
                    HStack {
                        Button("Export…") { SettingsFile.export(model.config) }
                        Button("Import…") { if let c = SettingsFile.importConfig() { model.config = c } }
                    }
                }
            }
            MusicSection()
        }
        .formStyle(.grouped)
    }
}

extension Binding where Value == String? {
    var orEmpty: Binding<String> {
        Binding<String>(get: { wrappedValue ?? "" }, set: { wrappedValue = $0.isEmpty ? nil : $0 })
    }
}

/// Palm rejection settings, with the size of the touch on the pad right now to tune against.
private struct PalmSection: View {
    @Binding var config: Config
    @ObservedObject var live: LiveTouch

    var body: some View {
        Section {
            LabeledContent("Ignore the trackpad after typing") {
                HStack {
                    Slider(value: $config.typingPause, in: 0.25...3, step: 0.25)
                    Text(String(format: "%.2g s", config.typingPause)).monospacedDigit().frame(width: 44, alignment: .trailing)
                }
            }
            LabeledContent("Palm size limit") {
                HStack {
                    Slider(value: $config.palmLimit, in: 1.2...3, step: 0.1)
                    Text(String(format: "%.1f×", config.palmLimit)).monospacedDigit().frame(width: 44, alignment: .trailing)
                }
            }
            LabeledContent("Last touch") { readout }
            PalmSuggestion(activity: .shared, config: $config)
            Button("Reset Palm Rejection") {
                let d = Config()
                config.typingPause = d.typingPause; config.palmLimit = d.palmLimit; config.holdDelay = d.holdDelay
            }
        } header: { Text("Palm rejection") } footer: {
            Text("Rest your palm on the pad the way you do when typing: if Last touch shows Palm, it's ignored. Lower the limit if palms still get through; raise it if your fingers get ignored. Touches also stop counting the moment you press a key, and a longer Press and hold delay keeps a resting palm from holding a corner.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var readout: some View {
        if let finger = live.finger, finger > 0 {
            let size = live.size ?? 0
            let palm = size > finger * config.palmLimit
            HStack(spacing: 6) {
                if live.size != nil {
                    Text(String(format: "%.1f× your finger", size / finger)).monospacedDigit()
                    Text(palm ? "Palm" : "Finger")
                        .font(.caption.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(palm ? Color.red.opacity(0.2) : Color.green.opacity(0.2)))
                        .foregroundStyle(palm ? .red : .green)
                } else {
                    Text("Touch the trackpad").foregroundStyle(.secondary)
                }
            }
        } else {
            Text("Learning your finger size: slide the volume a few times").foregroundStyle(.secondary)
        }
    }
}

/// A lower palm limit, when your recent finger touches leave room for one.
private struct PalmSuggestion: View {
    @ObservedObject var activity: Activity
    @Binding var config: Config
    var body: some View {
        if let s = activity.suggestedPalmLimit(current: config.palmLimit) {
            LabeledContent {
                Button("Use \(String(format: "%.1f×", s.limit))") { config.palmLimit = s.limit }
            } label: {
                Text("Suggested limit: \(String(format: "%.1f×", s.limit))")
                Text("Your recent finger touches measured up to \(String(format: "%.1f×", s.fingers)), so a lower limit still lets them through and catches more palms.")
            }
        }
    }
}

/// How often each gesture has run, and the ones set up but never used.
private struct UsageSection: View {
    @ObservedObject var activity: Activity
    let config: Config
    @State private var showAll = false

    var body: some View {
        let used = activity.usage.sorted { $0.value > $1.value }
        let unused = config.gestureNames.filter { activity.usage[$0] == nil }
        Section {
            if used.isEmpty { Text("Nothing yet.").foregroundStyle(.secondary) }
            ForEach(Array((showAll ? used : Array(used.prefix(6))).enumerated()), id: \.offset) { _, u in
                LabeledContent(u.key) { Text("\(u.value)×").monospacedDigit().foregroundStyle(.secondary) }
            }
            if used.count > 6 { Button(showAll ? "Show Fewer" : "Show All \(used.count)") { showAll.toggle() }.buttonStyle(.link) }
            if !unused.isEmpty {
                LabeledContent("Set up, not used yet") {
                    Text(unused.joined(separator: "\n")).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                }
            }
            HStack {
                Spacer()
                Button("Clear Touch Map") { activity.clearMap() }.disabled(activity.points.isEmpty)
                Button("Reset Counts") { activity.clearUsage() }.disabled(activity.usage.isEmpty)
            }
        } header: { Text("Usage") } footer: {
            Text("Counted on this Mac since you installed 0.15. Gestures you never use are good candidates to change; the touch map (Gestures tab) shows where your touches land.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Show the overlay, where, and how see-through.
private struct OverlaySection: View {
    @ObservedObject var overlay: Overlay
    var body: some View {
        Section {
            Toggle("Show the overlay", isOn: $overlay.shown)
            if overlay.shown {
                Picker("Place it", selection: $overlay.placement) {
                    ForEach(Overlay.Placement.allCases) { Text($0.label).tag($0) }
                }
                LabeledContent("Opacity") {
                    HStack {
                        Slider(value: $overlay.opacity, in: 0.3...1)
                        Text("\(Int(overlay.opacity * 100))%").monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
                Toggle("Show recent gestures", isOn: $overlay.showRecent)
            }
        } header: { Text("Overlay") } footer: {
            Text("A glass window with your zones, your finger on the pad, and what last ran, so Settings don't need to stay open. Drag it to move it, drag an edge to resize it; right-click it for options. Also in the menu bar menu. On the desktop, it sits behind your windows like a desktop widget: move windows aside (or show the desktop) to see it.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// The last gestures EdgePad ran, and touches it ignored as palms or typing.
private struct RecentSection: View {
    @ObservedObject var activity: Activity
    @AppStorage("recentShowIgnored") private var showIgnored = true

    var body: some View {
        let entries = activity.entries.filter { showIgnored || !$0.ignored }
        Section {
            if entries.isEmpty {
                Text("Nothing yet. Gestures show here as you make them.").foregroundStyle(.secondary)
            }
            ForEach(entries) { e in
                HStack(spacing: 8) {
                    Image(systemName: e.ignored ? "hand.raised.slash" : "checkmark.circle.fill")
                        .foregroundStyle(e.ignored ? Color.orange : .green)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(e.zone) · \(e.gesture)").font(.callout)
                        Text(e.what).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    if let r = e.ratio {
                        Text(String(format: "%.1f×", r)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            .help("Touch size compared with your finger")
                    }
                    Text(e.time, format: .dateTime.hour().minute().second()).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            HStack {
                Toggle("Show ignored touches", isOn: $showIgnored)
                Spacer()
                Button("Clear") { activity.clear() }.disabled(activity.entries.isEmpty)
            }
        } header: { Text("Recent gestures") } footer: {
            Text("If something goes off by itself, it's listed here with the zone and how big the touch was. An ignored touch at a size near the palm limit means the limit is about right; a palm that ran something means it could go lower.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// The easter egg: tunes on the trackpad, with carols at Christmas.
private struct MusicSection: View {
    @State private var playing = false
    @State private var tune = Tune.available[0]
    @AppStorage("tuneAloud") private var aloud = true

    var body: some View {
        Section {
            LabeledContent {
                HStack {
                    if Tune.available.count > 1 {
                        Picker("", selection: $tune) { ForEach(Tune.available) { Text($0.title).tag($0) } }
                            .labelsHidden().fixedSize()
                            .onChange(of: tune) { if playing { play() } }
                    }
                    Button(playing ? "Stop" : "Play") { playing ? Haptics.stopTune() : play() }
                }
            } label: {
                Label("Play Music", systemImage: playing ? "music.note.list" : "music.note")
                    .symbolEffect(.pulse, isActive: playing)
            }
            if tune.hasMelody { Toggle("Play the melody out loud too", isOn: $aloud) }
        } footer: {
            Text(tune.hasMelody
                 ? "\(tune.title) on the trackpad's motor, at full strength while it plays. The motor can't play notes, so the pad taps the rhythm and the speakers carry the tune. Rest a finger on the pad to feel it."
                 : "A 15-second spy theme on the trackpad's motor, at full strength while it plays. Rest a finger on the pad to feel it.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Starts the chosen tune from the beginning, stopping whatever is playing first.
    private func play() {
        Haptics.playTune(tune, aloud: aloud) { playing = false }
        playing = true
    }
}

/// Settings to and from a file.
enum SettingsFile {
    static func export(_ config: Config) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "EdgePad Settings.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do { try enc.encode(config).write(to: url, options: .atomic) }
        catch { alert("Couldn't export the settings", "\(error.localizedDescription)") }
    }

    /// Reads a settings file; plugins it uses that come with EdgePad are installed too.
    static func importConfig() -> Config? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            let c = try JSONDecoder().decode(Config.self, from: Data(contentsOf: url))
            let used = Config.slots.map { c[keyPath: $0.path] } + c.profiles.flatMap { $0.actions.values }
            let ids = Set(used.compactMap { a in a.type == .plugin ? a.value?.split(separator: "/").first.map(String.init) : nil })
            var missing: [String] = []
            for id in ids where !Plugins.modules.contains(where: { $0.id == id }) && !Plugins.isInstalled(id) {
                Catalog.installBundled(id)
                if !Plugins.isInstalled(id) { missing.append(id) }
            }
            if !missing.isEmpty {
                alert("Some plugins aren't installed", "These settings use plugins this Mac doesn't have: \(missing.joined(separator: ", ")). Gestures that use them do nothing until you add them.")
            }
            return c
        } catch {
            alert("Couldn't import the settings", "That file isn't an EdgePad settings file (\(error.localizedDescription)).")
            return nil
        }
    }

    private static func alert(_ title: String, _ text: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = text; a.runModal()
    }
}
