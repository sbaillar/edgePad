import AppKit
import SwiftUI

/// A small glass window with the trackpad's zones, your finger on it, and what last ran.
/// It can float above windows or sit on the desktop like a widget; drag to move, drag an edge
/// to resize. Its frame is remembered.
final class Overlay: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = Overlay()

    enum Placement: String, CaseIterable, Identifiable {
        case desktop, floating
        var id: String { rawValue }
        var label: String { self == .desktop ? "On the desktop, behind windows" : "Above other windows" }
    }

    @Published var shown = UserDefaults.standard.bool(forKey: "overlayShown") {
        didSet { UserDefaults.standard.set(shown, forKey: "overlayShown"); update(); onShownChange?(shown) }
    }
    @Published var placement = Placement(rawValue: UserDefaults.standard.string(forKey: "overlayPlacement") ?? "") ?? .floating {
        didSet { UserDefaults.standard.set(placement.rawValue, forKey: "overlayPlacement"); applyLevel() }
    }
    @Published var opacity = UserDefaults.standard.object(forKey: "overlayOpacity") as? Double ?? 1 {
        didSet { UserDefaults.standard.set(opacity, forKey: "overlayOpacity"); panel?.alphaValue = opacity }
    }
    @Published var showRecent = UserDefaults.standard.object(forKey: "overlayRecent") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showRecent, forKey: "overlayRecent") }
    }

    /// The App feeds live touches while the overlay is shown.
    var onShownChange: ((Bool) -> Void)?
    var openSettings: (() -> Void)?
    private var panel: NSPanel?
    private weak var model: SettingsModel?

    func attach(_ model: SettingsModel) {
        self.model = model
        update()
    }

    private func update() {
        guard let model else { return }
        if shown {
            let p = panel ?? make(model)
            applyLevel()
            p.alphaValue = opacity
            if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(p.frame) }) { place(p) }
            p.orderFrontRegardless()
        } else {
            panel?.orderOut(nil)
        }
    }

    private func make(_ model: SettingsModel) -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 260),
                        styleMask: [.titled, .resizable, .fullSizeContentView, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        [.closeButton, .miniaturizeButton, .zoomButton].forEach { p.standardWindowButton($0)?.isHidden = true }
        p.isMovableByWindowBackground = true
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.minSize = NSSize(width: 200, height: 150)
        p.delegate = self

        let glass = NSVisualEffectView()
        glass.material = .hudWindow
        glass.blendingMode = .behindWindow
        glass.state = .active
        let host = NSHostingView(rootView: OverlayView(model: model, live: model.live, activity: .shared, overlay: self))
        host.translatesAutoresizingMaskIntoConstraints = false
        host.safeAreaRegions = []                                       // no gap for the hidden title bar
        glass.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: glass.leadingAnchor), host.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
            host.topAnchor.constraint(equalTo: glass.topAnchor), host.bottomAnchor.constraint(equalTo: glass.bottomAnchor),
        ])
        p.contentView = glass

        if !p.setFrameUsingName("EdgePadOverlay") { place(p) }
        p.setFrameAutosaveName("EdgePadOverlay")
        panel = p
        return p
    }

    /// Bottom centre of the screen the pointer is on, where it's easy to find.
    private func place(_ p: NSPanel) {
        let mouse = NSEvent.mouseLocation
        guard let s = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame else { return }
        p.setFrameOrigin(NSPoint(x: s.midX - p.frame.width / 2, y: s.minY + 40))
    }

    /// Desktop: just above the desktop icons, under every window, on every Space, like a
    /// widget. Floating: above normal windows.
    private func applyLevel() {
        guard let p = panel else { return }
        switch placement {
        case .desktop:
            p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        case .floating:
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        }
        if shown { p.orderFrontRegardless() }
    }
}

private struct OverlayView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var live: LiveTouch
    @ObservedObject var activity: Activity
    @ObservedObject var overlay: Overlay

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "rectangle.and.hand.point.up.left").foregroundStyle(.secondary)
                Text("EdgePad").font(.caption.weight(.semibold))
                Spacer()
                if !model.effective.enabled {
                    Text("Paused").font(.caption2.bold()).foregroundStyle(.orange)
                }
                if let finger = live.finger, finger > 0, let size = live.size {
                    let palm = size > finger * model.config.palmLimit
                    Text(palm ? "Palm" : "Finger")
                        .font(.caption2.bold()).padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill((palm ? Color.red : .green).opacity(0.25)))
                        .foregroundStyle(palm ? .red : .green)
                }
            }
            TrackpadDiagram(config: model.effective, touch: live.touch, aspect: live.aspect) { p in
                // Clicking a zone opens its settings.
                UserDefaults.standard.set("gestures", forKey: "settingsTab")
                UserDefaults.standard.set(GesturesTab.area(at: p, model.effective, aspect: live.aspect), forKey: "gesturesArea")
                overlay.openSettings?()
            }
            .help("Click a zone to change it")
            if overlay.showRecent {
                let recent = Array(activity.entries.prefix(3))
                VStack(alignment: .leading, spacing: 2) {
                    if recent.isEmpty {
                        Text("Gestures you make show here").foregroundStyle(.secondary)
                    }
                    ForEach(recent) { e in
                        HStack(spacing: 4) {
                            Image(systemName: e.ignored ? "hand.raised.slash" : "checkmark.circle.fill")
                                .foregroundStyle(e.ignored ? Color.orange : .green)
                            Text("\(e.zone) · \(e.gesture): \(e.what)").lineLimit(1).truncationMode(.tail)
                            Spacer(minLength: 4)
                            Text(e.time, style: .relative).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                .font(.system(size: 10))
            }
        }
        .padding(12)
        .contextMenu {
            Picker("Show", selection: $overlay.placement) {
                ForEach(Overlay.Placement.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Recent Gestures", isOn: $overlay.showRecent)
            Divider()
            Button("Settings…") { overlay.openSettings?() }
            Button("Hide Overlay") { overlay.shown = false }
        }
    }
}
