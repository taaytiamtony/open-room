import SwiftUI

/// Authentic FL Studio-inspired matte slate top toolbar:
/// edge-to-edge, 1px hairline dividers, recessed dark LCDs, zero neon glow, zero gradients.
struct TopToolbarView: View {
    @ObservedObject var engine: AudioEngineBridge

    @State private var bpmDragStart: Double? = nil
    @State private var editingBpmText: String = ""
    @State private var isEditingBpm: Bool = false

    var body: some View {
        HStack(spacing: 0) {
            // Left traffic-light clearance on macOS hiddenTitleBar window
            Spacer().frame(width: 72)

            // 1. Brand + File/Project Quick Menu + Master Vol/Pitch
            HStack(spacing: 6) {
                Menu {
                    Button("Open Project (.orp)...") { engine.loadProjectInteractive() }
                    Button("Save Project") { engine.saveProjectInteractive(saveAs: false) }
                    Button("Save Project As...") { engine.saveProjectInteractive(saveAs: true) }
                    Button("Auto-Backup Now") { engine.performAutoBackup() }
                    Divider()
                    Button("Export Audio (WAV / FLAC / M4A)...") { engine.showExportAudio = true }
                    Divider()
                    Button("Plugin Manager (AU / VST3)...") { engine.showPluginManager = true }
                    Button("CoreMIDI & MIDI Learn...") { engine.showMIDISettings = true }
                } label: {
                    HStack(spacing: 4) {
                        Text("OPEN ROOM")
                            .font(.system(size: 10.5, weight: .bold, design: .default))
                            .foregroundStyle(OpenRoomTheme.textPrimary)
                        Text("1.0")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(OpenRoomTheme.amber)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(OpenRoomTheme.textSecondary)
                    }
                    .padding(.horizontal, 7)
                    .frame(height: 24)
                    .background(OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))
                    .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()

                GlassKnob(
                    label: "VOL",
                    value: Binding(get: { engine.masterVolume }, set: { engine.setMasterVolume($0) }),
                    range: 0.0...1.25,
                    defaultValue: 0.85,
                    accent: OpenRoomTheme.amber,
                    size: 22,
                    valueFormatter: { "\(Int($0 * 100))%" }
                )
                .fixedSize()

                GlassKnob(
                    label: "PITCH",
                    value: Binding(get: { engine.masterPitch }, set: { engine.setMasterPitch($0) }),
                    range: -12.0...12.0,
                    defaultValue: 0.0,
                    accent: OpenRoomTheme.cyan,
                    size: 22,
                    bipolar: true,
                    valueFormatter: { String(format: "%+.1f st", $0) }
                )
                .fixedSize()
            }
            .padding(.horizontal, 8)

            toolbarDivider

            // 2. Transport Controls (PAT/SONG, Play, Stop, Rec, Metronome, Countdown, Typing Piano)
            HStack(spacing: 3) {
                VStack(spacing: 1) {
                    ForEach(TransportMode.allCases) { mode in
                        let selected = engine.transportMode == mode
                        Button { engine.setTransportMode(mode) } label: {
                            Text(mode.label)
                                .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(selected ? Color.black : OpenRoomTheme.textSecondary)
                                .frame(width: 32, height: 11.5)
                                .background(selected ? (mode == .pattern ? OpenRoomTheme.amber : OpenRoomTheme.emerald) : OpenRoomTheme.glassFillDark)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .overlay(Rectangle().strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1))

                GlassIconButton(
                    systemName: engine.isPlaying ? "pause.fill" : "play.fill",
                    isActive: engine.isPlaying,
                    activeColor: OpenRoomTheme.emerald,
                    tooltip: "Play / Pause (Space)"
                ) { engine.togglePlay() }

                GlassIconButton(systemName: "stop.fill", isActive: false, tooltip: "Stop & Rewind") {
                    engine.stopTransport()
                }

                GlassIconButton(
                    systemName: "record.circle",
                    isActive: engine.isRecording,
                    activeColor: OpenRoomTheme.crimson,
                    tooltip: "Arm Recording"
                ) { engine.toggleRecord() }

                GlassIconButton(
                    systemName: "metronome.fill",
                    isActive: engine.metronomeEnabled,
                    activeColor: OpenRoomTheme.amber,
                    tooltip: "Metronome (\(engine.metronomeSound.title))"
                ) { engine.toggleMetronome() }

                GlassIconButton(
                    systemName: "timer",
                    isActive: engine.countdownEnabled,
                    activeColor: OpenRoomTheme.amber,
                    tooltip: "3-2-1 Countdown"
                ) { engine.setCountdown(!engine.countdownEnabled) }

                GlassIconButton(
                    systemName: "pianokeys",
                    isActive: engine.typingKeyboardEnabled,
                    activeColor: OpenRoomTheme.amber,
                    tooltip: "Typing Keyboard to Piano (Z-M / Q-I)"
                ) { engine.typingKeyboardEnabled.toggle() }
            }
            .padding(.horizontal, 7)

            toolbarDivider

            // 3. BPM, Tap, Time Signature & Recessed Position LCD
            HStack(spacing: 4) {
                Group {
                    if isEditingBpm {
                        TextField("BPM", text: $editingBpmText, onCommit: {
                            if let parsed = Double(editingBpmText.replacingOccurrences(of: ",", with: ".")) {
                                engine.setBpm(parsed)
                            }
                            isEditingBpm = false
                        })
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.textPrimary)
                        .multilineTextAlignment(.center)
                        .frame(width: 58, height: 24)
                    } else {
                        Text(String(format: "%.2f", engine.bpm))
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(OpenRoomTheme.textPrimary)
                            .frame(width: 58, height: 24)
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 1)
                                    .onChanged { g in
                                        if bpmDragStart == nil { bpmDragStart = engine.bpm }
                                        let base = bpmDragStart ?? engine.bpm
                                        engine.setBpm(base - Double(g.translation.height) * 0.35)
                                    }
                                    .onEnded { _ in bpmDragStart = nil }
                            )
                            .onTapGesture(count: 2) {
                                editingBpmText = String(format: "%.1f", engine.bpm)
                                isEditingBpm = true
                            }
                            .help("Drag vertically to adjust BPM; double-click to type")
                    }
                }
                .background(OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))
                .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1))

                Button("TAP") { engine.tapTempo() }
                    .buttonStyle(.plain)
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.textSecondary)
                    .frame(width: 28, height: 24)
                    .background(OpenRoomTheme.channelButton, in: RoundedRectangle(cornerRadius: 2))
                    .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1))
                    .help("Tap Tempo")

                Menu {
                    ForEach(TimeSignaturePreset.allCases) { preset in
                        Button(preset.rawValue + (engine.timeSignature == preset ? " ✓" : "")) {
                            engine.setTimeSignature(preset)
                        }
                    }
                } label: {
                    Text(engine.timeSignature.rawValue)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.textPrimary)
                        .frame(width: 30, height: 24)
                        .background(OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))
                        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()

                HStack(spacing: 4) {
                    if engine.countdownBeatsLeft > 0 {
                        Text("CNT -\(engine.countdownBeatsLeft)")
                            .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(OpenRoomTheme.amber)
                    } else {
                        Text(String(format: "%d:%02d:%02d", engine.bar, engine.beat, engine.step))
                            .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(OpenRoomTheme.textPrimary)
                    }
                }
                .padding(.horizontal, 7)
                .frame(width: 78, height: 24, alignment: .center)
                .background(OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))
                .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1))
            }
            .padding(.horizontal, 7)

            toolbarDivider

            // 4. Pattern Selector (classic FL Studio recessed light-grey/dark pill)
            HStack(spacing: 3) {
                Menu {
                    ForEach(engine.patterns) { pat in
                        Button(pat.name + (pat.id == engine.selectedPatternID ? " ✓" : "")) {
                            engine.selectPattern(pat.id)
                        }
                    }
                    Divider()
                    Button("New Pattern") { engine.addPattern() }
                    Button("Clone Current Pattern") { engine.cloneCurrentPattern() }
                } label: {
                    HStack(spacing: 5) {
                        Text("Pattern \(engine.selectedPatternID)")
                            .font(.system(size: 10.5, weight: .semibold, design: .default))
                            .foregroundStyle(OpenRoomTheme.textPrimary)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(OpenRoomTheme.textSecondary)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))
                    .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()

                GlassIconButton(systemName: "plus", tooltip: "New Pattern") { engine.addPattern() }
            }
            .padding(.horizontal, 7)

            toolbarDivider

            // 5. Recessed Oscilloscope & Stereo Peak Meter
            OscilloscopeMeterView(
                samples: engine.scopeSamples,
                peakL: engine.peakL,
                peakR: engine.peakR,
                peakHoldL: engine.peakHoldL,
                peakHoldR: engine.peakHoldR,
                isPlaying: engine.isPlaying
            )
            .padding(.horizontal, 7)
            .fixedSize()

            Spacer(minLength: 4)

            toolbarDivider

            // 6. Window Switcher & Pro Studio Tools (F5-F9, Plugins, Edison, Analyzers, AU/VST3, MIDI, Export, Browser)
            HStack(spacing: 3) {
                ForEach(StudioWindowID.allCases) { win in
                    GlassIconButton(
                        systemName: win.systemIcon,
                        label: win.shortcut,
                        isActive: engine.visibleWindows.contains(win),
                        activeColor: OpenRoomTheme.amber,
                        tooltip: "\(win.rawValue) (\(win.shortcut))"
                    ) { engine.toggleWindow(win) }
                }

                GlassIconButton(
                    systemName: "waveform.and.mic",
                    isActive: engine.showEdison,
                    activeColor: OpenRoomTheme.crimson,
                    tooltip: "Edison Audio Editor (⌘E)"
                ) { engine.showEdison.toggle() }

                GlassIconButton(
                    systemName: "waveform.path.ecg.rectangle",
                    isActive: engine.showAnalyzers,
                    activeColor: OpenRoomTheme.cyan,
                    tooltip: "Studio Analyzers (Vectorscope / LUFS / Tuner)"
                ) { engine.showAnalyzers.toggle() }

                GlassIconButton(
                    systemName: "puzzlepiece.extension",
                    isActive: engine.showPluginManager,
                    activeColor: OpenRoomTheme.amber,
                    tooltip: "Plugin Manager (AUv2 / AUv3 / VST3)"
                ) { engine.showPluginManager.toggle() }

                GlassIconButton(
                    systemName: "cable.connector",
                    isActive: engine.showMIDISettings,
                    activeColor: OpenRoomTheme.emerald,
                    tooltip: "CoreMIDI & MIDI Learn"
                ) { engine.showMIDISettings.toggle() }

                GlassIconButton(
                    systemName: "square.and.arrow.up",
                    isActive: engine.showExportAudio,
                    activeColor: OpenRoomTheme.amber,
                    tooltip: "Export Audio (WAV / FLAC / M4A)"
                ) { engine.showExportAudio.toggle() }

                GlassIconButton(
                    systemName: "sidebar.left",
                    isActive: engine.showBrowser,
                    activeColor: OpenRoomTheme.cyan,
                    tooltip: "Toggle Browser (⌥F8)"
                ) { engine.showBrowser.toggle() }
            }
            .padding(.horizontal, 7)

            toolbarDivider

            // 7. Recessed FL Studio-style CPU / RAM Monitor
            VStack(alignment: .trailing, spacing: 1) {
                HStack(spacing: 5) {
                    Text(String(format: "CPU %02.0f%%", min(engine.cpuLoadPercent, 99.0)))
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(engine.cpuLoadPercent > 65 ? OpenRoomTheme.crimson : OpenRoomTheme.textPrimary)
                    Text(String(format: "%.0f MB", engine.memoryMB))
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.textSecondary)
                }
                Text(String(format: "%.1fms • %dV", engine.latencyMs, engine.activeVoices))
                    .font(.system(size: 8.5, weight: .regular, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.textMuted)
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))
            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1))
            .padding(.horizontal, 7)
            .fixedSize()
        }
        .frame(height: 44)
        .frame(maxWidth: .infinity)
        .background(OpenRoomTheme.glassFillElevated)
        .overlay(
            Rectangle()
                .fill(OpenRoomTheme.glassBorder)
                .frame(height: 1),
            alignment: .bottom
        )
        .fixedSize(horizontal: false, vertical: true)
    }

    private var toolbarDivider: some View {
        Rectangle()
            .fill(OpenRoomTheme.glassBorder)
            .frame(width: 1, height: 28)
    }
}
