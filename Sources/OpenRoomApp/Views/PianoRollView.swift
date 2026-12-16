import SwiftUI

struct PianoRollView: View {
    @ObservedObject var engine: AudioEngineBridge

    // Viewport & zoom state
    @State private var pixelsPerBeat: CGFloat = 86.0
    @State private var rowHeight: CGFloat = 18.0
    @State private var totalBeats: Double = 8.0 // 2 bars visible by default (auto-expands if notes exceed)

    // Interactive drag state
    @State private var dragMode: DragOperation = .none
    @State private var draggedNoteID: UUID? = nil
    @State private var dragOriginBeat: Double = 0
    @State private var dragOriginMidi: Int = 60
    @State private var dragInitialSnapshots: [UUID: (start: Double, dur: Double, midi: UInt8)] = [:]
    @State private var marqueeRect: CGRect? = nil
    @State private var lastPaintedBeat: Double? = nil
    @State private var slicePreviewX: CGFloat? = nil

    private let minMidi: Int = 55  // G3
    private let maxMidi: Int = 75  // D#5 (centers C4-C5 notes immediately in view!)
    private let keySidebarWidth: CGFloat = 54

    private enum DragOperation {
        case none, moveNotes, resizeNote, paint, erase, marquee, slice
    }

    private var midiRangeDescending: [Int] {
        Array((minMidi...maxMidi).reversed())
    }

    private var effectiveBeats: Double {
        let maxNote = engine.currentPianoNotes.map(\.endBeat).max() ?? 4.0
        return max(totalBeats, ceil(maxNote / 4.0) * 4.0)
    }

    var body: some View {
        VStack(spacing: 0) {
            // 1. Piano Roll Toolbar
            toolbarRow

            Divider().background(Color.white.opacity(0.08))

            // 2. Minimap Overview + Bar Ruler
            minimapRulerRow

            Divider().background(Color.white.opacity(0.08))

            // 3. Main Scrollable Piano Sidebar + Grid Canvas
            ScrollView([.horizontal, .vertical], showsIndicators: true) {
                HStack(alignment: .top, spacing: 0) {
                    pianoKeySidebar
                    noteGridCanvas
                }
            }
            .defaultScrollAnchor(UnitPoint(x: 0.0, y: 0.5))
            .background(Color.black.opacity(0.22))

            Divider().background(Color.white.opacity(0.10))

            // 4. Bottom Note Events Lane (Velocity / Pan / Release / Mod X / Mod Y / Fine Pitch)
            noteEventsLaneView
        }
        .sheet(isPresented: Binding(
            get: { engine.editingNoteID != nil },
            set: { if !$0 { engine.editingNoteID = nil } }
        )) {
            if let editID = engine.editingNoteID,
               let note = engine.currentPianoNotes.first(where: { $0.id == editID }) {
                NotePropertiesSheet(engine: engine, note: note) {
                    engine.editingNoteID = nil
                }
            }
        }
    }

    // MARK: - 1. Toolbar Row

    private var toolbarRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                // Active Channel Picker
                Menu {
                    ForEach(engine.channels) { ch in
                        Button {
                            engine.selectedChannelID = ch.id
                            engine.selectedNoteIDs.removeAll()
                        } label: {
                            let count = ch.readNotes(for: engine.selectedPatternID).count
                            if ch.id == engine.selectedChannelID {
                                Label("\(ch.name) (\(count))", systemImage: "checkmark")
                            } else {
                                Text("\(ch.name) (\(count))")
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(engine.activePianoChannel?.color ?? OpenRoomTheme.emerald)
                            .frame(width: 7, height: 7)
                        Text(engine.activePianoChannel?.name ?? "Channel")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(OpenRoomTheme.textPrimary)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(OpenRoomTheme.textMuted)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()

                // Tools Palette (Draw, Paint, Delete, Mute, Slice, Select, Chord Stamp)
                HStack(spacing: 2) {
                    ForEach(PianoRollTool.allCases) { tool in
                        let active = engine.pianoRollTool == tool
                        Button {
                            engine.pianoRollTool = tool
                        } label: {
                            Image(systemName: tool.icon)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(active ? .black : OpenRoomTheme.textSecondary)
                                .frame(width: 24, height: 22)
                                .background(active ? OpenRoomTheme.emerald : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                        .help(tool.rawValue)
                    }
                }

                // Chord Stamp selector when Stamp tool active
                if engine.pianoRollTool == .stamp {
                    Menu {
                        ForEach(ChordStampType.allCases) { chord in
                            Button(chord.rawValue) { engine.pianoRollChordStamp = chord }
                        }
                    } label: {
                        Text(engine.pianoRollChordStamp.rawValue)
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(OpenRoomTheme.amber)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3.5)
                            .background(OpenRoomTheme.amber.opacity(0.16), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }

                // Slide & Porta Note Mode Toggles
                Button {
                    engine.pianoRollSlideMode.toggle()
                    if engine.pianoRollSlideMode { engine.pianoRollPortaMode = false }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrowtriangle.right.fill")
                            .font(.system(size: 8))
                        Text("Slide")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(engine.pianoRollSlideMode ? .black : OpenRoomTheme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3.5)
                    .background(engine.pianoRollSlideMode ? OpenRoomTheme.amber : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help("Draw Slide Notes (glides active notes' pitch, velocity & pan)")

                Button {
                    engine.pianoRollPortaMode.toggle()
                    if engine.pianoRollPortaMode { engine.pianoRollSlideMode = false }
                } label: {
                    Text("Porta")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(engine.pianoRollPortaMode ? .black : OpenRoomTheme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3.5)
                        .background(engine.pianoRollPortaMode ? OpenRoomTheme.cyan : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help("Draw Portamento Notes")

                // Color Group (1..16) for MIDI/Slide targeting
                Menu {
                    ForEach(0..<16, id: \.self) { g in
                        Button("Group \(g + 1)") { engine.pianoRollColorGroup = UInt8(g) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(PianoNoteModel.colorGroupPalette[Int(engine.pianoRollColorGroup)])
                            .frame(width: 8, height: 8)
                        Text("\(engine.pianoRollColorGroup + 1)")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(OpenRoomTheme.textPrimary)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3.5)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Note Color Group (1–16, links Slide notes to matching voices)")

                // Snap Resolution Menu
                Menu {
                    ForEach(SnapResolution.allCases) { snap in
                        Button {
                            engine.pianoRollSnap = snap
                        } label: {
                            if engine.pianoRollSnap == snap {
                                Label(snap.rawValue, systemImage: "checkmark")
                            } else {
                                Text(snap.rawValue)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "magnet")
                            .font(.system(size: 9))
                            .foregroundStyle(OpenRoomTheme.cyan)
                        Text(engine.pianoRollSnap.rawValue)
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
                .help("Grid Snap Resolution")

                // Scale Highlighting + Snap to Scale
                Menu {
                    Menu("Root: \(PianoRollTransformations.rootNames[engine.pianoRollScaleRoot])") {
                        ForEach(0..<12, id: \.self) { r in
                            Button(PianoRollTransformations.rootNames[r]) { engine.pianoRollScaleRoot = r }
                        }
                    }
                    Menu("Scale: \(engine.pianoRollScale.rawValue)") {
                        ForEach(MusicalScale.allCases) { sc in
                            Button(sc.rawValue) { engine.pianoRollScale = sc }
                        }
                    }
                    Divider()
                    Button(engine.pianoRollSnapToScale ? "Snap to Scale ✓" : "Snap to Scale") {
                        engine.pianoRollSnapToScale.toggle()
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "music.quarternote.3")
                            .font(.system(size: 9))
                            .foregroundStyle(engine.pianoRollSnapToScale ? OpenRoomTheme.amber : OpenRoomTheme.violet)
                        Text("\(PianoRollTransformations.rootNames[engine.pianoRollScaleRoot]) \(engine.pianoRollScale == .naturalMinor ? "Min" : (engine.pianoRollScale == .major ? "Maj" : engine.pianoRollScale.rawValue))")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(OpenRoomTheme.textPrimary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3.5)
                    .background(
                        (engine.pianoRollSnapToScale ? OpenRoomTheme.amber : OpenRoomTheme.violet).opacity(0.15),
                        in: RoundedRectangle(cornerRadius: 5)
                    )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Scale Highlighting & Snap to Scale")

                // Ghost Channels Toggle
                Button {
                    engine.pianoRollShowGhosts.toggle()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "square.2.layers.3d")
                            .font(.system(size: 9))
                        Text("Ghosts")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(engine.pianoRollShowGhosts ? OpenRoomTheme.cyan : OpenRoomTheme.textMuted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3.5)
                    .background(engine.pianoRollShowGhosts ? OpenRoomTheme.cyan.opacity(0.16) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help("Show Ghost Channels (notes from other instruments in current pattern)")

                // Piano Roll Tools (Chopper, Strum, Arp, Randomizer, Humanizer, Quantize, Legato, Flip, Transpose)
                Menu {
                    Menu("Chopper (⌥U)") {
                        Button("1/2 Step Roll (32nd)") { engine.applyPianoChopper(sliceBeats: 0.125) }
                        Button("1/3 Step Triplet Roll") { engine.applyPianoChopper(sliceBeats: 0.25 / 3.0) }
                        Button("1/4 Step Trap Roll (64th)") { engine.applyPianoChopper(sliceBeats: 0.0625) }
                    }
                    Button("Strum Chords (⌥S)") { engine.applyPianoStrum() }
                    Menu("Arpeggiator (⌥A)") {
                        Button("Arp Up (1/16)") { engine.applyPianoArpeggiator(stepBeats: 0.25, descending: false) }
                        Button("Arp Down (1/16)") { engine.applyPianoArpeggiator(stepBeats: 0.25, descending: true) }
                        Button("Arp Fast Up (1/32)") { engine.applyPianoArpeggiator(stepBeats: 0.125, descending: false) }
                    }
                    Divider()
                    Button("Quantize to Grid (⌥Q)") { engine.applyPianoQuantize() }
                    Button("Quick Legato (⌘L)") { engine.applyPianoLegato() }
                    Button("Humanize Groove") { engine.applyPianoHumanize() }
                    Menu("Randomizer (⌥R)") {
                        Button("Randomize Velocity & Pan") { engine.applyPianoRandomize(randomizePitch: false) }
                        Button("Randomize In-Scale Notes") { engine.applyPianoRandomize(randomizePitch: true) }
                    }
                    Divider()
                    Menu("Transpose") {
                        Button("+1 Semitone") { engine.applyPianoTranspose(1) }
                        Button("-1 Semitone") { engine.applyPianoTranspose(-1) }
                        Button("+1 Octave (+12)") { engine.applyPianoTranspose(12) }
                        Button("-1 Octave (-12)") { engine.applyPianoTranspose(-12) }
                    }
                    Button("Flip Horizontal (Reverse)") { engine.applyPianoFlip(horizontal: true) }
                    Button("Flip Vertical (Invert)") { engine.applyPianoFlip(horizontal: false) }
                    Divider()
                    Button("Convert Channel Steps → Piano Roll") { engine.convertStepsToPianoRoll() }
                    Button("Clear All Notes", role: .destructive) { engine.setActiveChannelNotes([]) }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "wrench.and.screwdriver.fill")
                            .font(.system(size: 9))
                        Text("Tools")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(OpenRoomTheme.amber)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(OpenRoomTheme.amber.opacity(0.16), in: RoundedRectangle(cornerRadius: 5))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Piano Roll Tools: Chopper, Strum, Arpeggiator, Quantize, Legato, Humanizer, Randomizer")

                // Undo / Redo & Zoom
                HStack(spacing: 2) {
                    Button { engine.undoPianoEdit() } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(engine.canUndoPiano ? OpenRoomTheme.textPrimary : OpenRoomTheme.textMuted)
                            .frame(width: 22, height: 22)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .disabled(!engine.canUndoPiano)
                    .help("Undo Piano Roll (⌘Z)")

                    Button { engine.redoPianoEdit() } label: {
                        Image(systemName: "arrow.uturn.forward")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(engine.canRedoPiano ? OpenRoomTheme.textPrimary : OpenRoomTheme.textMuted)
                            .frame(width: 22, height: 22)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .disabled(!engine.canRedoPiano)
                    .help("Redo Piano Roll (⇧⌘Z)")

                    Button { pixelsPerBeat = max(44, pixelsPerBeat - 14) } label: {
                        Image(systemName: "minus.magnifyingglass")
                            .font(.system(size: 9.5))
                            .foregroundStyle(OpenRoomTheme.textSecondary)
                            .frame(width: 22, height: 22)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)

                    Button { pixelsPerBeat = min(180, pixelsPerBeat + 14) } label: {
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

    // MARK: - 2. Top Minimap Overview + Bar Ruler

    private var minimapRulerRow: some View {
        HStack(spacing: 0) {
            Text("MINIMAP")
                .font(.system(size: 7.5, weight: .heavy, design: .monospaced))
                .foregroundStyle(OpenRoomTheme.textMuted)
                .frame(width: keySidebarWidth)

            Canvas { ctx, size in
                let beats = effectiveBeats
                let notes = engine.currentPianoNotes
                let barCount = max(1, Int(beats / 4.0))

                // Bar markers
                for b in 0..<barCount {
                    let x = CGFloat(Double(b * 4) / beats) * size.width
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: size.height))
                    ctx.stroke(p, with: .color(.white.opacity(0.14)), lineWidth: 0.8)
                    ctx.draw(
                        Text("\(b + 1)").font(.system(size: 7.5, weight: .bold, design: .monospaced)).foregroundStyle(OpenRoomTheme.textMuted),
                        at: CGPoint(x: x + 7, y: 6)
                    )
                }

                // Miniature note dots
                let pitchSpan = CGFloat(max(1, maxMidi - minMidi))
                for n in notes {
                    let x = CGFloat(n.startBeat / beats) * size.width
                    let w = max(2.5, CGFloat(n.durationBeats / beats) * size.width)
                    let normY = 1.0 - CGFloat(Int(n.midiNote) - minMidi) / pitchSpan
                    let y = max(2, min(size.height - 4, normY * size.height))
                    ctx.fill(Path(CGRect(x: x, y: y, width: w, height: 2.2)), with: .color(n.displayColor.opacity(n.muted ? 0.3 : 0.9)))
                }

                // Playhead needle
                let phX = CGFloat(engine.ppqPosition.truncatingRemainder(dividingBy: beats) / beats) * size.width
                var ph = Path()
                ph.move(to: CGPoint(x: phX, y: 0))
                ph.addLine(to: CGPoint(x: phX, y: size.height))
                ctx.stroke(ph, with: .color(OpenRoomTheme.amber), lineWidth: 1.5)
            }
            .frame(height: 18)
        }
        .background(Color.black.opacity(0.32))
    }

    // MARK: - 3. Playable Piano Key Sidebar

    private var pianoKeySidebar: some View {
        VStack(spacing: 0) {
            ForEach(midiRangeDescending, id: \.self) { midi in
                let isBlack = Self.isBlackKey(midi)
                let pressed = engine.activeMidiNotes.contains(UInt8(midi))
                let inScale = engine.pianoRollScale.contains(midi: midi, root: engine.pianoRollScaleRoot)
                let isC = (midi % 12) == 0

                HStack(spacing: 0) {
                    if inScale && engine.pianoRollScale != .chromatic {
                        Rectangle()
                            .fill(OpenRoomTheme.violet.opacity(0.75))
                            .frame(width: 2.5)
                    }
                    Spacer()
                    if isC || pressed {
                        Text(midiNoteName(UInt8(midi)))
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(pressed ? .black : (isBlack ? OpenRoomTheme.textPrimary : Color.black.opacity(0.78)))
                            .padding(.trailing, 5)
                    }
                }
                .frame(width: keySidebarWidth, height: rowHeight)
                .background(
                    pressed
                        ? OpenRoomTheme.amber
                        : (isBlack ? Color(red: 0.11, green: 0.12, blue: 0.17) : Color.white.opacity(0.86))
                )
                .overlay(
                    Rectangle()
                        .frame(height: 0.5)
                        .foregroundStyle(Color.black.opacity(0.35)),
                    alignment: .bottom
                )
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            let m = UInt8(midi)
                            if !engine.activeMidiNotes.contains(m) {
                                engine.noteOn(m, velocity: 0.85)
                            }
                        }
                        .onEnded { _ in
                            engine.noteOff(UInt8(midi))
                        }
                )
            }
        }
    }

    // MARK: - 4. High-FPS Interactive Note Grid Canvas

    private var noteGridCanvas: some View {
        let beats = effectiveBeats
        let gridWidth = max(620, CGFloat(beats) * pixelsPerBeat)
        let gridHeight = CGFloat(midiRangeDescending.count) * rowHeight
        let notes = engine.currentPianoNotes

        return ZStack(alignment: .topLeading) {
            OpenRoomTheme.gridBg
            Canvas { ctx, size in
                let rows = midiRangeDescending

                // 1. Scale Highlighted Rows
                for (rowIdx, midi) in rows.enumerated() {
                    let y = CGFloat(rowIdx) * rowHeight
                    let isBlack = Self.isBlackKey(midi)
                    let inScale = engine.pianoRollScale.contains(midi: midi, root: engine.pianoRollScaleRoot)
                    let pressed = engine.activeMidiNotes.contains(UInt8(midi))

                    let fill: Color
                    if pressed {
                        fill = OpenRoomTheme.amber.opacity(0.20)
                    } else if engine.pianoRollScale != .chromatic && inScale {
                        fill = Color.white.opacity(isBlack ? 0.055 : 0.08)
                    } else {
                        fill = Color.black.opacity(isBlack ? 0.28 : 0.12)
                    }
                    ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: rowHeight)), with: .color(fill))

                    var hl = Path()
                    hl.move(to: CGPoint(x: 0, y: y + rowHeight))
                    hl.addLine(to: CGPoint(x: size.width, y: y + rowHeight))
                    ctx.stroke(hl, with: .color(.white.opacity(midi % 12 == 0 ? 0.16 : 0.055)), lineWidth: midi % 12 == 0 ? 1.0 : 0.5)
                }

                // 2. Vertical Grid Lines (Bar / Beat / Step)
                let totalSteps = Int(beats * 4.0)
                for s in 0...totalSteps {
                    let x = CGFloat(Double(s) * 0.25) * pixelsPerBeat
                    let isBar = (s % 16 == 0)
                    let isBeat = (s % 4 == 0)
                    var vl = Path()
                    vl.move(to: CGPoint(x: x, y: 0))
                    vl.addLine(to: CGPoint(x: x, y: size.height))
                    ctx.stroke(
                        vl,
                        with: .color(.white.opacity(isBar ? 0.24 : (isBeat ? 0.13 : 0.05))),
                        lineWidth: isBar ? 1.2 : (isBeat ? 0.9 : 0.5)
                    )
                }

                // 3. Ghost Channels (notes from ALL other channels in current pattern!)
                if engine.pianoRollShowGhosts {
                    for ch in engine.channels where ch.id != engine.activePianoChannel?.id {
                        let ghostNotes = ch.readNotes(for: engine.selectedPatternID)
                        for gn in ghostNotes {
                            guard Int(gn.midiNote) >= minMidi && Int(gn.midiNote) <= maxMidi else { continue }
                            let rect = noteRect(for: gn)
                            let path = Path(roundedRect: rect, cornerRadius: 3.5)
                            ctx.fill(path, with: .color(ch.color.opacity(0.14)))
                            ctx.stroke(path, with: .color(ch.color.opacity(0.32)), lineWidth: 0.7)
                        }
                    }
                }

                // 4. Active Channel Notes
                for n in notes {
                    guard Int(n.midiNote) >= minMidi && Int(n.midiNote) <= maxMidi else { continue }
                    let rect = noteRect(for: n)
                    let isSelected = engine.selectedNoteIDs.contains(n.id)
                    let baseColor = n.displayColor
                    let path = Path(roundedRect: rect, cornerRadius: 4)

                    if n.muted {
                        ctx.fill(path, with: .color(baseColor.opacity(0.14)))
                        ctx.stroke(path, with: .color(baseColor.opacity(0.55)), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    } else {
                        let velOpacity = 0.52 + 0.48 * Double(n.velocity)
                        ctx.fill(path, with: .color(baseColor.opacity(velOpacity)))
                        // Top specular highlight inside note
                        let shine = CGRect(x: rect.minX + 1, y: rect.minY + 1, width: max(0, rect.width - 2), height: 2.5)
                        ctx.fill(Path(roundedRect: shine, cornerRadius: 1.5), with: .color(.white.opacity(0.32)))
                        ctx.stroke(
                            path,
                            with: .color(isSelected ? .white : .white.opacity(0.45)),
                            lineWidth: isSelected ? 1.8 : 0.8
                        )
                    }

                    // FL Slide Triangle Icon
                    if n.isSlide && rect.width > 12 {
                        var tri = Path()
                        tri.move(to: CGPoint(x: rect.minX + 4, y: rect.minY + 4))
                        tri.addLine(to: CGPoint(x: rect.minX + 11, y: rect.midY))
                        tri.addLine(to: CGPoint(x: rect.minX + 4, y: rect.maxY - 4))
                        tri.closeSubpath()
                        ctx.fill(tri, with: .color(.black.opacity(0.85)))
                    }

                    // Note Name Label (if wide enough)
                    if rect.width >= 26 {
                        let prefix = n.isSlide ? "▷ " : (n.isPorta ? "P " : "")
                        let label = prefix + midiNoteName(n.midiNote)
                        ctx.draw(
                            Text(label)
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(n.muted ? OpenRoomTheme.textMuted : Color.black.opacity(0.85)),
                            at: CGPoint(x: rect.minX + (n.isSlide ? 16 : 6), y: rect.midY),
                            anchor: .leading
                        )
                    }
                }

                // 5. Box Selection Marquee
                if let mRect = marqueeRect {
                    let mp = Path(roundedRect: mRect, cornerRadius: 3)
                    ctx.fill(mp, with: .color(OpenRoomTheme.cyan.opacity(0.16)))
                    ctx.stroke(mp, with: .color(OpenRoomTheme.cyan.opacity(0.85)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                }

                // 6. Slice Knife Preview Line
                if let sx = slicePreviewX {
                    var sp = Path()
                    sp.move(to: CGPoint(x: sx, y: 0))
                    sp.addLine(to: CGPoint(x: sx, y: size.height))
                    ctx.stroke(sp, with: .color(OpenRoomTheme.crimson), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }

                // 7. Live Playhead
                let phBeat = engine.ppqPosition.truncatingRemainder(dividingBy: beats)
                let phX = CGFloat(phBeat) * pixelsPerBeat
                var ph = Path()
                ph.move(to: CGPoint(x: phX, y: 0))
                ph.addLine(to: CGPoint(x: phX, y: size.height))
                ctx.stroke(ph, with: .color(OpenRoomTheme.amber), lineWidth: 2)
            }
            .frame(width: gridWidth, height: gridHeight)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { loc in
                handleDoubleClick(at: loc)
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in handleGridDragChanged(drag) }
                    .onEnded { drag in handleGridDragEnded(drag) }
            )
        }
        .frame(width: gridWidth, height: gridHeight)
    }

    // MARK: - 5. Bottom Note Events Lane (Velocity / Pan / Release / Mod X / Mod Y / Fine Pitch)

    private var noteEventsLaneView: some View {
        let beats = effectiveBeats
        let notes = engine.currentPianoNotes

        return VStack(spacing: 0) {
            // Event Lane Tabs
            HStack(spacing: 5) {
                Text("EVENTS")
                    .font(.system(size: 8, weight: .heavy, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.textMuted)

                ForEach(NoteEventLane.allCases) { lane in
                    let active = engine.pianoRollEventLane == lane
                    Button {
                        engine.pianoRollEventLane = lane
                    } label: {
                        Text(lane.rawValue)
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .foregroundStyle(active ? .black : OpenRoomTheme.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(active ? OpenRoomTheme.cyan : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
                Text("\(notes.count) notes • \(engine.selectedNoteIDs.count) selected")
                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.textMuted)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.28))

            // Interactive Stem Bars aligned to beats
            GeometryReader { geo in
                let laneW = geo.size.width
                let laneH = geo.size.height

                Canvas { ctx, size in
                    // Midline for bipolar parameters (Pan / Fine Pitch)
                    if engine.pianoRollEventLane == .pan || engine.pianoRollEventLane == .finePitch {
                        var mid = Path()
                        mid.move(to: CGPoint(x: 0, y: size.height * 0.5))
                        mid.addLine(to: CGPoint(x: size.width, y: size.height * 0.5))
                        ctx.stroke(mid, with: .color(.white.opacity(0.14)), lineWidth: 0.7)
                    }

                    for n in notes {
                        let x = CGFloat(n.startBeat / beats) * size.width + 6
                        let norm = CGFloat(eventNormalized(note: n, lane: engine.pianoRollEventLane))
                        let topY = size.height * (1.0 - norm)
                        let baseY = (engine.pianoRollEventLane == .pan || engine.pianoRollEventLane == .finePitch)
                            ? size.height * 0.5
                            : size.height

                        var stem = Path()
                        stem.move(to: CGPoint(x: x, y: baseY))
                        stem.addLine(to: CGPoint(x: x, y: topY))
                        ctx.stroke(stem, with: .color(n.displayColor.opacity(0.85)), lineWidth: 2.5)

                        let cap = CGRect(x: x - 3.5, y: topY - 3.5, width: 7, height: 7)
                        ctx.fill(Path(ellipseIn: cap), with: .color(n.displayColor))
                        ctx.stroke(Path(ellipseIn: cap), with: .color(.white.opacity(0.65)), lineWidth: 0.8)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            let targetBeat = Double(drag.location.x / max(1, laneW)) * beats
                            let normVal = Float(1.0 - max(0, min(laneH, drag.location.y)) / max(1, laneH))
                            // Adjust closest note within 0.28 beats
                            if let closest = notes.min(by: { abs($0.startBeat - targetBeat) < abs($1.startBeat - targetBeat) }),
                               abs(closest.startBeat - targetBeat) < 0.35 {
                                engine.updateNote(id: closest.id) { n in
                                    applyEventNormalized(&n, lane: engine.pianoRollEventLane, norm: normVal)
                                }
                            }
                        }
                )
            }
            .frame(height: 50)
            .padding(.horizontal, 6)
            .background(Color.black.opacity(0.32))
        }
    }

    // MARK: - Grid Coordinate Math & Interactions

    private func noteRect(for n: PianoNoteModel) -> CGRect {
        let rowIdx = maxMidi - Int(n.midiNote)
        let x = CGFloat(n.startBeat) * pixelsPerBeat
        let w = max(8, CGFloat(n.durationBeats) * pixelsPerBeat - 1)
        let y = CGFloat(rowIdx) * rowHeight + 1
        return CGRect(x: x, y: y, width: w, height: max(4, rowHeight - 2))
    }

    private func midiAt(y: CGFloat) -> Int {
        let row = Int(floor(y / rowHeight))
        return min(max(maxMidi - row, minMidi), maxMidi)
    }

    private func beatAt(x: CGFloat) -> Double {
        max(0, Double(x / pixelsPerBeat))
    }

    private func hitTestNote(at point: CGPoint) -> (note: PianoNoteModel, onRightEdge: Bool)? {
        for n in engine.currentPianoNotes.reversed() {
            let r = noteRect(for: n)
            if r.contains(point) {
                let onEdge = (r.maxX - point.x) <= min(10, r.width * 0.35)
                return (n, onEdge)
            }
        }
        return nil
    }

    private func handleDoubleClick(at point: CGPoint) {
        if let hit = hitTestNote(at: point) {
            engine.editingNoteID = hit.note.id
            return
        }
        // Double-click on a Ghost Channel note jumps directly to editing that channel!
        if engine.pianoRollShowGhosts {
            for ch in engine.channels where ch.id != engine.activePianoChannel?.id {
                for gn in ch.readNotes(for: engine.selectedPatternID) {
                    if noteRect(for: gn).contains(point) {
                        engine.selectedChannelID = ch.id
                        engine.selectedNoteIDs.removeAll()
                        return
                    }
                }
            }
        }
    }

    private func handleGridDragChanged(_ drag: DragGesture.Value) {
        let start = drag.startLocation
        let loc = drag.location
        let snappedBeat = engine.pianoRollSnap.floorSnap(beatAt(x: loc.x))
        let midi = midiAt(y: loc.y)

        if dragMode == .none {
            switch engine.pianoRollTool {
            case .draw, .stamp:
                if let hit = hitTestNote(at: start) {
                    engine.pushPianoUndoSnapshot()
                    if !engine.selectedNoteIDs.contains(hit.note.id) {
                        engine.selectedNoteIDs = [hit.note.id]
                    }
                    draggedNoteID = hit.note.id
                    dragOriginBeat = beatAt(x: start.x)
                    dragOriginMidi = midiAt(y: start.y)
                    dragInitialSnapshots = Dictionary(uniqueKeysWithValues: engine.currentPianoNotes.map {
                        ($0.id, ($0.startBeat, $0.durationBeats, $0.midiNote))
                    })
                    dragMode = hit.onRightEdge ? .resizeNote : .moveNotes
                } else {
                    let createBeat = engine.pianoRollSnap.floorSnap(beatAt(x: start.x))
                    engine.addPianoNote(startBeat: createBeat, midiNote: UInt8(midiAt(y: start.y)))
                    if let created = engine.currentPianoNotes.last {
                        draggedNoteID = created.id
                        engine.selectedNoteIDs = [created.id]
                        dragOriginBeat = createBeat
                        dragOriginMidi = Int(created.midiNote)
                        dragInitialSnapshots = [created.id: (created.startBeat, created.durationBeats, created.midiNote)]
                        dragMode = .moveNotes
                    }
                }

            case .paint:
                dragMode = .paint
                lastPaintedBeat = nil
                paintNoteIfNeeded(beat: snappedBeat, midi: midi)

            case .delete:
                dragMode = .erase
                if let hit = hitTestNote(at: loc) {
                    engine.deletePianoNote(id: hit.note.id)
                }

            case .mute:
                dragMode = .erase // Single-click handled once
                if let hit = hitTestNote(at: start) {
                    engine.toggleMuteNote(id: hit.note.id)
                }

            case .slice:
                dragMode = .slice
                slicePreviewX = CGFloat(engine.pianoRollSnap.snap(beatAt(x: loc.x))) * pixelsPerBeat

            case .select:
                dragMode = .marquee
                marqueeRect = CGRect(x: start.x, y: start.y, width: 1, height: 1)
            }
            return
        }

        // Ongoing drag updates
        switch dragMode {
        case .moveNotes:
            let dBeatRaw = beatAt(x: loc.x) - dragOriginBeat
            let dBeat = engine.pianoRollSnap.beats > 0
                ? (dBeatRaw / engine.pianoRollSnap.beats).rounded() * engine.pianoRollSnap.beats
                : dBeatRaw
            let dMidi = midi - dragOriginMidi
            let ids = engine.selectedNoteIDs
            var updated = engine.currentPianoNotes
            for i in updated.indices where ids.contains(updated[i].id) {
                guard let orig = dragInitialSnapshots[updated[i].id] else { continue }
                updated[i].startBeat = max(0, orig.start + dBeat)
                let rawMidi = min(max(Int(orig.midi) + dMidi, minMidi), maxMidi)
                updated[i].midiNote = UInt8(engine.pianoRollSnapToScale
                    ? engine.pianoRollScale.snapMidi(rawMidi, root: engine.pianoRollScaleRoot)
                    : rawMidi)
            }
            engine.setActiveChannelNotes(updated, recordUndo: false)

        case .resizeNote:
            guard let id = draggedNoteID, let orig = dragInitialSnapshots[id] else { return }
            let minDur = max(0.0625, engine.pianoRollSnap.beats > 0 ? engine.pianoRollSnap.beats : 0.0625)
            let newEnd = engine.pianoRollSnap.snap(beatAt(x: loc.x))
            let newDur = max(minDur, newEnd - orig.start)
            engine.updateNote(id: id, recordUndo: false) { $0.durationBeats = newDur }

        case .paint:
            paintNoteIfNeeded(beat: snappedBeat, midi: midi)

        case .erase:
            if engine.pianoRollTool == .delete, let hit = hitTestNote(at: loc) {
                engine.deletePianoNote(id: hit.note.id, recordUndo: false)
            }

        case .slice:
            slicePreviewX = CGFloat(engine.pianoRollSnap.snap(beatAt(x: loc.x))) * pixelsPerBeat

        case .marquee:
            let rx = min(start.x, loc.x)
            let ry = min(start.y, loc.y)
            let rw = abs(loc.x - start.x)
            let rh = abs(loc.y - start.y)
            let rect = CGRect(x: rx, y: ry, width: rw, height: rh)
            marqueeRect = rect
            engine.selectedNoteIDs = Set(engine.currentPianoNotes.filter { noteRect(for: $0).intersects(rect) }.map(\.id))

        case .none:
            break
        }
    }

    private func handleGridDragEnded(_ drag: DragGesture.Value) {
        if dragMode == .slice {
            let cutBeat = engine.pianoRollSnap.snap(beatAt(x: drag.location.x))
            engine.sliceNotes(atBeat: cutBeat)
        }
        dragMode = .none
        draggedNoteID = nil
        dragInitialSnapshots.removeAll()
        marqueeRect = nil
        slicePreviewX = nil
        lastPaintedBeat = nil
    }

    private func paintNoteIfNeeded(beat: Double, midi: Int) {
        if let last = lastPaintedBeat, abs(last - beat) < 0.001 { return }
        lastPaintedBeat = beat
        engine.addPianoNote(startBeat: beat, midiNote: UInt8(midi), recordUndo: true)
    }

    private func eventNormalized(note: PianoNoteModel, lane: NoteEventLane) -> Float {
        switch lane {
        case .velocity: return note.velocity
        case .pan: return (note.pan + 1.0) * 0.5
        case .release: return (note.releaseScale - 0.2) / 2.3
        case .modX: return note.modX
        case .modY: return note.modY
        case .finePitch: return (note.finePitchCents + 100.0) / 200.0
        }
    }

    private func applyEventNormalized(_ n: inout PianoNoteModel, lane: NoteEventLane, norm: Float) {
        let v = min(max(norm, 0), 1)
        switch lane {
        case .velocity: n.velocity = max(0.05, v)
        case .pan: n.pan = v * 2.0 - 1.0
        case .release: n.releaseScale = 0.2 + v * 2.3
        case .modX: n.modX = max(0.05, v)
        case .modY: n.modY = v
        case .finePitch: n.finePitchCents = (v * 2.0 - 1.0) * 100.0
        }
    }

    private static func isBlackKey(_ midi: Int) -> Bool {
        let deg = midi % 12
        return deg == 1 || deg == 3 || deg == 6 || deg == 8 || deg == 10
    }
}

// MARK: - Double-Click Note Properties Sheet

private struct NotePropertiesSheet: View {
    @ObservedObject var engine: AudioEngineBridge
    let note: PianoNoteModel
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Note Properties • \(midiNoteName(note.midiNote))")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                Spacer()
                Button("Done", action: onClose).keyboardShortcut(.defaultAction)
            }

            HStack(spacing: 16) {
                Stepper("MIDI Pitch: \(midiNoteName(note.midiNote)) (\(note.midiNote))", value: Binding(
                    get: { Int(note.midiNote) },
                    set: { v in engine.updateNote(id: note.id) { $0.midiNote = UInt8(v) } }
                ), in: 24...108)

                Stepper("Color Group: \(note.colorGroup + 1)", value: Binding(
                    get: { Int(note.colorGroup) },
                    set: { v in engine.updateNote(id: note.id) { $0.colorGroup = UInt8(v) } }
                ), in: 0...15)
            }

            HStack(spacing: 14) {
                Toggle("Slide Note (▷)", isOn: Binding(
                    get: { note.isSlide },
                    set: { v in engine.updateNote(id: note.id) { $0.isSlide = v; if v { $0.isPorta = false } } }
                ))
                Toggle("Porta Note", isOn: Binding(
                    get: { note.isPorta },
                    set: { v in engine.updateNote(id: note.id) { $0.isPorta = v; if v { $0.isSlide = false } } }
                ))
                Toggle("Muted", isOn: Binding(
                    get: { note.muted },
                    set: { v in engine.updateNote(id: note.id) { $0.muted = v } }
                ))
            }

            VStack(spacing: 6) {
                HStack {
                    Text("Velocity: \(Int(note.velocity * 100))%").frame(width: 110, alignment: .leading)
                    Slider(value: Binding(get: { Double(note.velocity) }, set: { v in engine.updateNote(id: note.id) { $0.velocity = Float(v) } }), in: 0.05...1.0)
                }
                HStack {
                    Text("Pan: \(Int(note.pan * 100))%").frame(width: 110, alignment: .leading)
                    Slider(value: Binding(get: { Double(note.pan) }, set: { v in engine.updateNote(id: note.id) { $0.pan = Float(v) } }), in: -1.0...1.0)
                }
                HStack {
                    Text("Fine Pitch: \(Int(note.finePitchCents))¢").frame(width: 110, alignment: .leading)
                    Slider(value: Binding(get: { Double(note.finePitchCents) }, set: { v in engine.updateNote(id: note.id) { $0.finePitchCents = Float(v) } }), in: -100...100)
                }
            }
            .font(.system(size: 11, design: .monospaced))
        }
        .padding(18)
        .frame(width: 440)
    }
}
