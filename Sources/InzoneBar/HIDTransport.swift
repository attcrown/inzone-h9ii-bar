import Foundation
import IOKit.hid

/// Low-level USB HID link to the INZONE H9 II USB transceiver (VID 0x054C, PID 0x0FA8),
/// Sony vendor collection (usage page 0xFF04, usage 0x0001), report ID 0x02, 64-byte reports.
final class HIDTransport: @unchecked Sendable {
    static let vendorID = 0x054C
    static let productIDs = [0x0FA8]
    static let usagePage = 0xFF04
    static let usage = 0x0001
    static let reportID: UInt8 = 0x02
    static let reportSize = 64

    var onReport: (([UInt8]) -> Void)?
    var onConnectionChange: ((Bool) -> Void)?

    private let manager: IOHIDManager
    private var device: IOHIDDevice?
    private let deviceLock = NSLock()
    private let inputBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 256)
    private var thread: Thread?

    init() {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    var isConnected: Bool {
        deviceLock.lock(); defer { deviceLock.unlock() }
        return device != nil
    }

    func start() {
        let t = Thread { [weak self] in self?.runLoopMain() }
        t.name = "inzone.hid"
        thread = t
        t.start()
    }

    private func runLoopMain() {
        let matches: [[String: Any]] = Self.productIDs.map {
            [
                kIOHIDVendorIDKey: Self.vendorID,
                kIOHIDProductIDKey: $0,
                kIOHIDDeviceUsagePageKey: Self.usagePage,
                kIOHIDDeviceUsageKey: Self.usage,
            ]
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, dev in
            guard let ctx else { return }
            Unmanaged<HIDTransport>.fromOpaque(ctx).takeUnretainedValue().attach(dev)
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, dev in
            guard let ctx else { return }
            Unmanaged<HIDTransport>.fromOpaque(ctx).takeUnretainedValue().detach(dev)
        }, ctx)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        CFRunLoopRun()
    }

    private func attach(_ dev: IOHIDDevice) {
        deviceLock.lock()
        if device != nil { deviceLock.unlock(); return }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            deviceLock.unlock(); return
        }
        device = dev
        deviceLock.unlock()

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(dev, inputBuffer, 256, { ctx, _, _, _, reportID, report, length in
            guard let ctx else { return }
            let me = Unmanaged<HIDTransport>.fromOpaque(ctx).takeUnretainedValue()
            var bytes = Array(UnsafeBufferPointer(start: report, count: length))
            // macOS normally includes the report ID as byte 0 for numbered reports; normalise just in case.
            if bytes.first != UInt8(truncatingIfNeeded: reportID), reportID != 0 {
                bytes.insert(UInt8(truncatingIfNeeded: reportID), at: 0)
            }
            me.onReport?(bytes)
        }, ctx)
        onConnectionChange?(true)
    }

    private func detach(_ dev: IOHIDDevice) {
        deviceLock.lock()
        let was = device != nil && CFEqual(device, dev)
        if was { device = nil }
        deviceLock.unlock()
        if was { onConnectionChange?(false) }
    }

    /// `bytes[0]` must be the report ID.
    @discardableResult
    func write(_ bytes: [UInt8]) -> Bool {
        deviceLock.lock()
        let dev = device
        deviceLock.unlock()
        guard let dev, let rid = bytes.first else { return false }
        let r = bytes.withUnsafeBufferPointer {
            IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, CFIndex(rid), $0.baseAddress!, $0.count)
        }
        return r == kIOReturnSuccess
    }
}
