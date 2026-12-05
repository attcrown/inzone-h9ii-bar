import Foundation
import SwiftUI
import ServiceManagement

enum NCMode: Int, CaseIterable, Identifiable {
    case off = 0, nc = 1, ambient = 2
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .off: return L("Off")
        case .nc: return L("Noise Cancel")
        case .ambient: return L("Ambient")
        }
    }
}

@MainActor
final class HeadsetModel: ObservableObject {
    let client = InzoneClient()

    @Published var transceiverConnected = false
    @Published var headsetOnline = false
    @Published var battery: Int?
    @Published var charging = false
    @Published var lastError: String?

    // Noise control
    @Published var ncMode: NCMode = .nc
    @Published var ambientLevel: Double = 20   // 1...20
    @Published var voiceFocus = false
    @Published var ncStartup = 3               // 0 off, 1 NC, 2 ambient, 3 last used
    @Published var btnOff = true
    @Published var btnNC = true
    @Published var btnAmbient = true

    // Audio / mic
    @Published var sidetone: Double = 0        // 0...50
    @Published var chatMix: Int?               // 0 (game) ... 90 (chat)
    @Published var micAttached: Bool?
    @Published var micMuted: Bool?

    // System
    @Published var autoPowerOff = 0            // minutes, 0 = off
    @Published var guidance = true
    @Published var btOnPower = false
    @Published var btRaw: Int?             // device has been seen to report 2; meaning unknown
    @Published var language = AppLanguage.current
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled

    // EQ (Core Audio process tap on "INZONE H9 II - Game")
    static let eqPresets: [(name: String, gains: [Double])] = [
        ("Flat", [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        ("Bass Boost", [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        ("Music", [4, 3, 1, 0, -1, 0, 1, 2, 3, 3]),
        ("Movie", [5, 4, 2, 0, -1, 1, 2, 2, 3, 2]),
        ("FPS", [-4, -3, -2, -1, 0, 2, 4, 5, 3, 1]),
        ("Vocal", [-3, -2, -1, 1, 3, 4, 3, 1, 0, -1]),
        ("Treble", [0, 0, 0, 0, 0, 1, 3, 5, 6, 6]),
    ]
    let eq = EQEngine()
    @Published var eqEnabled = UserDefaults.standard.bool(forKey: "eqEnabled")
    @Published var eqGains: [Double] = (UserDefaults.standard.array(forKey: "eqGains") as? [Double]) ?? Array(repeating: 0, count: 10)
    @Published var eqPreset: String = UserDefaults.standard.string(forKey: "eqPreset") ?? "Flat"
    @Published var eqRunning = false
    @Published var eqError: String?
    private var debugTimer: Timer?

    /// Raw AMB_SETTING payload, kept so a SET preserves bytes we don't model.
    private var ambRaw: [UInt8] = [1, 20, 0xFF, 0]
    private var timer: Timer?

    init() {
        client.onConnectionChange = { [weak self] up in
            Task { @MainActor in self?.connectionChanged(up) }
        }
        client.onNotify = { [weak self] ev in
            Task { @MainActor in self?.apply(ev.eventID, ev.payload) }
        }
        client.start()
        eq.setGains(eqGains)
        EQEngine.observeDevices { [weak self] in Task { @MainActor in self?.syncEQ() } }
        syncEQ()
        if ProcessInfo.processInfo.environment["INZONE_DEBUG"] != nil {
            debugTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    print(String(format: "eq running=%d peak in=%.3f out=%.3f %@", self.eq.running ? 1 : 0,
                                 self.eq.peaks[0], self.eq.peaks[1], self.eq.lastError ?? ""))
                    fflush(stdout)
                    self.eq.peaks[0] = 0; self.eq.peaks[1] = 0
                }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh(batteryOnly: true) }
        }
    }

    private func connectionChanged(_ up: Bool) {
        transceiverConnected = up
        if up {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.refresh() }
        } else {
            headsetOnline = false
            battery = nil
        }
    }

    // MARK: reading

    func refresh(batteryOnly: Bool = false) {
        guard transceiverConnected else { return }
        let ids: [EID] = batteryOnly
            ? [.battery, .chatMix, .micVolume]
            : [.battery, .ambient, .sidetone, .chatMix, .micVolume, .micAttached,
               .ncStartup, .ncToggle, .autoPowerOff, .guidance, .btStartup]
        let client = client
        client.queue.async {
            var results: [(UInt8, [UInt8])] = []
            var err: String?
            for id in ids {
                do { results.append((id.rawValue, try client.get(id))) }
                catch { if err == nil { err = error.localizedDescription } }
            }
            Task { @MainActor in
                for (id, p) in results { self.apply(id, p) }
                self.headsetOnline = !results.isEmpty && self.battery != nil
                self.lastError = results.isEmpty ? err : nil
            }
        }
    }

    /// Payload layout is the same for GET replies and unsolicited notifications.
    private func apply(_ eid: UInt8, _ p: [UInt8]) {
        if ProcessInfo.processInfo.environment["INZONE_DEBUG"] != nil {
            print(String(format: "event 0x%02X:", eid), p.map { String(format: "%02X", $0) }.joined(separator: " "))
            fflush(stdout)
        }
        guard let e = EID(rawValue: eid), let b0 = p.first else { return }
        switch e {
        case .battery:
            if p.count >= 2, p[1] <= 100 {
                battery = Int(p[1]); charging = p[0] != 0; headsetOnline = true
            } else if p.count >= 2, p[1] == 0xFF {
                battery = nil; headsetOnline = false
            }
        case .ambient:
            guard p.count >= 4, b0 <= 2 else { return }
            ambRaw = Array(p.prefix(4))
            ncMode = NCMode(rawValue: Int(b0)) ?? .nc
            if p[1] >= 1 && p[1] <= 20 { ambientLevel = Double(p[1]) }
            voiceFocus = p[3] != 0
        case .sidetone:
            if b0 <= 50 { sidetone = Double(b0) }
        case .chatMix:
            if b0 <= 90 { chatMix = Int(b0) }
        case .micVolume:
            if b0 <= 1 { micMuted = b0 == 1 }
        case .micAttached:
            if b0 <= 1 { micAttached = b0 == 0 }
        case .ncStartup:
            if b0 <= 3 { ncStartup = Int(b0) }
        case .ncToggle:
            if p.count >= 3 { btnOff = p[0] != 0; btnNC = p[1] != 0; btnAmbient = p[2] != 0 }
        case .autoPowerOff:
            if b0 != 0xFF { autoPowerOff = Int(b0) }
        case .guidance:
            if b0 <= 1 { guidance = b0 == 1 }
        case .btStartup:
            btRaw = Int(b0); btOnPower = b0 == 1
        default: break
        }
    }

    // MARK: writing

    private func send(_ eid: EID, _ payload: [UInt8], thenGet: Bool = false) {
        let client = client
        client.queue.async {
            do {
                try client.set(eid, payload)
                var after: [UInt8]?
                if thenGet {
                    Thread.sleep(forTimeInterval: 0.3) // headset applies some settings asynchronously
                    after = try? client.get(eid)
                }
                Task { @MainActor in
                    self.lastError = nil
                    if let after { self.apply(eid.rawValue, after) }
                }
            } catch {
                Task { @MainActor in
                    self.lastError = error.localizedDescription
                    self.refresh() // resync UI with the device
                }
            }
        }
    }

    func setNCMode(_ m: NCMode) {
        ncMode = m
        ambRaw[0] = UInt8(m.rawValue)
        send(.ambient, ambRaw, thenGet: true)
    }

    func commitAmbient() {
        ambRaw[1] = UInt8(ambientLevel.rounded())
        ambRaw[2] = 0xFF
        ambRaw[3] = voiceFocus ? 1 : 0
        send(.ambient, ambRaw)
    }

    func commitSidetone() { send(.sidetone, [UInt8(sidetone.rounded()), 0xFF]) }

    func setNCStartup(_ v: Int) { ncStartup = v; send(.ncStartup, [UInt8(v)]) }

    func commitButtonModes() {
        if !(btnOff || btnNC || btnAmbient) { btnNC = true } // device needs at least one
        send(.ncToggle, [btnOff ? 1 : 0, btnNC ? 1 : 0, btnAmbient ? 1 : 0])
    }

    func setAutoPowerOff(_ m: Int) { autoPowerOff = m; send(.autoPowerOff, [UInt8(m), UInt8(m)]) }
    func setGuidance(_ on: Bool) { guidance = on; send(.guidance, [on ? 1 : 0]) }
    func setBTOnPower(_ on: Bool) { btOnPower = on; btRaw = on ? 1 : 0; send(.btStartup, [on ? 1 : 0], thenGet: true) }

    // MARK: EQ

    /// Start/stop the EQ to match the toggle and whether the Game device exists (handles plug/unplug).
    func syncEQ() {
        let game = EQEngine.gameDevice()
        if eqEnabled, game != nil {
            if !eq.running { eq.start() }
        } else if eq.running {
            eq.stop()
        }
        eqRunning = eq.running
        eqError = eqEnabled ? (game == nil ? L("\"INZONE H9 II - Game\" output not found (set the transceiver switch to PC)") : eq.lastError) : nil
    }

    func setEQEnabled(_ on: Bool) {
        eqEnabled = on
        UserDefaults.standard.set(on, forKey: "eqEnabled")
        syncEQ()
    }

    func applyPreset(_ name: String) {
        guard let p = Self.eqPresets.first(where: { $0.name == name }) else { return }
        eqPreset = name
        eqGains = p.gains
        commitEQ()
    }

    /// Called when a band slider moves.
    func bandChanged() {
        if Self.eqPresets.first(where: { $0.gains == eqGains })?.name != eqPreset { eqPreset = "Custom" }
        commitEQ()
    }

    private func commitEQ() {
        eq.setGains(eqGains)
        UserDefaults.standard.set(eqGains, forKey: "eqGains")
        UserDefaults.standard.set(eqPreset, forKey: "eqPreset")
    }

    func setLanguage(_ l: AppLanguage) {
        UserDefaults.standard.set(l.rawValue, forKey: "lang")
        language = l
        syncEQ() // re-render messages built in the model
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { lastError = L("Couldn't set launch at login: ") + error.localizedDescription }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
