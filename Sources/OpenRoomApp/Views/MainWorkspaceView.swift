import SwiftUI

struct MainWorkspaceView: View {
    @ObservedObject var engine: AudioEngineBridge

    var body: some View {
        ZStack {
            // Solid matte FL Studio slate backdrop (zero blurred orbs)
            StudioBackdropView(
                isPlaying: engine.isPlaying,
                beatPulse: Double(engine.peakL + engine.peakR) * 0.5
            )

            VStack(spacing: 0) {
                // Edge-to-edge Matte Top Toolbar
                TopToolbarView(engine: engine)

                // Middle Workspace: Docked Left Browser + Studio Grid (tight 2px seams)
                HStack(spacing: 2) {
                    if engine.showBrowser {
                        BrowserSidebarView(engine: engine)
                    }

                    studioGridWorkspace
                }
                .padding(2)

                // Edge-to-edge Matte Status Bar
                bottomStatusBar
            }

            if engine.showPluginPicker {
                PluginPickerOverlayView(engine: engine) {
                    engine.showPluginPicker = false
                }
            }

            // Floating Matte Instrument Editor
            if let openID = engine.openInstrumentChannelID,
               let openCh = engine.channels.first(where: { $0.id == openID }) {
                modalOverlay(onDismiss: { engine.openInstrumentChannelID = nil }) {
                    InstrumentEditorView(engine: engine, channel: openCh) {
                        engine.openInstrumentChannelID = nil
                    }
                }
            }

            // Floating Matte FX Plugin Window
            if let fxRef = engine.openFXEditor {
                modalOverlay(onDismiss: { engine.openFXEditor = nil }) {
                    FXPluginWindowView(engine: engine, trackIndex: fxRef.trackIndex, slotIndex: fxRef.slotIndex) {
                        engine.openFXEditor = nil
                    }
                }
            }

            // Floating Matte Edison Audio Recorder & Editor
            if engine.showEdison {
                modalOverlay(onDismiss: { engine.showEdison = false }) {
                    EdisonEditorWindowView(engine: engine) {
                        engine.showEdison = false
                    }
                }
            }

            // Floating Matte Studio Analyzers
            if engine.showAnalyzers {
                modalOverlay(onDismiss: { engine.showAnalyzers = false }) {
                    StudioAnalyzersWindowView(engine: engine) {
                        engine.showAnalyzers = false
                    }
                }
            }

            // Phase 7: Offline Audio Export Dialog
            if engine.showExportAudio {
                modalOverlay(onDismiss: { engine.showExportAudio = false }) {
                    ExportAudioWindowView(engine: engine) {
                        engine.showExportAudio = false
                    }
                }
            }

            // Phase 7: AUv2 / AUv3 / VST3 Plugin Manager
            if engine.showPluginManager {
                modalOverlay(onDismiss: { engine.showPluginManager = false }) {
                    PluginManagerWindowView(pluginHost: engine.pluginHost) {
                        engine.showPluginManager = false
                    }
                }
            }

            // Phase 7: CoreMIDI & MIDI Learn
            if engine.showMIDISettings {
                modalOverlay(onDismiss: { engine.showMIDISettings = false }) {
                    MIDISettingsWindowView(midi: engine.midiManager) {
                        engine.showMIDISettings = false
                    }
                }
            }
        }
        .frame(minWidth: 1180, minHeight: 740)
        .preferredColorScheme(.dark)
    }

    private func modalOverlay<Content: View>(onDismiss: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        ZStack {
            Color.black.opacity(0.42)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)
            content()
        }
    }

    @ViewBuilder
    private var studioGridWorkspace: some View {
        let showPlaylist = engine.visibleWindows.contains(.playlist)
        let showRack = engine.visibleWindows.contains(.channelRack)
        let showPiano = engine.visibleWindows.contains(.pianoRoll)
        let showMixer = engine.visibleWindows.contains(.mixer)

        VStack(spacing: 2) {
            if showPlaylist || showRack {
                HStack(spacing: 2) {
                    if showPlaylist {
                        StudioGlassWindow(
                            windowID: .playlist,
                            subtitle: "\(engine.playlistTracks.count) Tracks • \(engine.playlistClips.count) Clips • \(engine.transportMode.label)",
                            isActive: engine.activeWindow == .playlist,
                            onFocus: { engine.activeWindow = .playlist },
                            onClose: { engine.visibleWindows.remove(.playlist) }
                        ) {
                            PlaylistView(engine: engine)
                        }
                    }

                    if showRack {
                        StudioGlassWindow(
                            windowID: .channelRack,
                            subtitle: "Pattern \(engine.selectedPatternID) • \(engine.channels.count) Ch • Swing \(Int(engine.globalSwing * 100))%",
                            isActive: engine.activeWindow == .channelRack,
                            onFocus: { engine.activeWindow = .channelRack },
                            onClose: { engine.visibleWindows.remove(.channelRack) }
                        ) {
                            ChannelRackView(engine: engine)
                        }
                    }
                }
            }

            if showPiano || showMixer {
                HStack(spacing: 2) {
                    if showPiano {
                        StudioGlassWindow(
                            windowID: .pianoRoll,
                            subtitle: "\(engine.activePianoChannel?.name ?? "Channel") • \(engine.currentPianoNotes.count) notes • \(PianoRollTransformations.rootNames[engine.pianoRollScaleRoot]) \(engine.pianoRollScale.rawValue)",
                            isActive: engine.activeWindow == .pianoRoll,
                            onFocus: { engine.activeWindow = .pianoRoll },
                            onClose: { engine.visibleWindows.remove(.pianoRoll) }
                        ) {
                            PianoRollView(engine: engine)
                        }
                    }

                    if showMixer {
                        StudioGlassWindow(
                            windowID: .mixer,
                            subtitle: "Master + 125 Inserts • Sends/Sidechain • 10 FX Slots",
                            isActive: engine.activeWindow == .mixer,
                            onFocus: { engine.activeWindow = .mixer },
                            onClose: { engine.visibleWindows.remove(.mixer) }
                        ) {
                            MixerView(engine: engine)
                        }
                    }
                }
            }

            if !showPlaylist && !showRack && !showPiano && !showMixer {
                VStack(spacing: 10) {
                    Text("All Studio Windows Hidden")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(OpenRoomTheme.textPrimary)
                    Text("Press F5 (Playlist), F6 (Channel Rack), F7 (Piano Roll), or F9 (Mixer) to reopen.")
                        .font(.system(size: 11))
                        .foregroundStyle(OpenRoomTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(OpenRoomTheme.gridBg)
            }
        }
    }

    private var bottomStatusBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                GlassLED(isOn: engine.isEngineRunning, color: OpenRoomTheme.emerald, width: 7, height: 7)
                Text(engine.isEngineRunning ? "CoreAudio Active" : "Audio Engine Offline")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(OpenRoomTheme.textPrimary)
            }

            Text(String(format: "%.1f kHz  |  %d frames (%.2f ms)", engine.sampleRate / 1000.0, engine.bufferFrames, engine.latencyMs))
                .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                .foregroundStyle(OpenRoomTheme.textSecondary)

            Rectangle().fill(OpenRoomTheme.glassBorder).frame(width: 1, height: 12)

            Text(engine.projectStatusMessage)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(OpenRoomTheme.textSecondary)
                .lineLimit(1)

            Spacer()

            Text("MIDI: \(engine.midiManager.connectedDevices.count)  |  AU/VST3: \(engine.pluginHost.plugins.count)  |  Open Room v1.0.0 (MIT)")
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(OpenRoomTheme.textMuted)
        }
        .padding(.horizontal, 10)
        .frame(height: 22)
        .background(OpenRoomTheme.glassFillElevated)
        .overlay(Rectangle().fill(OpenRoomTheme.glassBorder).frame(height: 1), alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
    }
}
