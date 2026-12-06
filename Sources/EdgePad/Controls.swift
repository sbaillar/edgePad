import AppKit
import CoreAudio
import SwiftUI

/// Runs one step of a side-edge control. Main thread.
enum Controls {
    static func step(_ c: SlideControl, up: Bool, fine: Bool) {
        switch c.kind {
        case .none:
            return
        case .volume:
            guard let dev = Audio.defaultOutput() else { return }
            stepVolume(dev.id, name: dev.name, percent: c.stepPercent, up: up, fine: fine)
        case .brightness:
            Keys.press(up ? .brightnessUp : .brightnessDown, fine: fine)
        case .keyboardBacklight:
            Keys.press(up ? .illuminationUp : .illuminationDown, fine: fine)
        case .deviceVolume:
            let name = c.deviceName ?? "Audio device"
            guard let uid = c.deviceUID, let dev = Audio.device(uid: uid) else {
                HUD.shared.show(title: name, symbol: "speaker.slash", level: nil, detail: "Not connected")
                return
            }
            stepVolume(dev, name: name, percent: c.stepPercent, up: up, fine: fine)
        case .keys, .shortcut, .shell:
            guard let cmd = (up ? c.up : c.down), !cmd.isEmpty else { return }
            switch c.kind {
            case .keys: Keys.combo(cmd)
            case .shortcut: Run.shortcut(cmd)
            default: Run.shell(cmd, env: ["EDGEPAD_DIRECTION": up ? "up" : "down", "EDGEPAD_FINE": fine ? "1" : "0"])
            }
            HUD.shared.show(title: c.label?.isEmpty == false ? c.label! : "Custom control",
                            symbol: up ? "chevron.up.circle.fill" : "chevron.down.circle.fill", level: nil)
        }
    }

    /// Moves the volume to the next multiple of `percent` (1% with Shift+Option held).
    private static func stepVolume(_ dev: AudioDeviceID, name: String, percent: Int, up: Bool, fine: Bool) {
        guard let now = Audio.volume(dev) else {
            HUD.shared.show(title: name, symbol: "speaker.slash", level: nil, detail: "No volume control")
            return
        }
        let stepSize = Float(fine ? 1 : percent) / 100
        let target = ((now / stepSize).rounded() + (up ? 1 : -1)) * stepSize
        Audio.setVolume(dev, target)
        let v = min(max(target, 0), 1)
        HUD.shared.show(title: name, symbol: v == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", level: Double(v))
    }
}

enum Run {
    static func shortcut(_ name: String) {
        launch("/usr/bin/shortcuts", ["run", "--", name])
    }

    static func shell(_ command: String, env: [String: String] = [:]) {
        launch("/bin/zsh", ["-c", command], env: env)
    }

    /// Starts a program that is *not* covered by EdgePad's privacy permissions. Without the
    /// disclaim, macOS treats a child as EdgePad itself, so a command planted in the config or
    /// a plugin could borrow EdgePad's Accessibility access. With it, the child has to earn
    /// its own permissions like any other program. If the system call is missing, nothing runs.
    private static func launch(_ path: String, _ args: [String], env: [String: String] = [:]) {
        typealias Disclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_spawnattrs_setdisclaim") else {
            NSLog("EdgePad: can't start %@ without isolating it; not running it", path)
            return
        }
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        guard unsafeBitCast(sym, to: Disclaim.self)(&attr, 1) == 0 else { return }
        // CLOEXEC_DEFAULT: the child gets only stdin/out/err below, none of EdgePad's open files.
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT))
        var none = sigset_t(), all = sigset_t()
        sigemptyset(&none); sigfillset(&all)
        posix_spawnattr_setsigmask(&attr, &none)
        posix_spawnattr_setsigdefault(&attr, &all)

        var files: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&files)
        defer { posix_spawn_file_actions_destroy(&files) }
        posix_spawn_file_actions_addopen(&files, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&files, 1, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&files, 2, "/dev/null", O_WRONLY, 0)

        let environment = ProcessInfo.processInfo.environment.merging(env) { $1 }.map { "\($0)=\($1)" }
        let argv = ([path] + args).map { strdup($0) } + [nil]
        let envp = environment.map { strdup($0) } + [nil]
        defer { (argv + envp).forEach { free($0) } }
        var pid: pid_t = 0
        let rc = posix_spawn(&pid, path, &files, &attr, argv, envp)
        guard rc == 0 else { NSLog("EdgePad: %@ failed: %s", path, strerror(rc)); return }
        // Reap it when it exits, without parking a thread on waitpid meanwhile.
        let exit = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .global(qos: .utility))
        exit.setEventHandler { var status: Int32 = 0; waitpid(pid, &status, 0); exit.cancel() }
        exit.resume()
        var status: Int32 = 0
        if waitpid(pid, &status, WNOHANG) == pid { exit.cancel() }     // already gone before the source was armed
    }
}

/// Small indicator for controls macOS has no indicator for (device volume, custom controls).
final class HUD {
    static let shared = HUD()

    private final class Model: ObservableObject {
        @Published var title = ""
        @Published var symbol = "speaker.wave.2.fill"
        @Published var level: Double?
        @Published var detail: String?
    }

    private let model = Model()
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    /// Off in the tests, so they put nothing on screen.
    static var enabled = true

    func show(title: String, symbol: String, level: Double?, detail: String? = nil) {
        guard HUD.enabled else { return }
        model.title = title; model.symbol = symbol; model.level = level; model.detail = detail
        let p = panel ?? makePanel()
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            p.setFrameOrigin(NSPoint(x: f.midX - p.frame.width / 2, y: f.minY + 80))
        }
        p.alphaValue = 1
        p.orderFrontRegardless()
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak p] in
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; p?.animator().alphaValue = 0 }) { p?.orderOut(nil) }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 64),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        p.contentView = NSHostingView(rootView: HUDView(model: model))
        panel = p
        return p
    }

    private struct HUDView: View {
        @ObservedObject var model: Model
        var body: some View {
            HStack(spacing: 12) {
                Image(systemName: model.symbol).font(.system(size: 20, weight: .semibold)).frame(width: 26)
                VStack(alignment: .leading, spacing: 5) {
                    Text(model.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    if let level = model.level {
                        ProgressView(value: level).progressViewStyle(.linear)
                    } else if let detail = model.detail {
                        Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 16)
            .frame(width: 260, height: 64)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
    }
}
