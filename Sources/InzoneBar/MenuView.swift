import SwiftUI

struct MenuView: View {
    @ObservedObject var m: HeadsetModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if !m.transceiverConnected {
                Text(L("Plug in the INZONE H9 II USB transceiver (2.4 GHz) and set its switch to PC.\n\nThe app cannot control the headset when the switch is on OTHER or when it is connected directly by USB-C."))
                    .font(.callout).foregroundStyle(.secondary)
            } else if !m.headsetOnline {
                Text(L("Transceiver found — turn on the headset, then press Refresh"))
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                noiseSection
                Divider()
                audioSection
                Divider()
                eqSection
                Divider()
                systemSection
            }
            if let e = m.lastError {
                Label(e, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
            Divider()
            HStack {
                Toggle(L("Launch at login"), isOn: Binding(get: { m.launchAtLogin }, set: { m.setLaunchAtLogin($0) }))
                    .toggleStyle(.checkbox).font(.caption)
                Spacer()
                Picker("", selection: Binding(get: { m.language }, set: { m.setLanguage($0) })) {
                    ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden().fixedSize().controlSize(.small)
                Button(L("Refresh")) { m.refresh() }
                Button(L("Quit")) { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 360)
        .id(m.language)
    }

    private var header: some View {
        HStack {
            Image(systemName: "headphones").font(.title2)
            VStack(alignment: .leading) {
                Text("INZONE H9 II").font(.headline)
                Text(statusText).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let b = m.battery {
                Label("\(b)%", systemImage: m.charging ? "battery.100percent.bolt" : batteryIcon(b))
                    .font(.callout.monospacedDigit())
            }
        }
    }

    private var statusText: String {
        if !m.transceiverConnected { return L("USB transceiver not found") }
        if !m.headsetOnline { return L("Headset off / not connected") }
        var parts = [L("Connected")]
        if m.charging { parts.append(L("Charging")) }
        if m.micAttached == false { parts.append(L("Mic detached")) }
        else if m.micMuted == true { parts.append(L("Mic muted")) }
        return parts.joined(separator: " · ")
    }

    private func batteryIcon(_ b: Int) -> String {
        switch b { case ..<13: return "battery.0percent"; case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"; case ..<88: return "battery.75percent"
        default: return "battery.100percent" }
    }

    // MARK: sections

    private var noiseSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Noise Control")).font(.subheadline.bold())
            Picker("", selection: Binding(get: { m.ncMode }, set: { m.setNCMode($0) })) {
                ForEach(NCMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()

            if m.ncMode == .ambient {
                HStack {
                    Text(L("Ambient level")).font(.caption)
                    Slider(value: $m.ambientLevel, in: 1...20, step: 1) { editing in
                        if !editing { m.commitAmbient() }
                    }
                    Text("\(Int(m.ambientLevel))").font(.caption.monospacedDigit()).frame(width: 22)
                }
                Toggle(L("Focus on Voice"), isOn: Binding(
                    get: { m.voiceFocus }, set: { m.voiceFocus = $0; m.commitAmbient() }))
                    .font(.caption)
            }

            DisclosureGroup(L("NC button & power-on mode")) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("NC/AMB button cycles through:")).font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Toggle(L("Off"), isOn: Binding(get: { m.btnOff }, set: { m.btnOff = $0; m.commitButtonModes() }))
                        Toggle("NC", isOn: Binding(get: { m.btnNC }, set: { m.btnNC = $0; m.commitButtonModes() }))
                        Toggle(L("Ambient"), isOn: Binding(get: { m.btnAmbient }, set: { m.btnAmbient = $0; m.commitButtonModes() }))
                    }
                    .toggleStyle(.checkbox).font(.caption)
                    Picker(L("Mode at power-on"), selection: Binding(get: { m.ncStartup }, set: { m.setNCStartup($0) })) {
                        Text(L("Off")).tag(0); Text("NC").tag(1); Text(L("Ambient")).tag(2); Text(L("Last used")).tag(3)
                    }
                    .font(.caption)
                }
                .padding(.top, 4)
            }
            .font(.caption)
        }
    }

    private var audioSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Sound & Mic")).font(.subheadline.bold())
            HStack {
                Text("Sidetone").font(.caption).frame(width: 60, alignment: .leading)
                Slider(value: $m.sidetone, in: 0...50, step: 1) { editing in
                    if !editing { m.commitSidetone() }
                }
                Text("\(Int(m.sidetone))").font(.caption.monospacedDigit()).frame(width: 22)
            }
            if let mix = m.chatMix {
                HStack {
                    Text("Game").font(.caption)
                    ProgressView(value: Double(mix), total: 90)
                    Text("Chat").font(.caption)
                }
                Text(L("Game/Chat balance is set with the dial on the headset")).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private var eqSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Equalizer").font(.subheadline.bold())
                Spacer()
                Toggle("", isOn: Binding(get: { m.eqEnabled }, set: { m.setEQEnabled($0) }))
                    .toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
            if m.eqEnabled {
                Picker("Preset", selection: Binding(get: { m.eqPreset }, set: { m.applyPreset($0) })) {
                    ForEach(HeadsetModel.eqPresets, id: \.name) { Text(L($0.name)).tag($0.name) }
                    if m.eqPreset == "Custom" { Text("Custom").tag("Custom") }
                }
                .font(.caption)
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(0..<EQEngine.bandCount, id: \.self) { i in
                        VStack(spacing: 2) {
                            Text(String(format: "%+.0f", m.eqGains[i])).font(.system(size: 9).monospacedDigit())
                            VerticalSlider(value: Binding(get: { m.eqGains[i] },
                                                          set: { m.eqGains[i] = $0; m.bandChanged() }),
                                           range: -10...10, step: 0.5)
                                .frame(width: 30, height: 110)
                            Text(bandLabel(EQEngine.frequencies[i])).font(.system(size: 9))
                        }
                    }
                }
                HStack {
                    Button(L("Reset")) { m.applyPreset("Flat") }.controlSize(.small)
                    Spacer()
                    if m.eqRunning {
                        Label(L("Active · applies to Game audio"), systemImage: "waveform").font(.caption2).foregroundStyle(.green)
                    }
                }
            }
            if let e = m.eqError {
                Text(e).font(.caption2).foregroundStyle(.orange)
            }
        }
    }

    private func bandLabel(_ f: Double) -> String {
        f >= 1000 ? "\(Int(f / 1000))k" : "\(Int(f))"
    }

    private var systemSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("System")).font(.subheadline.bold())
            Picker(L("Auto power off"), selection: Binding(get: { m.autoPowerOff }, set: { m.setAutoPowerOff($0) })) {
                Text(L("Never")).tag(0); Text(L("5 min")).tag(5); Text(L("15 min")).tag(15)
                Text(L("30 min")).tag(30); Text(L("1 hour")).tag(60); Text(L("3 hours")).tag(180)
            }
            .font(.caption)
            Toggle(L("Voice guidance"), isOn: Binding(get: { m.guidance }, set: { m.setGuidance($0) }))
                .font(.caption)
            Toggle(L("Turn on Bluetooth at power-on"), isOn: Binding(get: { m.btOnPower }, set: { m.setBTOnPower($0) }))
                .font(.caption)
            if let r = m.btRaw, r > 1 {
                Text(String(format: L("Headset reports Bluetooth value = %d (meaning unknown)"), r)).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}


/// Vertical slider with a centre (0 dB) line; drag to set, double-click to reset to 0.
struct VerticalSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    var body: some View {
        GeometryReader { g in
            let h = g.size.height, w = g.size.width
            let span = range.upperBound - range.lowerBound
            let frac = (value - range.lowerBound) / span
            let y = h * (1 - frac)
            let zeroY = h * (1 - (0 - range.lowerBound) / span)
            ZStack(alignment: .topLeading) {
                Capsule().fill(Color.secondary.opacity(0.25))
                    .frame(width: 4, height: h).position(x: w / 2, y: h / 2)
                Rectangle().fill(Color.secondary.opacity(0.5))
                    .frame(width: 12, height: 1).position(x: w / 2, y: zeroY)
                Capsule().fill(Color.accentColor)
                    .frame(width: 4, height: abs(zeroY - y)).position(x: w / 2, y: (zeroY + y) / 2)
                Circle().fill(.white).shadow(radius: 1)
                    .frame(width: 12, height: 12).position(x: w / 2, y: y)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                let f = 1 - min(max(d.location.y / h, 0), 1)
                var v = range.lowerBound + f * span
                v = (v / step).rounded() * step
                if v != value { value = v }
            })
            .onTapGesture(count: 2) { value = 0 }
        }
    }
}
