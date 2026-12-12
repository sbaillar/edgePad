import AppKit
import os

/// Why edge touches start, end or are ignored: `log stream --predicate 'subsystem == "casa.baillargeon.edgepad"'`.
private let diag = Logger(subsystem: "casa.baillargeon.edgepad", category: "gesture")

/// Turns trackpad frames into edge gestures. A gesture only starts when a single finger
/// lands inside an edge strip while the trackpad is otherwise idle: not during a drag (a
/// button held), and not within a moment of other use (pointing, scrolling, dragging),
/// so re-placing a finger mid-scroll or mid-drag never lands on an edge action. A second
/// finger, a sideways move on a side edge, or a physical click (before the slide has
/// started) hands the touch back to macOS untouched.
final class GestureEngine {
    enum Zone: Equatable { case left, right, bottom, top, corner(String) }

    private struct Track {
        let device: UInt
        let id: Int32
        let zone: Zone
        let startX: Double, startY: Double, startTime: Double
        let at: CGPoint                // where it landed, 0…1 (y up), for the touch map
        var lastX: Double, lastY: Double
        var stepY: Double = 0          // y (mm) at the last emitted step
        var stepX: Double = 0          // x (mm) at the last step of a strip slide
        var maxMove: Double = 0
        var committed = false          // slide/swipe running: pointer frozen, clicks swallowed
        var fired = false              // media swipe already skipped a track
        var lastTime: Double           // time of the last frame from its pad
        var size: Double               // largest contact size (ellipse major axis) so far: a palm spreads as it lands
        var held: Action?              // press-and-hold fired: this runs its release on lift
    }

    private let lock = NSLock()
    private var cfg = Config()
    private var track: Track?
    private var savedCursor: CGPoint?
    private var previousIDs: [UInt: Set<Int32>] = [:]
    private var lastTap: (corner: String, time: Double)?
    private var tapToken = 0                // invalidates a pending corner single tap
    private var multiToken = 0              // same, for multi-finger taps
    /// A touch with several fingers, from the first finger down to the last one up.
    private struct Multi { var device: UInt; var start: Double; var last: Double; var fingers = 0; var origin: [Int32: (Double, Double)] = [:]; var maxMove = 0.0 }
    private var multi: Multi?
    private var lastMultiTap: (fingers: Int, time: Double)?
    private var swallowUntil: CFAbsoluteTime = 0
    private var swallowingUp = false
    /// A frame older than this from a pad that was mid-gesture means it went away (sleep,
    /// disconnect) without a lift; the gesture is dropped.
    private let staleAfter = 0.5
    /// Last frame, per pad, with fingers down that weren't an EdgePad gesture (pointing,
    /// scrolling, a drag). An edge touch within `quietAfter` of it is ordinary use going on.
    private var lastForeign: [UInt: Double] = [:]
    private let quietAfter = 0.4
    /// A slide or swipe commits only once the touch has been alone this long, so the first
    /// finger of a two-finger scroll can't change the volume before the second one lands.
    private let settleTime = 0.08
    /// Palms and resting thumbs: a touch that lands within `cfg.typingPause` of a key press, sees
    /// a key pressed while it's down, sits `restAfter` without starting a slide, or grows past
    /// `cfg.palmLimit` times your usual finger is ignored.
    private let restAfter = 0.8
    /// Running average size of deliberate touches (slides and swipes), kept across launches.
    private var fingerSize = UserDefaults.standard.double(forKey: "fingerSize")
    private var fingerSamples = UserDefaults.standard.integer(forKey: "fingerSamples")

    /// Turns the click-filtering event tap on and off: it only needs to see clicks while a
    /// gesture is under way or a tap-to-click is due to be dropped, so the rest of the time
    /// clicks go straight through without visiting EdgePad.
    var setTapEnabled: ((Bool) -> Void)?
    private var tapOn = false

    // Tunables, in millimetres and seconds.
    private let commitMM = 2.0, abandonMM = 3.0, stepMM = 4.0
    private let swipeMM = 12.0, tapMM = 3.0, tapTime = 0.3, doubleTapGap = 0.4
    /// A flick: along a side edge this far, lifted within `flickTime`. While an edge has a
    /// flick set, its slide waits `flickTime` before stepping, so a flick doesn't step too.
    private let flickMM = 8.0, flickTime = 0.22
    /// Dragging in from a corner: this far towards the middle.
    private let dragMM = 10.0

    var config: Config {
        get { lock.lock(); defer { lock.unlock() }; return cfg }
        set {
            lock.lock(); cfg = newValue; if !newValue.enabled { endTrack() }; lock.unlock()
            Haptics.steps = newValue.haptics; Haptics.media = newValue.hapticMedia; Haptics.actions = newValue.hapticActions
            Haptics.strength = newValue.hapticStrength; Haptics.sound = newValue.sound
            Plugins.installedModules = Set(newValue.installedModules)
        }
    }

    // MARK: touch frames (MultitouchSupport thread)

    /// Forget every touch in progress (trackpads restarted after wake or Rescan).
    func resetTouches() {
        lock.lock(); defer { lock.unlock() }
        endTrack()
        multi = nil
        previousIDs.removeAll()
        lastTap = nil
        lastMultiTap = nil
        lastForeign.removeAll()
    }

    func handle(_ f: TouchFrame) {
        lock.lock(); defer { lock.unlock() }
        let prev = previousIDs[f.device] ?? []
        previousIDs[f.device] = Set(f.contacts.map(\.id))
        publishLive(f)
        guard cfg.enabled else { return }
        multiFinger(f)

        guard var t = track else {
            // Start only on a brand-new single contact: not one that slid in, and not the
            // finger left behind when one of two lifts.
            guard f.contacts.count == 1, let c = f.contacts.first, !prev.contains(c.id),
                  f.time - (lastForeign[f.device] ?? -.infinity) > quietAfter,
                  let zone = zone(nx: c.nx, ny: c.ny, aspect: f.widthMM / f.heightMM),
                  !buttonDown(), !recentlyTyped(), !isPalm(c.size), modifierHeld() else {
                logIgnored(f, prev: prev)
                if !f.contacts.isEmpty { lastForeign[f.device] = f.time }   // the trackpad is in use
                return
            }
            diag.debug("start \(String(describing: zone), privacy: .public) size \(c.size, format: .fixed(precision: 1))")
            track = Track(device: f.device, id: c.id, zone: zone, startX: c.x, startY: c.y,
                          startTime: f.time, at: CGPoint(x: c.nx, y: c.ny), lastX: c.x, lastY: c.y, lastTime: f.time, size: c.size)
            savedCursor = CGEvent(source: nil)?.location
            updateTap()
            return
        }
        guard t.device == f.device else {                      // the pad touched first is in charge
            if f.time - t.lastTime > staleAfter { endTrack("its trackpad went quiet") }  // ...unless it went away mid-gesture
            return
        }
        t.lastTime = f.time
        if f.contacts.count > 1 {                                // multi-finger: leave it to macOS
            endTrack("second contact (\(f.contacts.count) on the pad)"); lastForeign[f.device] = f.time; return
        }
        guard let c = f.contacts.first(where: { $0.id == t.id }) else { lift(t, at: f.time); return }

        t.lastX = c.x; t.lastY = c.y
        t.size = max(t.size, c.size)
        if t.held == nil, isPalm(t.size) {                      // it spread: a palm settling, not a finger
            endTrack(String(format: "palm (size %.1f, finger ~%.1f)", t.size, fingerSize)); lastForeign[f.device] = f.time
            record(t, "Touch", "Ignored: palm", ignored: true); return
        }
        if t.held == nil,                                       // typing while it's down: a resting palm
           CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < f.time - t.startTime {
            endTrack("typing during the touch"); lastForeign[f.device] = f.time
            record(t, "Touch", "Ignored: typing", ignored: true); return
        }
        let dx = c.x - t.startX, dy = c.y - t.startY
        t.maxMove = max(t.maxMove, hypot(dx, dy))
        let settled = f.time - t.startTime >= settleTime
        if t.held != nil { track = t; return }                  // holding: nothing else until the lift
        if !t.committed, f.time - t.startTime >= cfg.holdDelay, t.maxMove < tapMM * 1.5,
           let hold = holdAction(t.zone), hold.type != .none {  // press and hold
            t.held = hold
            track = t
            let device = t.device
            NSLog("EdgePad: hold -> %@", hold.type.rawValue)
            record(t, "Hold", hold.summary)
            main { Haptics.action(hold, device); Actions.press(hold) }
            return
        }
        if !t.committed && f.time - t.startTime > max(restAfter, cfg.holdDelay + 0.05) {   // resting there, not sliding
            endTrack("rested without sliding"); lastForeign[f.device] = f.time; return
        }

        switch t.zone {
        case .left, .right:
            if !t.committed {
                if t.maxMove > abandonMM && abs(dx) > abs(dy) { endTrack("moved sideways"); return }   // pointer move
                if abs(dy) >= commitMM && settled { commit(&t); t.stepY = t.startY }
            }
            let waitForFlick = hasFlick(t.zone) && f.time - t.startTime < flickTime
            if t.committed && !waitForFlick { steps(&t, y: c.y) }
        case .bottom, .top:
            if !t.committed {
                if abs(dy) > 6 && abs(dy) > abs(dx) { endTrack("moved off the strip"); return }             // pointer move off the strip
                if abs(dx) > abandonMM && abs(dx) > abs(dy) && settled { commit(&t) }
            }
            let slide = t.zone == .top ? cfg.topSlide : cfg.bottomSlide
            if t.committed && slide.kind != .none {
                stepsX(&t, x: c.x, control: slide)              // stepping along the strip
            } else if t.committed && !t.fired && abs(dx) >= swipeMM {
                t.fired = true
                let top = t.zone == .top
                let action = dx > 0 ? (top ? cfg.topSwipeRight : cfg.swipeRight) : (top ? cfg.topSwipeLeft : cfg.swipeLeft)
                fire(action, t, dx > 0 ? "Swipe right" : "Swipe left")
            }
        case .corner(let name):
            let drag = cfg[keyPath: Config.cornerPaths(name).drag]
            // Towards the middle of the pad: right from a left corner, up from a bottom one.
            let inward = ((name.hasSuffix("Left") ? dx : -dx) + (name.hasPrefix("bottom") ? dy : -dy)) / 2.0.squareRoot()
            if drag.type != .none, t.maxMove > tapMM * 1.5, inward > 0, !t.fired {
                if !t.committed { commit(&t) }                    // pointer stays put while it drags
                if inward >= dragMM { t.fired = true; fire(drag, t, "Drag in") }
            } else if t.maxMove > tapMM * 1.5 && !t.committed {
                endTrack("corner touch moved"); return
            }
        }
        track = t
    }

    /// Which zone a touch at normalized (nx, ny) starts in. Corners are square on the pad,
    /// so their height fraction scales with the pad's aspect ratio (width / height).
    static func zone(_ cfg: Config, nx: Double, ny: Double, aspect: Double) -> Zone? {
        let cw = cfg.cornerSize, ch = cfg.cornerSize * aspect
        if ny > 1 - ch || ny < ch, nx < cw || nx > 1 - cw {
            let name = (ny > 1 - ch ? "top" : "bottom") + (nx < cw ? "Left" : "Right")
            if cfg.cornerUsed(name) { return .corner(name) }
        }
        if cfg.topStrip && ny > 1 - cfg.topHeight && abs(nx - 0.5) <= cfg.topWidth / 2 { return .top }
        if cfg.mediaStrip && ny < cfg.bottomHeight && abs(nx - 0.5) <= cfg.bottomWidth / 2 { return .bottom }
        if cfg.bottomQuarterOnly && ny > 0.25 { return nil }
        if nx < cfg.leftWidth, cfg.edgeUsed(left: true) { return .left }
        if nx > 1 - cfg.rightWidth, cfg.edgeUsed(left: false) { return .right }
        return nil
    }

    private func zone(nx: Double, ny: Double, aspect: Double) -> Zone? {
        GestureEngine.zone(cfg, nx: nx, ny: ny, aspect: aspect)
    }

    private func holdAction(_ z: Zone) -> Action? {
        switch z {
        case .bottom: cfg.bottomHold
        case .top: cfg.topHold
        case .corner(let name): cfg[keyPath: Config.cornerPaths(name).hold]
        case .left, .right: nil
        }
    }

    // MARK: live touch for the settings diagram

    /// Called on the main thread with the first contact (normalized) or nil, ~30 times a second.
    /// (position, pad aspect, contact size, learnt finger size)
    private var _onLiveTouch: ((CGPoint?, Double, Double?, Double?) -> Void)?
    var onLiveTouch: ((CGPoint?, Double, Double?, Double?) -> Void)? {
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
        let size = track.map { t in f.contacts.first { $0.id == t.id }.map { max(t.size, $0.size) } ?? t.size } ?? c?.size
        let finger = fingerSamples >= 3 ? fingerSize : nil
        DispatchQueue.main.async { cb(point, aspect, size, finger) }
    }

    private func steps(_ t: inout Track, y: Double) {
        guard abs(y - t.stepY) >= stepMM / 2 / cfg.sensitivity else { return }   // no step due: skip the flags read
        let flags = CGEventSource.flagsState(.combinedSessionState)
        let fine = flags.contains(.maskShift) && flags.contains(.maskAlternate)
        let size = (fine ? stepMM / 2 : stepMM) / cfg.sensitivity
        let control = t.zone == .right ? cfg.rightEdge : cfg.leftEdge
        while abs(y - t.stepY) >= size {
            let up = y > t.stepY
            t.stepY += up ? size : -size
            let device = t.device
            main { Controls.step(control, up: up, fine: fine); Haptics.step(device) }
        }
    }

    /// One step per `stepMM` along a strip (right = up).
    private func stepsX(_ t: inout Track, x: Double, control: SlideControl) {
        let size = stepMM * 1.5 / cfg.sensitivity                   // a little longer than edge steps: strips are wide
        while abs(x - t.stepX) >= size {
            let up = x > t.stepX
            t.stepX += up ? size : -size
            let device = t.device
            main { Controls.step(control, up: up, fine: false); Haptics.step(device) }
        }
    }

    /// Runs a strip swipe or tap and notes it in Activity.
    private func fire(_ a: Action, _ t: Track, _ gesture: String) {
        guard a.type != .none else { return }
        record(t, gesture, a.summary)
        let device = t.device
        main { Haptics.action(a, device); Actions.run(a) }
    }

    /// Notes a gesture (or an ignored touch) in Activity, with its size and where it landed.
    private func record(_ t: Track, _ gesture: String, _ what: String, ignored: Bool = false) {
        Activity.record(t.zone.title, gesture, what, ratio: ratio(t.size), ignored: ignored, at: t.at)
    }

    private func hasFlick(_ z: Zone) -> Bool {
        switch z {
        case .left: cfg.leftFlickUp.type != .none || cfg.leftFlickDown.type != .none
        case .right: cfg.rightFlickUp.type != .none || cfg.rightFlickDown.type != .none
        default: false
        }
    }

    /// Touch size as a multiple of your finger, once it's learnt.
    private func ratio(_ size: Double) -> Double? {
        fingerSamples >= 3 && fingerSize > 0 ? size / fingerSize : nil
    }

    private func lift(_ t: Track, at time: Double) {
        let isTap = t.held == nil && !t.committed && time - t.startTime < tapTime && t.maxMove < tapMM
        let device = t.device
        let stripTap = t.zone == .top ? cfg.topTap : cfg.tap
        switch t.zone {
        case .left, .right:
            let dy = t.lastY - t.startY, dx = t.lastX - t.startX
            guard t.held == nil, hasFlick(t.zone), time - t.startTime < flickTime, abs(dy) >= flickMM, abs(dy) > abs(dx) * 2 else { break }
            let left = t.zone == .left
            let a = dy > 0 ? (left ? cfg.leftFlickUp : cfg.rightFlickUp) : (left ? cfg.leftFlickDown : cfg.rightFlickDown)
            fire(a, t, dy > 0 ? "Flick up" : "Flick down")
            swallowUntil = CFAbsoluteTimeGetCurrent() + 0.3
        case .bottom, .top:
            guard isTap, stripTap.type != .none else { break }
            diag.notice("tap \(String(describing: t.zone), privacy: .public) size \(t.size, format: .fixed(precision: 1)) finger ~\(self.fingerSize, format: .fixed(precision: 1))")
            learnFinger(t.size)
            fire(stripTap, t, "Tap")
            swallowUntil = CFAbsoluteTimeGetCurrent() + 0.3
        case .corner where t.held != nil:
            break                                                   // the release runs in endTrack
        case .corner(let name) where !isTap:
            NSLog("EdgePad: %@ touch not a tap (%.2fs, moved %.1fmm)", name, time - t.startTime, t.maxMove)
        case .corner(let name) where isTap:
            diag.notice("tap \(name, privacy: .public) size \(t.size, format: .fixed(precision: 1)) finger ~\(self.fingerSize, format: .fixed(precision: 1))")
            learnFinger(t.size)
            let zone = t.zone.title, r = ratio(t.size), at = t.at
            let paths = Config.cornerPaths(name)
            let double = cfg[keyPath: paths.double], single = cfg[keyPath: paths.tap]
            tapToken += 1
            if let last = lastTap, last.corner == name, time - last.time < doubleTapGap {
                lastTap = nil                                       // second tap: the pending single is cancelled
                NSLog("EdgePad: %@ double-tap -> %@", name, double.type.rawValue)
                Activity.record(zone, "Double-tap", double.summary, ratio: r, at: at)
                main { Haptics.action(double, device); Actions.run(double) }
            } else if double.type == .none {
                NSLog("EdgePad: %@ tap -> %@", name, single.type.rawValue)   // no double-tap: no need to wait
                if single.type != .none { Activity.record(zone, "Tap", single.summary, ratio: r, at: at) }
                main { Haptics.action(single, device); Actions.run(single) }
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
                        Activity.record(zone, "Tap", single.summary, ratio: r, at: at)
                        DispatchQueue.main.async { Haptics.action(single, device); Actions.run(single) }
                    }
                }
            }
            swallowUntil = CFAbsoluteTimeGetCurrent() + 0.3      // eat the tap-to-click
        default:
            break
        }
        endTrack()
    }

    // MARK: multi-finger taps

    private func multiFinger(_ f: TouchFrame) {
        if let m = multi, m.device != f.device, f.time - m.last > staleAfter { multi = nil }   // its pad went away
        if var m = multi, m.device == f.device {
            m.last = f.time
            for c in f.contacts {
                if let o = m.origin[c.id] { m.maxMove = max(m.maxMove, hypot(c.x - o.0, c.y - o.1)) }
                else { m.origin[c.id] = (c.x, c.y) }
            }
            m.fingers = max(m.fingers, f.contacts.count)
            if f.contacts.isEmpty {
                multi = nil
                if m.fingers >= 3, f.time - m.start < 0.35, m.maxMove < tapMM * 1.5, modifierHeld() {
                    multiTap(fingers: min(m.fingers, 4), time: f.time, device: m.device)
                }
            } else {
                multi = m
            }
        } else if multi == nil, !f.contacts.isEmpty {
            var m = Multi(device: f.device, start: f.time, last: f.time)
            for c in f.contacts { m.origin[c.id] = (c.x, c.y) }
            m.fingers = f.contacts.count
            multi = m
        }
    }

    /// Same rules as the corners: with only a tap set it runs at once; with a double-tap set
    /// too, the tap waits `doubleTapGap` for a second one.
    private func multiTap(fingers: Int, time: Double, device: UInt) {
        let single = fingers == 3 ? cfg.threeFingerTap : cfg.fourFingerTap
        let double = fingers == 3 ? cfg.threeFingerDoubleTap : cfg.fourFingerDoubleTap
        guard single.type != .none || double.type != .none else { return }
        multiToken += 1
        if let last = lastMultiTap, last.fingers == fingers, time - last.time < doubleTapGap, double.type != .none {
            lastMultiTap = nil
            NSLog("EdgePad: %d-finger double-tap -> %@", fingers, double.type.rawValue)
            Activity.record("\(fingers) fingers", "Double-tap", double.summary)
            main { Haptics.action(double, device); Actions.run(double) }
        } else if double.type == .none {
            NSLog("EdgePad: %d-finger tap -> %@", fingers, single.type.rawValue)
            if single.type != .none { Activity.record("\(fingers) fingers", "Tap", single.summary) }
            main { Haptics.action(single, device); Actions.run(single) }
        } else {
            lastMultiTap = (fingers, time)
            guard single.type != .none else { return }
            let token = multiToken
            DispatchQueue.global().asyncAfter(deadline: .now() + doubleTapGap) { [weak self] in
                guard let self else { return }
                self.lock.lock()
                let still = self.multiToken == token
                if still { self.lastMultiTap = nil }
                self.lock.unlock()
                guard still else { return }
                NSLog("EdgePad: %d-finger tap -> %@", fingers, single.type.rawValue)
                Activity.record("\(fingers) fingers", "Tap", single.summary)
                DispatchQueue.main.async { Haptics.action(single, device); Actions.run(single) }
            }
        }
    }

    private func commit(_ t: inout Track) {
        t.committed = true
        t.stepX = t.startX
        switch t.zone {
        case .left, .right:
            let edge = t.zone == .left ? cfg.leftEdge : cfg.rightEdge
            if edge.kind != .none { record(t, "Slide", edge.short) }
        case .bottom where cfg.bottomSlide.kind != .none:
            record(t, "Slide", cfg.bottomSlide.short)
        case .top where cfg.topSlide.kind != .none:
            record(t, "Slide", cfg.topSlide.short)
        default: break
        }
        learnFinger(t.size)
        CGAssociateMouseAndMouseCursorPosition(0)                  // pointer stays put
    }

    private func endTrack(_ why: String? = nil) {
        if let why, let t = track { diag.notice("end \(String(describing: t.zone), privacy: .public): \(why, privacy: .public)") }
        if let hold = track?.held {                                 // lifted (or interrupted): let go
            NSLog("EdgePad: release -> %@", hold.type.rawValue)
            main { Actions.release(hold) }
        }
        if let t = track, t.committed {
            if let p = savedCursor { CGWarpMouseCursorPosition(p) }  // undo the pre-commit drift,
            CGAssociateMouseAndMouseCursorPosition(1)               // then release (avoids a post-warp stall)
        }
        track = nil
        savedCursor = nil
        updateTap()
        if swallowUntil > CFAbsoluteTimeGetCurrent() {              // turn the tap off once the window has passed
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self else { return }
                self.lock.lock(); self.updateTap(); self.lock.unlock()
            }
        }
    }

    /// Lock held.
    private func updateTap() {
        let want = track != nil || swallowingUp || CFAbsoluteTimeGetCurrent() < swallowUntil
        guard want != tapOn else { return }
        tapOn = want
        setTapEnabled?(want)
    }

    /// Whether the tap should be on (it re-enables itself after a timeout only then).
    var tapWanted: Bool { lock.lock(); defer { lock.unlock() }; return tapOn }

    /// Logs why a finger that just landed alone in a zone didn't start a gesture.
    private func logIgnored(_ f: TouchFrame, prev: Set<Int32>) {
        guard f.contacts.count == 1, let c = f.contacts.first, !prev.contains(c.id),
              let zone = zone(nx: c.nx, ny: c.ny, aspect: f.widthMM / f.heightMM) else { return }
        let since = f.time - (lastForeign[f.device] ?? -.infinity)
        let why = since <= quietAfter ? String(format: "trackpad in use %.2fs ago", since)
            : buttonDown() ? "mouse button down"
            : recentlyTyped() ? "typing"
            : isPalm(c.size) ? String(format: "palm (size %.1f, finger ~%.1f)", c.size, fingerSize)
            : "modifier not held"
        diag.notice("ignored \(String(describing: zone), privacy: .public): \(why, privacy: .public)")
        if since > quietAfter, !buttonDown(), recentlyTyped() || isPalm(c.size) {
            Activity.record(zone.title, "Touch", recentlyTyped() ? "Ignored: typing" : "Ignored: palm", ratio: ratio(c.size), ignored: true,
                            at: CGPoint(x: c.nx, y: c.ny))
        }
    }

    /// Typing just now: a palm brushing the pad, not a gesture.
    private func recentlyTyped() -> Bool {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < cfg.typingPause
    }

    /// Much larger than the touches that have run gestures so far (learnt as you use it; no
    /// opinion until there are a few).
    private func isPalm(_ size: Double) -> Bool {
        fingerSamples >= 3 && fingerSize > 0 && size > fingerSize * cfg.palmLimit
    }

    /// Learns from slides, swipes and taps. Once it knows your finger, a touch much bigger
    /// than it (a palm that got through) isn't allowed to drag the average up.
    private func learnFinger(_ size: Double) {
        guard size > 0, fingerSamples < 3 || size < fingerSize * 1.3 else { return }
        fingerSamples += 1
        let w = 1 / Double(min(fingerSamples, 30))         // plain average at first, then a moving one
        fingerSize += (size - fingerSize) * w
        let (s, n) = (fingerSize, fingerSamples)
        DispatchQueue.main.async { UserDefaults.standard.set(s, forKey: "fingerSize"); UserDefaults.standard.set(n, forKey: "fingerSamples") }
    }

    /// A mouse button is down: a drag (click-hold, tap-to-drag, drag lock) is in progress.
    private func buttonDown() -> Bool {
        CGEventSource.buttonState(.combinedSessionState, button: .left)
            || CGEventSource.buttonState(.combinedSessionState, button: .right)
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
            if let t = track {
                if t.committed { swallowingUp = true; return true }
                endTrack("clicked")                                 // a real click: the touch is macOS's
                return false
            }
            if CFAbsoluteTimeGetCurrent() < swallowUntil { swallowingUp = true; return true }
            return false
        case .leftMouseUp, .rightMouseUp:
            if swallowingUp { swallowingUp = false; updateTap(); return true }
            return false
        case .leftMouseDragged, .rightMouseDragged:
            return track?.committed == true
        default:
            return false
        }
    }
}

/// Force Touch trackpad clicks, felt while a finger is on the pad. Each kind can be off.
/// Main thread.
enum Haptics {
    static var steps = true, media = true, actions = false
    /// 1 (faint) ... 10 (strong).
    static var strength = 6
    /// Each pad's motor (by device), opened by Multitouch.
    static var actuators: [UInt: CFTypeRef] = [:]

    /// Also a sound with each step and action (Feel → Sound).
    static var sound = false

    static func step(_ device: UInt?) {
        if steps { tick(device) }
        if sound { Sounds.play("Tink", volume: 0.25) }
    }
    /// For a gesture that runs `a`: media controls tick if `media`, everything else
    /// (plugins, apps, keys, shortcuts) if `actions`.
    static func action(_ a: Action, _ device: UInt?) {
        if sound, a.type != .none { Sounds.play("Pop", volume: 0.5) }
        switch a.type {
        case .none: return
        case .playPause, .next, .previous, .mute: if media { tick(device) }
        default: if actions { tick(device) }
        }
    }

    /// The motor's click patterns, faint to strong; 10 adds a second strong click.
    private static let ladder: [Int32] = [1, 2, 3, 3, 4, 4, 5, 6, 6, 6]

    /// One click at `strength` on the pad being touched (nil: every pad, for the Settings
    /// preview); macOS's standard click if the motor can't be driven directly.
    static func tick(_ device: UInt?, strength level: Int? = nil) {
        let level = min(max(level ?? strength, 1), 10)
        let targets = device.flatMap { actuators[$0] }.map { [$0] } ?? Array(actuators.values)
        guard let actuate = Multitouch.actuate, !targets.isEmpty else { return fallback() }
        for act in targets { _ = actuate(act, ladder[level - 1], 0, 1.0, 2.0) }
        if level == 10 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { for act in targets { _ = actuate(act, 6, 0, 1.0, 2.0) } }
        }
    }

    private static func fallback() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}

/// Short system sounds for feedback. Main thread.
enum Sounds {
    private static var cache: [String: NSSound] = [:]
    private static var last: CFAbsoluteTime = 0

    static func play(_ name: String, volume: Float) {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - last > 0.04 else { return }            // quick steps: not a buzz
        last = now
        guard let base = cache[name] ?? NSSound(named: name) else { return }
        cache[name] = base
        let s = (base.copy() as? NSSound) ?? base
        s.volume = volume
        s.play()
    }
}
