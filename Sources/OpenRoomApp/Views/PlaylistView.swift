import SwiftUI

struct PlaylistView: View {
    @ObservedObject var engine: AudioEngineBridge

    @State private var pixelsPerBeat: CGFloat = 28.0
    @State private var trackHeight: CGFloat = 44.0
    @State private var minVisibleBeats: Double = 32.0 // 8 bars default

    // Drag interaction state
    @State private var dragOp: DragOp = .none
    @State private var activeClipID: UUID? = nil
    @State private var activeAutoPointID: UUID? = nil
    @State private var dragStartBeat: Double = 0
    @State private var dragStartTrack: Int = 0
    @State private var initialClipSnapshot: (track: Int, start: Double, dur: Double, offset: Double)? = nil
    @State private var slicePreviewX: CGFloat? = nil
    @State private var marqueeRect: CGRect? = nil
    @State private var isDropTargeted: Bool = false

    private let trackHeaderWidth: CGFloat = 128

    private enum DragOp {
        case none, moveClip, resizeClip, slipClip, moveAutoPoint, paint, erase, slice, marquee
    }

    private var effectiveBeats: Double {
        let maxEnd = engine.playlistClips.map(\.endBeat).max() ?? 32.0
        return max(minVisibleBeats, ceil(maxEnd / 4.0) * 4.0 + 4.0)
    }

    var body: some View {
        VStack(spacing: 0) {
            // 1. Playlist Toolbar
            toolbarRow

            Divider().background(Color.white.opacity(0.08))

            // 2. Main Split: Optional Picker Panel + Timeline Area
            HStack(spacing: 0) {
                if engine.showPlaylistPicker {
                    pickerSidebar
                    Divider().background(Color.white.opacity(0.08))
                }

                VStack(spacing: 0) {
                    // Clickable Bar Ruler + Time Markers
                    rulerAndMarkersRow

                    Divider().background(Color.white.opacity(0.08))

                    // Scrollable Tracks + Interactive Clip Canvas
                    ScrollView([.horizontal, .vertical], showsIndicators: true) {
                        HStack(alignment: .top, spacing: 0) {
                            trackHeadersColumn
                            clipsCanvas
                        }
                    }
                    .background(Color.black.opacity(0.20))
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { engine.editingPlaylistClipID != nil },
            set: { if !$0 { engine.editingPlaylistClipID = nil } }
        )) {
            if let id = engine.editingPlaylistClipID,
               let clip = engine.playlistClips.first(where: { $0.id == id }) {
                PlaylistClipPropertiesSheet(engine: engine, clip: clip) {
                    engine.editingPlaylistClipID = nil
                }
            }
        }
    }

    // MARK: - 1. Toolbar

    private var toolbarRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                // Picker Panel Toggle
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                        engine.showPlaylistPicker.toggle()
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "sidebar.left")
                            .font(.system(size: 9.5))
                        Text("Picker")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(engine.showPlaylistPicker ? OpenRoomTheme.cyan : OpenRoomTheme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3.5)
                    .background(engine.showPlaylistPicker ? OpenRoomTheme.cyan.opacity(0.16) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)

                // Tool Palette (Draw, Paint, Delete, Mute, Slip, Slice, Select)
                HStack(spacing: 2) {
                    ForEach(PlaylistTool.allCases) { tool in
                        let active = engine.playlistTool == tool
                        Button {
                            engine.playlistTool = tool
                        } label: {
                            Image(systemName: tool.icon)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(active ? .black : OpenRoomTheme.textSecondary)
                                .frame(width: 24, height: 22)
                                .background(active ? OpenRoomTheme.cyan : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                        .help(tool.rawValue)
                    }
                }

                // Snap Resolution Menu
                Menu {
                    ForEach([SnapResolution.none, .step, .halfBeat, .beat, .bar], id: \.self) { snap in
                        Button(snap.rawValue) { engine.playlistSnap = snap }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "magnet")
                            .font(.system(size: 9))
                            .foregroundStyle(OpenRoomTheme.cyan)
                        Text(engine.playlistSnap.rawValue)
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(OpenRoomTheme.textPrimary)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3.5)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()

                // + Automation Clip Menu
                Menu {
                    ForEach(AutomationTargetOption.allCases) { target in
                        Button("Auto: \(target.title)") {
                            let trackIdx = min(4, max(0, engine.playlistTracks.count - 1))
                            engine.addPlaylistClip(trackIndex: trackIdx, startBeat: engine.playlistSnap.floorSnap(engine.ppqPosition), kind: .automation(target: target))
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                            .font(.system(size: 9))
                        Text("+ Auto")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(OpenRoomTheme.emerald)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3.5)
                    .background(OpenRoomTheme.emerald.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()

                // + Time Marker Menu
                Menu {
                    ForEach(["Intro", "Verse", "Pre-Chorus", "Chorus", "Drop", "Bridge", "Outro"], id: \.self) { label in
                        Button("Add '\(label)' at Bar \(engine.bar)") {
                            let beat = floor(engine.ppqPosition / 4.0) * 4.0
                            engine.addTimeMarker(name: label, atBeat: beat)
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "flag.fill")
                            .font(.system(size: 8.5))
                        Text("+ Marker")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(OpenRoomTheme.amber)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3.5)
                    .background(OpenRoomTheme.amber.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()

                // +8 Tracks button (scales to 250 tracks!)
                Button {
                    engine.addPlaylistTracks(count: 8)
                } label: {
                    Text("+8 Tr (\(engine.playlistTracks.count))")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3.5)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help("Expand Playlist Tracks (supports 200+ tracks)")

                // Quick SONG mode button
                Button {
                    engine.setTransportMode(engine.transportMode == .song ? .pattern : .song)
                } label: {
                    Text(engine.transportMode == .song ? "SONG LIVE" : "Switch to SONG")
                        .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(engine.transportMode == .song ? .black : OpenRoomTheme.emerald)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(engine.transportMode == .song ? OpenRoomTheme.emerald : OpenRoomTheme.emerald.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)

                // Horizontal Zoom
                HStack(spacing: 2) {
                    Button { pixelsPerBeat = max(16, pixelsPerBeat - 6) } label: {
                        Image(systemName: "minus.magnifyingglass")
                            .font(.system(size: 9.5))
                            .foregroundStyle(OpenRoomTheme.textSecondary)
                            .frame(width: 22, height: 22)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)

                    Button { pixelsPerBeat = min(84, pixelsPerBeat + 6) } label: {
                        Image(systemName: "plus.magnifyingglass")
                            .font(.system(size: 9.5))
                            .foregroundStyle(OpenRoomTheme.textSecondary)
                            .frame(width: 22, height: 22)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
        }
        .background(Color.black.opacity(0.24))
    }

    // MARK: - 2. Left Picker Panel

    private var pickerSidebar: some View {
        VStack(spacing: 0) {
            // Category tabs
            HStack(spacing: 2) {
                ForEach(PickerCategory.allCases) { cat in
                    let active = engine.pickerCategory == cat
                    Button {
                        engine.pickerCategory = cat
                    } label: {
                        Text(cat.rawValue)
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .foregroundStyle(active ? .black : OpenRoomTheme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 3)
                            .background(active ? OpenRoomTheme.cyan : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(5)

            Divider().background(Color.white.opacity(0.08))

            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    if engine.pickerCategory == .all || engine.pickerCategory == .patterns {
                        ForEach(engine.patterns) { pat in
                            let kind = PlaylistClipKind.pattern(patternID: pat.id)
                            pickerItemRow(title: pat.name, icon: "square.grid.2x2.fill", color: pat.color, isSelected: engine.activeBrushClipKind == kind) {
                                engine.activeBrushClipKind = kind
                            }
                        }
                    }

                    if engine.pickerCategory == .all || engine.pickerCategory == .audio {
                        let audioClips = uniqueAudioClips
                        ForEach(audioClips, id: \.path) { item in
                            let kind = PlaylistClipKind.audio(filePath: item.path)
                            pickerItemRow(title: item.name, icon: "waveform", color: OpenRoomTheme.magenta, isSelected: engine.activeBrushClipKind == kind) {
                                engine.activeBrushClipKind = kind
                            }
                        }
                    }

                    if engine.pickerCategory == .all || engine.pickerCategory == .automation {
                        ForEach(AutomationTargetOption.allCases) { target in
                            let kind = PlaylistClipKind.automation(target: target)
                            pickerItemRow(title: "Auto: \(target.title)", icon: "point.topleft.down.to.point.bottomright.curvepath", color: OpenRoomTheme.emerald, isSelected: engine.activeBrushClipKind == kind) {
                                engine.activeBrushClipKind = kind
                            }
                        }
                    }
                }
                .padding(5)
            }
        }
        .frame(width: 130)
        .background(Color.black.opacity(0.24))
    }

    private var uniqueAudioClips: [(name: String, path: String)] {
        var seen = Set<String>()
        var result: [(String, String)] = []
        for c in engine.playlistClips {
            if case .audio(let p) = c.kind, !seen.contains(p) {
                seen.insert(p)
                result.append((URL(fileURLWithPath: p).lastPathComponent, p))
            }
        }
        return result
    }

    private func pickerItemRow(title: String, icon: String, color: Color, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 8.5))
                    .foregroundStyle(color)
                Text(title)
                    .font(.system(size: 9.5, weight: isSelected ? .bold : .medium, design: .rounded))
                    .foregroundStyle(isSelected ? OpenRoomTheme.textPrimary : OpenRoomTheme.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(isSelected ? color.opacity(0.22) : Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(isSelected ? color.opacity(0.75) : .clear, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3. Bar Ruler & Time Markers

    private var rulerAndMarkersRow: some View {
        let beats = effectiveBeats
        let bars = max(1, Int(ceil(beats / 4.0)))

        return HStack(spacing: 0) {
            Text("TRACKS")
                .font(.system(size: 8, weight: .heavy, design: .monospaced))
                .foregroundStyle(OpenRoomTheme.textMuted)
                .frame(width: trackHeaderWidth, alignment: .leading)
                .padding(.leading, 8)

            GeometryReader { geo in
                let totalW = max(geo.size.width, CGFloat(beats) * pixelsPerBeat)
                ZStack(alignment: .leading) {
                    // Bar numbers
                    ForEach(0..<bars, id: \.self) { b in
                        let x = CGFloat(b * 4) * pixelsPerBeat
                        Text("\(b + 1)")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle((b + 1) == engine.bar ? OpenRoomTheme.amber : OpenRoomTheme.textMuted)
                            .position(x: x + 8, y: 12)
                    }

                    // Time Marker Flags (click to jump!)
                    ForEach(engine.timeMarkers) { marker in
                        let x = CGFloat(marker.beat) * pixelsPerBeat
                        Button {
                            engine.seekToBeat(marker.beat)
                        } label: {
                            HStack(spacing: 2) {
                                Image(systemName: "flag.fill")
                                    .font(.system(size: 7))
                                Text(marker.name)
                                    .font(.system(size: 8, weight: .heavy, design: .rounded))
                            }
                            .foregroundStyle(.black)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(marker.color, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .offset(x: x + 16)
                    }

                    // Playhead Triangle
                    let phX = CGFloat(engine.ppqPosition.truncatingRemainder(dividingBy: beats)) * pixelsPerBeat
                    Path { p in
                        p.move(to: CGPoint(x: phX - 5, y: 0))
                        p.addLine(to: CGPoint(x: phX + 5, y: 0))
                        p.addLine(to: CGPoint(x: phX, y: 8))
                        p.closeSubpath()
                    }
                    .fill(OpenRoomTheme.amber)
                }
                .frame(width: totalW, height: 22, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { loc in
                    let target = engine.playlistSnap.floorSnap(Double(loc.x / pixelsPerBeat))
                    engine.seekToBeat(target)
                }
            }
            .frame(height: 22)
        }
        .background(Color.black.opacity(0.32))
    }

    // MARK: - 4. Track Headers Column

    private var trackHeadersColumn: some View {
        VStack(spacing: 0) {
            ForEach(engine.playlistTracks) { tr in
                HStack(spacing: 5) {
                    Button {
                        if NSEvent.modifierFlags.contains(.option) {
                            engine.togglePlaylistTrackSolo(index: tr.index)
                        } else {
                            engine.togglePlaylistTrackMute(index: tr.index)
                        }
                    } label: {
                        GlassLED(
                            isOn: tr.soloed || !tr.muted,
                            color: tr.soloed ? OpenRoomTheme.amber : tr.color,
                            width: 7,
                            height: 18
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Click: Mute Track • ⌥-Click: Solo Track")

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text("\(tr.index + 1) • \(tr.name)")
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(tr.muted ? OpenRoomTheme.textMuted : OpenRoomTheme.textPrimary)
                                .lineLimit(1)
                            if tr.lockedToContent {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 7.5))
                                    .foregroundStyle(OpenRoomTheme.amber)
                            }
                        }
                        if tr.mode != .free {
                            Text(tr.mode.rawValue.uppercased())
                                .font(.system(size: 7, weight: .bold, design: .monospaced))
                                .foregroundStyle(tr.color.opacity(0.85))
                        }
                    }
                    Spacer(minLength: 2)
                }
                .padding(.horizontal, 7)
                .frame(width: trackHeaderWidth, height: trackHeight)
                .background(Color.white.opacity(tr.index % 2 == 0 ? 0.03 : 0.015))
                .overlay(
                    Rectangle().frame(height: 0.5).foregroundStyle(Color.white.opacity(0.08)),
                    alignment: .bottom
                )
                .contextMenu {
                    Button(tr.lockedToContent ? "Unlock Content" : "Lock to Content") {
                        engine.playlistTracks[tr.index].lockedToContent.toggle()
                    }
                    Menu("Track Mode") {
                        ForEach(PlaylistTrackMode.allCases) { m in
                            Button(m.rawValue) { engine.playlistTracks[tr.index].mode = m }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 5. High-FPS Clips Canvas (Pattern / Audio / Automation Clips + Live Playhead)

    private var clipsCanvas: some View {
        let beats = effectiveBeats
        let canvasW = max(560, CGFloat(beats) * pixelsPerBeat)
        let canvasH = CGFloat(engine.playlistTracks.count) * trackHeight

        return ZStack(alignment: .topLeading) {
            Canvas { ctx, size in
                let trackCount = engine.playlistTracks.count
                let totalBeatsInt = Int(ceil(beats))

                // 1. Authentic FL Studio deep slate-teal grid rows (#283742 / #23303A)
                for r in 0..<trackCount {
                    let y = CGFloat(r) * trackHeight
                    ctx.fill(
                        Path(CGRect(x: 0, y: y, width: size.width, height: trackHeight)),
                        with: .color(r % 2 == 0 ? OpenRoomTheme.gridBg : OpenRoomTheme.gridAlt)
                    )
                    var hl = Path()
                    hl.move(to: CGPoint(x: 0, y: y + trackHeight))
                    hl.addLine(to: CGPoint(x: size.width, y: y + trackHeight))
                    ctx.stroke(hl, with: .color(OpenRoomTheme.gridLine), lineWidth: 0.9)
                }

                // 2. Vertical Bar / Beat Grid
                for b in 0...totalBeatsInt {
                    let x = CGFloat(b) * pixelsPerBeat
                    let isBar = (b % 4 == 0)
                    var vl = Path()
                    vl.move(to: CGPoint(x: x, y: 0))
                    vl.addLine(to: CGPoint(x: x, y: size.height))
                    ctx.stroke(vl, with: .color(isBar ? OpenRoomTheme.gridLine : OpenRoomTheme.gridLine.opacity(0.45)), lineWidth: isBar ? 1.2 : 0.6)
                }

                // 3. Time Marker vertical accent guides
                for marker in engine.timeMarkers {
                    let mx = CGFloat(marker.beat) * pixelsPerBeat
                    var ml = Path()
                    ml.move(to: CGPoint(x: mx, y: 0))
                    ml.addLine(to: CGPoint(x: mx, y: size.height))
                    ctx.stroke(ml, with: .color(marker.color.opacity(0.28)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }

                // 4. Clips (Pattern / Audio / Automation) — crisp 2px FL Studio corners
                for clip in engine.playlistClips {
                    let rect = clipRect(for: clip)
                    let isSelected = engine.selectedPlaylistClipIDs.contains(clip.id)
                    let path = Path(roundedRect: rect, cornerRadius: 2)

                    // Matte body
                    ctx.fill(path, with: .color(clip.color.opacity(clip.muted ? 0.10 : 0.24)))

                    // Header band
                    let headerRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 14)
                    ctx.fill(
                        Path(roundedRect: headerRect, cornerRadius: 2),
                        with: .color(clip.color.opacity(clip.muted ? 0.18 : 0.55))
                    )

                    // Clip-kind specific visual content
                    let bodyRect = CGRect(x: rect.minX + 3, y: rect.minY + 15, width: max(2, rect.width - 6), height: max(4, rect.height - 18))

                    switch clip.kind {
                    case .pattern(let patID):
                        // Draw miniature notes/steps preview inside Pattern Clip!
                        let patLen = max(4.0, engine.patternLengthBeats(patternID: patID))
                        for (cIdx, ch) in engine.channels.prefix(6).enumerated() {
                            let y = bodyRect.minY + CGFloat(cIdx) * (bodyRect.height / 6.0) + 1
                            let notes = ch.readNotes(for: patID)
                            if !notes.isEmpty {
                                for n in notes {
                                    let rel = n.startBeat - clip.offsetBeats
                                    guard rel >= 0 && rel < clip.durationBeats else { continue }
                                    let nx = bodyRect.minX + CGFloat(rel / clip.durationBeats) * bodyRect.width
                                    let nw = max(3, CGFloat(n.durationBeats / clip.durationBeats) * bodyRect.width)
                                    ctx.fill(Path(CGRect(x: nx, y: y, width: min(nw, bodyRect.maxX - nx), height: 2.2)), with: .color(ch.color.opacity(0.85)))
                                }
                            } else {
                                let steps = ch.readSteps(for: patID)
                                for s in 0..<min(16, ch.stepLength) where steps[s].active {
                                    let rel = Double(s) * 0.25 - clip.offsetBeats
                                    guard rel >= 0 && rel < min(patLen, clip.durationBeats) else { continue }
                                    let sx = bodyRect.minX + CGFloat(rel / clip.durationBeats) * bodyRect.width
                                    ctx.fill(Path(CGRect(x: sx, y: y, width: 3.5, height: 2.0)), with: .color(ch.color.opacity(0.75)))
                                }
                            }
                        }

                    case .audio:
                        // Draw real waveform + Fade-In / Fade-Out ramps!
                        let peaks = clip.waveformPeaks
                        let midY = bodyRect.midY
                        if !peaks.isEmpty {
                            let w = bodyRect.width / CGFloat(peaks.count)
                            for i in 0..<peaks.count {
                                let idx = clip.reverse ? (peaks.count - 1 - i) : i
                                let amp = CGFloat(min(1.0, peaks[idx] * clip.gain)) * (bodyRect.height * 0.48)
                                let r = CGRect(x: bodyRect.minX + CGFloat(i) * w, y: midY - amp, width: max(1.0, w - 0.5), height: max(1.5, amp * 2))
                                ctx.fill(Path(r), with: .color(clip.color.opacity(0.82)))
                            }
                        }
                        if clip.fadeInBeats > 0.02 {
                            let fw = min(bodyRect.width * 0.5, CGFloat(clip.fadeInBeats / clip.durationBeats) * bodyRect.width)
                            var fadeP = Path()
                            fadeP.move(to: CGPoint(x: bodyRect.minX, y: bodyRect.maxY))
                            fadeP.addLine(to: CGPoint(x: bodyRect.minX + fw, y: bodyRect.minY))
                            fadeP.addLine(to: CGPoint(x: bodyRect.minX, y: bodyRect.minY))
                            fadeP.closeSubpath()
                            ctx.fill(fadeP, with: .color(.black.opacity(0.45)))
                        }
                        if clip.fadeOutBeats > 0.02 {
                            let fw = min(bodyRect.width * 0.5, CGFloat(clip.fadeOutBeats / clip.durationBeats) * bodyRect.width)
                            var fadeP = Path()
                            fadeP.move(to: CGPoint(x: bodyRect.maxX - fw, y: bodyRect.minY))
                            fadeP.addLine(to: CGPoint(x: bodyRect.maxX, y: bodyRect.maxY))
                            fadeP.addLine(to: CGPoint(x: bodyRect.maxX, y: bodyRect.minY))
                            fadeP.closeSubpath()
                            ctx.fill(fadeP, with: .color(.black.opacity(0.45)))
                        }

                    case .automation:
                        // Draw smooth multi-point automation curve + draggable circular handles!
                        let samples = max(24, Int(bodyRect.width / 4))
                        var curvePath = Path()
                        for s in 0...samples {
                            let frac = Double(s) / Double(samples)
                            let val = clip.evaluateCurve(atRelBeat: frac * clip.durationBeats)
                            let px = bodyRect.minX + CGFloat(frac) * bodyRect.width
                            let py = bodyRect.maxY - CGFloat(val) * bodyRect.height
                            if s == 0 { curvePath.move(to: CGPoint(x: px, y: py)) }
                            else { curvePath.addLine(to: CGPoint(x: px, y: py)) }
                        }
                        ctx.stroke(curvePath, with: .color(clip.color), style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round))

                        for pt in clip.autoPoints {
                            let frac = min(max(pt.beatOffset / max(0.01, clip.durationBeats), 0), 1)
                            let px = bodyRect.minX + CGFloat(frac) * bodyRect.width
                            let py = bodyRect.maxY - CGFloat(pt.value) * bodyRect.height
                            let dot = CGRect(x: px - 3.5, y: py - 3.5, width: 7, height: 7)
                            ctx.fill(Path(ellipseIn: dot), with: .color(.white))
                            ctx.stroke(Path(ellipseIn: dot), with: .color(clip.color), lineWidth: 1.4)
                        }
                    }

                    // Clip Border & Title
                    ctx.stroke(
                        path,
                        with: .color(isSelected ? .white : clip.color.opacity(clip.muted ? 0.35 : 0.72)),
                        style: clip.muted ? StrokeStyle(lineWidth: 1, dash: [4, 3]) : StrokeStyle(lineWidth: isSelected ? 1.8 : 1.0)
                    )

                    if rect.width >= 30 {
                        let suffix = clip.reverse ? " [REV]" : (clip.offsetBeats > 0.05 ? " [SLIP]" : "")
                        ctx.draw(
                            Text(clip.title + suffix)
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .foregroundStyle(clip.muted ? OpenRoomTheme.textMuted : OpenRoomTheme.textPrimary),
                            at: CGPoint(x: rect.minX + 6, y: rect.minY + 7),
                            anchor: .leading
                        )
                    }
                }

                // 5. Marquee Selection Box
                if let mRect = marqueeRect {
                    let mp = Path(roundedRect: mRect, cornerRadius: 3)
                    ctx.fill(mp, with: .color(OpenRoomTheme.cyan.opacity(0.15)))
                    ctx.stroke(mp, with: .color(OpenRoomTheme.cyan), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                }

                // 6. Slice Knife Preview Line
                if let sx = slicePreviewX {
                    var sp = Path()
                    sp.move(to: CGPoint(x: sx, y: 0))
                    sp.addLine(to: CGPoint(x: sx, y: size.height))
                    ctx.stroke(sp, with: .color(OpenRoomTheme.crimson), style: StrokeStyle(lineWidth: 1.6, dash: [4, 3]))
                }

                // 7. Live Playhead
                let phX = CGFloat(engine.ppqPosition.truncatingRemainder(dividingBy: beats)) * pixelsPerBeat
                var ph = Path()
                ph.move(to: CGPoint(x: phX, y: 0))
                ph.addLine(to: CGPoint(x: phX, y: size.height))
                ctx.stroke(ph, with: .color(OpenRoomTheme.amber), lineWidth: 2)
            }
            .frame(width: canvasW, height: canvasH)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(OpenRoomTheme.magenta.opacity(isDropTargeted ? 0.85 : 0), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            )
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { loc in
                handleDoubleClick(at: loc)
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in handleDragChanged(drag) }
                    .onEnded { drag in handleDragEnded(drag) }
            )
            .dropDestination(for: String.self) { items, loc in
                guard let path = items.first else { return false }
                let tr = trackAt(y: loc.y)
                let beat = engine.playlistSnap.floorSnap(beatAt(x: loc.x))
                engine.addPlaylistClip(trackIndex: tr, startBeat: beat, kind: .audio(filePath: path))
                return true
            } isTargeted: { isDropTargeted = $0 }
        }
        .frame(width: canvasW, height: canvasH)
    }

    // MARK: - Coordinate Math & Drag Handlers

    private func clipRect(for clip: PlaylistClipModel) -> CGRect {
        let x = CGFloat(clip.startBeat) * pixelsPerBeat
        let w = max(14, CGFloat(clip.durationBeats) * pixelsPerBeat - 2)
        let y = CGFloat(clip.trackIndex) * trackHeight + 2
        return CGRect(x: x, y: y, width: w, height: trackHeight - 4)
    }

    private func beatAt(x: CGFloat) -> Double { max(0, Double(x / pixelsPerBeat)) }
    private func trackAt(y: CGFloat) -> Int {
        min(max(Int(floor(y / trackHeight)), 0), max(0, engine.playlistTracks.count - 1))
    }

    private func hitTestClip(at pt: CGPoint) -> (clip: PlaylistClipModel, onRightEdge: Bool, autoPointID: UUID?)? {
        for clip in engine.playlistClips.reversed() {
            let r = clipRect(for: clip)
            if r.contains(pt) {
                if case .automation = clip.kind {
                    let body = CGRect(x: r.minX + 3, y: r.minY + 15, width: max(2, r.width - 6), height: max(4, r.height - 18))
                    for p in clip.autoPoints {
                        let px = body.minX + CGFloat(p.beatOffset / max(0.01, clip.durationBeats)) * body.width
                        let py = body.maxY - CGFloat(p.value) * body.height
                        if hypot(pt.x - px, pt.y - py) <= 9 {
                            return (clip, false, p.id)
                        }
                    }
                }
                let onEdge = (r.maxX - pt.x) <= min(10, r.width * 0.25)
                return (clip, onEdge, nil)
            }
        }
        return nil
    }

    private func handleDoubleClick(at pt: CGPoint) {
        guard let hit = hitTestClip(at: pt) else { return }
        if case .pattern(let patID) = hit.clip.kind {
            engine.selectPattern(patID)
            engine.visibleWindows.insert(.pianoRoll)
            engine.activeWindow = .pianoRoll
        } else {
            engine.editingPlaylistClipID = hit.clip.id
        }
    }

    private func handleDragChanged(_ drag: DragGesture.Value) {
        let start = drag.startLocation
        let loc = drag.location

        if dragOp == .none {
            switch engine.playlistTool {
            case .draw, .paint:
                if let hit = hitTestClip(at: start) {
                    activeClipID = hit.clip.id
                    engine.selectedPlaylistClipIDs = [hit.clip.id]
                    dragStartBeat = beatAt(x: start.x)
                    dragStartTrack = trackAt(y: start.y)
                    initialClipSnapshot = (hit.clip.trackIndex, hit.clip.startBeat, hit.clip.durationBeats, hit.clip.offsetBeats)

                    if let ptID = hit.autoPointID {
                        activeAutoPointID = ptID
                        dragOp = .moveAutoPoint
                    } else if hit.onRightEdge {
                        dragOp = .resizeClip
                    } else {
                        dragOp = .moveClip
                    }
                } else {
                    let b = engine.playlistSnap.floorSnap(beatAt(x: start.x))
                    let tr = trackAt(y: start.y)
                    engine.addPlaylistClip(trackIndex: tr, startBeat: b)
                    dragOp = (engine.playlistTool == .paint) ? .paint : .none
                }

            case .slip:
                if let hit = hitTestClip(at: start) {
                    activeClipID = hit.clip.id
                    dragStartBeat = beatAt(x: start.x)
                    initialClipSnapshot = (hit.clip.trackIndex, hit.clip.startBeat, hit.clip.durationBeats, hit.clip.offsetBeats)
                    dragOp = .slipClip
                }

            case .delete:
                dragOp = .erase
                if let hit = hitTestClip(at: loc) {
                    engine.deletePlaylistClip(id: hit.clip.id)
                }

            case .mute:
                dragOp = .erase
                if let hit = hitTestClip(at: start) {
                    engine.updatePlaylistClip(id: hit.clip.id) { $0.muted.toggle() }
                }

            case .slice:
                dragOp = .slice
                slicePreviewX = CGFloat(engine.playlistSnap.snap(beatAt(x: loc.x))) * pixelsPerBeat

            case .select:
                dragOp = .marquee
                marqueeRect = CGRect(x: start.x, y: start.y, width: 1, height: 1)
            }
            return
        }

        // Ongoing drag
        switch dragOp {
        case .moveClip:
            guard let id = activeClipID, let snap = initialClipSnapshot else { return }
            let dBeatRaw = beatAt(x: loc.x) - dragStartBeat
            let dBeat = engine.playlistSnap.beats > 0
                ? (dBeatRaw / engine.playlistSnap.beats).rounded() * engine.playlistSnap.beats
                : dBeatRaw
            let newTrack = trackAt(y: loc.y)
            engine.updatePlaylistClip(id: id) { c in
                c.startBeat = max(0, snap.start + dBeat)
                c.trackIndex = newTrack
            }

        case .resizeClip:
            guard let id = activeClipID, let snap = initialClipSnapshot else { return }
            let minDur = max(0.25, engine.playlistSnap.beats > 0 ? engine.playlistSnap.beats : 0.25)
            let newEnd = engine.playlistSnap.snap(beatAt(x: loc.x))
            engine.updatePlaylistClip(id: id) { c in
                c.durationBeats = max(minDur, newEnd - snap.start)
            }

        case .slipClip:
            guard let id = activeClipID, let snap = initialClipSnapshot else { return }
            let dBeat = beatAt(x: loc.x) - dragStartBeat
            engine.updatePlaylistClip(id: id) { c in
                c.offsetBeats = max(0, snap.offset - dBeat)
            }

        case .moveAutoPoint:
            guard let id = activeClipID, let ptID = activeAutoPointID,
                  let clip = engine.playlistClips.first(where: { $0.id == id }) else { return }
            let r = clipRect(for: clip)
            let body = CGRect(x: r.minX + 3, y: r.minY + 15, width: max(2, r.width - 6), height: max(4, r.height - 18))
            let relFrac = Double(max(0, min(body.width, loc.x - body.minX)) / max(1, body.width))
            let val = Float(1.0 - max(0, min(body.height, loc.y - body.minY)) / max(1, body.height))
            engine.updatePlaylistClip(id: id) { c in
                if let pIdx = c.autoPoints.firstIndex(where: { $0.id == ptID }) {
                    c.autoPoints[pIdx].beatOffset = relFrac * c.durationBeats
                    c.autoPoints[pIdx].value = val
                }
            }

        case .erase:
            if engine.playlistTool == .delete, let hit = hitTestClip(at: loc) {
                engine.deletePlaylistClip(id: hit.clip.id)
            }

        case .slice:
            slicePreviewX = CGFloat(engine.playlistSnap.snap(beatAt(x: loc.x))) * pixelsPerBeat

        case .marquee:
            let rect = CGRect(
                x: min(start.x, loc.x), y: min(start.y, loc.y),
                width: abs(loc.x - start.x), height: abs(loc.y - start.y)
            )
            marqueeRect = rect
            engine.selectedPlaylistClipIDs = Set(engine.playlistClips.filter { clipRect(for: $0).intersects(rect) }.map(\.id))

        case .paint, .none:
            break
        }
    }

    private func handleDragEnded(_ drag: DragGesture.Value) {
        if dragOp == .slice {
            let cutBeat = engine.playlistSnap.snap(beatAt(x: drag.location.x))
            let tr = trackAt(y: drag.location.y)
            engine.slicePlaylistClips(atBeat: cutBeat, trackIndex: tr)
        }
        dragOp = .none
        activeClipID = nil
        activeAutoPointID = nil
        initialClipSnapshot = nil
        slicePreviewX = nil
        marqueeRect = nil
    }
}

// MARK: - Audio & Automation Clip Properties Sheet

private struct PlaylistClipPropertiesSheet: View {
    @ObservedObject var engine: AudioEngineBridge
    let clip: PlaylistClipModel
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Clip Settings • \(clip.title)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                Spacer()
                Button("Delete", role: .destructive) {
                    engine.deletePlaylistClip(id: clip.id)
                    onClose()
                }
                Button("Done", action: onClose).keyboardShortcut(.defaultAction)
            }

            if case .audio = clip.kind {
                HStack(spacing: 14) {
                    Toggle("Reverse", isOn: Binding(get: { clip.reverse }, set: { v in engine.updatePlaylistClip(id: clip.id) { $0.reverse = v } }))
                    Toggle("Normalize", isOn: Binding(get: { clip.normalize }, set: { v in engine.updatePlaylistClip(id: clip.id) { $0.normalize = v } }))
                    Picker("Stretch", selection: Binding(get: { clip.stretchMode }, set: { v in engine.updatePlaylistClip(id: clip.id) { $0.stretchMode = v } })) {
                        ForEach(TimeStretchMode.allCases) { m in Text(m.rawValue).tag(m) }
                    }
                    .frame(width: 200)
                }

                VStack(spacing: 6) {
                    HStack {
                        Text("Gain: \(Int(clip.gain * 100))%").frame(width: 115, alignment: .leading)
                        Slider(value: Binding(get: { Double(clip.gain) }, set: { v in engine.updatePlaylistClip(id: clip.id) { $0.gain = Float(v) } }), in: 0...2.0)
                    }
                    HStack {
                        Text(String(format: "Fade In: %.2f b", clip.fadeInBeats)).frame(width: 115, alignment: .leading)
                        Slider(value: Binding(get: { clip.fadeInBeats }, set: { v in engine.updatePlaylistClip(id: clip.id) { $0.fadeInBeats = v } }), in: 0...min(4.0, clip.durationBeats))
                    }
                    HStack {
                        Text(String(format: "Fade Out: %.2f b", clip.fadeOutBeats)).frame(width: 115, alignment: .leading)
                        Slider(value: Binding(get: { clip.fadeOutBeats }, set: { v in engine.updatePlaylistClip(id: clip.id) { $0.fadeOutBeats = v } }), in: 0...min(4.0, clip.durationBeats))
                    }
                    HStack {
                        Text(String(format: "Rate: %.2fx", clip.playbackRate)).frame(width: 115, alignment: .leading)
                        Slider(value: Binding(get: { Double(clip.playbackRate) }, set: { v in engine.updatePlaylistClip(id: clip.id) { $0.playbackRate = Float(v) } }), in: 0.25...2.0)
                    }
                }
                .font(.system(size: 11, design: .monospaced))
            } else if case .automation(let target) = clip.kind {
                Picker("Target Parameter", selection: Binding(
                    get: { target },
                    set: { newT in
                        engine.updatePlaylistClip(id: clip.id) {
                            $0.kind = .automation(target: newT)
                            $0.title = "\(newT.title) (Auto)"
                        }
                    }
                )) {
                    ForEach(AutomationTargetOption.allCases) { t in Text(t.title).tag(t) }
                }

                HStack {
                    Text(String(format: "Min: %.0f%%", clip.autoMinRange * 100)).frame(width: 90, alignment: .leading)
                    Slider(value: Binding(get: { Double(clip.autoMinRange) }, set: { v in engine.updatePlaylistClip(id: clip.id) { $0.autoMinRange = Float(v) } }), in: 0...1)
                }
                HStack {
                    Text(String(format: "Max: %.0f%%", clip.autoMaxRange * 100)).frame(width: 90, alignment: .leading)
                    Slider(value: Binding(get: { Double(clip.autoMaxRange) }, set: { v in engine.updatePlaylistClip(id: clip.id) { $0.autoMaxRange = Float(v) } }), in: 0...1)
                }

                HStack {
                    Button("+ Add Mid Point") {
                        engine.updatePlaylistClip(id: clip.id) { c in
                            c.autoPoints.append(AutomationPointModel(beatOffset: c.durationBeats * 0.5, value: 0.75, curveMode: .doubleCurve))
                        }
                    }
                    Picker("Curve Mode", selection: Binding(
                        get: { clip.autoPoints.first?.curveMode ?? .singleCurve },
                        set: { mode in
                            engine.updatePlaylistClip(id: clip.id) { c in
                                for i in c.autoPoints.indices { c.autoPoints[i].curveMode = mode }
                            }
                        }
                    )) {
                        ForEach(AutomationCurveOption.allCases) { m in Text(m.title).tag(m) }
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 470)
    }
}
