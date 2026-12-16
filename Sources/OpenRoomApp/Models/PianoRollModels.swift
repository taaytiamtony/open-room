import SwiftUI
import OpenRoomDSP

enum PianoRollTool: String, CaseIterable, Identifiable {
    case draw = "Draw"
    case paint = "Paint"
    case delete = "Delete"
    case mute = "Mute"
    case slice = "Slice"
    case select = "Select"
    case stamp = "Chord"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .draw: return "pencil"
        case .paint: return "paintbrush.fill"
        case .delete: return "eraser.fill"
        case .mute: return "speaker.slash.fill"
        case .slice: return "scissors"
        case .select: return "rectangle.dashed"
        case .stamp: return "music.note.list"
        }
    }
}

enum SnapResolution: String, CaseIterable, Identifiable {
    case none = "None"
    case sixthStep = "1/6 Step"
    case quarterStep = "1/4 Step"
    case halfStep = "1/2 Step"
    case step = "Step (1/16)"
    case halfBeat = "1/2 Beat"
    case beat = "Beat"
    case bar = "Bar"

    var id: String { rawValue }

    /// Size of 1 grid unit in quarter-note beats (0 = free)
    var beats: Double {
        switch self {
        case .none: return 0.0
        case .sixthStep: return 0.25 / 6.0
        case .quarterStep: return 0.0625
        case .halfStep: return 0.125
        case .step: return 0.25
        case .halfBeat: return 0.5
        case .beat: return 1.0
        case .bar: return 4.0
        }
    }

    func snap(_ beat: Double) -> Double {
        guard beats > 0 else { return max(0, beat) }
        return max(0, (beat / beats).rounded() * beats)
    }

    func floorSnap(_ beat: Double) -> Double {
        guard beats > 0 else { return max(0, beat) }
        return max(0, floor(beat / beats) * beats)
    }
}

enum MusicalScale: String, CaseIterable, Identifiable {
    case chromatic = "Chromatic (Off)"
    case major = "Major (Ionian)"
    case naturalMinor = "Natural Minor"
    case harmonicMinor = "Harmonic Minor"
    case melodicMinor = "Melodic Minor"
    case dorian = "Dorian"
    case phrygian = "Phrygian"
    case pentatonicMajor = "Pentatonic Maj"
    case pentatonicMinor = "Pentatonic Min"
    case blues = "Blues"

    var id: String { rawValue }

    var intervals: Set<Int> {
        switch self {
        case .chromatic: return Set(0..<12)
        case .major: return [0, 2, 4, 5, 7, 9, 11]
        case .naturalMinor: return [0, 2, 3, 5, 7, 8, 10]
        case .harmonicMinor: return [0, 2, 3, 5, 7, 8, 11]
        case .melodicMinor: return [0, 2, 3, 5, 7, 9, 11]
        case .dorian: return [0, 2, 3, 5, 7, 9, 10]
        case .phrygian: return [0, 1, 3, 5, 7, 8, 10]
        case .pentatonicMajor: return [0, 2, 4, 7, 9]
        case .pentatonicMinor: return [0, 3, 5, 7, 10]
        case .blues: return [0, 3, 5, 6, 7, 10]
        }
    }

    func contains(midi: Int, root: Int) -> Bool {
        let deg = ((midi - root) % 12 + 12) % 12
        return intervals.contains(deg)
    }

    func snapMidi(_ midi: Int, root: Int) -> Int {
        if contains(midi: midi, root: root) { return midi }
        for offset in 1...6 {
            if midi - offset >= 0 && contains(midi: midi - offset, root: root) { return midi - offset }
            if midi + offset <= 127 && contains(midi: midi + offset, root: root) { return midi + offset }
        }
        return midi
    }
}

enum ChordStampType: String, CaseIterable, Identifiable {
    case major = "Major"
    case minor = "Minor"
    case maj7 = "Maj7"
    case min7 = "Min7"
    case dom7 = "Dom7"
    case sus2 = "Sus2"
    case sus4 = "Sus4"
    case dim = "Dim"
    case aug = "Aug"
    case add9 = "Add9"
    case power5 = "Power 5th"

    var id: String { rawValue }

    var semitones: [Int] {
        switch self {
        case .major: return [0, 4, 7]
        case .minor: return [0, 3, 7]
        case .maj7: return [0, 4, 7, 11]
        case .min7: return [0, 3, 7, 10]
        case .dom7: return [0, 4, 7, 10]
        case .sus2: return [0, 2, 7]
        case .sus4: return [0, 5, 7]
        case .dim: return [0, 3, 6]
        case .aug: return [0, 4, 8]
        case .add9: return [0, 4, 7, 14]
        case .power5: return [0, 7, 12]
        }
    }
}

enum NoteEventLane: String, CaseIterable, Identifiable {
    case velocity = "Velocity"
    case pan = "Pan"
    case release = "Release"
    case modX = "Mod X"
    case modY = "Mod Y"
    case finePitch = "Fine Pitch"

    var id: String { rawValue }
}

struct PianoNoteModel: Identifiable, Equatable {
    let id: UUID
    let engineID: UInt32
    var startBeat: Double
    var durationBeats: Double
    var midiNote: UInt8
    var velocity: Float
    var pan: Float
    var releaseScale: Float
    var modX: Float
    var modY: Float
    var finePitchCents: Float
    var colorGroup: UInt8   // 0..15 (MIDI/Slide color group)
    var isSlide: Bool
    var isPorta: Bool
    var muted: Bool

    private static var nextEngineID: UInt32 = 100

    init(
        id: UUID = UUID(),
        engineID: UInt32? = nil,
        startBeat: Double,
        durationBeats: Double = 0.5,
        midiNote: UInt8,
        velocity: Float = 0.84,
        pan: Float = 0.0,
        releaseScale: Float = 1.0,
        modX: Float = 1.0,
        modY: Float = 0.5,
        finePitchCents: Float = 0.0,
        colorGroup: UInt8 = 0,
        isSlide: Bool = false,
        isPorta: Bool = false,
        muted: Bool = false
    ) {
        self.id = id
        if let eid = engineID {
            self.engineID = eid
        } else {
            Self.nextEngineID &+= 1
            self.engineID = Self.nextEngineID
        }
        self.startBeat = max(0, startBeat)
        self.durationBeats = max(0.03125, durationBeats)
        self.midiNote = midiNote
        self.velocity = min(max(velocity, 0.02), 1.0)
        self.pan = min(max(pan, -1.0), 1.0)
        self.releaseScale = min(max(releaseScale, 0.2), 2.5)
        self.modX = min(max(modX, 0.05), 1.0)
        self.modY = min(max(modY, 0.0), 1.0)
        self.finePitchCents = min(max(finePitchCents, -100.0), 100.0)
        self.colorGroup = min(colorGroup, 15)
        self.isSlide = isSlide
        self.isPorta = isPorta
        self.muted = muted
    }

    var endBeat: Double { startBeat + durationBeats }

    func toCNote() -> ORPianoNote {
        ORPianoNote(
            id: engineID,
            start_beat: startBeat,
            duration_beats: durationBeats,
            midi_note: midiNote,
            velocity: velocity,
            pan: pan,
            release_scale: releaseScale,
            mod_x: modX,
            mod_y: modY,
            fine_pitch_cents: finePitchCents,
            color_group: colorGroup,
            is_slide: isSlide,
            is_porta: isPorta,
            muted: muted
        )
    }

    static let colorGroupPalette: [Color] = [
        OpenRoomTheme.emerald, OpenRoomTheme.cyan, OpenRoomTheme.amber, OpenRoomTheme.violet,
        OpenRoomTheme.magenta, OpenRoomTheme.crimson, Color(red: 0.45, green: 0.85, blue: 0.35),
        Color(red: 0.98, green: 0.78, blue: 0.22), Color(red: 0.30, green: 0.65, blue: 1.0),
        Color(red: 0.85, green: 0.45, blue: 0.95), Color(red: 1.0, green: 0.42, blue: 0.42),
        Color(red: 0.25, green: 0.92, blue: 0.82), Color(red: 0.95, green: 0.58, blue: 0.45),
        Color(red: 0.62, green: 0.72, blue: 0.98), Color(red: 0.82, green: 0.92, blue: 0.38),
        Color(red: 0.92, green: 0.92, blue: 0.95)
    ]

    var displayColor: Color {
        Self.colorGroupPalette[Int(colorGroup) % Self.colorGroupPalette.count]
    }
}

// MARK: - Piano Roll Transformation & Generation Tools (Chopper, Strum, Arp, Randomizer, Humanizer, Quantize, Legato, Flip)

enum PianoRollTransformations {
    static let rootNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    /// Chopper (Alt+U): Slices target notes into rhythmic rolls (e.g. 1/2 step or 1/3 step trap rolls) with optional velocity crescendo/decrescendo.
    static func chop(notes: [PianoNoteModel], selectedIDs: Set<UUID>, sliceBeats: Double = 0.125, velocityRamp: Bool = true) -> [PianoNoteModel] {
        let targets = selectedIDs.isEmpty ? Set(notes.map(\.id)) : selectedIDs
        var out: [PianoNoteModel] = []
        let step = max(0.03125, sliceBeats)

        for n in notes {
            guard targets.contains(n.id), !n.isSlide, n.durationBeats > step * 1.1 else {
                out.append(n)
                continue
            }
            let pieces = max(1, Int(floor(n.durationBeats / step + 1e-6)))
            for p in 0..<pieces {
                let start = n.startBeat + Double(p) * step
                let rem = n.endBeat - start
                guard rem > 0.01 else { break }
                let dur = min(step * 0.94, rem)
                let ramp = velocityRamp ? Float(0.62 + 0.38 * (Double(p + 1) / Double(pieces))) : 1.0
                out.append(PianoNoteModel(
                    startBeat: start,
                    durationBeats: dur,
                    midiNote: n.midiNote,
                    velocity: min(1.0, n.velocity * ramp),
                    pan: n.pan,
                    releaseScale: n.releaseScale,
                    modX: n.modX,
                    modY: n.modY,
                    finePitchCents: n.finePitchCents,
                    colorGroup: n.colorGroup,
                    isSlide: false,
                    isPorta: n.isPorta,
                    muted: n.muted
                ))
            }
        }
        return out
    }

    /// Strum (Alt+S): Staggers simultaneous chord notes from bottom to top with gentle velocity falloff.
    static func strum(notes: [PianoNoteModel], selectedIDs: Set<UUID>, offsetBeats: Double = 0.045) -> [PianoNoteModel] {
        let targets = selectedIDs.isEmpty ? Set(notes.map(\.id)) : selectedIDs
        var result = notes

        // Group target notes that share a chord start time (within 0.02 beats)
        let targetIndices = result.indices.filter { targets.contains(result[$0].id) && !result[$0].isSlide }
        var visited = Set<Int>()

        for idx in targetIndices where !visited.contains(idx) {
            let baseStart = result[idx].startBeat
            var group = targetIndices.filter { !visited.contains($0) && abs(result[$0].startBeat - baseStart) < 0.02 }
            group.sort { result[$0].midiNote < result[$1].midiNote }
            for (rank, gIdx) in group.enumerated() {
                visited.insert(gIdx)
                guard group.count > 1 else { continue }
                let shift = Double(rank) * offsetBeats
                let origEnd = result[gIdx].endBeat
                result[gIdx].startBeat = baseStart + shift
                result[gIdx].durationBeats = max(0.06, origEnd - result[gIdx].startBeat)
                result[gIdx].velocity = max(0.2, result[gIdx].velocity * Float(1.0 - Double(rank) * 0.05))
            }
        }
        return result
    }

    /// Arpeggiator (Alt+A): Turns chords into sequential Up / Down / Up-Down arpeggio steps.
    static func arpeggiate(notes: [PianoNoteModel], selectedIDs: Set<UUID>, stepBeats: Double = 0.25, descending: Bool = false) -> [PianoNoteModel] {
        let targets = selectedIDs.isEmpty ? Set(notes.map(\.id)) : selectedIDs
        let untouched = notes.filter { !targets.contains($0.id) || $0.isSlide }
        let selected = notes.filter { targets.contains($0.id) && !$0.isSlide }
        guard !selected.isEmpty else { return notes }

        // Bucket by chord onset
        var buckets: [[PianoNoteModel]] = []
        for n in selected.sorted(by: { $0.startBeat < $1.startBeat }) {
            if let lastIdx = buckets.indices.last, abs(buckets[lastIdx][0].startBeat - n.startBeat) < 0.05 {
                buckets[lastIdx].append(n)
            } else {
                buckets.append([n])
            }
        }

        var generated: [PianoNoteModel] = []
        for chord in buckets {
            let sortedChord = chord.sorted { descending ? ($0.midiNote > $1.midiNote) : ($0.midiNote < $1.midiNote) }
            let chordStart = chord.map(\.startBeat).min() ?? 0
            let chordEnd = chord.map(\.endBeat).max() ?? (chordStart + 1.0)
            let totalSteps = max(1, Int(floor((chordEnd - chordStart) / stepBeats + 1e-6)))

            for s in 0..<totalSteps {
                let template = sortedChord[s % sortedChord.count]
                let st = chordStart + Double(s) * stepBeats
                generated.append(PianoNoteModel(
                    startBeat: st,
                    durationBeats: stepBeats * 0.88,
                    midiNote: template.midiNote,
                    velocity: template.velocity,
                    pan: template.pan,
                    releaseScale: template.releaseScale,
                    modX: template.modX,
                    modY: template.modY,
                    finePitchCents: template.finePitchCents,
                    colorGroup: template.colorGroup
                ))
            }
        }
        return untouched + generated
    }

    /// Quantize (Alt+Q): Snaps note start positions cleanly to the active grid.
    static func quantize(notes: [PianoNoteModel], selectedIDs: Set<UUID>, gridBeats: Double) -> [PianoNoteModel] {
        guard gridBeats > 0 else { return notes }
        let targets = selectedIDs.isEmpty ? Set(notes.map(\.id)) : selectedIDs
        return notes.map { n in
            guard targets.contains(n.id) else { return n }
            var copy = n
            copy.startBeat = max(0, (n.startBeat / gridBeats).rounded() * gridBeats)
            return copy
        }
    }

    /// Quick Legato (Cmd+L): Extends each note's duration cleanly to touch the start of the next note.
    static func quickLegato(notes: [PianoNoteModel], selectedIDs: Set<UUID>, patternLengthBeats: Double) -> [PianoNoteModel] {
        let targets = selectedIDs.isEmpty ? Set(notes.map(\.id)) : selectedIDs
        var result = notes
        let targetIndices = result.indices
            .filter { targets.contains(result[$0].id) && !result[$0].isSlide }
            .sorted { result[$0].startBeat < result[$1].startBeat }

        for i in 0..<targetIndices.count {
            let cur = targetIndices[i]
            let curStart = result[cur].startBeat
            // Find next distinct start time after curStart
            let nextStart = targetIndices[(i + 1)...]
                .map { result[$0].startBeat }
                .first(where: { $0 > curStart + 0.01 }) ?? patternLengthBeats
            if nextStart > curStart + 0.03 {
                result[cur].durationBeats = nextStart - curStart
            }
        }
        return result
    }

    /// Humanizer: Adds subtle organic timing & velocity micro-variations.
    static func humanize(notes: [PianoNoteModel], selectedIDs: Set<UUID>, timeJitter: Double = 0.018, velJitter: Float = 0.10) -> [PianoNoteModel] {
        let targets = selectedIDs.isEmpty ? Set(notes.map(\.id)) : selectedIDs
        return notes.map { n in
            guard targets.contains(n.id) && !n.isSlide else { return n }
            var copy = n
            let dt = Double.random(in: -timeJitter...timeJitter)
            let dv = Float.random(in: -velJitter...velJitter)
            copy.startBeat = max(0, n.startBeat + dt)
            copy.velocity = min(max(n.velocity + dv, 0.15), 1.0)
            copy.pan = min(max(n.pan + Float.random(in: -0.06...0.06), -1.0), 1.0)
            return copy
        }
    }

    /// Randomizer (Alt+R): Randomizes velocity/pan/pitch (constrained cleanly to active scale).
    static func randomize(notes: [PianoNoteModel], selectedIDs: Set<UUID>, root: Int, scale: MusicalScale, randomizePitch: Bool = false) -> [PianoNoteModel] {
        let targets = selectedIDs.isEmpty ? Set(notes.map(\.id)) : selectedIDs
        return notes.map { n in
            guard targets.contains(n.id) else { return n }
            var copy = n
            copy.velocity = Float.random(in: 0.45...0.98)
            copy.pan = Float.random(in: -0.35...0.35)
            copy.finePitchCents = Float.random(in: -12.0...12.0)
            if randomizePitch && !n.isSlide {
                let raw = Int(n.midiNote) + Int.random(in: -5...5)
                let clamped = min(max(raw, 36), 84)
                copy.midiNote = UInt8(scale.snapMidi(clamped, root: root))
            }
            return copy
        }
    }

    /// Transpose selected notes by semitones (±1 or ±12).
    static func transpose(notes: [PianoNoteModel], selectedIDs: Set<UUID>, semitones: Int) -> [PianoNoteModel] {
        let targets = selectedIDs.isEmpty ? Set(notes.map(\.id)) : selectedIDs
        return notes.map { n in
            guard targets.contains(n.id) else { return n }
            var copy = n
            copy.midiNote = UInt8(min(max(Int(n.midiNote) + semitones, 24), 108))
            return copy
        }
    }

    /// Flip Horizontal (mirror in time) or Vertical (invert pitch around median).
    static func flip(notes: [PianoNoteModel], selectedIDs: Set<UUID>, horizontal: Bool) -> [PianoNoteModel] {
        let targets = selectedIDs.isEmpty ? Set(notes.map(\.id)) : selectedIDs
        let targetNotes = notes.filter { targets.contains($0.id) }
        guard !targetNotes.isEmpty else { return notes }

        if horizontal {
            let minStart = targetNotes.map(\.startBeat).min() ?? 0
            let maxEnd = targetNotes.map(\.endBeat).max() ?? 4
            return notes.map { n in
                guard targets.contains(n.id) else { return n }
                var copy = n
                copy.startBeat = max(0, (minStart + maxEnd) - n.endBeat)
                return copy
            }
        } else {
            let minPitch = Int(targetNotes.map(\.midiNote).min() ?? 60)
            let maxPitch = Int(targetNotes.map(\.midiNote).max() ?? 72)
            let sum = minPitch + maxPitch
            return notes.map { n in
                guard targets.contains(n.id) else { return n }
                var copy = n
                copy.midiNote = UInt8(min(max(sum - Int(n.midiNote), 24), 108))
                return copy
            }
        }
    }
}
