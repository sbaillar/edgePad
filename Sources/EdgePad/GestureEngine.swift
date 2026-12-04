import AppKit

/// Turns trackpad frames into edge gestures. A gesture only starts when a single finger
/// lands inside an edge strip; a second finger, a sideways move on a side edge, or a
/// physical click hands the touch back to macOS untouched.
final class GestureEngine {
    enum Zone: Equatable { case left, right, bottom, corner(String) }

    private struct Track {
        let device: UInt
        let id: Int32
        let zone: Zone
        let startX: Double, startY: Double, startTime: Double
        var lastX: Double, lastY: Double
        var stepY: Double = 0          // y (mm) at the last emitted step
        var maxMove: Double = 0
        var committed = false          // slide/swipe running: pointer frozen, clicks swallowed
        var fired = false              // media swipe already skipped a track
        var clicked = false            // a click arrived during the touch: never a tap
    }

    private let lock = NSLock()
    private var cfg = Config()
    private var track: Track?
    private var savedCursor: CGPoint?
    private var previousIDs: [UInt: Set<Int32>] = [:]
    private var lastTap: (corner: String, time: Double)?
    private var tapToken = 0                // invalidates a pending single tap
    private var swallowUntil: CFAbsoluteTime = 0
    private var swallowingUp = false

    // Tunables, in millimetres and seconds.
    private let commitMM = 2.0, abandonMM = 3.0, stepMM = 4.0
    private let swipeMM = 12.0, tapMM = 3.0, tapTime = 0.3, doubleTapGap = 0.4

    var config: Config {
        get { lock.lock(); defer { lock.unlock() }; return cfg }
        set {
            lock.lock(); cfg = newValue; if !newValue.enabled { endTrack() }; lock.unlock()
            Haptics.enabled = newValue.haptics
        }
    }

    // MARK: touch frames (MultitouchSupport thread)

    func handle(_ f: TouchFrame) {
        lock.lock(); defer { lock.unlock() }
        let prev = previousIDs[f.device] ?? []
        previousIDs[f.device] = Set(f.contacts.map(\.id))
        publishLive(f)
        guard cfg.enabled else { return }

        guard var t = track else {
            // Start only on a brand-new single contact: not one that slid in, and not the
            // finger left behind when one of two lifts.
            guard f.contacts.count == 1, let c = f.contacts.first, !prev.contains(c.id),
                  modifierHeld(), let zone = zone(nx: c.nx, ny: c.ny, aspect: f.widthMM / f.heightMM) else { return }
            track = Track(device: f.device, id: c.id, zone: zone, startX: c.x, startY: c.y,
                          startTime: f.time, lastX: c.x, lastY: c.y)
            savedCursor = CGEvent(source: nil)?.location
            return
        }
        guard t.device == f.device else { return }             // the pad touched first is in charge
        if f.contacts.count > 1 { endTrack(); return }           // multi-finger: leave it to macOS
        guard let c = f.contacts.first(where: { $0.id == t.id }) else { lift(t, at: f.time); return }

        t.lastX = c.x; t.lastY = c.y
        let dx = c.x - t.startX, dy = c.y - t.startY
        t.maxMove = max(t.maxMove, hypot(dx, dy))

        switch t.zone {
        case .left, .right:
            if !t.committed {
                if t.maxMove > abandonMM && abs(dx) > abs(dy) { endTrack(); return }   // pointer move
                if abs(dy) >= commitMM { commit(&t); t.stepY = c.y }
            }
            if t.committed { steps(&t, y: c.y) }
        case .bottom:
            if !t.committed {
                if abs(dy) > 6 && abs(dy) > abs(dx) { endTrack(); return }             // pointer move up
                if abs(dx) > abandonMM && abs(dx) > abs(dy) { commit(&t) }
            }
            if t.committed && !t.fired && abs(dx) >= swipeMM {
                t.fired = true
                let action = dx > 0 ? cfg.swipeRight : cfg.swipeLeft
                if action.type != .none { main { Actions.run(action); Haptics.tick() } }
            }
        case .corner:
            if t.maxMove > tapMM * 1.5 { endTrack(); return }
        }
        track = t
    }

    /// Which zone a touch at normalized (nx, ny) starts in. Corners are square on the pad,
    /// so their height fraction scales with the pad's aspect ratio (width / height).
    static func zone(_ cfg: Config, nx: Double, ny: Double, aspect: Double) -> Zone? {
        let cw = cfg.cornerSize, ch = cfg.cornerSize * aspect
        if ny > 1 - ch {
            if nx < cw, cfg.topLeft.type != .none || cfg.topLeftTap.type != .none { return .corner("topLeft") }
            if nx > 1 - cw, cfg.topRight.type != .none || cfg.topRightTap.type != .none { return .corner("topRight") }
        }
        if cfg.mediaStrip && ny < cfg.bottomHeight { return .bottom }
        if cfg.bottomQuarterOnly && ny > 0.25 { return nil }
        if nx < cfg.leftWidth, cfg.leftEdge.kind != .none { return .left }
        if nx > 1 - cfg.rightWidth, cfg.rightEdge.kind != .none { return .right }
        return nil
    }

    private func zone(nx: Double, ny: Double, aspect: Double) -> Zone? {
        GestureEngine.zone(cfg, nx: nx, ny: ny, aspect: aspect)
    }

    // MARK: live touch for the settings diagram

    /// Called on the main thread with the first contact (normalized) or nil, ~30 times a second.
    private var _onLiveTouch: ((CGPoint?, Double) -> Void)?
    var onLiveTouch: ((CGPoint?, Double) -> Void)? {
        get { _onLiveTouch }                                  // read with the lock held (handle)
        set { lock.lock(); _onLiveTouch = newValue; lock.unlock() }
    }
    private var lastLive: Double = 0
    private var liveWasEmpty = true

    private func publishLive(_ f: TouchFrame) {
        guard let cb = _onLiveTouch else { return }
        let c = f.contacts.first
        if c == nil && liveWasEmpty { return }
        if c != nil && f.time - lastLive < 1.0 / 30 { return }
        lastLive = f.time
        liveWasEmpty = c == nil
        let point = c.map { CGPoint(x: $0.nx, y: $0.ny) }
        let aspect = f.widthMM / f.heightMM
        DispatchQueue.main.async { cb(point, aspect) }
    }

    private func steps(_ t: inout Track, y: Double) {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        let fine = flags.contains(.maskShift) && flags.contains(.maskAlternate)
        let size = (fine ? stepMM / 2 : stepMM) / cfg.sensitivity
        let control = t.zone == .right ? cfg.rightEdge : cfg.leftEdge
        while abs(y - t.stepY) >= size {
            let up = y > t.stepY
            t.stepY += up ? size : -size
            main { Controls.step(control, up: up, fine: fine); Haptics.tick() }
        }
    }

    private func lift(_ t: Track, at time: Double) {
        let isTap = !t.clicked && !t.committed && time - t.startTime < tapTime && t.maxMove < tapMM
        switch t.zone {
        case .bottom where isTap && cfg.tap.type != .none:
            let action = cfg.tap
            main { Actions.run(action); Haptics.tick() }
            swallowUntil = CFAbsoluteTimeGetCurrent() + 0.3
        case .corner(let name) where !isTap:
            NSLog("EdgePad: %@ touch not a tap (clicked=%d, %.2fs, moved %.1fmm)", name, t.clicked ? 1 : 0, time - t.startTime, t.maxMove)
        case .corner(let name) where isTap:
            let double = name == "topLeft" ? cfg.topLeft : cfg.topRight
            let single = name == "topLeft" ? cfg.topLeftTap : cfg.topRightTap
            tapToken += 1
            if let last = lastTap, last.corner == name, time - last.time < doubleTapGap {
                lastTap = nil                                       // second tap: the pending single is cancelled
                NSLog("EdgePad: %@ double-tap -> %@", name, double.type.rawValue)
                main { Haptics.tick(); Actions.run(double) }
            } else if double.type == .none {
                NSLog("EdgePad: %@ tap -> %@", name, single.type.rawValue)   // no double-tap: no need to wait
                main { Haptics.tick(); Actions.run(single) }
            } else {
                lastTap = (name, time)
                if single.type != .none {                           // wait to see if a second tap comes
                    let token = tapToken
                    DispatchQueue.global().asyncAfter(deadline: .now() + doubleTapGap) { [weak self] in
                        guard let self else { return }
                        self.lock.lock()
                        let still = self.tapToken == token
                        if still { self.lastTap = nil }
                        self.lock.unlock()
                        guard still else { return }
                        NSLog("EdgePad: %@ tap -> %@", name, single.type.rawValue)
                        DispatchQueue.main.async { Haptics.tick(); Actions.run(single) }
                    }
                }
            }
            swallowUntil = CFAbsoluteTimeGetCurrent() + 0.3      // eat the tap-to-click
        default:
            break
        }
        endTrack()
    }

    private func commit(_ t: inout Track) {
        t.committed = true
        CGAssociateMouseAndMouseCursorPosition(0)                  // pointer stays put
    }

    private func endTrack() {
        if let t = track, t.committed {
            CGAssociateMouseAndMouseCursorPosition(1)
            if let p = savedCursor { CGWarpMouseCursorPosition(p) }  // undo the pre-commit drift
        }
        track = nil
        savedCursor = nil
    }

    private func modifierHeld() -> Bool {
        guard let m = cfg.requireModifier?.lowercased() else { return true }
        let flags = CGEventSource.flagsState(.combinedSessionState)
        switch m {
        case "fn": return flags.contains(.maskSecondaryFn)
        case "ctrl", "control": return flags.contains(.maskControl)
        case "option", "opt", "alt": return flags.contains(.maskAlternate)
        case "cmd", "command": return flags.contains(.maskCommand)
        case "shift": return flags.contains(.maskShift)
        default: return true
        }
    }

    private func main(_ work: @escaping () -> Void) {
        DispatchQueue.main.async {
            work()
        }
    }

    // MARK: mouse events (event tap, main thread)

    /// true = drop the event. Swallows clicks and drags during a slide, and the
    /// tap-to-click that follows a corner or play/pause tap.
    func shouldSwallow(_ type: CGEventType) -> Bool {
        lock.lock(); defer { lock.unlock() }
        switch type {
        case .leftMouseDown, .rightMouseDown:
            if var t = track {
                if t.committed { swallowingUp = true; return true }
                t.clicked = true                                    // a real click: not a tap
                track = t
                return false
            }
            if CFAbsoluteTimeGetCurrent() < swallowUntil { swallowingUp = true; return true }
            return false
        case .leftMouseUp, .rightMouseUp:
            if swallowingUp { swallowingUp = false; return true }
            return false
        case .leftMouseDragged, .rightMouseDragged:
            return track?.committed == true
        default:
            return false
        }
    }
}

enum Haptics {
    static var enabled = true
    static func tick() {
        guard enabled else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}
