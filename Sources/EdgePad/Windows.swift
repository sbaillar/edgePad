import AppKit

/// Moves and sizes the front window through Accessibility (which EdgePad already has), so
/// it works on every macOS EdgePad supports, not only where the system tiling shortcuts exist.
enum WindowMover {
    enum Place { case left, right, top, bottom, fill, center, nextDisplay }

    static func move(_ place: Place) throws {
        guard let app = NSWorkspace.shared.frontmostApplication else { throw PluginError("No app in front") }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(ax, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let v = value, CFGetTypeID(v) == AXUIElementGetTypeID() else { throw PluginError("No window in front") }
        let win = v as! AXUIElement
        guard let frame = frame(win) else { throw PluginError("Can't read the window") }

        // Accessibility uses top-left origin coordinates on the primary display; NSScreen uses bottom-left.
        let primaryH = NSScreen.screens.first?.frame.height ?? 0
        func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: primaryH - r.maxY, width: r.width, height: r.height) }
        let screens = NSScreen.screens
        let current = screens.max { flip($0.frame).intersection(frame).area < flip($1.frame).intersection(frame).area } ?? NSScreen.main!
        var area = flip(current.visibleFrame)

        var target: CGRect
        switch place {
        case .left: target = CGRect(x: area.minX, y: area.minY, width: area.width / 2, height: area.height)
        case .right: target = CGRect(x: area.midX, y: area.minY, width: area.width / 2, height: area.height)
        case .top: target = CGRect(x: area.minX, y: area.minY, width: area.width, height: area.height / 2)
        case .bottom: target = CGRect(x: area.minX, y: area.midY, width: area.width, height: area.height / 2)
        case .fill: target = area
        case .center:
            let w = min(frame.width, area.width), h = min(frame.height, area.height)
            target = CGRect(x: area.midX - w / 2, y: area.midY - h / 2, width: w, height: h)
        case .nextDisplay:
            guard screens.count > 1, let i = screens.firstIndex(of: current) else { throw PluginError("Only one display") }
            let from = area
            area = flip(screens[(i + 1) % screens.count].visibleFrame)
            // Same place and size relative to the display, shrunk if the new one is smaller.
            let w = min(frame.width, area.width), h = min(frame.height, area.height)
            let rx = (frame.minX - from.minX) / max(from.width - frame.width, 1), ry = (frame.minY - from.minY) / max(from.height - frame.height, 1)
            target = CGRect(x: area.minX + max(0, min(rx, 1)) * (area.width - w), y: area.minY + max(0, min(ry, 1)) * (area.height - h), width: w, height: h)
        }
        set(win, target)
    }

    private static func frame(_ w: AXUIElement) -> CGRect? {
        var p: CFTypeRef?, s: CFTypeRef?
        guard AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &p) == .success,
              AXUIElementCopyAttributeValue(w, kAXSizeAttribute as CFString, &s) == .success else { return nil }
        var pt = CGPoint.zero, sz = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &pt)
        AXValueGetValue(s as! AXValue, .cgSize, &sz)
        return CGRect(origin: pt, size: sz)
    }

    /// Size, move, size again: a window too big for the new spot can't move there first.
    private static func set(_ w: AXUIElement, _ r: CGRect) {
        var pt = r.origin, sz = r.size
        let pos = AXValueCreate(.cgPoint, &pt)!, size = AXValueCreate(.cgSize, &sz)!
        AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, size)
        AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, pos)
        AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, size)
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
