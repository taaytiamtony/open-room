import SwiftUI

// MARK: - Edison Audio Recorder & Editor (Floating Open Room Glass Window)

struct EdisonEditorWindowView: View {
    @ObservedObject var engine: AudioEngineBridge
    let onClose: () -> Void

    var body: some View {
        let durSec = Double(engine.edisonLeft.count) / max(1, engine.sampleRate)

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "waveform.and.mic")
                    .foregroundStyle(OpenRoomTheme.crimson)
                Text("EDISON • AUDIO RECORDER & EDITOR")
                    .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(OpenRoomTheme.textPrimary)
                Spacer()
                Text(String(format: "%.2f sec", durSec))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.cyan)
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
            .background(OpenRoomTheme.crimson.opacity(0.14))

            Divider().background(Color.white.opacity(0.12))

            VStack(spacing: 10) {
                // Transport & DSP Edit Controls
                HStack(spacing: 6) {
                    Button {
                        engine.toggleEdisonRecording()
                    } label: {
                        Label(engine.edisonRecording ? "Stop Rec" : "Record Master", systemImage: engine.edisonRecording ? "stop.fill" : "record.circle.fill")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(engine.edisonRecording ? .white : OpenRoomTheme.crimson)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(engine.edisonRecording ? OpenRoomTheme.crimson : OpenRoomTheme.crimson.opacity(0.18), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    edisonBtn("Play", icon: "play.fill", color: OpenRoomTheme.emerald) { engine.edisonExportTo(destination: "audition") }
                    edisonBtn("Trim", icon: "scissors", color: OpenRoomTheme.cyan) { engine.edisonTrimToSelection() }
                    edisonBtn("Fade In", icon: "arrow.up.right", color: OpenRoomTheme.cyan) { engine.edisonFade(isIn: true) }
                    edisonBtn("Fade Out", icon: "arrow.down.right", color: OpenRoomTheme.cyan) { engine.edisonFade(isIn: false) }
                    edisonBtn("Normalize", icon: "arrow.up.and.down", color: OpenRoomTheme.amber) { engine.edisonNormalize() }
                    edisonBtn("Reverse", icon: "arrow.left.arrow.right", color: OpenRoomTheme.violet) { engine.edisonReverse() }
                    Spacer()
                }

                // Interactive Waveform with Draggable Selection Region
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Canvas { ctx, size in
                            let midY = size.height * 0.5
                            var zero = Path()
                            zero.move(to: CGPoint(x: 0, y: midY)); zero.addLine(to: CGPoint(x: size.width, y: midY))
                            ctx.stroke(zero, with: .color(.white.opacity(0.12)), lineWidth: 0.7)

                            let peaks = engine.edisonPeaks
                            if !peaks.isEmpty {
                                let w = size.width / CGFloat(peaks.count)
                                for i in 0..<peaks.count {
                                    let h = max(2, CGFloat(min(1, peaks[i])) * size.height * 0.88)
                                    let rect = CGRect(x: CGFloat(i) * w, y: midY - h * 0.5, width: max(1.5, w - 0.8), height: h)
                                    ctx.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(OpenRoomTheme.amber.opacity(0.88)))
                                }
                            } else {
                                ctx.draw(
                                    Text("Hit 'Record Master' + Play to capture audio, select a region, edit & send to Sampler / Playlist")
                                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                        .foregroundStyle(OpenRoomTheme.textMuted),
                                    at: CGPoint(x: size.width * 0.5, y: midY)
                                )
                            }

                            let sx = CGFloat(engine.edisonSelStart) * size.width
                            let ex = CGFloat(engine.edisonSelEnd) * size.width
                            ctx.fill(Path(CGRect(x: sx, y: 0, width: max(0, ex - sx), height: size.height)), with: .color(OpenRoomTheme.cyan.opacity(0.16)))
                        }
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 2)
                                .onChanged { g in
                                    let a = Double(max(0, min(geo.size.width, g.startLocation.x)) / max(1, geo.size.width))
                                    let b = Double(max(0, min(geo.size.width, g.location.x)) / max(1, geo.size.width))
                                    engine.edisonSelStart = min(a, b)
                                    engine.edisonSelEnd = max(a, b)
                                }
                        )
                    }
                }
                .frame(height: 120)
                .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.9))

                // Export Buttons (Send directly to Sampler or Playlist!)
                HStack(spacing: 10) {
                    Spacer()
                    Button {
                        engine.edisonExportTo(destination: "sampler")
                    } label: {
                        Label("Send to Channel Rack (Sampler)", systemImage: "plus.circle.fill")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(OpenRoomTheme.amber, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(engine.edisonLeft.isEmpty)

                    Button {
                        engine.edisonExportTo(destination: "playlist")
                    } label: {
                        Label("Send to Playlist (Audio Clip)", systemImage: "rectangle.stack.badge.plus")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(OpenRoomTheme.cyan, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(engine.edisonLeft.isEmpty)
                }
            }
            .padding(14)
        }
        .frame(width: 620)
        .openRoomGlass(cornerRadius: 18, tint: OpenRoomTheme.glassFillElevated, accentGlow: OpenRoomTheme.crimson, elevated: true)
    }

    private func edisonBtn(_ title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 8.5))
                Text(title).font(.system(size: 9.5, weight: .bold, design: .rounded))
            }
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .disabled(engine.edisonLeft.isEmpty)
    }
}

// MARK: - Studio Analyzers Suite (Wave Candy: Vectorscope, Spectrometer, LUFS/RMS & Chromatic Tuner)

struct StudioAnalyzersWindowView: View {
    @ObservedObject var engine: AudioEngineBridge
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "waveform.path.ecg.rectangle.fill")
                    .foregroundStyle(OpenRoomTheme.cyan)
                Text("OPEN ROOM ANALYZERS • WAVE CANDY & TUNER")
                    .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(OpenRoomTheme.textPrimary)
                Spacer()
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
            .background(OpenRoomTheme.cyan.opacity(0.14))

            Divider().background(Color.white.opacity(0.12))

            HStack(spacing: 12) {
                // 1. Stereo Vectorscope / Goniometer + Phase Correlation Bar
                VStack(spacing: 6) {
                    Text("VECTORSCOPE (STEREO PHASE)")
                        .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.cyan)

                    Canvas { ctx, size in
                        let cx = size.width * 0.5, cy = size.height * 0.5
                        let r = min(cx, cy) - 6
                        ctx.stroke(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.12)), lineWidth: 1)
                        var diag1 = Path(); diag1.move(to: CGPoint(x: cx - r * 0.7, y: cy - r * 0.7)); diag1.addLine(to: CGPoint(x: cx + r * 0.7, y: cy + r * 0.7))
                        var diag2 = Path(); diag2.move(to: CGPoint(x: cx + r * 0.7, y: cy - r * 0.7)); diag2.addLine(to: CGPoint(x: cx - r * 0.7, y: cy + r * 0.7))
                        ctx.stroke(diag1, with: .color(.white.opacity(0.08)), lineWidth: 0.7)
                        ctx.stroke(diag2, with: .color(.white.opacity(0.08)), lineWidth: 0.7)

                        let n = min(engine.stereoScopeL.count, engine.stereoScopeR.count)
                        for i in stride(from: 0, to: n, by: 2) {
                            let l = Double(engine.stereoScopeL[i])
                            let rv = Double(engine.stereoScopeR[i])
                            // Classic 45-deg rotated M/S Goniometer coordinates
                            let x = cx + CGFloat((l - rv) * 0.707) * r
                            let y = cy - CGFloat((l + rv) * 0.707) * r
                            ctx.fill(Path(CGRect(x: x - 1.2, y: y - 1.2, width: 2.4, height: 2.4)), with: .color(OpenRoomTheme.cyan.opacity(0.75)))
                        }
                    }
                    .frame(width: 155, height: 155)
                    .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.9))

                    HStack {
                        Text("CORR")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(OpenRoomTheme.textMuted)
                        Spacer()
                        Text(String(format: "%+.2f", engine.phaseCorrelation))
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(engine.phaseCorrelation >= 0 ? OpenRoomTheme.emerald : OpenRoomTheme.crimson)
                    }
                    .frame(width: 155)
                }

                // 2. Spectrometer + LUFS Loudness
                VStack(spacing: 6) {
                    Text("SPECTROMETER & LUFS")
                        .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.amber)

                    Canvas { ctx, size in
                        let spec = engine.spectrum16
                        let w = size.width / CGFloat(max(1, spec.count))
                        for i in 0..<spec.count {
                            let lvl = min(1.0, CGFloat(spec[i]) * 2.5)
                            let h = lvl * size.height * 0.92
                            let rect = CGRect(x: CGFloat(i) * w + 1.5, y: size.height - h, width: max(3, w - 3), height: h)
                            ctx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(lvl > 0.65 ? OpenRoomTheme.amber : OpenRoomTheme.emerald.opacity(0.85)))
                        }
                    }
                    .frame(width: 205, height: 155)
                    .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.9))

                    HStack {
                        Text("MOMENTARY LUFS")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(OpenRoomTheme.textMuted)
                        Spacer()
                        Text(String(format: "%.1f LUFS", engine.lufsMomentary))
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(OpenRoomTheme.amber)
                    }
                    .frame(width: 205)
                }

                // 3. Chromatic Tuner
                VStack(spacing: 8) {
                    Text("CHROMATIC TUNER")
                        .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.emerald)

                    VStack(spacing: 6) {
                        Text(engine.tunerNoteName)
                            .font(.system(size: 36, weight: .heavy, design: .rounded))
                            .foregroundStyle(abs(engine.tunerCents) < 8 && engine.tunerFreqHz > 0 ? OpenRoomTheme.emerald : OpenRoomTheme.amber)
                        Text(engine.tunerFreqHz > 0 ? String(format: "%.1f Hz", engine.tunerFreqHz) : "Play a note...")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(OpenRoomTheme.textSecondary)

                        // Cents deviation gauge (-50 .. +50)
                        GeometryReader { g in
                            let cx = g.size.width * 0.5
                            let offset = CGFloat(min(max(engine.tunerCents / 50.0, -1), 1)) * (g.size.width * 0.44)
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.10)).frame(height: 6)
                                Rectangle().fill(OpenRoomTheme.emerald).frame(width: 2, height: 12).position(x: cx, y: 6)
                                Circle()
                                    .fill(abs(engine.tunerCents) < 8 ? OpenRoomTheme.emerald : OpenRoomTheme.amber)
                                    .frame(width: 10, height: 10)
                                    .position(x: cx + offset, y: 6)
                            }
                        }
                        .frame(height: 14)
                        .padding(.horizontal, 12)

                        Text(String(format: "%+.0f cents", engine.tunerCents))
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(OpenRoomTheme.textMuted)
                    }
                    .frame(width: 160, height: 155)
                    .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.9))

                    Text("A4 = 440.0 Hz")
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.textMuted)
                }
            }
            .padding(14)
        }
        .frame(width: 580)
        .openRoomGlass(cornerRadius: 18, tint: OpenRoomTheme.glassFillElevated, accentGlow: OpenRoomTheme.cyan, elevated: true)
    }
}
