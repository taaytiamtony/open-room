import SwiftUI

struct MixerView: View {
    @ObservedObject var engine: AudioEngineBridge

    private var leftTracks: [MixerTrackModel] {
        engine.mixerTracks.filter { $0.dockZone == .left }
    }
    private var centerTracks: [MixerTrackModel] {
        engine.mixerTracks.filter { $0.dockZone == .center }
    }
    private var rightTracks: [MixerTrackModel] {
        engine.mixerTracks.filter { $0.dockZone == .right }
    }

    private var selectedTrack: MixerTrackModel? {
        guard engine.selectedMixerTrackIndex >= 0 && engine.selectedMixerTrackIndex < engine.mixerTracks.count else { return nil }
        return engine.mixerTracks[engine.selectedMixerTrackIndex]
    }

    var body: some View {
        HStack(spacing: 0) {
            // 1. Docked Left (Master)
            HStack(spacing: 4) {
                ForEach(leftTracks) { tr in
                    MixerStripView(
                        engine: engine,
                        track: tr,
                        isSelected: engine.selectedMixerTrackIndex == tr.index,
                        peakL: engine.mixerPeaksL[tr.index],
                        peakR: engine.mixerPeaksR[tr.index]
                    )
                }
            }
            .padding(.leading, 8)
            .padding(.vertical, 6)

            Divider().background(Color.white.opacity(0.12)).padding(.vertical, 8)

            // 2. Scrollable Center (Insert 1..125 — lazy for instant 60/120fps scrolling!)
            ScrollView(.horizontal, showsIndicators: true) {
                LazyHStack(spacing: 4) {
                    ForEach(centerTracks) { tr in
                        MixerStripView(
                            engine: engine,
                            track: tr,
                            isSelected: engine.selectedMixerTrackIndex == tr.index,
                            peakL: engine.mixerPeaksL[tr.index],
                            peakR: engine.mixerPeaksR[tr.index]
                        )
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
            }

            // 3. Docked Right (FX Send Buses)
            if !rightTracks.isEmpty {
                Divider().background(Color.white.opacity(0.12)).padding(.vertical, 8)
                HStack(spacing: 4) {
                    ForEach(rightTracks) { tr in
                        MixerStripView(
                            engine: engine,
                            track: tr,
                            isSelected: engine.selectedMixerTrackIndex == tr.index,
                            peakL: engine.mixerPeaksL[tr.index],
                            peakR: engine.mixerPeaksR[tr.index]
                        )
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
            }

            Divider().background(Color.white.opacity(0.14))

            // 4. Right Inspector: 10-Slot FX Rack + Built-In 3-Band Track EQ + Sends/Sidechain + PDC
            if let tr = selectedTrack {
                MixerInspectorView(engine: engine, track: tr)
                    .frame(width: 214)
            }
        }
    }
}

// MARK: - Single Mixer Channel Strip

private struct MixerStripView: View {
    @ObservedObject var engine: AudioEngineBridge
    let track: MixerTrackModel
    let isSelected: Bool
    let peakL: Float
    let peakR: Float

    var body: some View {
        let isMaster = (track.index == 0)
        let activeSendCount = track.sends.filter { $0.destTrack >= 0 }.count
        let activeFxCount = track.fxSlots.filter { $0.type != .none && !$0.bypass }.count

        VStack(spacing: 4) {
            // Track Index & Name
            HStack(spacing: 3) {
                Text(isMaster ? "M" : "\(track.index)")
                    .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                    .foregroundStyle(isMaster ? OpenRoomTheme.amber : OpenRoomTheme.textMuted)
                if activeFxCount > 0 {
                    Circle().fill(OpenRoomTheme.cyan).frame(width: 4.5, height: 4.5)
                }
            }

            Text(track.name)
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundStyle(track.muted ? OpenRoomTheme.textMuted : OpenRoomTheme.textPrimary)
                .lineLimit(1)

            // Mute / Solo LED + Polarity / Swap buttons
            HStack(spacing: 4) {
                Button {
                    if !isMaster && NSEvent.modifierFlags.contains(.option) {
                        engine.toggleMixerSolo(track.index)
                    } else {
                        engine.updateMixerTrack(track.index) { $0.muted.toggle() }
                    }
                } label: {
                    GlassLED(
                        isOn: track.soloed || !track.muted,
                        color: track.soloed ? OpenRoomTheme.amber : OpenRoomTheme.emerald,
                        width: 11,
                        height: 6
                    )
                }
                .buttonStyle(.plain)
                .help("Click: Mute • ⌥-Click: Solo")

                Button {
                    engine.updateMixerTrack(track.index) { $0.polarityInvert.toggle() }
                } label: {
                    Text("Ø")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(track.polarityInvert ? OpenRoomTheme.amber : OpenRoomTheme.textMuted)
                }
                .buttonStyle(.plain)
                .help("Invert Polarity (Phase)")

                Button {
                    engine.updateMixerTrack(track.index) { $0.swapLR.toggle() }
                } label: {
                    Text("⇄")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(track.swapLR ? OpenRoomTheme.cyan : OpenRoomTheme.textMuted)
                }
                .buttonStyle(.plain)
                .help("Swap Left / Right")
            }

            // Stereo Separation & Pan compact dials
            HStack(spacing: 4) {
                StripTinyKnob(
                    value: Binding(
                        get: { track.pan },
                        set: { v in engine.updateMixerTrack(track.index) { $0.pan = v } }
                    ),
                    range: -1...1,
                    defaultVal: 0,
                    accent: OpenRoomTheme.cyan,
                    tooltip: "Pan: \(Int(track.pan * 100))%"
                )
                StripTinyKnob(
                    value: Binding(
                        get: { track.stereoSep },
                        set: { v in engine.updateMixerTrack(track.index) { $0.stereoSep = v } }
                    ),
                    range: -1...1,
                    defaultVal: 0,
                    accent: OpenRoomTheme.violet,
                    tooltip: "Stereo Separation: \(track.stereoSep < 0 ? "Mono" : "Wide") \(Int(track.stereoSep * 100))%"
                )
            }

            // Live Stereo Peak Meter + Tactile Glass Fader
            HStack(spacing: 4) {
                SinglePeakBar(level: peakL, hold: 0)
                SinglePeakBar(level: peakR, hold: 0)

                GeometryReader { g in
                    let norm = Double(min(max(track.volume / 1.25, 0), 1))
                    let thumbY = g.size.height * (1.0 - CGFloat(norm))
                    ZStack(alignment: .top) {
                        Capsule()
                            .fill(Color.black.opacity(0.45))
                            .frame(width: 4)

                        // Unity 0 dB tick mark
                        Rectangle()
                            .fill(Color.white.opacity(0.28))
                            .frame(width: 10, height: 1)
                            .offset(y: g.size.height * (1.0 - CGFloat(0.85 / 1.25)))

                        RoundedRectangle(cornerRadius: 3)
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.88), Color.white.opacity(0.45)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 15, height: 10)
                            .overlay(Rectangle().fill(track.color).frame(height: 1.8))
                            .offset(y: max(0, min(g.size.height - 10, thumbY - 5)))
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { drag in
                                let ratio = 1.0 - Double(max(0, min(g.size.height, drag.location.y)) / max(1, g.size.height))
                                engine.updateMixerTrack(track.index) { $0.volume = Float(ratio * 1.25) }
                            }
                    )
                    .onTapGesture(count: 2) {
                        engine.updateMixerTrack(track.index) { $0.volume = 0.85 }
                    }
                }
                .frame(width: 17)
            }
            .frame(maxHeight: .infinity)

            // Bottom Routing / Sends / Sidechain Cable Indicator Bar
            HStack(spacing: 2) {
                if !isMaster {
                    Button {
                        engine.updateMixerTrack(track.index) { $0.routeToMaster.toggle() }
                    } label: {
                        Text("M")
                            .font(.system(size: 7, weight: .heavy, design: .monospaced))
                            .foregroundStyle(track.routeToMaster ? .black : OpenRoomTheme.textMuted)
                            .frame(width: 13, height: 12)
                            .background(track.routeToMaster ? OpenRoomTheme.amber : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 3))
                    }
                    .buttonStyle(.plain)
                    .help("Route to Master")

                    if activeSendCount > 0 {
                        let hasSC = track.sends.contains(where: { $0.destTrack >= 0 && $0.isSidechain })
                        Text(hasSC ? "SC" : "S\(activeSendCount)")
                            .font(.system(size: 7, weight: .heavy, design: .monospaced))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 3)
                            .frame(height: 12)
                            .background(hasSC ? OpenRoomTheme.cyan : OpenRoomTheme.violet, in: RoundedRectangle(cornerRadius: 3))
                    }
                } else {
                    Text("OUT")
                        .font(.system(size: 7, weight: .heavy, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.emerald)
                }
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 6)
        .frame(width: 56)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isSelected ? track.color.opacity(0.16) : Color.white.opacity(0.032))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(isSelected ? track.color.opacity(0.75) : OpenRoomTheme.glassBorder, lineWidth: isSelected ? 1.2 : 0.7)
        )
        .onTapGesture {
            engine.selectedMixerTrackIndex = track.index
        }
        .contextMenu {
            if !isMaster {
                Menu("Dock Track") {
                    ForEach(MixerDockZone.allCases) { zone in
                        Button(zone.title) { engine.updateMixerTrack(track.index) { $0.dockZone = zone } }
                    }
                }
                Menu("Send to Bus") {
                    Button("Send to Reverb Bus (124)") { engine.addOrUpdateSend(srcTrack: track.index, destTrack: 124, amount: 0.35, isSidechain: false) }
                    Button("Send to Delay Bus (125)") { engine.addOrUpdateSend(srcTrack: track.index, destTrack: 125, amount: 0.35, isSidechain: false) }
                    Button("Sidechain to 808 Sub (4)") { engine.addOrUpdateSend(srcTrack: track.index, destTrack: 4, amount: 1.0, isSidechain: true) }
                    Button("Sidechain to 3xOsc Lead (5)") { engine.addOrUpdateSend(srcTrack: track.index, destTrack: 5, amount: 1.0, isSidechain: true) }
                }
            }
            Menu("Load Track Preset") {
                ForEach(["Clean", "Drum Punch", "808 Warmth", "Ambient Space", "Master Glue"], id: \.self) { p in
                    Button(p) { engine.loadMixerTrackPreset(trackIndex: track.index, presetName: p) }
                }
            }
        }
    }
}

private struct StripTinyKnob: View {
    @Binding var value: Float
    let range: ClosedRange<Float>
    let defaultVal: Float
    let accent: Color
    let tooltip: String
    @State private var startVal: Float? = nil

    private var norm: Double {
        let span = range.upperBound - range.lowerBound
        return span > 0 ? Double((value - range.lowerBound) / span) : 0.5
    }

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0.125, to: 0.875)
                .stroke(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(90))
            let s = min(0.5, 0.125 + norm * 0.75)
            let e = max(0.5, 0.125 + norm * 0.75)
            Circle()
                .trim(from: s, to: e)
                .stroke(accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(90))
            Capsule()
                .fill(accent)
                .frame(width: 1.4, height: 4.5)
                .offset(y: -3)
                .rotationEffect(.degrees(-135 + norm * 270))
        }
        .frame(width: 17, height: 17)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { g in
                    if startVal == nil { startVal = value }
                    let base = startVal ?? value
                    let span = range.upperBound - range.lowerBound
                    value = min(max(base + Float(-g.translation.height) / 90.0 * span, range.lowerBound), range.upperBound)
                }
                .onEnded { _ in startVal = nil }
        )
        .onTapGesture(count: 2) { value = defaultVal }
        .help(tooltip)
    }
}

// MARK: - Right Inspector: 10 FX Slots, 3-Band Track EQ, Sends/Sidechain & PDC

private struct MixerInspectorView: View {
    @ObservedObject var engine: AudioEngineBridge
    let track: MixerTrackModel

    var body: some View {
        VStack(spacing: 0) {
            // Header + Presets
            HStack {
                Text("\(track.index == 0 ? "MASTER" : "INS \(track.index)") • \(track.name.uppercased())")
                    .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                    .foregroundStyle(track.color)
                    .lineLimit(1)
                Spacer()
                Menu {
                    ForEach(["Clean", "Drum Punch", "808 Warmth", "Ambient Space", "Master Glue"], id: \.self) { p in
                        Button(p) { engine.loadMixerTrackPreset(trackIndex: track.index, presetName: p) }
                    }
                } label: {
                    Text("Preset")
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .foregroundStyle(OpenRoomTheme.cyan)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(OpenRoomTheme.cyan.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.black.opacity(0.24))

            // 10 FX Slots
            ScrollView {
                VStack(spacing: 3) {
                    ForEach(0..<10, id: \.self) { slotIdx in
                        let slot = track.fxSlots[slotIdx]
                        HStack(spacing: 4) {
                            Text("\(slotIdx + 1)")
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .foregroundStyle(OpenRoomTheme.textMuted)
                                .frame(width: 13)

                            // Slot Name / Load Menu
                            if slot.type == .none {
                                Menu {
                                    ForEach(FXTypeOption.allCases.filter { $0 != .none }) { fx in
                                        Button(fx.title) { engine.setMixerFXType(trackIndex: track.index, slotIndex: slotIdx, type: fx) }
                                    }
                                } label: {
                                    HStack {
                                        Text("+ Empty Slot")
                                            .font(.system(size: 9, weight: .medium, design: .rounded))
                                            .foregroundStyle(OpenRoomTheme.textMuted)
                                        Spacer()
                                    }
                                }
                                .menuStyle(.borderlessButton)
                                .menuIndicator(.hidden)
                            } else {
                                Button {
                                    engine.openFXEditor = OpenFXEditorRef(trackIndex: track.index, slotIndex: slotIdx)
                                } label: {
                                    HStack(spacing: 4) {
                                        Circle().fill(slot.type.accentColor).frame(width: 5, height: 5)
                                        Text(slot.type.title)
                                            .font(.system(size: 9, weight: .bold, design: .rounded))
                                            .foregroundStyle(slot.bypass ? OpenRoomTheme.textMuted : OpenRoomTheme.textPrimary)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Open Plugin Window") {
                                        engine.openFXEditor = OpenFXEditorRef(trackIndex: track.index, slotIndex: slotIdx)
                                    }
                                    if slotIdx > 0 {
                                        Button("Move Up") { engine.moveMixerFXSlot(trackIndex: track.index, from: slotIdx, to: slotIdx - 1) }
                                    }
                                    if slotIdx < 9 {
                                        Button("Move Down") { engine.moveMixerFXSlot(trackIndex: track.index, from: slotIdx, to: slotIdx + 1) }
                                    }
                                    Menu("Replace FX") {
                                        ForEach(FXTypeOption.allCases.filter { $0 != .none }) { fx in
                                            Button(fx.title) { engine.setMixerFXType(trackIndex: track.index, slotIndex: slotIdx, type: fx) }
                                        }
                                    }
                                    Divider()
                                    Button("Remove FX", role: .destructive) {
                                        engine.setMixerFXType(trackIndex: track.index, slotIndex: slotIdx, type: .none)
                                    }
                                }
                            }

                            // Wet/Dry Mix Tiny Knob
                            if slot.type != .none {
                                StripTinyKnob(
                                    value: Binding(
                                        get: { slot.wetDry },
                                        set: { v in engine.updateMixerFXSlot(trackIndex: track.index, slotIndex: slotIdx) { $0.wetDry = v } }
                                    ),
                                    range: 0...1,
                                    defaultVal: 1.0,
                                    accent: slot.type.accentColor,
                                    tooltip: "Wet/Dry Mix: \(Int(slot.wetDry * 100))%"
                                )

                                Button {
                                    engine.updateMixerFXSlot(trackIndex: track.index, slotIndex: slotIdx) { $0.bypass.toggle() }
                                } label: {
                                    GlassLED(isOn: !slot.bypass, color: OpenRoomTheme.emerald, width: 7, height: 7)
                                }
                                .buttonStyle(.plain)
                                .help("Bypass FX")
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            slot.type != .none ? slot.type.accentColor.opacity(0.08) : Color.black.opacity(0.24),
                            in: RoundedRectangle(cornerRadius: 5)
                        )
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
            }

            Divider().background(Color.white.opacity(0.10))

            // Built-in 3-Band Track EQ + Active Sends/Sidechain + PDC
            VStack(spacing: 5) {
                HStack(spacing: 12) {
                    GlassKnob(
                        label: "LOW",
                        value: Binding(get: { track.eqLowDb }, set: { v in engine.updateMixerTrack(track.index) { $0.eqLowDb = v } }),
                        range: -12...12, defaultValue: 0, accent: OpenRoomTheme.amber, size: 22, bipolar: true,
                        valueFormatter: { String(format: "%+.1f dB", $0) }
                    )
                    GlassKnob(
                        label: "MID",
                        value: Binding(get: { track.eqMidDb }, set: { v in engine.updateMixerTrack(track.index) { $0.eqMidDb = v } }),
                        range: -12...12, defaultValue: 0, accent: OpenRoomTheme.cyan, size: 22, bipolar: true,
                        valueFormatter: { String(format: "%+.1f dB", $0) }
                    )
                    GlassKnob(
                        label: "HIGH",
                        value: Binding(get: { track.eqHighDb }, set: { v in engine.updateMixerTrack(track.index) { $0.eqHighDb = v } }),
                        range: -12...12, defaultValue: 0, accent: OpenRoomTheme.emerald, size: 22, bipolar: true,
                        valueFormatter: { String(format: "%+.1f dB", $0) }
                    )
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("PDC")
                            .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(OpenRoomTheme.textMuted)
                        Text(String(format: "%.1fms", Double(track.pdcDelaySamples) / max(1, engine.sampleRate) * 1000.0))
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(track.pdcDelaySamples > 0 ? OpenRoomTheme.amber : OpenRoomTheme.textSecondary)
                    }
                }

                // Active Sends / Sidechain pills
                if track.index > 0 {
                    HStack(spacing: 4) {
                        let activeSends = track.sends.enumerated().filter { $0.element.destTrack >= 0 }
                        if activeSends.isEmpty {
                            Text("No Sends")
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundStyle(OpenRoomTheme.textMuted)
                        } else {
                            ForEach(activeSends, id: \.offset) { idx, send in
                                Button {
                                    engine.removeMixerSend(srcTrack: track.index, sendSlot: idx)
                                } label: {
                                    Text(send.isSidechain ? "SC→\(send.destTrack) ×" : "→\(send.destTrack) \(Int(send.amount * 100))% ×")
                                        .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(send.isSidechain ? OpenRoomTheme.cyan : OpenRoomTheme.violet)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 2)
                                        .background((send.isSidechain ? OpenRoomTheme.cyan : OpenRoomTheme.violet).opacity(0.16), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Spacer()
                        Menu {
                            Button("Send → Reverb Bus (124)") { engine.addOrUpdateSend(srcTrack: track.index, destTrack: 124, amount: 0.35, isSidechain: false) }
                            Button("Send → Delay Bus (125)") { engine.addOrUpdateSend(srcTrack: track.index, destTrack: 125, amount: 0.35, isSidechain: false) }
                            Divider()
                            Button("Sidechain → 808 Sub (4)") { engine.addOrUpdateSend(srcTrack: track.index, destTrack: 4, amount: 1.0, isSidechain: true) }
                            Button("Sidechain → 3xOsc Lead (5)") { engine.addOrUpdateSend(srcTrack: track.index, destTrack: 5, amount: 1.0, isSidechain: true) }
                        } label: {
                            Text("+ Send")
                                .font(.system(size: 8, weight: .bold, design: .rounded))
                                .foregroundStyle(OpenRoomTheme.amber)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(OpenRoomTheme.amber.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.24))
        }
    }
}
