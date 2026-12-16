import SwiftUI

// MARK: - Offline Audio Export Dialog (WAV 16/24/32, FLAC, M4A + Split Mixer Tracks)

struct ExportAudioWindowView: View {
    @ObservedObject var engine: AudioEngineBridge
    let onClose: () -> Void

    @State private var options = AudioExportOptions()
    @State private var statusText: String = "Ready to render offline"
    @State private var isExporting: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            windowHeader(title: "Export Audio", subtitle: "Deterministic C++20 Offline Render", onClose: onClose)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Format")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(OpenRoomTheme.textSecondary)
                        .frame(width: 110, alignment: .leading)
                    Picker("", selection: $options.format) {
                        ForEach(ExportAudioFormat.allCases) { f in
                            Text(f.rawValue).tag(f)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                }

                HStack {
                    Text("Length (Bars)")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(OpenRoomTheme.textSecondary)
                        .frame(width: 110, alignment: .leading)
                    HStack(spacing: 4) {
                        ForEach([4.0, 8.0, 16.0, 32.0], id: \.self) { beats in
                            let active = options.durationBeats == beats
                            Button("\(Int(beats / 4)) Bars") { options.durationBeats = beats }
                                .buttonStyle(.plain)
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(active ? Color.black : OpenRoomTheme.textPrimary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(active ? OpenRoomTheme.amber : OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))
                                .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1))
                        }
                    }
                }

                HStack {
                    Text("Tail (Reverb/Delay)")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(OpenRoomTheme.textSecondary)
                        .frame(width: 110, alignment: .leading)
                    Slider(value: $options.tailSeconds, in: 0.0...6.0, step: 0.5)
                        .tint(OpenRoomTheme.amber)
                    Text(String(format: "%.1fs", options.tailSeconds))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.textPrimary)
                        .frame(width: 34, alignment: .trailing)
                }

                Toggle("Normalize Output (-0.1 dB)", isOn: $options.normalize)
                    .font(.system(size: 10.5))
                    .foregroundStyle(OpenRoomTheme.textPrimary)

                Toggle("Split Mixer Tracks (Export Individual Stems)", isOn: $options.splitMixerTracks)
                    .font(.system(size: 10.5))
                    .foregroundStyle(OpenRoomTheme.textPrimary)

                Rectangle().fill(OpenRoomTheme.glassBorder).frame(height: 1)

                HStack {
                    Text(statusText)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.textSecondary)
                        .lineLimit(2)
                    Spacer()
                    Button {
                        isExporting = true
                        statusText = "Rendering..."
                        engine.exportAudioInteractive(options: options) { msg in
                            statusText = msg
                            isExporting = false
                        }
                    } label: {
                        Text(isExporting ? "Rendering..." : "Start Export")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(OpenRoomTheme.amber, in: RoundedRectangle(cornerRadius: 2))
                    }
                    .buttonStyle(.plain)
                    .disabled(isExporting)
                }
            }
            .padding(14)
        }
        .frame(width: 440)
        .openRoomGlass(cornerRadius: 3, tint: OpenRoomTheme.glassFill, elevated: true)
    }
}

// MARK: - AUv2/AUv3 & VST3 Plugin Manager Window

struct PluginManagerWindowView: View {
    @ObservedObject var pluginHost: PluginHostManager
    let onClose: () -> Void

    @State private var searchText: String = ""
    @State private var filterFormat: ExternalPluginFormat? = nil

    private var filtered: [DiscoveredPlugin] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return pluginHost.plugins.filter { p in
            let fmtOK = filterFormat == nil || p.format == filterFormat
            let qOK = q.isEmpty || p.name.lowercased().contains(q) || p.manufacturer.lowercased().contains(q)
            return fmtOK && qOK
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            windowHeader(title: "Plugin Manager (AUv2 / AUv3 / VST3)", subtitle: pluginHost.lastStatus, onClose: onClose)

            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    TextField("Search installed Audio Units & VST3...", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(OpenRoomTheme.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))
                        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1))

                    Button("All") { filterFormat = nil }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(filterFormat == nil ? Color.black : OpenRoomTheme.textSecondary)
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .background(filterFormat == nil ? OpenRoomTheme.amber : OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))

                    ForEach(ExternalPluginFormat.allCases) { fmt in
                        let active = filterFormat == fmt
                        Button(fmt.rawValue) { filterFormat = fmt }
                            .buttonStyle(.plain)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(active ? Color.black : OpenRoomTheme.textSecondary)
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .background(active ? OpenRoomTheme.amber : OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))
                    }

                    Button("Rescan") { pluginHost.scanAllPlugins() }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(OpenRoomTheme.textPrimary)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(OpenRoomTheme.channelButton, in: RoundedRectangle(cornerRadius: 2))
                        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1))
                }

                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filtered) { plugin in
                            HStack(spacing: 8) {
                                Text(plugin.format == .vst3 ? "VST3" : (plugin.format == .auInstrument ? "AUi" : "AUfx"))
                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(plugin.format == .auInstrument ? OpenRoomTheme.amber : OpenRoomTheme.cyan)
                                    .frame(width: 34)
                                    .padding(.vertical, 2)
                                    .background(OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))

                                Text(plugin.name)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(OpenRoomTheme.textPrimary)
                                    .lineLimit(1)

                                Text(plugin.manufacturer)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(OpenRoomTheme.textSecondary)
                                    .lineLimit(1)

                                Spacer()

                                Button("Open") {
                                    pluginHost.openPlugin(plugin)
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(OpenRoomTheme.textPrimary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(OpenRoomTheme.channelButton, in: RoundedRectangle(cornerRadius: 2))
                                .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(OpenRoomTheme.glassFillDark.opacity(0.65), in: RoundedRectangle(cornerRadius: 2))
                        }
                    }
                }
                .frame(height: 290)
            }
            .padding(12)
        }
        .frame(width: 600)
        .openRoomGlass(cornerRadius: 3, tint: OpenRoomTheme.glassFill, elevated: true)
    }
}

// MARK: - CoreMIDI Settings & MIDI Learn Window

struct MIDISettingsWindowView: View {
    @ObservedObject var midi: CoreMIDIManager
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            windowHeader(title: "CoreMIDI & MIDI Learn", subtitle: midi.lastEventSummary, onClose: onClose)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("CONNECTED MIDI INPUTS (\(midi.connectedDevices.count))")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.textSecondary)
                    Spacer()
                    Button("Refresh Devices") { midi.refreshDevices() }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(OpenRoomTheme.textPrimary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(OpenRoomTheme.channelButton, in: RoundedRectangle(cornerRadius: 2))
                        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1))
                }

                if midi.connectedDevices.isEmpty {
                    Text("No hardware MIDI controllers detected. Connect a USB/Bluetooth MIDI keyboard or virtual IAC Bus.")
                        .font(.system(size: 10))
                        .foregroundStyle(OpenRoomTheme.textMuted)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(midi.connectedDevices, id: \.self) { dev in
                            HStack(spacing: 6) {
                                GlassLED(isOn: true, color: OpenRoomTheme.emerald, width: 7, height: 7)
                                Text(dev)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(OpenRoomTheme.textPrimary)
                                Spacer()
                                Text("Active")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(OpenRoomTheme.emerald)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))
                        }
                    }
                }

                Rectangle().fill(OpenRoomTheme.glassBorder).frame(height: 1)

                Text("MIDI LEARN (LINK HARDWARE CC KNOB TO PARAMETER)")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.textSecondary)

                HStack(spacing: 6) {
                    Picker("", selection: $midi.learnTarget) {
                        ForEach(MIDILearnTarget.allCases) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    .labelsHidden()

                    Button(midi.isLearning ? "Waiting for CC..." : "Start MIDI Learn") {
                        midi.isLearning.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(midi.isLearning ? Color.black : OpenRoomTheme.textPrimary)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(midi.isLearning ? OpenRoomTheme.amber : OpenRoomTheme.channelButton, in: RoundedRectangle(cornerRadius: 2))
                    .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1))
                }

                if !midi.mappings.isEmpty {
                    VStack(spacing: 3) {
                        ForEach(midi.mappings) { m in
                            HStack {
                                Text("CC #\(m.cc) (Ch \(m.channel + 1))")
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(OpenRoomTheme.amber)
                                Text("-> \(m.target.rawValue)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(OpenRoomTheme.textPrimary)
                                Spacer()
                                Button("Remove") { midi.removeMapping(m.id) }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 9))
                                    .foregroundStyle(OpenRoomTheme.crimson)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))
                        }
                    }
                }
            }
            .padding(14)
        }
        .frame(width: 470)
        .openRoomGlass(cornerRadius: 3, tint: OpenRoomTheme.glassFill, elevated: true)
    }
}

private func windowHeader(title: String, subtitle: String, onClose: @escaping () -> Void) -> some View {
    VStack(spacing: 0) {
        HStack {
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(OpenRoomTheme.textPrimary)
            Text("— \(subtitle)")
                .font(.system(size: 9.5))
                .foregroundStyle(OpenRoomTheme.textSecondary)
                .lineLimit(1)
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(OpenRoomTheme.textSecondary)
                    .frame(width: 18, height: 18)
                    .background(OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(OpenRoomTheme.glassFillElevated)

        Rectangle().fill(OpenRoomTheme.glassBorder).frame(height: 1)
    }
}
