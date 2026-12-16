import SwiftUI

/// Bespoke Floating Open Room Glass FX Plugin Window for Parametric EQ 2, Comp/Limiter, Reverb 2, Delay 3 & WaveShaper.
struct FXPluginWindowView: View {
    @ObservedObject var engine: AudioEngineBridge
    let trackIndex: Int
    let slotIndex: Int
    let onClose: () -> Void

    @State private var selectedEQBand: Int = 0

    private var slot: FXSlotModel {
        engine.mixerTracks[trackIndex].fxSlots[slotIndex]
    }

    private var trackName: String {
        engine.mixerTracks[trackIndex].name
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header Chrome
            HStack(spacing: 8) {
                Button {
                    engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.bypass.toggle() }
                } label: {
                    GlassLED(isOn: !slot.bypass, color: OpenRoomTheme.emerald, width: 9, height: 9)
                }
                .buttonStyle(.plain)

                Text(slot.type.title.uppercased())
                    .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(OpenRoomTheme.textPrimary)

                Text("•  \(trackName) (Slot \(slotIndex + 1))")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(slot.type.accentColor)

                Spacer()

                HStack(spacing: 5) {
                    Text("MIX \(Int(slot.wetDry * 100))%")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.textSecondary)
                    Slider(
                        value: Binding(
                            get: { Double(slot.wetDry) },
                            set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.wetDry = Float(v) } }
                        ),
                        in: 0...1
                    )
                    .tint(slot.type.accentColor)
                    .frame(width: 72)
                }

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(OpenRoomTheme.textSecondary)
                        .frame(width: 20, height: 20)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(slot.type.accentColor.opacity(0.15))

            Divider().background(Color.white.opacity(0.12))

            // Plugin-Specific Interactive Body
            switch slot.type {
            case .parametricEQ:
                parametricEQBody
            case .compLimiter:
                compLimiterBody
            case .reverb:
                reverbBody
            case .delay:
                delayBody
            case .waveShaper:
                waveShaperBody
            case .modulation:
                modulationBody
            case .grossBeat:
                grossBeatBody
            case .none:
                EmptyView()
            }
        }
        .frame(width: 560)
        .openRoomGlass(cornerRadius: 18, tint: OpenRoomTheme.glassFillElevated, accentGlow: slot.type.accentColor, elevated: true)
    }

    // MARK: - 1. Parametric EQ 2 (Live 16-Band Spectrum Heatmap + 7-Band Curve)

    private var parametricEQBody: some View {
        let bands = slot.eqBands
        let bIdx = min(max(selectedEQBand, 0), bands.count - 1)
        let activeBand = bands[bIdx]

        return VStack(spacing: 10) {
            // Live Spectrum Heatmap + Composite EQ Curve Canvas
            Canvas { ctx, size in
                let midY = size.height * 0.5

                // 0 dB center line
                var zero = Path()
                zero.move(to: CGPoint(x: 0, y: midY))
                zero.addLine(to: CGPoint(x: size.width, y: midY))
                ctx.stroke(zero, with: .color(.white.opacity(0.15)), lineWidth: 0.8)

                // Live 16-Band Spectrum Analyzer & Heatmap Glow
                let spec = engine.spectrum16
                let binW = size.width / CGFloat(max(1, spec.count))
                for i in 0..<spec.count {
                    let level = min(1.0, CGFloat(spec[i]) * 2.4)
                    let h = level * size.height * 0.92
                    let rect = CGRect(x: CGFloat(i) * binW + 2, y: size.height - h, width: max(4, binW - 4), height: h)
                    let heatColor = level > 0.6 ? OpenRoomTheme.amber : (level > 0.3 ? OpenRoomTheme.cyan : OpenRoomTheme.violet)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(heatColor.opacity(0.28 + 0.35 * level)))
                }

                // Composite 7-Band EQ Curve Approximation
                var curve = Path()
                let pts = 96
                for i in 0...pts {
                    let normX = Double(i) / Double(pts)
                    let freq = 20.0 * pow(1000.0, normX) // 20 Hz .. 20 kHz log
                    var totalDb: Double = 0
                    for b in bands where b.enabled {
                        let octDist = log2(max(20.0, freq) / max(20.0, Double(b.freqHz)))
                        switch b.type {
                        case .peak:
                            let width = max(0.15, 1.0 / Double(b.q))
                            totalDb += Double(b.gainDb) * exp(-(octDist * octDist) / (width * width))
                        case .lowShelf:
                            let s = 1.0 / (1.0 + exp(octDist * 3.0))
                            totalDb += Double(b.gainDb) * s
                        case .highShelf:
                            let s = 1.0 / (1.0 + exp(-octDist * 3.0))
                            totalDb += Double(b.gainDb) * s
                        case .lowPass:
                            if octDist > 0 { totalDb -= octDist * 14.0 }
                        case .highPass:
                            if octDist < 0 { totalDb += octDist * 14.0 }
                        case .notch:
                            totalDb -= 14.0 * exp(-(octDist * octDist) / 0.08)
                        case .bandPass:
                            totalDb -= abs(octDist) * 10.0
                        }
                    }
                    let y = midY - CGFloat(max(-16, min(16, totalDb)) / 16.0) * (size.height * 0.44)
                    let x = CGFloat(normX) * size.width
                    if i == 0 { curve.move(to: CGPoint(x: x, y: y)) } else { curve.addLine(to: CGPoint(x: x, y: y)) }
                }
                ctx.stroke(curve, with: .color(OpenRoomTheme.cyan), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))

                // Band Control Nodes (1..7)
                for (idx, b) in bands.enumerated() {
                    let nx = log10(max(20.0, Double(b.freqHz)) / 20.0) / 3.0
                    let x = CGFloat(min(max(nx, 0.02), 0.98)) * size.width
                    let y = midY - CGFloat(max(-15, min(15, b.gainDb)) / 15.0) * (size.height * 0.44)
                    let sel = (idx == bIdx)
                    let r: CGFloat = sel ? 8 : 6
                    let circle = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
                    ctx.fill(Path(ellipseIn: circle), with: .color(sel ? OpenRoomTheme.amber : OpenRoomTheme.cyan.opacity(0.85)))
                    ctx.stroke(Path(ellipseIn: circle), with: .color(.white), lineWidth: sel ? 1.8 : 0.8)
                    ctx.draw(Text("\(idx + 1)").font(.system(size: 8, weight: .heavy)).foregroundStyle(.black), at: CGPoint(x: x, y: y))
                }
            }
            .frame(height: 150)
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.9))

            // Band Selector Row + Controls
            HStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { i in
                    Button("Band \(i + 1)") { selectedEQBand = i }
                        .buttonStyle(.plain)
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(selectedEQBand == i ? .black : OpenRoomTheme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(selectedEQBand == i ? OpenRoomTheme.amber : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                }
                Spacer()
            }

            HStack(spacing: 14) {
                Picker("Type", selection: Binding(
                    get: { activeBand.type },
                    set: { t in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.eqBands[bIdx].type = t } }
                )) {
                    ForEach(BiquadTypeOption.allCases) { t in Text(t.shortName).tag(t) }
                }
                .frame(width: 110)

                GlassKnob(
                    label: "FREQ",
                    value: Binding(
                        get: { Float(log10(max(20.0, Double(activeBand.freqHz)) / 20.0) / 3.0) },
                        set: { norm in
                            let hz = Float(20.0 * pow(1000.0, Double(norm)))
                            engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.eqBands[bIdx].freqHz = hz }
                        }
                    ),
                    range: 0...1, defaultValue: 0.5, accent: OpenRoomTheme.cyan, size: 30,
                    valueFormatter: { v in "\(Int(20.0 * pow(1000.0, Double(v)))) Hz" }
                )
                GlassKnob(
                    label: "GAIN",
                    value: Binding(
                        get: { activeBand.gainDb },
                        set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.eqBands[bIdx].gainDb = v } }
                    ),
                    range: -15...15, defaultValue: 0, accent: OpenRoomTheme.amber, size: 30, bipolar: true,
                    valueFormatter: { String(format: "%+.1f dB", $0) }
                )
                GlassKnob(
                    label: "Q",
                    value: Binding(
                        get: { activeBand.q },
                        set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.eqBands[bIdx].q = v } }
                    ),
                    range: 0.25...8.0, defaultValue: 1.0, accent: OpenRoomTheme.emerald, size: 30,
                    valueFormatter: { String(format: "%.2f", $0) }
                )
                Spacer()
                Text("\(Int(activeBand.freqHz)) Hz • \(String(format: "%+.1f dB", activeBand.gainDb))")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.cyan)
            }
            .padding(10)
            .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(14)
    }

    // MARK: - 2. Compressor & Limiter (Live Gain Reduction Graph + Sidechain)

    private var compLimiterBody: some View {
        let latestGR = engine.fxGainReductionHistory.last ?? 0

        return VStack(spacing: 12) {
            // Mode & Sidechain Row
            HStack(spacing: 8) {
                ForEach([(0, "Limiter"), (1, "Compressor"), (2, "Soft Clipper")], id: \.0) { code, title in
                    Button(title) {
                        engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.compMode = Int32(code) }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(slot.compMode == Int32(code) ? .black : OpenRoomTheme.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(slot.compMode == Int32(code) ? OpenRoomTheme.amber : Color.white.opacity(0.06), in: Capsule())
                }
                Spacer()
                Button {
                    engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.compUseSidechain.toggle() }
                } label: {
                    Label(slot.compUseSidechain ? "Sidechain ON" : "Sidechain OFF", systemImage: "arrow.triangle.branch")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(slot.compUseSidechain ? .black : OpenRoomTheme.cyan)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(slot.compUseSidechain ? OpenRoomTheme.cyan : OpenRoomTheme.cyan.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            // Live Scrolling Gain Reduction Graph
            Canvas { ctx, size in
                let hist = engine.fxGainReductionHistory
                let stepX = size.width / CGFloat(max(1, hist.count - 1))
                var grPath = Path()
                grPath.move(to: CGPoint(x: 0, y: 0))
                for i in 0..<hist.count {
                    let db = min(0, max(-24, Double(hist[i])))
                    let y = CGFloat(-db / 24.0) * size.height
                    grPath.addLine(to: CGPoint(x: CGFloat(i) * stepX, y: y))
                }
                var fillPath = grPath
                fillPath.addLine(to: CGPoint(x: size.width, y: 0))
                fillPath.closeSubpath()
                ctx.fill(fillPath, with: .color(OpenRoomTheme.amber.opacity(0.28)))
                ctx.stroke(grPath, with: .color(OpenRoomTheme.amber), lineWidth: 2)

                ctx.draw(
                    Text(String(format: "GR: %.1f dB", latestGR))
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.amber),
                    at: CGPoint(x: size.width - 10, y: size.height - 14),
                    anchor: .trailing
                )
            }
            .frame(height: 110)
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.9))

            // Knobs
            HStack(spacing: 18) {
                GlassKnob(label: "THRESH", value: Binding(get: { slot.compThresholdDb }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.compThresholdDb = v } }), range: -36...0, defaultValue: -6, accent: OpenRoomTheme.amber, size: 32, valueFormatter: { String(format: "%.1f dB", $0) })
                GlassKnob(label: "RATIO", value: Binding(get: { slot.compRatio }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.compRatio = v } }), range: 1...20, defaultValue: 4, accent: OpenRoomTheme.cyan, size: 32, valueFormatter: { String(format: "%.1f:1", $0) })
                GlassKnob(label: "ATTACK", value: Binding(get: { slot.compAttackMs }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.compAttackMs = v } }), range: 0.5...100, defaultValue: 8, accent: OpenRoomTheme.emerald, size: 32, valueFormatter: { String(format: "%.1f ms", $0) })
                GlassKnob(label: "RELEASE", value: Binding(get: { slot.compReleaseMs }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.compReleaseMs = v } }), range: 15...800, defaultValue: 110, accent: OpenRoomTheme.emerald, size: 32, valueFormatter: { String(format: "%.0f ms", $0) })
                GlassKnob(label: "MAKEUP", value: Binding(get: { slot.compMakeupDb }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.compMakeupDb = v } }), range: -6...18, defaultValue: 0, accent: OpenRoomTheme.magenta, size: 32, bipolar: true, valueFormatter: { String(format: "%+.1f dB", $0) })
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(14)
    }

    // MARK: - 3. Reverb 2

    private var reverbBody: some View {
        VStack(spacing: 12) {
            Canvas { ctx, size in
                let preFrac = CGFloat(slot.revPreDelayMs / 100.0) * 0.22
                let startX = preFrac * size.width
                let decayRate = max(1.2, 7.5 - Double(slot.revRoomSize) * 6.0)
                var env = Path()
                env.move(to: CGPoint(x: startX, y: size.height))
                for i in 0...64 {
                    let t = Double(i) / 64.0
                    let x = startX + CGFloat(t) * (size.width - startX)
                    let amp = exp(-t * decayRate)
                    let y = size.height - CGFloat(amp) * (size.height * 0.85)
                    env.addLine(to: CGPoint(x: x, y: y))
                }
                env.addLine(to: CGPoint(x: size.width, y: size.height))
                env.closeSubpath()
                ctx.fill(env, with: .color(OpenRoomTheme.violet.opacity(0.32)))
                ctx.stroke(env, with: .color(OpenRoomTheme.violet), lineWidth: 2)
            }
            .frame(height: 105)
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.9))

            HStack(spacing: 18) {
                GlassKnob(label: "SIZE", value: Binding(get: { slot.revRoomSize }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.revRoomSize = v } }), range: 0.1...0.96, defaultValue: 0.72, accent: OpenRoomTheme.violet, size: 32)
                GlassKnob(label: "DAMP", value: Binding(get: { slot.revDampening }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.revDampening = v } }), range: 0...0.92, defaultValue: 0.35, accent: OpenRoomTheme.cyan, size: 32)
                GlassKnob(label: "PRE-DLY", value: Binding(get: { slot.revPreDelayMs }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.revPreDelayMs = v } }), range: 0...100, defaultValue: 14, accent: OpenRoomTheme.amber, size: 32, valueFormatter: { "\(Int($0)) ms" })
                GlassKnob(label: "WIDTH", value: Binding(get: { slot.revWidth }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.revWidth = v } }), range: 0...1, defaultValue: 0.85, accent: OpenRoomTheme.emerald, size: 32)
                GlassKnob(label: "HI-CUT", value: Binding(get: { slot.revHighCut }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.revHighCut = v } }), range: 0.05...1, defaultValue: 0.78, accent: OpenRoomTheme.magenta, size: 32)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(14)
    }

    // MARK: - 4. Delay 3 (Tempo-Synced Stereo & Ping-Pong)

    private var delayBody: some View {
        let syncOptions: [(String, Float)] = [("1/16", 0.25), ("1/8", 0.5), ("1/8D", 0.75), ("1/4", 1.0), ("1/3", 0.667)]

        return VStack(spacing: 12) {
            HStack(spacing: 6) {
                Text("TEMPO SYNC")
                    .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.textMuted)
                ForEach(syncOptions, id: \.0) { label, beats in
                    let active = abs(slot.dlyBeats - beats) < 0.02
                    Button(label) {
                        engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.dlyBeats = beats }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(active ? .black : OpenRoomTheme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(active ? OpenRoomTheme.emerald : Color.white.opacity(0.06), in: Capsule())
                }
                Spacer()
                Button(slot.dlyPingPong ? "Ping-Pong ON" : "Stereo") {
                    engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.dlyPingPong.toggle() }
                }
                .buttonStyle(.plain)
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .foregroundStyle(slot.dlyPingPong ? .black : OpenRoomTheme.cyan)
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(slot.dlyPingPong ? OpenRoomTheme.cyan : OpenRoomTheme.cyan.opacity(0.15), in: Capsule())
            }

            // Visual Delay Tap Decay Canvas
            Canvas { ctx, size in
                let taps = 8
                let midY = size.height * 0.5
                for t in 0..<taps {
                    let x = CGFloat(t + 1) / CGFloat(taps + 1) * size.width
                    let amp = pow(Double(slot.dlyFeedback), Double(t))
                    let h = CGFloat(amp) * (size.height * 0.42)
                    let isRight = slot.dlyPingPong && (t % 2 == 1)
                    let rect = CGRect(x: x - 5, y: isRight ? midY : midY - h, width: 10, height: h)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color((isRight ? OpenRoomTheme.cyan : OpenRoomTheme.emerald).opacity(0.85)))
                }
            }
            .frame(height: 95)
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.9))

            HStack(spacing: 18) {
                GlassKnob(label: "FEEDBACK", value: Binding(get: { slot.dlyFeedback }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.dlyFeedback = v } }), range: 0...0.90, defaultValue: 0.38, accent: OpenRoomTheme.emerald, size: 32)
                GlassKnob(label: "FILTER", value: Binding(get: { slot.dlyFilterCutoff }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.dlyFilterCutoff = v } }), range: 0.05...1, defaultValue: 0.65, accent: OpenRoomTheme.cyan, size: 32)
                GlassKnob(label: "DRIVE", value: Binding(get: { slot.dlyDrive }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.dlyDrive = v } }), range: 0...1, defaultValue: 0.14, accent: OpenRoomTheme.amber, size: 32)
                GlassKnob(label: "WOW", value: Binding(get: { slot.dlyWowDepth }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.dlyWowDepth = v } }), range: 0...1, defaultValue: 0.08, accent: OpenRoomTheme.violet, size: 32)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(14)
    }

    // MARK: - 5. WaveShaper / Distortion

    private var waveShaperBody: some View {
        let modes: [(Int32, String)] = [(0, "Soft Clip"), (1, "Overdrive"), (2, "Tube"), (3, "Bitcrush"), (4, "Foldback")]

        return VStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(modes, id: \.0) { code, label in
                    Button(label) {
                        engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.wsMode = code }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(slot.wsMode == code ? .black : OpenRoomTheme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(slot.wsMode == code ? OpenRoomTheme.magenta : Color.white.opacity(0.06), in: Capsule())
                }
                Spacer()
            }

            // Live Non-Linear Transfer Function Canvas (-1..+1 -> -1..+1)
            Canvas { ctx, size in
                var diag = Path()
                diag.move(to: CGPoint(x: 0, y: size.height))
                diag.addLine(to: CGPoint(x: size.width, y: 0))
                ctx.stroke(diag, with: .color(.white.opacity(0.12)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                var curve = Path()
                let pre = 1.0 + Double(slot.wsDrive) * 11.0
                for i in 0...96 {
                    let t = Double(i) / 96.0
                    let xIn = (t * 2.0 - 1.0) * pre
                    let yOut: Double
                    switch slot.wsMode {
                    case 1: yOut = min(0.92, max(-0.92, xIn * 0.85))
                    case 2: yOut = xIn >= 0 ? tanh(xIn * 1.15) : tanh(xIn * 0.80) * 0.92
                    case 3:
                        let lv = pow(2.0, Double(max(2, min(16, slot.wsCrushBits))))
                        yOut = round(min(1, max(-1, xIn)) * lv) / lv
                    case 4:
                        var v = min(4, max(-4, xIn))
                        while v > 1 || v < -1 { v = v > 1 ? 2 - v : -2 - v }
                        yOut = v
                    default: yOut = tanh(xIn)
                    }
                    let px = CGFloat(t) * size.width
                    let py = size.height * 0.5 - CGFloat(yOut) * (size.height * 0.44)
                    if i == 0 { curve.move(to: CGPoint(x: px, y: py)) } else { curve.addLine(to: CGPoint(x: px, y: py)) }
                }
                ctx.stroke(curve, with: .color(OpenRoomTheme.magenta), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            }
            .frame(height: 115)
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.9))

            HStack(spacing: 22) {
                GlassKnob(label: "DRIVE", value: Binding(get: { slot.wsDrive }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.wsDrive = v } }), range: 0...1, defaultValue: 0.35, accent: OpenRoomTheme.magenta, size: 32)
                GlassKnob(label: "BITS", value: Binding(get: { slot.wsCrushBits }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.wsCrushBits = v } }), range: 2...16, defaultValue: 12, accent: OpenRoomTheme.cyan, size: 32, valueFormatter: { "\(Int($0))-bit" })
                GlassKnob(label: "OUTPUT", value: Binding(get: { slot.wsOutputGain }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.wsOutputGain = v } }), range: 0...1.5, defaultValue: 0.85, accent: OpenRoomTheme.amber, size: 32)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(14)
    }

    // MARK: - 6. Modulation FX (Chorus / Flanger / Phaser)

    private var modulationBody: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach([(0, "Chorus"), (1, "Flanger"), (2, "Phaser")], id: \.0) { code, label in
                    Button(label) {
                        engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.modMode = Int32(code) }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(slot.modMode == Int32(code) ? .black : OpenRoomTheme.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(slot.modMode == Int32(code) ? OpenRoomTheme.cyan : Color.white.opacity(0.06), in: Capsule())
                }
                Spacer()
            }

            // Dual Stereo LFO Sweep Visualization
            Canvas { ctx, size in
                let midY = size.height * 0.5
                var lPath = Path(), rPath = Path()
                for i in 0...96 {
                    let t = Double(i) / 96.0
                    let x = CGFloat(t) * size.width
                    let yL = midY - CGFloat(sin(t * .pi * 2.0 * Double(max(0.5, slot.modRateHz))) * Double(slot.modDepth)) * (size.height * 0.38)
                    let yR = midY - CGFloat(sin(t * .pi * 2.0 * Double(max(0.5, slot.modRateHz)) + Double(slot.modStereoSpread) * 1.57) * Double(slot.modDepth)) * (size.height * 0.38)
                    if i == 0 { lPath.move(to: CGPoint(x: x, y: yL)); rPath.move(to: CGPoint(x: x, y: yR)) }
                    else { lPath.addLine(to: CGPoint(x: x, y: yL)); rPath.addLine(to: CGPoint(x: x, y: yR)) }
                }
                ctx.stroke(lPath, with: .color(OpenRoomTheme.cyan), lineWidth: 2)
                ctx.stroke(rPath, with: .color(OpenRoomTheme.magenta.opacity(0.85)), lineWidth: 2)
            }
            .frame(height: 95)
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.9))

            HStack(spacing: 20) {
                GlassKnob(label: "RATE", value: Binding(get: { slot.modRateHz }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.modRateHz = v } }), range: 0.05...8.0, defaultValue: 0.85, accent: OpenRoomTheme.cyan, size: 32, valueFormatter: { String(format: "%.2f Hz", $0) })
                GlassKnob(label: "DEPTH", value: Binding(get: { slot.modDepth }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.modDepth = v } }), range: 0...1, defaultValue: 0.55, accent: OpenRoomTheme.amber, size: 32)
                GlassKnob(label: "FEEDBK", value: Binding(get: { slot.modFeedback }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.modFeedback = v } }), range: 0...0.88, defaultValue: 0.35, accent: OpenRoomTheme.magenta, size: 32)
                GlassKnob(label: "SPREAD", value: Binding(get: { slot.modStereoSpread }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.modStereoSpread = v } }), range: 0...1, defaultValue: 0.70, accent: OpenRoomTheme.emerald, size: 32)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(14)
    }

    // MARK: - 7. Time / Volume Modulator (Gross Beat)

    private var grossBeatBody: some View {
        let timePresets: [(Int32, String)] = [(0, "Bypass"), (1, "Half-Time"), (2, "Tape Stop"), (3, "Stutter 1/8"), (4, "Reverse"), (5, "Scratch")]
        let volPresets: [(Int32, String)] = [(0, "Bypass"), (1, "Sidechain 1/4"), (2, "Trance Gate"), (3, "Off-Beat"), (4, "Tremolo")]

        return VStack(spacing: 10) {
            // Beat-Synced Time & Volume Envelope Matrix Canvas
            Canvas { ctx, size in
                // 4-beat grid
                for b in 1..<4 {
                    let x = CGFloat(b) / 4.0 * size.width
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                    ctx.stroke(p, with: .color(.white.opacity(0.12)), lineWidth: 0.8)
                }

                // Time Curve (amber)
                var tPath = Path()
                for i in 0...64 {
                    let u = Double(i) / 64.0
                    let yNorm: Double
                    switch slot.gbTimePreset {
                    case 1: yNorm = 1.0 - (u.truncatingRemainder(dividingBy: 0.5)) * 1.0 // Half-time ramp
                    case 2: yNorm = u < 0.5 ? 1.0 : max(0.05, 1.0 - pow((u - 0.5) * 2.0, 2.0))
                    case 3: yNorm = (Int(u * 8) % 2 == 0) ? 0.9 : 0.45
                    case 4: yNorm = u.truncatingRemainder(dividingBy: 0.25) * 4.0
                    case 5: yNorm = 0.5 + 0.4 * cos(u * .pi * 8.0)
                    default: yNorm = 1.0
                    }
                    let pt = CGPoint(x: CGFloat(u) * size.width, y: size.height - CGFloat(yNorm) * (size.height * 0.85) - 6)
                    if i == 0 { tPath.move(to: pt) } else { tPath.addLine(to: pt) }
                }
                ctx.stroke(tPath, with: .color(OpenRoomTheme.amber), lineWidth: 2.2)

                // Volume Curve (emerald)
                var vPath = Path()
                for i in 0...64 {
                    let u = Double(i) / 64.0
                    let beatF = (u * 4.0).truncatingRemainder(dividingBy: 1.0)
                    let g: Double
                    switch slot.gbVolumePreset {
                    case 1: g = pow(beatF, 0.45)
                    case 2: g = ((beatF * 4.0).truncatingRemainder(dividingBy: 1.0) < 0.55) ? 1.0 : 0.08
                    case 3: g = (beatF > 0.45 && beatF < 0.72) ? 0.12 : 1.0
                    case 4: g = 0.55 + 0.45 * sin(beatF * .pi * 4.0)
                    default: g = 1.0
                    }
                    let pt = CGPoint(x: CGFloat(u) * size.width, y: size.height - CGFloat(g) * (size.height * 0.85) - 6)
                    if i == 0 { vPath.move(to: pt) } else { vPath.addLine(to: pt) }
                }
                ctx.stroke(vPath, with: .color(OpenRoomTheme.emerald), lineWidth: 1.8)

                // Live 1-Bar Playhead
                let phX = CGFloat((engine.ppqPosition.truncatingRemainder(dividingBy: 4.0)) / 4.0) * size.width
                var ph = Path()
                ph.move(to: CGPoint(x: phX, y: 0)); ph.addLine(to: CGPoint(x: phX, y: size.height))
                ctx.stroke(ph, with: .color(.white.opacity(0.85)), lineWidth: 1.5)
            }
            .frame(height: 110)
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.9))

            // Time & Volume Preset Matrices + Mix Knobs
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("TIME SLOT (AMBER)")
                        .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.amber)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                        ForEach(timePresets, id: \.0) { code, label in
                            Button(label) {
                                engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.gbTimePreset = code }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(slot.gbTimePreset == code ? .black : OpenRoomTheme.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 22)
                            .background(slot.gbTimePreset == code ? OpenRoomTheme.amber : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                        }
                    }
                }
                .padding(8)
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 5) {
                    Text("VOLUME SLOT (EMERALD)")
                        .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.emerald)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                        ForEach(volPresets, id: \.0) { code, label in
                            Button(label) {
                                engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.gbVolumePreset = code }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(slot.gbVolumePreset == code ? .black : OpenRoomTheme.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 22)
                            .background(slot.gbVolumePreset == code ? OpenRoomTheme.emerald : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                        }
                    }
                }
                .padding(8)
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))

                VStack(spacing: 10) {
                    GlassKnob(label: "TIME", value: Binding(get: { slot.gbTimeMix }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.gbTimeMix = v } }), range: 0...1, defaultValue: 1, accent: OpenRoomTheme.amber, size: 28)
                    GlassKnob(label: "VOL", value: Binding(get: { slot.gbVolMix }, set: { v in engine.updateMixerFXSlot(trackIndex: trackIndex, slotIndex: slotIndex) { $0.gbVolMix = v } }), range: 0...1, defaultValue: 1, accent: OpenRoomTheme.emerald, size: 28)
                }
                .padding(8)
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(14)
    }
}
