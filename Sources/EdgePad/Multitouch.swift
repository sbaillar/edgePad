import Foundation
import IOKit

// Raw trackpad contacts from the private MultitouchSupport framework, loaded with dlopen
// so nothing links against a private framework at build time. Layout matches the C
// struct used by every open-source reader of this API (96 bytes per contact).
struct MTPoint { var x: Float; var y: Float }
struct MTVector { var position: MTPoint; var velocity: MTPoint }
struct MTTouch {
    var frame: Int32
    var timestamp: Double
    var identifier: Int32
    var state: Int32
    var fingerID: Int32
    var handID: Int32
    var normalized: MTVector      // 0...1, origin bottom-left
    var size: Float
    var zero1: Int32
    var angle: Float
    var majorAxis: Float
    var minorAxis: Float
    var absolute: MTVector
    var zero2: (Int32, Int32)
    var density: Float
}

typealias MTDeviceRef = UnsafeMutableRawPointer
// Contacts arrive as a raw pointer: a Swift struct can't appear in a C function type.
typealias MTContactCallback = @convention(c) (MTDeviceRef?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32

/// A touch frame: contacts currently on the pad, with positions in millimetres.
struct TouchFrame {
    struct Contact { let id: Int32; let x: Double; let y: Double; let nx: Double; let ny: Double; var size = 0.0 }
    let device: UInt
    let contacts: [Contact]
    let time: Double
    let widthMM: Double
    let heightMM: Double
}

final class Multitouch {
    private typealias CreateList = @convention(c) () -> Unmanaged<CFMutableArray>?
    private typealias Register = @convention(c) (MTDeviceRef, MTContactCallback) -> Void
    private typealias Start = @convention(c) (MTDeviceRef, Int32) -> Int32
    private typealias Stop = @convention(c) (MTDeviceRef) -> Int32
    private typealias Dims = @convention(c) (MTDeviceRef, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32
    private typealias DeviceID = @convention(c) (MTDeviceRef, UnsafeMutablePointer<UInt64>) -> Int32
    private typealias ActuatorCreate = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
    private typealias ActuatorOpen = @convention(c) (CFTypeRef) -> Int32
    typealias ActuatorActuate = @convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32

    private let createList: CreateList
    private let register: Register
    private let unregister: Register
    private let start: Start
    private let stop: Stop
    private let dims: Dims?
    private let deviceID: DeviceID?
    private let actuatorCreate: ActuatorCreate?
    private let actuatorOpen: ActuatorOpen?
    static var actuate: ActuatorActuate?
    private var devices: [MTDeviceRef] = []
    private var list: CFArray?

    /// Called on MultitouchSupport's own thread, once per frame per device.
    static var onFrame: ((TouchFrame) -> Void)?
    fileprivate static var sizes: [UInt: (Double, Double)] = [:]
    fileprivate static let sizesLock = NSLock()

    init?() {
        guard MemoryLayout<MTTouch>.stride == 96,
              let h = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW),
              let c = dlsym(h, "MTDeviceCreateList"), let r = dlsym(h, "MTRegisterContactFrameCallback"),
              let u = dlsym(h, "MTUnregisterContactFrameCallback"), let s = dlsym(h, "MTDeviceStart"),
              let t = dlsym(h, "MTDeviceStop") else { return nil }
        createList = unsafeBitCast(c, to: CreateList.self)
        register = unsafeBitCast(r, to: Register.self)
        unregister = unsafeBitCast(u, to: Register.self)
        start = unsafeBitCast(s, to: Start.self)
        stop = unsafeBitCast(t, to: Stop.self)
        dims = dlsym(h, "MTDeviceGetSensorSurfaceDimensions").map { unsafeBitCast($0, to: Dims.self) }
        deviceID = dlsym(h, "MTDeviceGetDeviceID").map { unsafeBitCast($0, to: DeviceID.self) }
        actuatorCreate = dlsym(h, "MTActuatorCreateFromDeviceID").map { unsafeBitCast($0, to: ActuatorCreate.self) }
        actuatorOpen = dlsym(h, "MTActuatorOpen").map { unsafeBitCast($0, to: ActuatorOpen.self) }
        Multitouch.actuate = dlsym(h, "MTActuatorActuate").map { unsafeBitCast($0, to: ActuatorActuate.self) }
    }

    /// Start every trackpad (built-in and Magic Trackpad). Safe to call again after wake
    /// or when a trackpad connects: it stops the old devices first.
    func restart() {
        stopAll()
        Haptics.actuators.removeAll()
        guard let list = createList()?.takeRetainedValue() else { return }
        self.list = list                    // keeps the device refs alive while they're in use
        for i in 0..<CFArrayGetCount(list) {
            guard let raw = CFArrayGetValueAtIndex(list, i) else { continue }
            let dev = UnsafeMutableRawPointer(mutating: raw)
            var w: Int32 = 0, hgt: Int32 = 0
            if let dims, dims(dev, &w, &hgt) == 0, w > 0, hgt > 0 {
                Multitouch.sizesLock.lock()
                Multitouch.sizes[UInt(bitPattern: dev)] = (Double(w) / 100, Double(hgt) / 100)
                Multitouch.sizesLock.unlock()
            }
            // The pad's haptic motor, driven directly so the strength can be set.
            var id: UInt64 = 0
            if let deviceID, let actuatorCreate, let actuatorOpen, deviceID(dev, &id) == 0,
               let act = actuatorCreate(id)?.takeRetainedValue(), actuatorOpen(act) == 0 {
                Haptics.actuators[UInt(bitPattern: dev)] = act
            }
            register(dev, contactCallback)
            _ = start(dev, 0)
            devices.append(dev)
        }
    }

    func stopAll() {
        for dev in devices { unregister(dev, contactCallback); _ = stop(dev) }
        devices.removeAll()
        list = nil
    }

    var deviceCount: Int { devices.count }

    // MARK: trackpads coming and going

    private var notifyPort: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []
    private var onDevicesChanged: (() -> Void)?

    /// Calls `changed` (main thread, once things settle) when a trackpad connects or goes
    /// away, e.g. a Magic Trackpad switched on or paired. Event-driven: no polling.
    func watchDevices(_ changed: @escaping () -> Void) {
        guard notifyPort == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifyPort = port
        onDevicesChanged = changed
        IONotificationPortSetDispatchQueue(port, .main)
        let me = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOServiceMatchingCallback = { refcon, iterator in
            Multitouch.drain(iterator)
            guard let refcon else { return }
            Unmanaged<Multitouch>.fromOpaque(refcon).takeUnretainedValue().devicesChanged()
        }
        for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var it: io_iterator_t = 0
            if IOServiceAddMatchingNotification(port, kind, IOServiceMatching("AppleMultitouchDevice"), callback, me, &it) == KERN_SUCCESS {
                Multitouch.drain(it)                // arms the notification; existing pads are already started
                iterators.append(it)
            }
        }
    }

    private static func drain(_ it: io_iterator_t) {
        while case let o = IOIteratorNext(it), o != 0 { IOObjectRelease(o) }
    }

    private var pending: DispatchWorkItem?
    private func devicesChanged() {
        pending?.cancel()                           // a pad shows up as several services at once
        let work = DispatchWorkItem { [weak self] in self?.onDevicesChanged?() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }
}

private let contactCallback: MTContactCallback = { device, touches, count, timestamp, _ in
    guard let device, let handler = Multitouch.onFrame else { return 0 }
    let key = UInt(bitPattern: device)
    Multitouch.sizesLock.lock()
    let (w, h) = Multitouch.sizes[key] ?? (160, 100)   // fallback: 16" MacBook Pro pad
    Multitouch.sizesLock.unlock()
    var contacts: [TouchFrame.Contact] = []
    if let touches, count > 0 {
        let typed = touches.bindMemory(to: MTTouch.self, capacity: Int(count))
        for t in UnsafeBufferPointer(start: typed, count: Int(count)) {
            // 3...5 = making/touching/breaking contact. Hover and linger states are not contact.
            guard (3...5).contains(t.state) else { continue }
            let nx = Double(t.normalized.position.x), ny = Double(t.normalized.position.y)
            contacts.append(.init(id: t.identifier, x: nx * w, y: ny * h, nx: nx, ny: ny, size: Double(t.majorAxis)))
        }
    }
    handler(TouchFrame(device: key, contacts: contacts, time: timestamp, widthMM: w, heightMM: h))
    return 0
}
