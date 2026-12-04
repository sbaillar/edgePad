// Prints the window number of the first on-screen window owned by the named app.
import CoreGraphics
let owner = CommandLine.arguments.dropFirst().first ?? "EdgePad"
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
if let w = list.first(where: { $0[kCGWindowOwnerName as String] as? String == owner && ($0[kCGWindowLayer as String] as? Int) == 0 }) {
    print(w[kCGWindowNumber as String] as! Int)
}
