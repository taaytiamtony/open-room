import SwiftUI

/// Floating Open Room Glass Instrument Window for Sampler & 3xOsc channels.
struct InstrumentEditorView: View {
    @ObservedObject var engine: AudioEngineBridge
    let channel: ChannelModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                GlassLED(isOn: !channel.muted, color: channel.color, width: 8, height: 8)
                Image(systemName: channel.type == .sampler ? "waveform" : "dial.medium.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(channel.color)
                Text(channel.name.uppercased())
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(OpenRoomTheme.textPrimary)
                Text("•  \(channel.type.title)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(channel.color)

                Spacer()

                // Test Note Audition Button
                Button {
                    engine.triggerChannelPreview(id: channel.id, midiNote: 60)
                } label: {
                    Label("Play C4", systemImage: "play.circle.fill")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(OpenRoomTheme.emerald)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(OpenRoomTheme.emerald.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)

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
            .background(channel.color.opacity(0.14))

            Divider().background(Color.white.opacity(0.12))

            // Body: All 6 Open Room Native Generators
            switch channel.type {
            case .sampler:
                samplerBody
            case .threeOsc:
                threeOscBody
            case .openSynth:
                openSynthBody
            case .drumPadRack:
                drumPadRackBody
            case .loopSlicer:
                loopSlicerBody
            case .layer:
                layerBody
            }
        }
        .frame(width: 580)
        .openRoomGlass(cornerRadius: 18, tint: OpenRoomTheme.glassFillElevated, accentGlow: channel.color, elevated: true)
    }

    // MARK: - Sampler Editor (Waveform, Trim, Reverse/Normalize, Cut Groups, Filter, DAHDSR)

    private var samplerBody: some View {
        let cfg = channel.samplerSettings

        return VStack(spacing: 12) {
            // Sample File & Waveform Preview
            VStack(spacing: 6) {
                HStack {
                    Image(systemName: "doc.badge.gearshape")
                        .font(.system(size: 10.5))
                        .foregroundStyle(OpenRoomTheme.cyan)
                    Text(channel.sampleName)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    Button("Load Sample...") {
                        engine.pickSampleFileForChannel(id: channel.id)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(OpenRoomTheme.cyan)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(OpenRoomTheme.cyan.opacity(0.16), in: RoundedRectangle(cornerRadius: 6))
                }

                // Waveform Canvas with Trim Start / End visual markers
                Canvas { ctx, size in
                    let midY = size.height * 0.5
                    let peaks = channel.samplePeaks
                    if !peaks.isEmpty {
                        let w = size.width / CGFloat(peaks.count)
                        for i in 0..<peaks.count {
                            let idx = cfg.reverse ? (peaks.count - 1 - i) : i
                            let h = max(2, CGFloat(min(1, peaks[idx])) * size.height * 0.88)
                            let rect = CGRect(x: CGFloat(i) * w, y: midY - h * 0.5, width: max(1.5, w - 1), height: h)
                            ctx.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(channel.color.opacity(0.85)))
                        }
                    }
                    // Shaded trimmed-out areas
                    let startX = CGFloat(cfg.trimStart) * size.width
                    let endX = CGFloat(cfg.trimEnd) * size.width
                    if startX > 0 {
                        ctx.fill(Path(CGRect(x: 0, y: 0, width: startX, height: size.height)), with: .color(.black.opacity(0.55)))
                    }
                    if endX < size.width {
                        ctx.fill(Path(CGRect(x: endX, y: 0, width: size.width - endX, height: size.height)), with: .color(.black.opacity(0.55)))
                    }
                }
                .frame(height: 68)
                .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.9))
                .dropDestination(for: String.self) { items, _ in
                    guard let path = items.first else { return false }
                    engine.loadSample(url: URL(fileURLWithPath: path), intoChannel: channel.id)
                    return true
                }
            }

            // Sample Modifiers + Cut Groups + Swing Mix
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("SAMPLE & PRECOMPUTED")
                        .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.textMuted)
                    HStack(spacing: 6) {
                        togglePill("Reverse", isOn: cfg.reverse, color: OpenRoomTheme.amber) {
                            engine.updateSamplerSettings(channelID: channel.id) { $0.reverse.toggle() }
                        }
                        togglePill("Normalize", isOn: cfg.normalize, color: OpenRoomTheme.cyan) {
                            engine.updateSamplerSettings(channelID: channel.id) { $0.normalize.toggle() }
                        }
                    }
                    HStack(spacing: 12) {
                        GlassKnob(
                            label: "START",
                            value: Binding(
                                get: { cfg.trimStart },
                                set: { v in engine.updateSamplerSettings(channelID: channel.id) { $0.trimStart = min(v, $0.trimEnd - 0.05) } }
                            ),
                            range: 0...0.9,
                            defaultValue: 0,
                            accent: OpenRoomTheme.cyan,
                            size: 28
                        )
                        GlassKnob(
                            label: "END",
                            value: Binding(
                                get: { cfg.trimEnd },
                                set: { v in engine.updateSamplerSettings(channelID: channel.id) { $0.trimEnd = max(v, $0.trimStart + 0.05) } }
                            ),
                            range: 0.1...1.0,
                            defaultValue: 1.0,
                            accent: OpenRoomTheme.cyan,
                            size: 28
                        )
                        GlassKnob(
                            label: "SWING",
                            value: Binding(
                                get: { channel.swingMix },
                                set: { engine.updateChannelMix(channelID: channel.id, swingMix: $0) }
                            ),
                            range: 0...1.0,
                            defaultValue: 1.0,
                            accent: OpenRoomTheme.amber,
                            size: 28
                        )
                    }
                }
                .padding(10)
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))

                // Cut Groups (Cut / Cut By — essential for 808 & Hi-Hats!)
                VStack(alignment: .leading, spacing: 6) {
                    Text("CUT GROUP (808 / HATS)")
                        .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.textMuted)
                    togglePill("Cut Itself", isOn: channel.cutItself, color: OpenRoomTheme.amber) {
                        engine.toggleCutItself(channelID: channel.id)
                    }
                    HStack(spacing: 8) {
                        Stepper("Cut: \(channel.cutGroup)", value: Binding(
                            get: { channel.cutGroup },
                            set: { engine.updateChannelMix(channelID: channel.id, cutGroup: $0) }
                        ), in: 0...16)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))

                        Stepper("By: \(channel.cutByGroup)", value: Binding(
                            get: { channel.cutByGroup },
                            set: { engine.updateChannelMix(channelID: channel.id, cutByGroup: $0) }
                        ), in: 0...16)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
            }

            // Filter + DAHDSR Volume Envelope
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("FILTER (SVF LP)")
                        .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.textMuted)
                    HStack(spacing: 12) {
                        GlassKnob(
                            label: "CUTOFF",
                            value: Binding(
                                get: { cfg.filterCutoff },
                                set: { v in engine.updateSamplerSettings(channelID: channel.id) { $0.filterCutoff = v } }
                            ),
                            range: 0...1,
                            defaultValue: 1.0,
                            accent: OpenRoomTheme.emerald,
                            size: 30
                        )
                        GlassKnob(
                            label: "RES",
                            value: Binding(
                                get: { cfg.filterRes },
                                set: { v in engine.updateSamplerSettings(channelID: channel.id) { $0.filterRes = v } }
                            ),
                            range: 0...0.92,
                            defaultValue: 0.08,
                            accent: OpenRoomTheme.emerald,
                            size: 30
                        )
                    }
                }
                .padding(10)
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("VOLUME ENVELOPE (DAHDSR)")
                            .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                            .foregroundStyle(OpenRoomTheme.textMuted)
                        Spacer()
                        togglePill(cfg.envEnabled ? "ON" : "OFF", isOn: cfg.envEnabled, color: OpenRoomTheme.emerald) {
                            engine.updateSamplerSettings(channelID: channel.id) { $0.envEnabled.toggle() }
                        }
                    }
                    HStack(spacing: 10) {
                        GlassKnob(label: "DEL", value: Binding(get: { cfg.envDelay }, set: { v in engine.updateSamplerSettings(channelID: channel.id) { $0.envDelay = v } }), range: 0...0.5, defaultValue: 0, accent: OpenRoomTheme.cyan, size: 28)
                        GlassKnob(label: "ATT", value: Binding(get: { cfg.envAttack }, set: { v in engine.updateSamplerSettings(channelID: channel.id) { $0.envAttack = v } }), range: 0.001...0.8, defaultValue: 0.002, accent: OpenRoomTheme.cyan, size: 28)
                        GlassKnob(label: "HOLD", value: Binding(get: { cfg.envHold }, set: { v in engine.updateSamplerSettings(channelID: channel.id) { $0.envHold = v } }), range: 0...0.8, defaultValue: 0, accent: OpenRoomTheme.cyan, size: 28)
                        GlassKnob(label: "DEC", value: Binding(get: { cfg.envDecay }, set: { v in engine.updateSamplerSettings(channelID: channel.id) { $0.envDecay = v } }), range: 0.01...1.5, defaultValue: 0.22, accent: OpenRoomTheme.amber, size: 28)
                        GlassKnob(label: "SUS", value: Binding(get: { cfg.envSustain }, set: { v in engine.updateSamplerSettings(channelID: channel.id) { $0.envSustain = v } }), range: 0...1.0, defaultValue: 0.72, accent: OpenRoomTheme.amber, size: 28)
                        GlassKnob(label: "REL", value: Binding(get: { cfg.envRelease }, set: { v in engine.updateSamplerSettings(channelID: channel.id) { $0.envRelease = v } }), range: 0.005...1.5, defaultValue: 0.14, accent: OpenRoomTheme.magenta, size: 28)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(14)
    }

    // MARK: - 3xOsc Synthesizer Editor

    private var threeOscBody: some View {
        let cfg = channel.threeOscSettings

        return VStack(spacing: 10) {
            // Preset Bar
            HStack(spacing: 6) {
                Text("PRESETS")
                    .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.textMuted)
                ForEach(["Glass Lead", "Deep Sub", "Pluck Arp", "Acid Square", "Warm Pad"], id: \.self) { name in
                    Button(name) {
                        engine.updateThreeOscSettings(channelID: channel.id) { $0 = ThreeOscSettings.preset(name) }
                        engine.triggerChannelPreview(id: channel.id, midiNote: 60)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(OpenRoomTheme.textPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Color.white.opacity(0.07), in: Capsule())
                }
                Spacer()
            }

            // 3 Oscillator Rows
            oscRow(index: 1, unit: cfg.osc1, showMix: false, amToggle: nil) { mutate in
                engine.updateThreeOscSettings(channelID: channel.id) { mutate(&$0.osc1) }
            }
            oscRow(index: 2, unit: cfg.osc2, showMix: true, amToggle: nil) { mutate in
                engine.updateThreeOscSettings(channelID: channel.id) { mutate(&$0.osc2) }
            }
            oscRow(index: 3, unit: cfg.osc3, showMix: true, amToggle: Binding(
                get: { cfg.amOsc3 },
                set: { v in engine.updateThreeOscSettings(channelID: channel.id) { $0.amOsc3 = v } }
            )) { mutate in
                engine.updateThreeOscSettings(channelID: channel.id) { mutate(&$0.osc3) }
            }

            // Filter + Envelope
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("FILTER")
                        .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.textMuted)
                    HStack(spacing: 10) {
                        GlassKnob(label: "CUT", value: Binding(get: { cfg.filterCutoff }, set: { v in engine.updateThreeOscSettings(channelID: channel.id) { $0.filterCutoff = v } }), range: 0...1, defaultValue: 0.72, accent: OpenRoomTheme.emerald, size: 28)
                        GlassKnob(label: "RES", value: Binding(get: { cfg.filterRes }, set: { v in engine.updateThreeOscSettings(channelID: channel.id) { $0.filterRes = v } }), range: 0...0.92, defaultValue: 0.22, accent: OpenRoomTheme.emerald, size: 28)
                    }
                }
                .padding(9)
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 5) {
                    Text("DAHDSR ENVELOPE")
                        .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.textMuted)
                    HStack(spacing: 10) {
                        GlassKnob(label: "ATT", value: Binding(get: { cfg.envAttack }, set: { v in engine.updateThreeOscSettings(channelID: channel.id) { $0.envAttack = v } }), range: 0.001...0.8, defaultValue: 0.008, accent: OpenRoomTheme.cyan, size: 28)
                        GlassKnob(label: "HOLD", value: Binding(get: { cfg.envHold }, set: { v in engine.updateThreeOscSettings(channelID: channel.id) { $0.envHold = v } }), range: 0...0.5, defaultValue: 0.01, accent: OpenRoomTheme.cyan, size: 28)
                        GlassKnob(label: "DEC", value: Binding(get: { cfg.envDecay }, set: { v in engine.updateThreeOscSettings(channelID: channel.id) { $0.envDecay = v } }), range: 0.01...1.5, defaultValue: 0.24, accent: OpenRoomTheme.amber, size: 28)
                        GlassKnob(label: "SUS", value: Binding(get: { cfg.envSustain }, set: { v in engine.updateThreeOscSettings(channelID: channel.id) { $0.envSustain = v } }), range: 0...1, defaultValue: 0.50, accent: OpenRoomTheme.amber, size: 28)
                        GlassKnob(label: "REL", value: Binding(get: { cfg.envRelease }, set: { v in engine.updateThreeOscSettings(channelID: channel.id) { $0.envRelease = v } }), range: 0.005...1.5, defaultValue: 0.20, accent: OpenRoomTheme.magenta, size: 28)
                    }
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(14)
    }

    private func oscRow(
        index: Int,
        unit: OscUnitSettings,
        showMix: Bool,
        amToggle: Binding<Bool>?,
        update: @escaping ((inout OscUnitSettings) -> Void) -> Void
    ) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text("OSC \(index)")
                        .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.amber)
                    togglePill("INV", isOn: unit.invertPhase, color: OpenRoomTheme.magenta) {
                        update { $0.invertPhase.toggle() }
                    }
                    if let amToggle {
                        togglePill("AM", isOn: amToggle.wrappedValue, color: OpenRoomTheme.cyan) {
                            amToggle.wrappedValue.toggle()
                        }
                    }
                }

                // Waveform pills
                HStack(spacing: 3) {
                    ForEach(OscWaveformOption.allCases) { wf in
                        let sel = unit.waveform == wf
                        Button {
                            update { $0.waveform = wf }
                        } label: {
                            Text(wf.shortName)
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .foregroundStyle(sel ? .black : OpenRoomTheme.textSecondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 3)
                                .background(sel ? OpenRoomTheme.emerald : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Spacer()

            GlassKnob(
                label: "CRS",
                value: Binding(get: { Float(unit.coarseSemitones) }, set: { v in update { $0.coarseSemitones = Int32(v.rounded()) } }),
                range: -24...24,
                defaultValue: 0,
                accent: OpenRoomTheme.amber,
                size: 27,
                bipolar: true,
                valueFormatter: { "\(Int($0.rounded())) st" }
            )
            GlassKnob(
                label: "FINE",
                value: Binding(get: { unit.fineCents }, set: { v in update { $0.fineCents = v } }),
                range: -100...100,
                defaultValue: 0,
                accent: OpenRoomTheme.cyan,
                size: 27,
                bipolar: true,
                valueFormatter: { "\(Int($0))¢" }
            )
            GlassKnob(
                label: "DET",
                value: Binding(get: { unit.stereoDetune }, set: { v in update { $0.stereoDetune = v } }),
                range: -0.5...0.5,
                defaultValue: 0,
                accent: OpenRoomTheme.violet,
                size: 27,
                bipolar: true
            )
            GlassKnob(
                label: "PAN",
                value: Binding(get: { unit.pan }, set: { v in update { $0.pan = v } }),
                range: -1...1,
                defaultValue: 0,
                accent: OpenRoomTheme.cyan,
                size: 27,
                bipolar: true
            )
            if showMix {
                GlassKnob(
                    label: "MIX",
                    value: Binding(get: { unit.mixLevel }, set: { v in update { $0.mixLevel = v } }),
                    range: 0...1,
                    defaultValue: 0.4,
                    accent: OpenRoomTheme.emerald,
                    size: 27
                )
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
    }

    private func togglePill(_ title: String, isOn: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                .foregroundStyle(isOn ? .black : OpenRoomTheme.textSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(isOn ? color : Color.white.opacity(0.07), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Open Synth (Wavetable + FM + Unison + Mod Matrix)

    private var openSynthBody: some View {
        let cfg = channel.openSynthSettings

        return VStack(spacing: 10) {
            // Presets
            HStack(spacing: 5) {
                Text("PRESETS")
                    .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.textMuted)
                ForEach(["Hyper Lead", "Reese Bass", "Glass 808", "Future Pluck", "Lush Pad", "Electric Keys"], id: \.self) { name in
                    Button(name) {
                        engine.updateOpenSynthSettings(channelID: channel.id) { $0 = OpenSynthSettings.preset(name) }
                        engine.triggerChannelPreview(id: channel.id, midiNote: 60)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(OpenRoomTheme.textPrimary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.07), in: Capsule())
                }
                Spacer()
            }

            // Wavetable Oscillators + Unison + FM
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("OSC 1 • WAVETABLE")
                        .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.cyan)
                    Picker("", selection: Binding(get: { cfg.wavetable1 }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.wavetable1 = v } })) {
                        ForEach(0..<4, id: \.self) { i in Text(OpenSynthSettings.wavetableNames[i]).tag(Int32(i)) }
                    }
                    .labelsHidden()
                    HStack(spacing: 10) {
                        GlassKnob(label: "POS", value: Binding(get: { cfg.wtPos1 }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.wtPos1 = v } }), range: 0...1, defaultValue: 0.35, accent: OpenRoomTheme.cyan, size: 28)
                        GlassKnob(label: "UNISON", value: Binding(get: { Float(cfg.unisonVoices) }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.unisonVoices = Int32(v.rounded()) } }), range: 1...5, defaultValue: 3, accent: OpenRoomTheme.amber, size: 28, valueFormatter: { "\(Int($0.rounded()))V" })
                        GlassKnob(label: "DETUNE", value: Binding(get: { cfg.unisonDetune }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.unisonDetune = v } }), range: 0...1, defaultValue: 0.24, accent: OpenRoomTheme.violet, size: 28)
                        GlassKnob(label: "SUB", value: Binding(get: { cfg.subLevel }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.subLevel = v } }), range: 0...1, defaultValue: 0.30, accent: OpenRoomTheme.emerald, size: 28)
                    }
                }
                .padding(10)
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 6) {
                    Text("OSC 2 • FM MODULATOR")
                        .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.magenta)
                    Picker("", selection: Binding(get: { cfg.wavetable2 }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.wavetable2 = v } })) {
                        ForEach(0..<4, id: \.self) { i in Text(OpenSynthSettings.wavetableNames[i]).tag(Int32(i)) }
                    }
                    .labelsHidden()
                    HStack(spacing: 10) {
                        GlassKnob(label: "POS 2", value: Binding(get: { cfg.wtPos2 }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.wtPos2 = v } }), range: 0...1, defaultValue: 0.50, accent: OpenRoomTheme.magenta, size: 28)
                        GlassKnob(label: "MIX", value: Binding(get: { cfg.osc2Mix }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.osc2Mix = v } }), range: 0...1, defaultValue: 0.45, accent: OpenRoomTheme.cyan, size: 28)
                        GlassKnob(label: "FM", value: Binding(get: { cfg.fmAmount }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.fmAmount = v } }), range: 0...1, defaultValue: 0.16, accent: OpenRoomTheme.amber, size: 28)
                        GlassKnob(label: "SEMI", value: Binding(get: { Float(cfg.osc2Semitones) }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.osc2Semitones = Int32(v.rounded()) } }), range: -24...24, defaultValue: 0, accent: OpenRoomTheme.violet, size: 28, bipolar: true)
                    }
                }
                .padding(10)
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
            }

            // Filter + Mod Matrix + ADSR
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 4) {
                        Text("FILTER")
                            .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                            .foregroundStyle(OpenRoomTheme.emerald)
                        ForEach(0..<4, id: \.self) { m in
                            togglePill(OpenSynthSettings.filterModeNames[m], isOn: cfg.filterMode == Int32(m), color: OpenRoomTheme.emerald) {
                                engine.updateOpenSynthSettings(channelID: channel.id) { $0.filterMode = Int32(m) }
                            }
                        }
                    }
                    HStack(spacing: 10) {
                        GlassKnob(label: "CUT", value: Binding(get: { cfg.filterCutoff }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.filterCutoff = v } }), range: 0...1, defaultValue: 0.68, accent: OpenRoomTheme.emerald, size: 28)
                        GlassKnob(label: "RES", value: Binding(get: { cfg.filterRes }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.filterRes = v } }), range: 0...0.92, defaultValue: 0.28, accent: OpenRoomTheme.emerald, size: 28)
                        GlassKnob(label: "ENV→F", value: Binding(get: { cfg.envToFilter }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.envToFilter = v } }), range: -1...1, defaultValue: 0.38, accent: OpenRoomTheme.amber, size: 28, bipolar: true)
                        GlassKnob(label: "DRIVE", value: Binding(get: { cfg.drive }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.drive = v } }), range: 0...1, defaultValue: 0.18, accent: OpenRoomTheme.magenta, size: 28)
                    }
                }
                .padding(10)
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 6) {
                    Text("LFO & ADSR")
                        .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.cyan)
                    HStack(spacing: 8) {
                        GlassKnob(label: "RATE", value: Binding(get: { cfg.lfoRateHz }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.lfoRateHz = v } }), range: 0.1...14, defaultValue: 2.4, accent: OpenRoomTheme.cyan, size: 26)
                        GlassKnob(label: "→WT", value: Binding(get: { cfg.lfoToWtPos }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.lfoToWtPos = v } }), range: 0...1, defaultValue: 0.18, accent: OpenRoomTheme.cyan, size: 26)
                        GlassKnob(label: "ATT", value: Binding(get: { cfg.envAttack }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.envAttack = v } }), range: 0.001...0.8, defaultValue: 0.012, accent: OpenRoomTheme.amber, size: 26)
                        GlassKnob(label: "DEC", value: Binding(get: { cfg.envDecay }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.envDecay = v } }), range: 0.01...1.5, defaultValue: 0.32, accent: OpenRoomTheme.amber, size: 26)
                        GlassKnob(label: "SUS", value: Binding(get: { cfg.envSustain }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.envSustain = v } }), range: 0...1, defaultValue: 0.58, accent: OpenRoomTheme.amber, size: 26)
                        GlassKnob(label: "REL", value: Binding(get: { cfg.envRelease }, set: { v in engine.updateOpenSynthSettings(channelID: channel.id) { $0.envRelease = v } }), range: 0.005...1.5, defaultValue: 0.28, accent: OpenRoomTheme.magenta, size: 26)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(14)
    }

    // MARK: - Drum Pad Rack (FPC — 16 Velocity Pads, Drag & Drop Samples)

    private var drumPadRackBody: some View {
        VStack(spacing: 10) {
            Text("CLICK PADS TO PLAY (MIDI C2–D#3) • DRAG ANY WAV FROM BROWSER ONTO A PAD")
                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                .foregroundStyle(OpenRoomTheme.textMuted)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(channel.drumPads) { pad in
                    let hasSample = pad.samplePath != nil
                    Button {
                        engine.triggerChannelPreview(id: channel.id, midiNote: UInt8(36 + pad.index))
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("P\(pad.index + 1)")
                                    .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(hasSample ? OpenRoomTheme.amber : OpenRoomTheme.textMuted)
                                Spacer()
                                Text(midiNoteName(UInt8(36 + pad.index)))
                                    .font(.system(size: 8, design: .monospaced))
                                    .foregroundStyle(OpenRoomTheme.textMuted)
                            }
                            Text(pad.name)
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(hasSample ? OpenRoomTheme.textPrimary : OpenRoomTheme.textMuted)
                                .lineLimit(1)
                            if pad.cutGroup > 0 {
                                Text("Cut \(pad.cutGroup)")
                                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(OpenRoomTheme.cyan)
                            }
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(hasSample ? OpenRoomTheme.magenta.opacity(0.18) : Color.white.opacity(0.04))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(hasSample ? OpenRoomTheme.magenta.opacity(0.6) : OpenRoomTheme.glassBorder, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .dropDestination(for: String.self) { items, _ in
                        guard let path = items.first else { return false }
                        engine.updateDrumPad(channelID: channel.id, padIndex: pad.index, sampleURL: URL(fileURLWithPath: path))
                        return true
                    }
                }
            }
        }
        .padding(14)
    }

    // MARK: - Loop Slicer (Auto-Slice + Pitch + Dump to Piano Roll)

    private var loopSlicerBody: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text(channel.sampleName)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.textPrimary)
                Spacer()
                ForEach([4, 8, 16], id: \.self) { n in
                    Button("Slice \(n)") { engine.autoSliceChannel(channelID: channel.id, count: n) }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(channel.sliceRegions.count == n ? .black : OpenRoomTheme.cyan)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(channel.sliceRegions.count == n ? OpenRoomTheme.cyan : OpenRoomTheme.cyan.opacity(0.14), in: Capsule())
                }
                Button("Dump → Piano Roll") {
                    engine.dumpSlicesToPianoRoll(channelID: channel.id)
                }
                .buttonStyle(.plain)
                .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                .foregroundStyle(.black)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(OpenRoomTheme.amber, in: Capsule())
            }

            // Waveform with Bright Amber Slice Boundaries
            Canvas { ctx, size in
                let midY = size.height * 0.5
                let peaks = channel.samplePeaks
                if !peaks.isEmpty {
                    let w = size.width / CGFloat(peaks.count)
                    for i in 0..<peaks.count {
                        let h = max(2, CGFloat(min(1, peaks[i])) * size.height * 0.85)
                        ctx.fill(Path(CGRect(x: CGFloat(i) * w, y: midY - h * 0.5, width: max(1.2, w - 0.8), height: h)), with: .color(OpenRoomTheme.violet.opacity(0.85)))
                    }
                }
                for reg in channel.sliceRegions {
                    let sx = CGFloat(reg.startNorm) * size.width
                    var p = Path()
                    p.move(to: CGPoint(x: sx, y: 0))
                    p.addLine(to: CGPoint(x: sx, y: size.height))
                    ctx.stroke(p, with: .color(OpenRoomTheme.amber), lineWidth: 1.4)
                    ctx.draw(Text("S\(reg.index + 1)").font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(OpenRoomTheme.amber), at: CGPoint(x: sx + 10, y: 8))
                }
            }
            .frame(height: 82)
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.9))

            // Playable Slice Triggers
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 6) {
                ForEach(channel.sliceRegions) { reg in
                    Button("S\(reg.index + 1)") {
                        engine.triggerChannelPreview(id: channel.id, midiNote: UInt8(60 + reg.index))
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 28)
                    .background(OpenRoomTheme.violet.opacity(0.22), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(OpenRoomTheme.violet.opacity(0.55), lineWidth: 0.8))
                }
            }
        }
        .padding(14)
    }

    // MARK: - Layer Channel (Combine Multiple Instruments + Split Children)

    private var layerBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("LAYER CHILDREN (PLAY MULTIPLE CHANNELS TOGETHER)")
                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.textSecondary)
                Spacer()
                togglePill(channel.layerSplitZones ? "Split Children: ON" : "Split Children: OFF", isOn: channel.layerSplitZones, color: OpenRoomTheme.emerald) {
                    engine.setLayerSplitZones(layerChannelID: channel.id, split: !channel.layerSplitZones)
                }
            }

            VStack(spacing: 5) {
                ForEach(Array(engine.channels.enumerated()), id: \.element.id) { idx, child in
                    if child.id != channel.id {
                        let linked = channel.layerChildIndices.contains(idx)
                        Button {
                            engine.toggleLayerChild(layerChannelID: channel.id, childIndex: idx)
                        } label: {
                            HStack(spacing: 8) {
                                GlassLED(isOn: linked, color: OpenRoomTheme.emerald, width: 10, height: 10)
                                Text(child.name)
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(OpenRoomTheme.textPrimary)
                                Spacer()
                                Text(child.type.title)
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(OpenRoomTheme.textMuted)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(linked ? OpenRoomTheme.emerald.opacity(0.14) : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
    }
}
