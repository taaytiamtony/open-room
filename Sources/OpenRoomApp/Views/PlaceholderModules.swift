import SwiftUI

// MARK: - Channel Rack (F6) — Phase 1 Interactive Shell synced to C++ Clock

struct PreviewChannel: Identifiable {
    let id = UUID()
    let name: String
    let color: Color
    let mixerTrack: Int
    var muted: Bool = false
    var steps: [Bool]
}

struct ChannelRackModuleView: View {
    @ObservedObject var engine: AudioEngineBridge

    @State private var channels: [PreviewChannel] = [
        PreviewChannel(name: "OR Kick 808", color: OpenRoomTheme.amber, mixerTrack: 1,
                       steps: [true,false,false,false, true,false,false,false, true,false,false,false, true,false,false,false]),
        PreviewChannel(name: "Glass Clap", color: OpenRoomTheme.magenta, mixerTrack: 2,
                       steps: [false,false,false,false, true,false,false,false, false,false,false,false, true,false,false,false]),
        PreviewChannel(name: "Crisp Hat", color: OpenRoomTheme.cyan, mixerTrack: 3,
                       steps: [true,false,true,false, true,false,true,false, true,false,true,false, true,false,true,true]),
        PreviewChannel(name: "Open Synth", color: OpenRoomTheme.emerald, mixerTrack: 4,
                       steps: [true,false,false,true, false,false,true,false, false,false,true,false, false,true,false,false])
    ]

    var body: some View {
        VStack(spacing: 8) {
            // Channel Rows
            ScrollView {
                VStack(spacing: 6) {
                    ForEach($channels) { $ch in
                        HStack(spacing: 7) {
                            // Mute LED
                            Button {
                                ch.muted.toggle()
                            } label: {
                                GlassLED(isOn: !ch.muted, color: OpenRoomTheme.emerald, width: 10, height: 10)
                            }
                            .buttonStyle(.plain)

                            // Mixer Track badge
                            Text(String(format: "%02d", ch.mixerTrack))
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(OpenRoomTheme.textSecondary)
                                .frame(width: 24, height: 22)
                                .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 5))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5)
                                        .strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.7)
                                )

                            // Channel Name Pill
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(ch.color)
                                    .frame(width: 3, height: 14)
                                Text(ch.name)
                                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(ch.muted ? OpenRoomTheme.textMuted : OpenRoomTheme.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .frame(width: 112, height: 26)
                            .background(ch.color.opacity(ch.muted ? 0.04 : 0.14), in: RoundedRectangle(cornerRadius: 7))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .strokeBorder(ch.color.opacity(ch.muted ? 0.15 : 0.42), lineWidth: 0.8)
                            )

                            // 16 Glass Step Buttons (4 beats × 4 steps)
                            HStack(spacing: 3) {
                                ForEach(0..<16, id: \.self) { idx in
                                    let isBeatGroupAlt = (idx / 4) % 2 == 1
                                    let isCurrentStep = engine.isPlaying && ((engine.step - 1) % 16 == idx)
                                    let isOn = ch.steps[idx]

                                    Button {
                                        ch.steps[idx].toggle()
                                    } label: {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(
                                                isOn
                                                    ? ch.color.opacity(isCurrentStep ? 1.0 : 0.78)
                                                    : (isBeatGroupAlt ? Color.white.opacity(0.08) : Color.white.opacity(0.04))
                                            )
                                            .frame(height: 24)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                    .strokeBorder(
                                                        isCurrentStep ? OpenRoomTheme.amber : Color.white.opacity(isOn ? 0.45 : 0.10),
                                                        lineWidth: isCurrentStep ? 1.5 : 0.7
                                                    )
                                            )
                                            .shadow(color: isOn ? ch.color.opacity(isCurrentStep ? 0.85 : 0.35) : .clear, radius: isCurrentStep ? 7 : 3)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)
            }

            // Live Step Indicator Bar synced with C++ DSP clock
            HStack(spacing: 3) {
                Text("STEP CLOCK")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.textMuted)
                    .frame(width: 158, alignment: .leading)

                ForEach(0..<16, id: \.self) { idx in
                    let active = engine.isPlaying && ((engine.step - 1) % 16 == idx)
                    Capsule()
                        .fill(active ? OpenRoomTheme.amber : Color.white.opacity(idx % 4 == 0 ? 0.16 : 0.06))
                        .frame(height: 4)
                        .shadow(color: active ? OpenRoomTheme.amber.opacity(0.9) : .clear, radius: 5)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
        }
    }
}

// MARK: - Playlist (F5) — Phase 1 Arrangement Canvas with Live Playhead

struct PlaylistModuleView: View {
    @ObservedObject var engine: AudioEngineBridge

    private let trackLabels: [(String, Color)] = [
        ("1 • Drums", OpenRoomTheme.amber),
        ("2 • Synth Lead", OpenRoomTheme.cyan),
        ("3 • 808 Sub", OpenRoomTheme.violet),
        ("4 • Audio Loop", OpenRoomTheme.magenta),
        ("5 • Automation", OpenRoomTheme.emerald)
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Bar Ruler
            HStack(spacing: 0) {
                Text("TRACKS")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.textMuted)
                    .frame(width: 124, alignment: .leading)
                    .padding(.leading, 10)

                GeometryReader { geo in
                    let bars = 8
                    let barW = geo.size.width / CGFloat(bars)
                    ZStack(alignment: .leading) {
                        ForEach(1...bars, id: \.self) { b in
                            Text("\(b)")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(b == engine.bar ? OpenRoomTheme.amber : OpenRoomTheme.textMuted)
                                .position(x: CGFloat(b - 1) * barW + 10, y: 10)
                        }
                    }
                }
            }
            .frame(height: 20)
            .background(Color.black.opacity(0.28))

            Divider().background(Color.white.opacity(0.08))

            // Track Lanes + Live Playhead Overlay
            HStack(spacing: 0) {
                // Track Headers
                VStack(spacing: 4) {
                    ForEach(trackLabels.indices, id: \.self) { i in
                        HStack(spacing: 6) {
                            GlassLED(isOn: true, color: trackLabels[i].1, width: 6, height: 14)
                            Text(trackLabels[i].0)
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(OpenRoomTheme.textPrimary)
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                .padding(6)
                .frame(width: 134)

                // Canvas Grid + Preview Clips + Live Playhead
                GeometryReader { geo in
                    let totalBeats: Double = 32.0 // 8 bars of 4/4
                    let playheadRatio = CGFloat(engine.ppqPosition.truncatingRemainder(dividingBy: totalBeats) / totalBeats)
                    let playheadX = max(0, min(geo.size.width, playheadRatio * geo.size.width))

                    ZStack(alignment: .topLeading) {
                        // Beat/Bar Grid
                        Canvas { context, size in
                            let barCount = 8
                            let barWidth = size.width / CGFloat(barCount)
                            for i in 0...barCount {
                                let x = CGFloat(i) * barWidth
                                var path = Path()
                                path.move(to: CGPoint(x: x, y: 0))
                                path.addLine(to: CGPoint(x: x, y: size.height))
                                context.stroke(path, with: .color(.white.opacity(0.11)), lineWidth: 1)

                                if i < barCount {
                                    for sub in 1..<4 {
                                        let sx = x + barWidth * CGFloat(sub) / 4.0
                                        var sp = Path()
                                        sp.move(to: CGPoint(x: sx, y: 0))
                                        sp.addLine(to: CGPoint(x: sx, y: size.height))
                                        context.stroke(sp, with: .color(.white.opacity(0.04)), lineWidth: 0.7)
                                    }
                                }
                            }
                            let rowH = size.height / 5.0
                            for r in 1..<5 {
                                let y = CGFloat(r) * rowH
                                var hp = Path()
                                hp.move(to: CGPoint(x: 0, y: y))
                                hp.addLine(to: CGPoint(x: size.width, y: y))
                                context.stroke(hp, with: .color(.white.opacity(0.07)), lineWidth: 0.8)
                            }
                        }

                        // Preview Clips
                        let rowH = geo.size.height / 5.0
                        let barW = geo.size.width / 8.0
                        PlaylistClipPreview(title: "Pattern 1 — Main Beat", color: OpenRoomTheme.amber)
                            .frame(width: barW * 4 - 4, height: rowH - 8)
                            .offset(x: 2, y: 4)
                        PlaylistClipPreview(title: "Pattern 1 — Main Beat", color: OpenRoomTheme.amber)
                            .frame(width: barW * 4 - 4, height: rowH - 8)
                            .offset(x: barW * 4 + 2, y: 4)
                        PlaylistClipPreview(title: "Pattern 2 — Lead Synth", color: OpenRoomTheme.cyan)
                            .frame(width: barW * 4 - 4, height: rowH - 8)
                            .offset(x: barW * 2 + 2, y: rowH + 4)
                        PlaylistClipPreview(title: "Pattern 3 — 808 Sub", color: OpenRoomTheme.violet)
                            .frame(width: barW * 6 - 4, height: rowH - 8)
                            .offset(x: barW * 1 + 2, y: rowH * 2 + 4)
                        PlaylistClipPreview(title: "Master Filter Cutoff (Auto)", color: OpenRoomTheme.emerald, isAutomation: true)
                            .frame(width: barW * 8 - 4, height: rowH - 8)
                            .offset(x: 2, y: rowH * 4 + 4)

                        // Glowing Live Playhead
                        Rectangle()
                            .fill(OpenRoomTheme.amber)
                            .frame(width: 2, height: geo.size.height)
                            .shadow(color: OpenRoomTheme.amber.opacity(0.9), radius: 6)
                            .offset(x: playheadX)
                    }
                }
                .padding(.vertical, 6)
                .padding(.trailing, 8)
            }
        }
    }
}

private struct PlaylistClipPreview: View {
    let title: String
    let color: Color
    var isAutomation: Bool = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(color.opacity(0.18))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(color.opacity(0.62), lineWidth: 1)
                )

            if isAutomation {
                GeometryReader { g in
                    Path { p in
                        p.move(to: CGPoint(x: 6, y: g.size.height - 6))
                        p.addCurve(
                            to: CGPoint(x: g.size.width - 6, y: 14),
                            control1: CGPoint(x: g.size.width * 0.35, y: g.size.height - 6),
                            control2: CGPoint(x: g.size.width * 0.65, y: 14)
                        )
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                }
            }

            Text(title)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(OpenRoomTheme.textPrimary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
        }
    }
}

// MARK: - Piano Roll (F7) — Interactive Playable Keys + Scale Grid

struct PianoRollModuleView: View {
    @ObservedObject var engine: AudioEngineBridge

    // 13 notes from C5 down to C4 (MIDI 72..60)
    private let midiNotes: [(UInt8, String, Bool)] = [
        (72, "C5", false), (71, "B4", false), (70, "A#4", true), (69, "A4", false),
        (68, "G#4", true), (67, "G4", false), (66, "F#4", true), (65, "F4", false),
        (64, "E4", false), (63, "D#4", true), (62, "D4", false), (61, "C#4", true), (60, "C4", false)
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                // Playable Piano Keyboard Column
                VStack(spacing: 1) {
                    ForEach(midiNotes, id: \.0) { note, label, isBlack in
                        let pressed = engine.activeMidiNotes.contains(note)
                        HStack {
                            Spacer()
                            Text(label)
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(pressed ? .black : (isBlack ? OpenRoomTheme.textSecondary : Color.black.opacity(0.75)))
                                .padding(.trailing, 5)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(
                            pressed
                                ? OpenRoomTheme.amber
                                : (isBlack ? Color(red: 0.12, green: 0.13, blue: 0.18) : Color.white.opacity(0.84))
                        )
                        .overlay(
                            Rectangle()
                                .strokeBorder(Color.black.opacity(0.35), lineWidth: 0.5)
                        )
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { _ in
                                    if !engine.activeMidiNotes.contains(note) {
                                        engine.noteOn(note, velocity: 0.85)
                                    }
                                }
                                .onEnded { _ in
                                    engine.noteOff(note)
                                }
                        )
                    }
                }
                .frame(width: 56)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .padding(6)

                // Scale-Highlighted Grid + Live Note Highlight + Playhead
                GeometryReader { geo in
                    let rowH = geo.size.height / CGFloat(midiNotes.count)
                    let playheadRatio = CGFloat(engine.ppqPosition.truncatingRemainder(dividingBy: 4.0) / 4.0)

                    ZStack(alignment: .topLeading) {
                        // Scale rows (C minor highlight)
                        VStack(spacing: 0) {
                            ForEach(midiNotes, id: \.0) { note, _, isBlack in
                                let pressed = engine.activeMidiNotes.contains(note)
                                Rectangle()
                                    .fill(
                                        pressed
                                            ? OpenRoomTheme.amber.opacity(0.24)
                                            : (isBlack ? Color.black.opacity(0.25) : Color.white.opacity(0.03))
                                    )
                                    .overlay(
                                        Rectangle()
                                            .frame(height: 0.5)
                                            .foregroundStyle(Color.white.opacity(0.06)),
                                        alignment: .bottom
                                    )
                            }
                        }

                        // Vertical 16th-note subdivisions
                        Canvas { ctx, size in
                            let stepW = size.width / 16.0
                            for s in 0...16 {
                                let x = CGFloat(s) * stepW
                                var p = Path()
                                p.move(to: CGPoint(x: x, y: 0))
                                p.addLine(to: CGPoint(x: x, y: size.height))
                                ctx.stroke(p, with: .color(.white.opacity(s % 4 == 0 ? 0.14 : 0.05)), lineWidth: s % 4 == 0 ? 1 : 0.6)
                            }
                        }

                        // Sample preview chord notes (C4, D#4, G4, A#4)
                        let stepW = geo.size.width / 16.0
                        PianoNoteBlock(label: "C4", color: OpenRoomTheme.emerald)
                            .frame(width: stepW * 4 - 2, height: rowH - 2)
                            .offset(x: 1, y: rowH * 12 + 1)
                        PianoNoteBlock(label: "D#4", color: OpenRoomTheme.emerald)
                            .frame(width: stepW * 4 - 2, height: rowH - 2)
                            .offset(x: stepW * 4 + 1, y: rowH * 9 + 1)
                        PianoNoteBlock(label: "G4", color: OpenRoomTheme.emerald)
                            .frame(width: stepW * 4 - 2, height: rowH - 2)
                            .offset(x: stepW * 8 + 1, y: rowH * 5 + 1)
                        PianoNoteBlock(label: "A#4", color: OpenRoomTheme.cyan)
                            .frame(width: stepW * 4 - 2, height: rowH - 2)
                            .offset(x: stepW * 12 + 1, y: rowH * 2 + 1)

                        // Playhead
                        Rectangle()
                            .fill(OpenRoomTheme.amber)
                            .frame(width: 2, height: geo.size.height)
                            .shadow(color: OpenRoomTheme.amber.opacity(0.85), radius: 5)
                            .offset(x: playheadRatio * geo.size.width)
                    }
                }
                .padding(.vertical, 6)
                .padding(.trailing, 8)
            }
        }
    }
}

private struct PianoNoteBlock: View {
    let label: String
    let color: Color

    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(.black.opacity(0.85))
                .padding(.leading, 4)
            Spacer()
        }
        .background(color.opacity(0.85), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(Color.white.opacity(0.45), lineWidth: 0.7)
        )
        .shadow(color: color.opacity(0.4), radius: 4)
    }
}

// MARK: - Mixer (F9) — Master + Insert Preview Strips & FX Rack

struct MixerModuleView: View {
    @ObservedObject var engine: AudioEngineBridge
    @State private var selectedInsert: Int = 0
    @State private var faderValues: [Double] = [0.82, 0.78, 0.70, 0.74, 0.85, 0.68, 0.64, 0.72, 0.60]

    private let stripNames = ["Master", "Kick", "Clap", "Hi-Hat", "808", "Lead", "Pad", "Vox", "FX Bus"]
    private let stripColors: [Color] = [
        OpenRoomTheme.amber, OpenRoomTheme.amber, OpenRoomTheme.magenta,
        OpenRoomTheme.cyan, OpenRoomTheme.violet, OpenRoomTheme.emerald,
        OpenRoomTheme.cyan, OpenRoomTheme.magenta, OpenRoomTheme.amber
    ]

    var body: some View {
        HStack(spacing: 8) {
            // Channel Strips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(0..<stripNames.count, id: \.self) { i in
                        let isMaster = i == 0
                        let isSelected = selectedInsert == i
                        VStack(spacing: 5) {
                            Text(isMaster ? "M" : "\(i)")
                                .font(.system(size: 9, weight: .heavy, design: .monospaced))
                                .foregroundStyle(isMaster ? OpenRoomTheme.amber : OpenRoomTheme.textMuted)

                            Text(stripNames[i])
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(OpenRoomTheme.textPrimary)
                                .lineLimit(1)

                            GlassLED(isOn: true, color: OpenRoomTheme.emerald, width: 12, height: 5)

                            // Live meter + glass fader track
                            HStack(spacing: 4) {
                                SinglePeakBar(
                                    level: isMaster ? engine.peakL : (engine.peakL * Float(faderValues[i]) * (i <= 4 ? 0.8 : 0.25)),
                                    hold: isMaster ? engine.peakHoldL : 0
                                )
                                SinglePeakBar(
                                    level: isMaster ? engine.peakR : (engine.peakR * Float(faderValues[i]) * (i <= 4 ? 0.8 : 0.25)),
                                    hold: isMaster ? engine.peakHoldR : 0
                                )

                                // Fader track
                                GeometryReader { g in
                                    let val = isMaster ? Double(engine.masterVolume / 1.25) : faderValues[i]
                                    let thumbY = g.size.height * (1.0 - CGFloat(val))
                                    ZStack(alignment: .top) {
                                        Capsule()
                                            .fill(Color.black.opacity(0.45))
                                            .frame(width: 4)
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(
                                                LinearGradient(
                                                    colors: [Color.white.opacity(0.85), Color.white.opacity(0.45)],
                                                    startPoint: .top,
                                                    endPoint: .bottom
                                                )
                                            )
                                            .frame(width: 14, height: 10)
                                            .overlay(
                                                Rectangle()
                                                    .fill(stripColors[i])
                                                    .frame(height: 1.5)
                                            )
                                            .offset(y: max(0, min(g.size.height - 10, thumbY - 5)))
                                    }
                                    .frame(maxWidth: .infinity)
                                    .contentShape(Rectangle())
                                    .gesture(
                                        DragGesture(minimumDistance: 0)
                                            .onChanged { drag in
                                                let ratio = 1.0 - Double(max(0, min(g.size.height, drag.location.y)) / max(g.size.height, 1))
                                                if isMaster {
                                                    engine.setMasterVolume(Float(ratio * 1.25))
                                                } else {
                                                    faderValues[i] = ratio
                                                }
                                            }
                                    )
                                }
                                .frame(width: 16)
                            }
                            .frame(maxHeight: .infinity)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 8)
                        .frame(width: 58)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(isSelected ? stripColors[i].opacity(0.14) : Color.white.opacity(0.035))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(isSelected ? stripColors[i].opacity(0.65) : OpenRoomTheme.glassBorder, lineWidth: 0.9)
                        )
                        .onTapGesture {
                            selectedInsert = i
                        }
                    }
                }
                .padding(.vertical, 8)
                .padding(.leading, 10)
            }

            Divider().background(Color.white.opacity(0.1))

            // 10-Slot Effect Rack Preview
            VStack(alignment: .leading, spacing: 4) {
                Text("FX RACK • \(stripNames[selectedInsert].uppercased())")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .foregroundStyle(OpenRoomTheme.textSecondary)
                    .padding(.bottom, 2)

                ForEach(1...10, id: \.self) { slot in
                    HStack(spacing: 6) {
                        Text("\(slot)")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(OpenRoomTheme.textMuted)
                            .frame(width: 14)
                        Text(slot == 1 && selectedInsert == 0 ? "Open Limiter (Phase 5)" : "Empty Slot")
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .foregroundStyle(slot == 1 && selectedInsert == 0 ? OpenRoomTheme.amber : OpenRoomTheme.textMuted)
                            .lineLimit(1)
                        Spacer()
                        GlassLED(isOn: slot == 1 && selectedInsert == 0, color: OpenRoomTheme.emerald, width: 7, height: 7)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 5))
                }
            }
            .frame(width: 175)
            .padding(.vertical, 8)
            .padding(.trailing, 10)
        }
    }
}

// MARK: - Plugin Picker Overlay (F8) — Interactive Launcher

struct PluginPickerOverlayView: View {
    @ObservedObject var engine: AudioEngineBridge
    let onDismiss: () -> Void

    private let generators: [(String, String, Color, ChannelTypeOption)] = [
        ("Sampler", "Ready", OpenRoomTheme.amber, .sampler),
        ("3xOsc", "Ready", OpenRoomTheme.amber, .threeOsc),
        ("Open Synth (WT+FM)", "Ready", OpenRoomTheme.cyan, .openSynth),
        ("Drum Pad Rack (FPC)", "Ready", OpenRoomTheme.magenta, .drumPadRack),
        ("Loop Slicer", "Ready", OpenRoomTheme.violet, .loopSlicer),
        ("Layer", "Ready", OpenRoomTheme.emerald, .layer)
    ]

    private let effects: [(String, String, Color, FXTypeOption?)] = [
        ("Parametric EQ 2", "FX", OpenRoomTheme.cyan, .parametricEQ),
        ("Compressor & Limiter", "FX", OpenRoomTheme.amber, .compLimiter),
        ("Reverb 2", "FX", OpenRoomTheme.violet, .reverb),
        ("Delay 3", "FX", OpenRoomTheme.emerald, .delay),
        ("WaveShaper / Dist", "FX", OpenRoomTheme.magenta, .waveShaper),
        ("Modulation (Ch/Fl/Ph)", "FX", OpenRoomTheme.cyan, .modulation),
        ("Gross Beat (Time/Vol)", "FX", OpenRoomTheme.amber, .grossBeat),
        ("Edison Audio Editor", "Tool", OpenRoomTheme.crimson, nil),
        ("Studio Analyzers", "Tool", OpenRoomTheme.emerald, nil)
    ]

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("PLUGIN PICKER (CLICK TO ADD / OPEN)", systemImage: "square.grid.2x2")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(OpenRoomTheme.textPrimary)
                    Spacer()
                    Button("Close (Esc)", action: onDismiss)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(OpenRoomTheme.textSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                }

                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("GENERATORS")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(OpenRoomTheme.amber)
                        ForEach(generators, id: \.0) { item in
                            Button {
                                engine.addChannel(type: item.3)
                                onDismiss()
                            } label: {
                                pluginCard(name: item.0, phase: item.1, color: item.2)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        Text("EFFECTS & STUDIO TOOLS")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(OpenRoomTheme.cyan)
                        ForEach(effects, id: \.0) { item in
                            Button {
                                if let fx = item.3 {
                                    let tr = engine.selectedMixerTrackIndex
                                    let slot = engine.mixerTracks[tr].fxSlots.firstIndex(where: { $0.type == .none }) ?? 0
                                    engine.setMixerFXType(trackIndex: tr, slotIndex: slot, type: fx)
                                    engine.openFXEditor = OpenFXEditorRef(trackIndex: tr, slotIndex: slot)
                                } else if item.0.contains("Edison") {
                                    engine.showEdison = true
                                } else {
                                    engine.showAnalyzers = true
                                }
                                onDismiss()
                            } label: {
                                pluginCard(name: item.0, phase: item.1, color: item.2)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(20)
            .frame(width: 600)
            .openRoomGlass(cornerRadius: 20, tint: OpenRoomTheme.glassFillElevated, accentGlow: OpenRoomTheme.magenta, elevated: true)
        }
    }

    private func pluginCard(name: String, phase: String, color: Color) -> some View {
        HStack {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(name)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(OpenRoomTheme.textPrimary)
            Spacer()
            Text(phase)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(color.opacity(0.14), in: Capsule())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.7))
    }
}
