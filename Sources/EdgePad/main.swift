import AppKit

// `EdgePad --probe`: report trackpads and live contacts for 5 s, then exit (no UI).
if CommandLine.arguments.contains("--probe") {
    guard let mt = Multitouch() else { print("MultitouchSupport did not load"); exit(1) }
    var frames = 0
    Multitouch.onFrame = { f in
        frames += 1
        if let c = f.contacts.first, frames % 20 == 0 {
            print(String(format: "pad %.0fx%.0f mm  contacts %d  first at x=%.2f y=%.2f",
                         f.widthMM, f.heightMM, f.contacts.count, c.nx, c.ny))
        }
    }
    mt.restart()
    print("trackpads: \(mt.deviceCount) · touch the trackpad now")
    RunLoop.main.run(until: Date().addingTimeInterval(5))
    print("frames received: \(frames)")
    exit(0)
}

// `EdgePad --devices`: list audio outputs with their current volume.
if CommandLine.arguments.contains("--devices") {
    for d in Audio.outputDevices() {
        let v = Audio.volume(d.id).map { String(format: "%3.0f%%", $0 * 100) } ?? " n/a"
        print("\(v)  \(d.name)  [\(d.uid)]")
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
app.run()
