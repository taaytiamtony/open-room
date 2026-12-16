import SwiftUI

struct ChannelRackView: View {
    @ObservedObject var engine: AudioEngineBridge
    @State private var isDropTargeted: Bool = false
    @State private var renamingChannelID: UUID? = nil
    @State private var renameDraft: String = ""

    private let colorSwatches: [Color] = [
        OpenRoomTheme.amber, OpenRoomTheme.cyan, OpenRoomTheme.emerald,
        OpenRoomTheme.violet, OpenRoomTheme.magenta, OpenRoomTheme.crimson
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Rack Control Bar: Global Swing, Step Length, Graph Editor Toggle, Add Channel
            rackControlHeader

            Divider().background(Color.white.opacity(0.08))

            // Channels List
            ScrollView {
                VStack(spacing: 5) {
                    ForEach(engine.channels) { ch in
                        ChannelRowView(
                            engine: engine,
                            channel: ch,
                            isSelected: engine.selectedChannelID == ch.id,
                            isInstrumentOpen: engine.openInstrumentChannelID == ch.id,
                            visibleSteps: max(engine.rackVisibleSteps, ch.stepLength),
                            colorSwatches: colorSwatches,
                            onStartRename: {
                                renamingChannelID = ch.id
                                renameDraft = ch.name
                            }
                        )
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(OpenRoomTheme.cyan.opacity(isDropTargeted ? 0.85 : 0.0), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(4)
            )
            .dropDestination(for: String.self) { items, _ in
                guard let path = items.first else { return false }
                let url = URL(fileURLWithPath: path)
                engine.addChannel(type: .sampler, sampleURL: url)
                return true
            } isTargeted: { targeted in
                isDropTargeted = targeted
            }

            // Live Step Clock Indicator Strip
            stepClockFooter

            // Slide-out Graph Editor Panel (Velocity / Pitch / Pan / Release / Mod X / Fine Pitch / Shift)
            if engine.showGraphEditor, let selected = selectedChannel {
                Divider().background(Color.white.opacity(0.12))
                GraphEditorPanelView(engine: engine, channel: selected)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sheet(isPresented: Binding(
            get: { renamingChannelID != nil },
            set: { if !$0 { renamingChannelID = nil } }
        )) {
            VStack(spacing: 12) {
                Text("Rename Channel")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                TextField("Channel Name", text: $renameDraft)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)
                HStack {
                    Button("Cancel") { renamingChannelID = nil }
                    Button("Save") {
                        if let id = renamingChannelID {
                            engine.renameChannel(channelID: id, newName: renameDraft)
                        }
                        renamingChannelID = nil
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(18)
        }
    }

    private var selectedChannel: ChannelModel? {
        engine.channels.first(where: { $0.id == engine.selectedChannelID }) ?? engine.channels.first
    }

    private var rackControlHeader: some View {
        HStack(spacing: 8) {
            // Global Swing Slider
            HStack(spacing: 5) {
                Text("SWING")
                    .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.textMuted)
                    .fixedSize()
                Slider(
                    value: Binding(
                        get: { Double(engine.globalSwing) },
                        set: { engine.setGlobalSwing(Float($0)) }
                    ),
                    in: 0.0...1.0
                )
                .tint(OpenRoomTheme.amber)
                .frame(width: 72)
                Text("\(Int(engine.globalSwing * 100))%")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.amber)
                    .frame(width: 28, alignment: .trailing)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 7))

            // Pattern Steps Selector (16 / 32 / 64)
            HStack(spacing: 2) {
                ForEach([16, 32, 64], id: \.self) { count in
                    let active = engine.rackVisibleSteps == count
                    Button {
                        engine.setRackVisibleSteps(count)
                    } label: {
                        Text("\(count)")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(active ? .black : OpenRoomTheme.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(active ? OpenRoomTheme.cyan : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                }
            }
            .help("Visible Step Sequencer Length (16 / 32 / 64 steps)")

            Spacer()

            // Graph Editor Toggle
            Button {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                    engine.showGraphEditor.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chart.bar.fill")
                        .font(.system(size: 10))
                    Text("Graph Editor")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                }
                .foregroundStyle(engine.showGraphEditor ? OpenRoomTheme.cyan : OpenRoomTheme.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    engine.showGraphEditor ? OpenRoomTheme.cyan.opacity(0.18) : Color.white.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 7)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(engine.showGraphEditor ? OpenRoomTheme.cyan.opacity(0.6) : OpenRoomTheme.glassBorder, lineWidth: 0.8)
                )
            }
            .buttonStyle(.plain)

            // Add Channel Menu (All 6 Phase 1-6 Generators)
            Menu {
                ForEach(ChannelTypeOption.allCases) { genType in
                    Button {
                        engine.addChannel(type: genType)
                    } label: {
                        Label("Add \(genType.title)", systemImage: genType.systemIcon)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.system(size: 9.5, weight: .bold))
                    Text("Channel")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                }
                .foregroundStyle(OpenRoomTheme.amber)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(OpenRoomTheme.amber.opacity(0.15), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(OpenRoomTheme.amber.opacity(0.45), lineWidth: 0.8))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.22))
    }

    private var stepClockFooter: some View {
        let totalSteps = engine.rackVisibleSteps
        let activeGlobalStep = ((engine.bar - 1) * 16 + (engine.step - 1)) % max(1, totalSteps)

        return HStack(spacing: 3) {
            Text("STEP \((activeGlobalStep + 1))/\(totalSteps)")
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(OpenRoomTheme.textMuted)
                .frame(width: 214, alignment: .leading)

            ForEach(0..<min(totalSteps, 16), id: \.self) { idx in
                let active = engine.isPlaying && (activeGlobalStep % 16 == idx)
                Rectangle()
                    .fill(active ? OpenRoomTheme.amber : Color.white.opacity(idx % 4 == 0 ? 0.18 : 0.06))
                    .frame(height: 3)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
    }
}

// MARK: - Single Channel Row with Pan/Vol Knobs, Mixer Track, Cut Badge, Drag-Paint Step Sequencer

private struct ChannelRowView: View {
    @ObservedObject var engine: AudioEngineBridge
    let channel: ChannelModel
    let isSelected: Bool
    let isInstrumentOpen: Bool
    let visibleSteps: Int
    let colorSwatches: [Color]
    let onStartRename: () -> Void

    @State private var paintValue: Bool? = nil
    @State private var isDropHighlight: Bool = false

    var body: some View {
        let steps = channel.readSteps(for: engine.selectedPatternID)
        let activeGlobalStep = (engine.bar - 1) * 16 + (engine.step - 1)
        let chCurrentStep = activeGlobalStep % max(1, channel.stepLength)

        HStack(spacing: 5) {
            // Mute / Solo LED (Option-click = Solo)
            Button {
                if NSEvent.modifierFlags.contains(.option) {
                    engine.toggleSolo(channelID: channel.id)
                } else {
                    engine.toggleMute(channelID: channel.id)
                }
            } label: {
                GlassLED(
                    isOn: channel.soloed || !channel.muted,
                    color: channel.soloed ? OpenRoomTheme.amber : OpenRoomTheme.emerald,
                    width: 9,
                    height: 16
                )
            }
            .buttonStyle(.plain)
            .help(channel.soloed ? "Soloed (⌥-click to unsolo)" : "Click: Mute • ⌥-Click: Solo")

            // Compact Pan & Volume Knobs
            MiniChannelKnob(
                value: Binding(
                    get: { channel.pan },
                    set: { engine.updateChannelMix(channelID: channel.id, pan: $0) }
                ),
                range: -1.0...1.0,
                defaultValue: 0.0,
                accent: OpenRoomTheme.cyan,
                bipolar: true,
                tooltip: "Pan: \(Int(channel.pan * 100))%"
            )

            MiniChannelKnob(
                value: Binding(
                    get: { channel.volume },
                    set: { engine.updateChannelMix(channelID: channel.id, volume: $0) }
                ),
                range: 0.0...1.25,
                defaultValue: 0.85,
                accent: OpenRoomTheme.amber,
                bipolar: false,
                tooltip: "Volume: \(Int(channel.volume * 100))%"
            )

            // Target Mixer Track Selector (--- or 01..125)
            Menu {
                Button("--- (Master)") { engine.updateChannelMix(channelID: channel.id, mixerTrack: 0) }
                ForEach(1...24, id: \.self) { tr in
                    Button("Insert \(tr)") { engine.updateChannelMix(channelID: channel.id, mixerTrack: tr) }
                }
            } label: {
                Text(channel.mixerTrack == 0 ? "---" : String(format: "%02d", channel.mixerTrack))
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.textSecondary)
                    .frame(width: 24, height: 24)
                    .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.7))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Target Mixer Track")

            // Channel Name Button (authentic FL Studio flat matte slate button)
            Button {
                engine.selectedChannelID = channel.id
                if engine.openInstrumentChannelID == channel.id {
                    engine.openInstrumentChannelID = nil
                } else {
                    engine.openInstrumentChannelID = channel.id
                }
                engine.triggerChannelPreview(id: channel.id)
            } label: {
                HStack(spacing: 5) {
                    Rectangle()
                        .fill(channel.color)
                        .frame(width: 3, height: 18)

                    Image(systemName: channel.type.systemIcon)
                        .font(.system(size: 8.5))
                        .foregroundStyle(OpenRoomTheme.textSecondary)

                    Text(channel.name)
                        .font(.system(size: 10, weight: .medium, design: .default))
                        .foregroundStyle(channel.muted ? OpenRoomTheme.textMuted : OpenRoomTheme.textPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    if channel.cutGroup > 0 {
                        Text("C\(channel.cutGroup)")
                            .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(OpenRoomTheme.amber)
                            .padding(.horizontal, 3)
                            .padding(.vertical, 1)
                            .background(OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))
                    }
                }
                .padding(.horizontal, 6)
                .frame(width: 122, height: 24)
                .background(
                    isDropHighlight ? OpenRoomTheme.amber.opacity(0.28) : (isInstrumentOpen ? Color(red: 0.37, green: 0.41, blue: 0.45) : OpenRoomTheme.channelButton),
                    in: RoundedRectangle(cornerRadius: 2)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 2)
                        .strokeBorder(
                            isInstrumentOpen ? OpenRoomTheme.amber : (isSelected ? OpenRoomTheme.emerald : OpenRoomTheme.glassBorder),
                            lineWidth: isInstrumentOpen || isSelected ? 1.2 : 1
                        )
                )
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button("Open Instrument Settings") {
                    engine.selectedChannelID = channel.id
                    engine.openInstrumentChannelID = channel.id
                }
                Button("Rename...") { onStartRename() }
                Divider()
                Menu("Fill Steps") {
                    Button("Fill each 2 steps") { engine.fillSteps(channelID: channel.id, every: 2) }
                    Button("Fill each 4 steps") { engine.fillSteps(channelID: channel.id, every: 4) }
                    Button("Fill each 8 steps") { engine.fillSteps(channelID: channel.id, every: 8) }
                    Divider()
                    Button("Euclidean 3 / \(channel.stepLength) (Tresillo)") { engine.fillEuclidean(channelID: channel.id, pulses: 3) }
                    Button("Euclidean 5 / \(channel.stepLength) (Cinquillo)") { engine.fillEuclidean(channelID: channel.id, pulses: 5) }
                    Button("Euclidean 7 / \(channel.stepLength) (Bossa)") { engine.fillEuclidean(channelID: channel.id, pulses: 7) }
                    Button("Euclidean 11 / \(channel.stepLength) (Dense)") { engine.fillEuclidean(channelID: channel.id, pulses: 11) }
                    Divider()
                    Button("Clear All Steps") { engine.clearChannelSteps(channelID: channel.id) }
                }
                Menu("Channel Length (Polyrhythm)") {
                    ForEach([8, 12, 16, 24, 32, 64], id: \.self) { len in
                        Button("\(len) Steps" + (channel.stepLength == len ? " ✓" : "")) {
                            engine.updateChannelMix(channelID: channel.id, stepLength: len)
                        }
                    }
                }
                Button(channel.cutItself ? "Disable Cut Itself ✓" : "Enable Cut Itself") {
                    engine.toggleCutItself(channelID: channel.id)
                }
                Divider()
                Menu("Color") {
                    Button("Amber") { engine.setChannelColor(channelID: channel.id, color: OpenRoomTheme.amber) }
                    Button("Cyan") { engine.setChannelColor(channelID: channel.id, color: OpenRoomTheme.cyan) }
                    Button("Emerald") { engine.setChannelColor(channelID: channel.id, color: OpenRoomTheme.emerald) }
                    Button("Violet") { engine.setChannelColor(channelID: channel.id, color: OpenRoomTheme.violet) }
                    Button("Magenta") { engine.setChannelColor(channelID: channel.id, color: OpenRoomTheme.magenta) }
                }
                Button("Clone Channel") { engine.cloneChannel(id: channel.id) }
                Menu("Replace Generator") {
                    ForEach(ChannelTypeOption.allCases) { genType in
                        Button(genType.title + (channel.type == genType ? " ✓" : "")) {
                            engine.replaceChannelType(id: channel.id, newType: genType)
                        }
                    }
                }
                if engine.channels.count > 1 {
                    Divider()
                    Button("Delete Channel", role: .destructive) { engine.deleteChannel(id: channel.id) }
                }
            }
            .dropDestination(for: String.self) { items, _ in
                guard let path = items.first else { return false }
                engine.loadSample(url: URL(fileURLWithPath: path), intoChannel: channel.id)
                return true
            } isTargeted: { isDropHighlight = $0 }

            // Interactive Step Sequencer Matrix (supports 16 / 32 / 64 + drag painting!)
            ScrollView(.horizontal, showsIndicators: visibleSteps > 16) {
                GeometryReader { geo in
                    let total = visibleSteps
                    let spacing: CGFloat = 2.5
                    let padW = max(16, (geo.size.width - spacing * CGFloat(total - 1)) / CGFloat(total))

                    HStack(spacing: spacing) {
                        ForEach(0..<total, id: \.self) { idx in
                            let inRange = idx < channel.stepLength
                            let isBeatAlt = (idx / 4) % 2 == 1
                            let isCurrent = engine.isPlaying && inRange && (chCurrentStep == idx)
                            let isOn = inRange && steps[idx].active
                            let velOpacity = isOn ? (0.45 + 0.55 * Double(steps[idx].velocity)) : 1.0

                            // Classic FL Studio alternating Steel-Grey & Dusty-Terracotta step buttons (zero glow/shadow)
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(
                                    !inRange
                                        ? OpenRoomTheme.glassFillDark.opacity(0.35)
                                        : (isOn
                                            ? (isCurrent ? OpenRoomTheme.amber : Color(red: 0.78, green: 0.82, blue: 0.85).opacity(velOpacity))
                                            : (isBeatAlt ? OpenRoomTheme.stepGroupB : OpenRoomTheme.stepGroupA))
                                )
                                .frame(width: padW, height: 22)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .strokeBorder(
                                            isCurrent ? OpenRoomTheme.amber : OpenRoomTheme.glassBorder,
                                            lineWidth: isCurrent ? 1.5 : 1
                                        )
                                )
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { drag in
                                let stride = padW + spacing
                                let stepIdx = Int(drag.location.x / stride)
                                guard stepIdx >= 0, stepIdx < channel.stepLength else { return }
                                if paintValue == nil {
                                    engine.selectedChannelID = channel.id
                                    paintValue = !steps[stepIdx].active
                                }
                                if let targetVal = paintValue, steps[stepIdx].active != targetVal {
                                    engine.setStepActive(channelID: channel.id, stepIndex: stepIdx, active: targetVal)
                                }
                            }
                            .onEnded { _ in
                                paintValue = nil
                            }
                    )
                }
                .frame(minWidth: visibleSteps > 16 ? CGFloat(visibleSteps) * 24 : 300, maxWidth: .infinity, minHeight: 24, maxHeight: 24)
            }
            .frame(height: 26)
        }
    }
}

private struct MiniChannelKnob: View {
    @Binding var value: Float
    let range: ClosedRange<Float>
    let defaultValue: Float
    let accent: Color
    let bipolar: Bool
    let tooltip: String

    @State private var dragStart: Float? = nil

    private var norm: Double {
        let span = range.upperBound - range.lowerBound
        return span > 0 ? Double((value - range.lowerBound) / span) : 0
    }

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0.125, to: 0.875)
                .stroke(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                .rotationEffect(.degrees(90))
            if bipolar {
                let s = min(0.5, 0.125 + norm * 0.75)
                let e = max(0.5, 0.125 + norm * 0.75)
                Circle()
                    .trim(from: s, to: e)
                    .stroke(accent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .rotationEffect(.degrees(90))
            } else {
                Circle()
                    .trim(from: 0.125, to: 0.125 + norm * 0.75)
                    .stroke(accent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .rotationEffect(.degrees(90))
            }
            Circle()
                .fill(Color(red: 0.11, green: 0.12, blue: 0.17))
                .frame(width: 14, height: 14)
            Capsule()
                .fill(accent)
                .frame(width: 1.6, height: 5)
                .offset(y: -3.5)
                .rotationEffect(.degrees(-135 + norm * 270))
        }
        .frame(width: 21, height: 21)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { g in
                    if dragStart == nil { dragStart = value }
                    let base = dragStart ?? value
                    let span = range.upperBound - range.lowerBound
                    value = min(max(base + Float(-g.translation.height) / 110.0 * span, range.lowerBound), range.upperBound)
                }
                .onEnded { _ in dragStart = nil }
        )
        .onTapGesture(count: 2) { value = defaultValue }
        .help(tooltip)
    }
}

// MARK: - Slide-Out Graph Editor Panel (Velocity, Note Pitch, Pan, Release, Mod X, Fine Pitch, Shift)

private struct GraphEditorPanelView: View {
    @ObservedObject var engine: AudioEngineBridge
    let channel: ChannelModel

    var body: some View {
        let steps = channel.readSteps(for: engine.selectedPatternID)
        let count = min(channel.stepLength, engine.rackVisibleSteps)

        VStack(spacing: 6) {
            // Parameter tabs
            HStack(spacing: 4) {
                Text("GRAPH • \(channel.name.uppercased())")
                    .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                    .foregroundStyle(channel.color)
                    .lineLimit(1)

                Spacer()

                ForEach(GraphEditorMode.allCases) { mode in
                    let active = engine.graphEditorMode == mode
                    Button {
                        engine.graphEditorMode = mode
                    } label: {
                        Text(mode.rawValue)
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .foregroundStyle(active ? .black : OpenRoomTheme.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(active ? OpenRoomTheme.cyan : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)

            // Interactive vertical bar editor (drag across bars to sculpt curves!)
            GeometryReader { geo in
                let spacing: CGFloat = 3
                let barW = max(10, (geo.size.width - spacing * CGFloat(max(1, count) - 1)) / CGFloat(max(1, count)))

                HStack(alignment: .bottom, spacing: spacing) {
                    ForEach(0..<count, id: \.self) { idx in
                        let step = steps[idx]
                        let norm = normalizedValue(step: step, mode: engine.graphEditorMode)
                        let h = max(3, CGFloat(norm) * (geo.size.height - 14))

                        VStack(spacing: 2) {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(step.active ? channel.color.opacity(0.88) : Color.white.opacity(0.16))
                                .frame(width: barW, height: h)
                            Text(shortLabel(step: step, mode: engine.graphEditorMode))
                                .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(step.active ? OpenRoomTheme.textPrimary : OpenRoomTheme.textMuted)
                                .lineLimit(1)
                        }
                        .frame(width: barW, height: geo.size.height)
                        .background(Color.white.opacity(idx % 4 == 0 ? 0.04 : 0.02), in: RoundedRectangle(cornerRadius: 4))
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            let stride = barW + spacing
                            let idx = Int(drag.location.x / stride)
                            guard idx >= 0, idx < count else { return }
                            let normY = 1.0 - Float(max(0, min(geo.size.height - 14, drag.location.y)) / max(1, geo.size.height - 14))
                            engine.updateStepGraphValue(channelID: channel.id, stepIndex: idx, mode: engine.graphEditorMode, normalizedValue: normY)
                        }
                )
            }
            .frame(height: 82)
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
        }
        .background(Color.black.opacity(0.32))
    }

    private func normalizedValue(step: StepData, mode: GraphEditorMode) -> Float {
        switch mode {
        case .velocity: return step.velocity
        case .notePitch: return Float(max(48, min(84, Int(step.note))) - 48) / 36.0
        case .pan: return (step.pan + 1.0) * 0.5
        case .release: return (step.releaseScale - 0.2) / 2.3
        case .modX: return step.modX
        case .finePitch: return (step.finePitch + 100.0) / 200.0
        case .shift: return step.shift / 0.92
        }
    }

    private func shortLabel(step: StepData, mode: GraphEditorMode) -> String {
        switch mode {
        case .velocity: return "\(Int(step.velocity * 100))"
        case .notePitch: return midiNoteName(step.note)
        case .pan: return step.pan == 0 ? "C" : (step.pan < 0 ? "L\(Int(-step.pan * 100))" : "R\(Int(step.pan * 100))")
        case .release: return String(format: "%.1f", step.releaseScale)
        case .modX: return "\(Int(step.modX * 100))"
        case .finePitch: return "\(Int(step.finePitch))"
        case .shift: return "\(Int(step.shift * 100))"
        }
    }
}
