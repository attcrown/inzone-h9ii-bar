import Foundation
import CoreAudio
import AudioToolbox

/// System-level EQ for the "INZONE H9 II - Game" output, built on Core Audio process taps (macOS 14.2+):
/// tap every process's audio headed to the Game device (muting the original), run it through a biquad
/// cascade in a private aggregate device's IOProc, and play it back out to the same device.
final class EQEngine: @unchecked Sendable {
    static let frequencies: [Double] = [31, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let bandCount = 10
    static let maxChannels = 8

    // MARK: realtime-shared memory (preallocated; the IOProc never allocates or locks)

    /// Coefficient block: [preamp, then per band b0 b1 b2 a1 a2]. Double-buffered; `active` picks one.
    private static let blockSize = 1 + bandCount * 5
    private let coefBlocks = UnsafeMutablePointer<Float>.allocate(capacity: 2 * blockSize)
    private let active = UnsafeMutablePointer<Int>.allocate(capacity: 1)
    /// Biquad state per output channel and band: z1, z2.
    private let state = UnsafeMutablePointer<Float>.allocate(capacity: maxChannels * bandCount * 2)
    /// Peak levels [in, out] written by the IOProc, read by the debug timer.
    let peaks = UnsafeMutablePointer<Float>.allocate(capacity: 2)

    // MARK: control-side state (main thread)

    private(set) var running = false
    private(set) var lastError: String?
    private var gains = [Double](repeating: 0, count: bandCount)
    private var sampleRate: Double = 48000
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let ioQueue = DispatchQueue(label: "inzone.eq.io", qos: .userInteractive)

    init() {
        coefBlocks.initialize(repeating: 0, count: 2 * Self.blockSize)
        active.initialize(to: 0)
        state.initialize(repeating: 0, count: Self.maxChannels * Self.bandCount * 2)
        peaks.initialize(repeating: 0, count: 2)
        writeCoefficients()
    }

    // MARK: DSP parameters

    func setGains(_ g: [Double]) {
        gains = Array(g.prefix(Self.bandCount))
        writeCoefficients()
    }

    /// RBJ peaking EQ, Q ≈ 1.41 (one octave), plus an automatic preamp of -max(boost)/2 and a soft limiter in the IOProc.
    private func writeCoefficients() {
        let next = 1 - active.pointee
        let blk = coefBlocks + next * Self.blockSize
        let maxBoost = max(0, gains.max() ?? 0)
        blk[0] = Float(pow(10, -0.5 * maxBoost / 20)) // half headroom; the soft limiter catches the rest
        let q = 1.41
        for i in 0..<Self.bandCount {
            let f = min(Self.frequencies[i], sampleRate * 0.45)
            let A = pow(10, gains[i] / 40)
            let w0 = 2 * Double.pi * f / sampleRate
            let alpha = sin(w0) / (2 * q)
            let a0 = 1 + alpha / A
            let p = blk + 1 + i * 5
            p[0] = Float((1 + alpha * A) / a0)
            p[1] = Float((-2 * cos(w0)) / a0)
            p[2] = Float((1 - alpha * A) / a0)
            p[3] = Float((-2 * cos(w0)) / a0)
            p[4] = Float((1 - alpha / A) / a0)
        }
        active.pointee = next
    }

    // MARK: device discovery

    static func gameDevice() -> (id: AudioObjectID, uid: String)? {
        for dev in allDevices() {
            guard let name = stringProp(dev, kAudioObjectPropertyName),
                  name.contains("INZONE"), name.contains("Game"),
                  outputChannelCount(dev) > 0,
                  let uid = stringProp(dev, kAudioDevicePropertyDeviceUID) else { continue }
            return (dev, uid)
        }
        return nil
    }

    // MARK: start / stop

    func start() {
        guard !running else { return }
        lastError = nil
        guard let game = Self.gameDevice() else {
            lastError = "\"INZONE H9 II - Game\" output not found"
            return
        }
        do {
            try build(gameUID: game.uid)
            running = true
        } catch {
            lastError = error.localizedDescription
            teardown()
        }
    }

    func stop() {
        teardown()
        running = false
    }

    private struct CAError: LocalizedError {
        let what: String; let status: OSStatus
        var errorDescription: String? { "EQ: failed to \(what) (OSStatus \(status))" }
    }

    private func check(_ s: OSStatus, _ what: String) throws {
        if s != noErr { throw CAError(what: what, status: s) }
    }

    private func build(gameUID: String) throws {
        // Exclude ourselves, otherwise the processed audio we play would be tapped again (feedback).
        var excluded: [AudioObjectID] = []
        if let me = Self.ownProcessObject() { excluded.append(me) }

        let desc = CATapDescription(excludingProcesses: excluded, deviceUID: gameUID, stream: 0)
        desc.uuid = UUID()
        desc.muteBehavior = .mutedWhenTapped
        desc.isPrivate = true
        desc.name = "InzoneBar EQ tap"
        try check(AudioHardwareCreateProcessTap(desc, &tapID), "create process tap")

        if let fmt = Self.tapFormat(tapID), fmt.mSampleRate > 0 {
            sampleRate = fmt.mSampleRate
        } else if let sr = Self.nominalRate(gameUID) {
            sampleRate = sr
        }
        writeCoefficients()
        state.update(repeating: 0, count: Self.maxChannels * Self.bandCount * 2)

        let aggUID = "local.inzonebar.eq.\(UUID().uuidString)"
        let dict: [String: Any] = [
            kAudioAggregateDeviceNameKey: "InzoneBar EQ",
            kAudioAggregateDeviceUIDKey: aggUID,
            kAudioAggregateDeviceMainSubDeviceKey: gameUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: gameUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: desc.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        try check(AudioHardwareCreateAggregateDevice(dict as CFDictionary, &aggID), "create aggregate device")

        let coefBlocks = coefBlocks, active = active, state = state, peaks = peaks
        let bs = Self.blockSize, nb = Self.bandCount, maxCh = Self.maxChannels
        try check(AudioDeviceCreateIOProcIDWithBlock(&procID, aggID, ioQueue) { _, inData, _, outData, _ in
            Self.process(input: inData, output: outData,
                         coef: coefBlocks + active.pointee * bs, bands: nb,
                         state: state, maxChannels: maxCh, peaks: peaks)
        }, "create IOProc")
        try check(AudioDeviceStart(aggID, procID), "start audio device")
    }

    private func teardown() {
        if aggID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggID, procID)
                AudioDeviceDestroyIOProcID(aggID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggID)
        }
        procID = nil
        aggID = AudioObjectID(kAudioObjectUnknown)
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    // MARK: realtime processing (no allocation, no locks, no ObjC)

    private static func process(input: UnsafePointer<AudioBufferList>,
                                output: UnsafeMutablePointer<AudioBufferList>,
                                coef: UnsafeMutablePointer<Float>, bands: Int,
                                state: UnsafeMutablePointer<Float>, maxChannels: Int,
                                peaks: UnsafeMutablePointer<Float>) {
        let inList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outList = UnsafeMutableAudioBufferListPointer(output)

        var inChannels = 0
        var inFrames = Int.max
        for b in inList where b.mData != nil && b.mNumberChannels > 0 {
            inChannels += Int(b.mNumberChannels)
            inFrames = min(inFrames, Int(b.mDataByteSize) / (4 * Int(b.mNumberChannels)))
        }
        if inChannels == 0 { inFrames = 0 }

        let preamp = coef[0]
        var inPeak: Float = 0, outPeak: Float = 0
        var outCh = 0
        for ob in outList {
            guard let od = ob.mData?.assumingMemoryBound(to: Float.self), ob.mNumberChannels > 0 else { continue }
            let oStride = Int(ob.mNumberChannels)
            let oFrames = Int(ob.mDataByteSize) / (4 * oStride)
            for c in 0..<oStride {
                defer { outCh += 1 }
                // Pick the matching tap channel (wrap if the tap has fewer channels, e.g. stereo -> more).
                var src: UnsafeMutablePointer<Float>? = nil
                var sStride = 1
                if inChannels > 0 {
                    var want = outCh % inChannels
                    for ib in inList where ib.mData != nil && ib.mNumberChannels > 0 {
                        let n = Int(ib.mNumberChannels)
                        if want < n {
                            src = ib.mData!.assumingMemoryBound(to: Float.self) + want
                            sStride = n
                            break
                        }
                        want -= n
                    }
                }
                let n = min(oFrames, inFrames)
                let st = state + min(outCh, maxChannels - 1) * bands * 2
                if let src {
                    for f in 0..<n {
                        let raw = src[f * sStride]
                        inPeak = max(inPeak, abs(raw))
                        var x = raw * preamp
                        for b in 0..<bands {
                            let p = coef + 1 + b * 5
                            let z = st + b * 2
                            // transposed direct form II
                            let y = p[0] * x + z[0]
                            z[0] = p[1] * x - p[3] * y + z[1]
                            z[1] = p[2] * x - p[4] * y
                            x = y
                        }
                        if !x.isFinite { x = 0; for k in 0..<(bands * 2) { st[k] = 0 } }
                        // soft limiter: transparent below 0.9, smoothly saturates toward 1.0
                        let ax = abs(x)
                        if ax > 0.9 { x = (x < 0 ? -1 : 1) * (0.9 + 0.1 * tanhf((ax - 0.9) / 0.1)) }
                        outPeak = max(outPeak, abs(x))
                        od[f * oStride + c] = x
                    }
                }
                let startZero = src == nil ? 0 : n
                if startZero < oFrames {
                    for f in startZero..<oFrames { od[f * oStride + c] = 0 }
                }
            }
        }
        peaks[0] = max(peaks[0], inPeak)
        peaks[1] = max(peaks[1], outPeak)
    }

    // MARK: Core Audio helpers

    private static func addr(_ sel: AudioObjectPropertySelector,
                             _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func allDevices() -> [AudioObjectID] {
        var a = addr(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func stringProp(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String? {
        var a = addr(sel)
        var s: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(obj, &a, 0, nil, &size, &s) == noErr, let s else { return nil }
        return s.takeRetainedValue() as String
    }

    private static func outputChannelCount(_ dev: AudioObjectID) -> Int {
        var a = addr(kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(dev, &a, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 16)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(dev, &a, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func ownProcessObject() -> AudioObjectID? {
        var a = addr(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var pid = getpid()
        var obj = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let s = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a,
                                           UInt32(MemoryLayout<pid_t>.size), &pid, &size, &obj)
        return (s == noErr && obj != kAudioObjectUnknown) ? obj : nil
    }

    private static func tapFormat(_ tap: AudioObjectID) -> AudioStreamBasicDescription? {
        var a = addr(kAudioTapPropertyFormat)
        var f = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        return AudioObjectGetPropertyData(tap, &a, 0, nil, &size, &f) == noErr ? f : nil
    }

    private static func nominalRate(_ uid: String) -> Double? {
        guard let dev = allDevices().first(where: { stringProp($0, kAudioDevicePropertyDeviceUID) == uid }) else { return nil }
        var a = addr(kAudioDevicePropertyNominalSampleRate)
        var r: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        return AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &r) == noErr ? r : nil
    }

    /// Calls `handler` on the main queue whenever the system device list changes.
    static func observeDevices(_ handler: @escaping () -> Void) {
        var a = addr(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, DispatchQueue.main) { _, _ in
            handler()
        }
    }
}
