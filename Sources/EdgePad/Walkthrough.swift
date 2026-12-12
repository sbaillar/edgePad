import AppKit
import SwiftUI

/// `edgepad://` links, for Shortcuts, Raycast, scripts (`open edgepad://pause`).
enum LinkCommand: Equatable {
    case pause, resume, toggle
    case overlay(Bool?)                 // show, hide, or toggle (nil)
    case settings(String?)              // a tab ("gestures", "apps", "plugins", "feel", "general") or a
                                        // Gestures page ("edges", "bottom", "top", "corners", "fingers")
    case walkthrough
    case play(Tune)

    static let gesturePages = ["edges", "bottom", "top", "corners", "fingers"]

    /// edgepad://pause · resume · toggle · overlay[/show|/hide] · settings[/tab] · walkthrough ·
    /// play[/spy|/jingleBells|/silentNight]
    init?(_ url: URL) {
        guard url.scheme?.lowercased() == "edgepad", let host = url.host?.lowercased() else { return nil }
        let arg = url.pathComponents.dropFirst().first
        switch host {
        case "pause": self = .pause
        case "resume": self = .resume
        case "toggle": self = .toggle
        case "overlay": self = .overlay(arg == "show" ? true : arg == "hide" ? false : nil)
        case "settings": self = .settings(arg?.lowercased())
        case "walkthrough", "tour": self = .walkthrough
        case "play":
            guard let t = arg.flatMap({ a in Tune.allCases.first { $0.rawValue.lowercased() == a.lowercased() } }) ?? Tune.available.first
            else { return nil }
            self = .play(t)
        default: return nil
        }
    }
}

/// A first look: try each zone that does something, ticked off as you go, with the live
/// finger on the trackpad picture. Shown once Accessibility is granted, and from the menu.
final class Walkthrough: NSObject, NSWindowDelegate {
    static let shared = Walkthrough()
    private var window: NSWindow?
    var isOpen: Bool { window?.isVisible ?? false }
    /// Called when it opens or closes, so the live finger feed can follow.
    var onChange: (() -> Void)?

    func show(_ model: SettingsModel) {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: WalkthroughView(model: model, activity: .shared,
                                                                                                 steps: Self.steps(model.config),
                                                                                                 close: { [weak self] in self?.window?.close() })))
            w.title = "Try EdgePad"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        UserDefaults.standard.set(true, forKey: "walkthroughShown")
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        onChange?()
    }

    func windowWillClose(_ notification: Notification) { DispatchQueue.main.async { self.window = nil; self.onChange?() } }

    struct Step: Identifiable {
        let id = UUID()
        let text: String
        let zone: String          // Activity zone title that ticks it off
    }

    /// One step per zone that does something with these settings.
    static func steps(_ c: Config) -> [Step] {
        var out: [Step] = []
        for left in [false, true] where c.edgeUsed(left: left) {
            let edge = left ? c.leftEdge : c.rightEdge
            let side = left ? "left" : "right"
            out.append(Step(text: edge.kind != .none ? "Slide one finger up and down the \(side) edge: \(edge.short)"
                                                     : "Flick up or down along the \(side) edge", zone: left ? "Left edge" : "Right edge"))
        }
        if c.mediaStrip {
            out.append(Step(text: "Swipe along the bottom strip, or tap it", zone: "Bottom strip"))
        } else if let app = c.profilesUsing(Config.bottomStripKeys).first {
            out.append(Step(text: "In \(app), swipe along the bottom strip", zone: "Bottom strip"))
        }
        if c.topStrip { out.append(Step(text: "Swipe along the top strip, or tap it", zone: "Top strip")) }
        for name in Config.corners where c.cornerUsed(name) {
            let p = Config.cornerPaths(name)
            let (verb, a) = [("Tap", c[keyPath: p.tap]), ("Double-tap", c[keyPath: p.double]), ("Press and hold", c[keyPath: p.hold]),
                             ("Drag in from", c[keyPath: p.drag])].first { $0.1.type != .none }!
            out.append(Step(text: "\(verb) the \(Config.cornerTitle(name).lowercased()): \(a.summary)", zone: Config.cornerTitle(name)))
        }
        if c.threeFingerTap.type != .none { out.append(Step(text: "Tap with three fingers anywhere: \(c.threeFingerTap.summary)", zone: "3 fingers")) }
        if c.fourFingerTap.type != .none { out.append(Step(text: "Tap with four fingers anywhere: \(c.fourFingerTap.summary)", zone: "4 fingers")) }
        return out
    }
}

private struct WalkthroughView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var activity: Activity
    let steps: [Walkthrough.Step]
    let close: () -> Void
    @State private var opened = Date()

    private func done(_ s: Walkthrough.Step) -> Bool {
        activity.entries.contains { !$0.ignored && $0.zone == s.zone && $0.time >= opened }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Try each gesture on your trackpad. Use one finger, and start inside the zone.")
                .foregroundStyle(.secondary)
            WalkthroughDiagram(config: model.effective, live: model.live)
                .frame(height: 200)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(steps) { s in
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: done(s) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(done(s) ? Color.green : .secondary)
                            .contentTransition(.symbolEffect(.replace))
                        Text(s.text)
                    }
                }
                if steps.isEmpty { Text("Nothing is set up yet: open Settings to give the zones something to do.").foregroundStyle(.secondary) }
            }
            .animation(.default, value: activity.entries.count)
            HStack {
                Text("Something not reacting? Lift your finger and try again, a little further in from the edge.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(steps.allSatisfy(done) ? "Done" : "Skip") { close() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
        .onAppear { model.liveViewer(true) }
        .onDisappear { model.liveViewer(false) }
    }
}

private struct WalkthroughDiagram: View {
    let config: Config
    @ObservedObject var live: LiveTouch
    var body: some View { TrackpadDiagram(config: config, touch: live.touch, aspect: live.aspect) }
}
