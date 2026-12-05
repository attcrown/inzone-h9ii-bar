import Foundation

/// Sony INZONE vendor "HCI-over-HID" protocol (INZONE H5 / H9 II USB transceivers).
/// Protocol facts courtesy of the HeadsetControl project (github.com/Sapd/HeadsetControl).
enum EID: UInt8 {
    case connectStatus = 0x01
    case battery = 0x04
    case headphoneVolume = 0x21
    case chatMix = 0x22
    case sidetone = 0x23
    case micVolume = 0x24
    case ambient = 0x41
    case ncToggle = 0x42
    case ncStartup = 0x43
    case btStartup = 0x63
    case autoPowerOff = 0x81
    case guidance = 0x84
    case micAttached = 0x8F
}

enum EType {
    static let get: UInt8 = 0x01
    static let set: UInt8 = 0x02
    static let ret: UInt8 = 0x10
    static let ntfy: UInt8 = 0x20
    static let ntfyActive: UInt8 = 0xA0
}

struct InzoneEvent {
    let eventID: UInt8
    let eventType: UInt8
    let tid: UInt16
    let payload: [UInt8]
}

enum InzoneError: LocalizedError {
    case notConnected, writeFailed, timeout(UInt8)
    var errorDescription: String? {
        switch self {
        case .notConnected: return L("INZONE H9 II USB transceiver not found")
        case .writeFailed: return L("Failed to send command to the transceiver")
        case .timeout(let e): return String(format: L("Headset did not respond (event 0x%02X) — is it turned on?"), e)
        }
    }
}

final class InzoneClient: @unchecked Sendable {
    private static let addrPCtoRX: UInt8 = 0x41

    let transport = HIDTransport()
    /// Unsolicited notifications (e.g. user pressed the NC button on the headset).
    var onNotify: ((InzoneEvent) -> Void)?
    var onConnectionChange: ((Bool) -> Void)?

    /// All exchanges are serialised on this queue.
    let queue = DispatchQueue(label: "inzone.cmd")

    private var tidCounter: UInt16 = 1
    private let lock = NSLock()
    private var pending: (eid: UInt8, tid: UInt16, want: UInt8, sem: DispatchSemaphore)?
    private var pendingResult: InzoneEvent?

    init() {
        transport.onReport = { [weak self] in self?.handle(report: $0) }
        transport.onConnectionChange = { [weak self] in self?.onConnectionChange?($0) }
    }

    func start() { transport.start() }

    // MARK: framing

    static func build(eid: UInt8, type: UInt8, tid: UInt16, payload: [UInt8]) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: HIDTransport.reportSize)
        let n = min(payload.count, HIDTransport.reportSize - 14)
        b[0] = HIDTransport.reportID
        b[1] = UInt8(12 + n)          // HCI length
        b[2] = 0x01                   // HCI command
        b[3] = 0x00; b[4] = 0xFC      // opcode 0xFC00 LE
        b[5] = UInt8(8 + n)           // param length
        b[6] = 0x96; b[7] = 0xC3      // Sony key id 0xC396 LE
        b[8] = addrPCtoRX
        b[9] = eid
        b[10] = type
        b[11] = UInt8(tid & 0xFF); b[12] = UInt8(tid >> 8)
        for i in 0..<n { b[13 + i] = payload[i] }
        var sum = 0
        for i in 6...(12 + n) { sum += Int(b[i]) }
        b[13 + n] = UInt8(sum & 0xFF)
        return b
    }

    static func parse(_ b: [UInt8]) -> InzoneEvent? {
        guard b.count >= 14, b[0] == HIDTransport.reportID else { return nil }
        let len = Int(b[1])
        guard len >= 12, len <= HIDTransport.reportSize - 2, b.count > len + 1 else { return nil }
        guard b[2] == 0x04, b[3] == 0xFF, b[5] == 0x00, b[6] == 0x96, b[7] == 0xC3 else { return nil }
        guard (b[8] >> 4) == 0x1 else { return nil } // destination = PC
        var sum = 0
        for i in 5...len { sum += Int(b[i]) }
        guard UInt8(sum & 0xFF) == b[len + 1] else { return nil }
        return InzoneEvent(eventID: b[9], eventType: b[10],
                           tid: UInt16(b[11]) | (UInt16(b[12]) << 8),
                           payload: len > 12 ? Array(b[13...len]) : [])
    }

    private func handle(report: [UInt8]) {
        guard let ev = Self.parse(report) else { return }
        lock.lock()
        if let p = pending, ev.eventID == p.eid, ev.tid == p.tid,
           ev.eventType == p.want || ev.eventType == EType.ntfyActive {
            pendingResult = ev
            pending = nil
            lock.unlock()
            p.sem.signal()
            return
        }
        lock.unlock()
        if ev.eventType == EType.ntfyActive || ev.eventType == EType.ntfy {
            onNotify?(ev)
        }
    }

    // MARK: exchange (call on `queue`)

    func exchange(_ eid: EID, _ type: UInt8, _ payload: [UInt8] = [], timeout: TimeInterval = 1.5) throws -> InzoneEvent {
        dispatchPrecondition(condition: .onQueue(queue))
        guard transport.isConnected else { throw InzoneError.notConnected }
        tidCounter &+= 1
        if tidCounter <= 1 { tidCounter = 2 } // TID 1 is used by the dongle's own pushes
        let tid = tidCounter
        let sem = DispatchSemaphore(value: 0)
        lock.lock()
        pending = (eid.rawValue, tid, type == EType.set ? EType.ntfy : EType.ret, sem)
        pendingResult = nil
        lock.unlock()

        guard transport.write(Self.build(eid: eid.rawValue, type: type, tid: tid, payload: payload)) else {
            lock.lock(); pending = nil; lock.unlock()
            throw InzoneError.writeFailed
        }
        if sem.wait(timeout: .now() + timeout) == .timedOut {
            lock.lock(); pending = nil; lock.unlock()
            throw InzoneError.timeout(eid.rawValue)
        }
        lock.lock(); defer { lock.unlock() }
        guard let r = pendingResult else { throw InzoneError.timeout(eid.rawValue) }
        return r
    }

    func get(_ eid: EID) throws -> [UInt8] { try exchange(eid, EType.get).payload }
    func set(_ eid: EID, _ payload: [UInt8]) throws { _ = try exchange(eid, EType.set, payload) }
}
