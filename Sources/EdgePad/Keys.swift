import AppKit

/// System "special" keys, posted exactly as the keyboard sends them, so macOS applies its
/// own step size and shows its own volume/brightness indicator.
enum SpecialKey: Int {
    case soundUp = 0, soundDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7
    case play = 16, next = 17, previous = 18
    case illuminationUp = 21, illuminationDown = 22
}

enum Keys {
    /// fine: Shift+Option, which macOS turns into quarter steps for volume and brightness.
    static func press(_ key: SpecialKey, fine: Bool = false) {
        let extra: UInt = fine ? (NSEvent.ModifierFlags.shift.rawValue | NSEvent.ModifierFlags.option.rawValue) : 0
        for down in [true, false] {
            let state = down ? 0xA : 0xB
            let ev = NSEvent.otherEvent(
                with: .systemDefined, location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8) | extra),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                data1: (key.rawValue << 16) | (state << 8), data2: -1)
            ev?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    /// Press a combination like "cmd+shift+4" or "ctrl+cmd+q". Returns false if unparseable.
    /// "cmd+shift+m" → "⌘⇧M"
    static func pretty(_ s: String) -> String {
        let sym = ["cmd": "⌘", "ctrl": "⌃", "option": "⌥", "shift": "⇧", "fn": "fn ",
                   "return": "↩", "escape": "⎋", "space": "Space", "tab": "⇥", "delete": "⌫",
                   "left": "←", "right": "→", "up": "↑", "down": "↓"]
        return s.split(separator: ",").map { combo in
            let c = combo.trimmingCharacters(in: .whitespaces)
            return wait(c).map { "wait \($0.formatted()) s" } ?? c.split(separator: "+").map { sym[String($0)] ?? $0.uppercased() }.joined()
        }.joined(separator: ", ")
    }

    /// Whether every step is a known combination (or a wait).
    static func isValid(_ spec: String) -> Bool {
        let steps = spec.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return !steps.isEmpty && steps.allSatisfy { wait($0) != nil || isValidCombo($0) }
    }

    private static func isValidCombo(_ spec: String) -> Bool {
        let parts = spec.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        return !parts.isEmpty && parts.allSatisfy { modifiers[$0] != nil || keyCodes[$0] != nil }
    }

    /// Presses a combination, or several in turn: "option, option" (a double-tap),
    /// "cmd+d, wait 1.5, return". Steps after the first run on the main queue, 0.08 s apart
    /// plus any waits. Returns false (sending nothing) if any step is unreadable.
    @discardableResult
    static func combo(_ spec: String) -> Bool {
        let steps = spec.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !steps.isEmpty, steps.allSatisfy({ wait($0) != nil || isValidCombo($0) }) else { return false }
        var at = 0.0
        for (i, step) in steps.enumerated() {
            if let w = wait(step) { at += w; continue }
            if i > 0 { at += 0.08 }
            if at == 0 { tap(step) } else { DispatchQueue.main.asyncAfter(deadline: .now() + at) { tap(step) } }
        }
        return true
    }

    private static func tap(_ combo: String) { hold(combo, down: true); hold(combo, down: false) }

    /// "wait 1.5" → 1.5 (seconds, at most 10).
    static func wait(_ step: String) -> Double? {
        let parts = step.lowercased().split(whereSeparator: { $0 == " " || $0 == ":" })
        guard parts.count == 2, parts[0] == "wait", let s = Double(parts[1]), s >= 0 else { return nil }
        return min(s, 10)
    }

    /// An Electron accelerator ("Alt+Ctrl+Cmd+/", "CmdOrCtrl+Shift+N") as EdgePad keys.
    static func fromAccelerator(_ a: String) -> String? {
        let map = ["alt": "option", "option": "option", "ctrl": "ctrl", "control": "ctrl", "cmd": "cmd", "command": "cmd",
                   "cmdorctrl": "cmd", "commandorcontrol": "cmd", "super": "cmd", "meta": "cmd", "shift": "shift",
                   "enter": "return", "return": "return", "esc": "escape", "plus": "="]
        let spec = a.split(separator: "+").map { p -> String in let k = p.lowercased(); return map[k] ?? k }.joined(separator: "+")
        return isValidCombo(spec) ? spec : nil
    }

    /// Presses (down) or lets go of a combination. A combination of modifiers alone, like
    /// "fn" or "ctrl+option", is sent as the modifier keys themselves (for push-to-talk
    /// dictation hot keys).
    @discardableResult
    static func hold(_ spec: String, down: Bool) -> Bool {
        var flags: CGEventFlags = []
        var code: CGKeyCode?
        var mods: [(CGEventFlags, CGKeyCode)] = []
        for part in spec.lowercased().split(separator: "+").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if let m = modifiers[part] { flags.insert(m.0); mods.append(m) }
            else if let c = keyCodes[part] { code = c }
            else { return false }
        }
        let src = CGEventSource(stateID: .hidSystemState)
        if let code {
            let ev = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)
            ev?.flags = flags
            ev?.post(tap: .cghidEventTap)
            return true
        }
        guard !mods.isEmpty else { return false }
        // Modifiers alone: one key at a time, as fingers would (pressed in order, let go in
        // reverse), since push-to-talk apps such as Superwhisper watch each key.
        var held: CGEventFlags = down ? [] : flags
        for (flag, key) in down ? mods : mods.reversed() {
            if down { held.insert(flag) } else { held.remove(flag) }
            guard let ev = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: down) else { return false }
            ev.type = .flagsChanged
            ev.flags = held
            ev.post(tap: .cghidEventTap)
        }
        return true
    }

    private static let modifiers: [String: (CGEventFlags, CGKeyCode)] = [
        "cmd": (.maskCommand, 55), "command": (.maskCommand, 55),
        "ctrl": (.maskControl, 59), "control": (.maskControl, 59),
        "opt": (.maskAlternate, 58), "option": (.maskAlternate, 58), "alt": (.maskAlternate, 58),
        "shift": (.maskShift, 56), "fn": (.maskSecondaryFn, 63),
    ]

    /// "fn" or "ctrl+option" for a recorded press of modifiers alone.
    static func spec(modifiers m: NSEvent.ModifierFlags) -> String? {
        var parts: [String] = []
        if m.contains(.function) { parts.append("fn") }
        if m.contains(.control) { parts.append("ctrl") }
        if m.contains(.option) { parts.append("option") }
        if m.contains(.shift) { parts.append("shift") }
        if m.contains(.command) { parts.append("cmd") }
        return parts.isEmpty ? nil : parts.joined(separator: "+")
    }

    // ANSI virtual key codes (Carbon kVK_*).
    static let keyCodes: [String: CGKeyCode] = {
        var m: [String: CGKeyCode] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
            "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19,
            "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28,
            "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38,
            "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47,
            "`": 50, "return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51,
            "escape": 53, "esc": 53, "left": 123, "right": 124, "down": 125, "up": 126,
            "home": 115, "end": 119, "pageup": 116, "pagedown": 121, "forwarddelete": 117,
        ]
        let f: [CGKeyCode] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]
        for (i, c) in f.enumerated() { m["f\(i + 1)"] = c }
        return m
    }()

    /// "cmd+shift+4" for a recorded key press (nil for a bare modifier).
    static func spec(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> String? {
        guard let name = names[CGKeyCode(keyCode)] else { return nil }
        var parts: [String] = []
        if flags.contains(.control) { parts.append("ctrl") }
        if flags.contains(.option) { parts.append("option") }
        if flags.contains(.shift) { parts.append("shift") }
        if flags.contains(.command) { parts.append("cmd") }
        return (parts + [name]).joined(separator: "+")
    }

    private static let names: [CGKeyCode: String] = {
        var m: [CGKeyCode: String] = [:]
        for (k, v) in keyCodes where m[v] == nil || k.count > m[v]!.count { m[v] = k }   // prefer "escape" over "esc"
        m[36] = "return"
        return m
    }()
}
