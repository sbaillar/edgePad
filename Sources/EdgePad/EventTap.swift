import AppKit

/// Session event tap that lets the gesture engine drop stray clicks and drags.
final class EventTap {
    private var port: CFMachPort?
    static weak var engine: GestureEngine?

    func start() -> Bool {
        let types: [CGEventType] = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                                    .leftMouseDragged, .rightMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: tapCallback, userInfo: nil) else { return false }
        self.port = port
        let src = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: port, enable: false)       // the engine turns it on during gestures
        EventTap.current = port
        EventTap.engine?.setTapEnabled = { on in CGEvent.tapEnable(tap: port, enable: on) }
        return true
    }

    fileprivate static var current: CFMachPort?
}

private func tapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                         userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let p = EventTap.current, EventTap.engine?.tapWanted == true { CGEvent.tapEnable(tap: p, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    if EventTap.engine?.shouldSwallow(type) == true { return nil }
    return Unmanaged.passUnretained(event)
}
