// Renders Resources/AppIcon.icns: the "finger on a trackpad" symbol on a macOS-style rounded
// square. Run: swift scripts/make-icon.swift  (needs iconutil, part of macOS)
import AppKit

let symbol = "rectangle.and.hand.point.up.left"
let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.icns")
let set = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    // Apple's grid: the shape is 824/1024 of the canvas, corner radius ~185/1024.
    let inset = s * 100 / 1024, side = s - 2 * inset
    let tile = NSBezierPath(roundedRect: NSRect(x: inset, y: inset, width: side, height: side),
                            xRadius: side * 0.225, yRadius: side * 0.225)
    NSGradient(colors: [NSColor(calibratedRed: 0.20, green: 0.55, blue: 1.00, alpha: 1),
                        NSColor(calibratedRed: 0.36, green: 0.25, blue: 0.95, alpha: 1)])!
        .draw(in: tile, angle: -90)
    let cfg = NSImage.SymbolConfiguration(pointSize: side * 0.5, weight: .semibold)
        .applying(.init(paletteColors: [.white]))
    if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        let sz = img.size, scale = min(side * 0.66 / sz.width, side * 0.66 / sz.height)
        let w = sz.width * scale, h = sz.height * scale
        img.draw(in: NSRect(x: (s - w) / 2, y: (s - h) / 2, width: w, height: h))
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: set.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: set.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", out.path]
try p.run(); p.waitUntilExit()
try render(1024).write(to: URL(fileURLWithPath: "docs/icon.png"))
print(p.terminationStatus == 0 ? "wrote \(out.path)" : "iconutil failed")
