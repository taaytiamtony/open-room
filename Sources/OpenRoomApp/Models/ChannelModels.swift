import SwiftUI
import OpenRoomDSP

enum ChannelTypeOption: Int32, CaseIterable, Identifiable {
    case sampler = 0
    case threeOsc = 1
    case openSynth = 2
    case drumPadRack = 3
    case loopSlicer = 4
    case layer = 5

    var id: Int32 { rawValue }
    var title: String {
        switch self {
        case .sampler: return "Sampler"
        case .threeOsc: return "3xOsc"
        case .openSynth: return "Open Synth"
        case .drumPadRack: return "Drum Pad Rack"
        case .loopSlicer: return "Loop Slicer"
        case .layer: return "Layer"
        }
    }

    var systemIcon: String {
        switch self {
        case .sampler: return "waveform"
        case .threeOsc: return "dial.medium.fill"
        case .openSynth: return "waveform.path"
        case .drumPadRack: return "square.grid.4x3.fill"
        case .loopSlicer: return "scissors"
        case .layer: return "square.3.layers.3d"
        }
    }
}

enum OscWaveformOption: Int32, CaseIterable, Identifiable {
    case sine = 0
    case triangle = 1
    case square = 2
    case saw = 3
    case roundedSaw = 4
    case noise = 5

    var id: Int32 { rawValue }
    var shortName: String {
        switch self {
        case .sine: return "SIN"
        case .triangle: return "TRI"
        case .square: return "SQR"
        case .saw: return "SAW"
        case .roundedSaw: return "RSW"
        case .noise: return "NOI"
        }
    }
}

enum GraphEditorMode: String, CaseIterable, Identifiable {
    case velocity = "Velocity"
    case notePitch = "Note Pitch"
    case pan = "Pan"
    case release = "Release"
    case modX = "Mod X"
    case finePitch = "Fine Pitch"
    case shift = "Shift"

    var id: String { rawValue }
}

struct StepData: Equatable {
    var active: Bool = false
    var note: UInt8 = 60          // C4 / FL C5
    var velocity: Float = 0.85    // 0..1
    var pan: Float = 0.0          // -1..1
    var releaseScale: Float = 1.0 // 0.2..2.5
    var modX: Float = 1.0         // 0..1
    var finePitch: Float = 0.0    // -100..+100 cents
    var shift: Float = 0.0        // 0..0.95 steps

    func toCParams() -> ORStepParams {
        ORStepParams(
            active: active,
            note: note,
            velocity: velocity,
            pan: pan,
            release_scale: releaseScale,
            mod_x: modX,
            fine_pitch: finePitch,
            shift: shift
        )
    }
}

struct SamplerSettings: Equatable {
    var trimStart: Float = 0.0
    var trimEnd: Float = 1.0
    var reverse: Bool = false
    var normalize: Bool = false
    var filterCutoff: Float = 1.0
    var filterRes: Float = 0.08
    var envEnabled: Bool = false
    var envDelay: Float = 0.0
    var envAttack: Float = 0.002
    var envHold: Float = 0.0
    var envDecay: Float = 0.22
    var envSustain: Float = 0.72
    var envRelease: Float = 0.14

    func toCParams() -> ORSamplerParams {
        ORSamplerParams(
            trim_start: trimStart,
            trim_end: trimEnd,
            reverse: reverse,
            normalize: normalize,
            filter_cutoff: filterCutoff,
            filter_res: filterRes,
            env_enabled: envEnabled,
            env_delay: envDelay,
            env_attack: envAttack,
            env_hold: envHold,
            env_decay: envDecay,
            env_sustain: envSustain,
            env_release: envRelease
        )
    }
}

struct OscUnitSettings: Equatable {
    var waveform: OscWaveformOption = .saw
    var coarseSemitones: Int32 = 0
    var fineCents: Float = 0.0
    var mixLevel: Float = 0.5
    var pan: Float = 0.0
    var phaseOffset: Float = 0.0
    var stereoDetune: Float = 0.0
    var invertPhase: Bool = false

    func toCParams() -> OROscUnitParams {
        OROscUnitParams(
            waveform: waveform.rawValue,
            coarse_semitones: coarseSemitones,
            fine_cents: fineCents,
            mix_level: mixLevel,
            pan: pan,
            phase_offset: phaseOffset,
            stereo_detune: stereoDetune,
            invert_phase: invertPhase
        )
    }
}

struct ThreeOscSettings: Equatable {
    var osc1 = OscUnitSettings(waveform: .saw, coarseSemitones: 0, fineCents: 0, mixLevel: 1.0, pan: -0.14, phaseOffset: 0, stereoDetune: 0.08, invertPhase: false)
    var osc2 = OscUnitSettings(waveform: .square, coarseSemitones: -12, fineCents: 6, mixLevel: 0.42, pan: 0.14, phaseOffset: 0.25, stereoDetune: -0.06, invertPhase: false)
    var osc3 = OscUnitSettings(waveform: .sine, coarseSemitones: -24, fineCents: 0, mixLevel: 0.30, pan: 0, phaseOffset: 0, stereoDetune: 0, invertPhase: false)
    var amOsc3: Bool = false
    var filterCutoff: Float = 0.72
    var filterRes: Float = 0.22
    var envDelay: Float = 0.0
    var envAttack: Float = 0.008
    var envHold: Float = 0.01
    var envDecay: Float = 0.24
    var envSustain: Float = 0.50
    var envRelease: Float = 0.20

    func toCParams() -> ORThreeOscParams {
        ORThreeOscParams(
            osc1: osc1.toCParams(),
            osc2: osc2.toCParams(),
            osc3: osc3.toCParams(),
            am_osc3: amOsc3,
            filter_cutoff: filterCutoff,
            filter_res: filterRes,
            env_delay: envDelay,
            env_attack: envAttack,
            env_hold: envHold,
            env_decay: envDecay,
            env_sustain: envSustain,
            env_release: envRelease
        )
    }

    static func preset(_ name: String) -> ThreeOscSettings {
        var s = ThreeOscSettings()
        switch name {
        case "Deep Sub":
            s.osc1 = OscUnitSettings(waveform: .sine, coarseSemitones: -12, fineCents: 0, mixLevel: 1.0, pan: 0, phaseOffset: 0, stereoDetune: 0, invertPhase: false)
            s.osc2 = OscUnitSettings(waveform: .triangle, coarseSemitones: -12, fineCents: 3, mixLevel: 0.28, pan: 0, phaseOffset: 0, stereoDetune: 0.02, invertPhase: false)
            s.osc3 = OscUnitSettings(waveform: .sine, coarseSemitones: -24, fineCents: 0, mixLevel: 0.35, pan: 0, phaseOffset: 0, stereoDetune: 0, invertPhase: false)
            s.filterCutoff = 0.42
            s.filterRes = 0.12
            s.envAttack = 0.005
            s.envDecay = 0.35
            s.envSustain = 0.75
            s.envRelease = 0.18
        case "Pluck Arp":
            s.osc1 = OscUnitSettings(waveform: .saw, coarseSemitones: 0, fineCents: -4, mixLevel: 1.0, pan: -0.25, phaseOffset: 0, stereoDetune: 0.10, invertPhase: false)
            s.osc2 = OscUnitSettings(waveform: .roundedSaw, coarseSemitones: 12, fineCents: 5, mixLevel: 0.38, pan: 0.25, phaseOffset: 0.1, stereoDetune: -0.08, invertPhase: false)
            s.osc3 = OscUnitSettings(waveform: .triangle, coarseSemitones: 0, fineCents: 0, mixLevel: 0.22, pan: 0, phaseOffset: 0, stereoDetune: 0, invertPhase: false)
            s.filterCutoff = 0.64
            s.filterRes = 0.32
            s.envAttack = 0.003
            s.envDecay = 0.14
            s.envSustain = 0.12
            s.envRelease = 0.16
        case "Acid Square":
            s.osc1 = OscUnitSettings(waveform: .square, coarseSemitones: -12, fineCents: 0, mixLevel: 1.0, pan: 0, phaseOffset: 0, stereoDetune: 0.04, invertPhase: false)
            s.osc2 = OscUnitSettings(waveform: .saw, coarseSemitones: -12, fineCents: 8, mixLevel: 0.55, pan: 0, phaseOffset: 0.3, stereoDetune: -0.04, invertPhase: false)
            s.osc3 = OscUnitSettings(waveform: .noise, coarseSemitones: 0, fineCents: 0, mixLevel: 0.08, pan: 0, phaseOffset: 0, stereoDetune: 0, invertPhase: false)
            s.filterCutoff = 0.48
            s.filterRes = 0.74
            s.envAttack = 0.002
            s.envDecay = 0.18
            s.envSustain = 0.28
            s.envRelease = 0.10
        case "Warm Pad":
            s.osc1 = OscUnitSettings(waveform: .roundedSaw, coarseSemitones: 0, fineCents: -7, mixLevel: 1.0, pan: -0.35, phaseOffset: 0, stereoDetune: 0.14, invertPhase: false)
            s.osc2 = OscUnitSettings(waveform: .triangle, coarseSemitones: 7, fineCents: 7, mixLevel: 0.48, pan: 0.35, phaseOffset: 0.5, stereoDetune: -0.14, invertPhase: false)
            s.osc3 = OscUnitSettings(waveform: .sine, coarseSemitones: -12, fineCents: 0, mixLevel: 0.36, pan: 0, phaseOffset: 0, stereoDetune: 0, invertPhase: false)
            s.filterCutoff = 0.58
            s.filterRes = 0.16
            s.envAttack = 0.18
            s.envDecay = 0.40
            s.envSustain = 0.75
            s.envRelease = 0.45
        default: // Glass Lead
            break
        }
        return s
    }
}

struct OpenSynthSettings: Equatable {
    var wavetable1: Int32 = 0 // 0=AnalogGlass, 1=Formant, 2=FMBell, 3=SuperSaw
    var wavetable2: Int32 = 1
    var wtPos1: Float = 0.35
    var wtPos2: Float = 0.50
    var osc2Mix: Float = 0.45
    var osc2Semitones: Int32 = 0
    var fmAmount: Float = 0.16
    var unisonVoices: Int32 = 3
    var unisonDetune: Float = 0.24
    var subLevel: Float = 0.30
    var filterMode: Int32 = 0 // 0=LP, 1=HP, 2=BP, 3=Notch
    var filterCutoff: Float = 0.68
    var filterRes: Float = 0.28
    var envToFilter: Float = 0.38
    var lfoRateHz: Float = 2.4
    var lfoToCutoff: Float = 0.12
    var lfoToWtPos: Float = 0.18
    var drive: Float = 0.18
    var envAttack: Float = 0.012
    var envDecay: Float = 0.32
    var envSustain: Float = 0.58
    var envRelease: Float = 0.28

    static let wavetableNames = ["Analog Glass", "Formant", "FM Bell", "SuperSaw"]
    static let filterModeNames = ["LP", "HP", "BP", "Notch"]

    func toCParams() -> OROpenSynthParams {
        OROpenSynthParams(
            wavetable1: wavetable1, wavetable2: wavetable2, wt_pos1: wtPos1, wt_pos2: wtPos2,
            osc2_mix: osc2Mix, osc2_semitones: osc2Semitones, fm_amount: fmAmount,
            unison_voices: unisonVoices, unison_detune: unisonDetune, sub_level: subLevel,
            filter_mode: filterMode, filter_cutoff: filterCutoff, filter_res: filterRes,
            env_to_filter: envToFilter, lfo_rate_hz: lfoRateHz, lfo_to_cutoff: lfoToCutoff,
            lfo_to_wt_pos: lfoToWtPos, drive: drive, env_attack: envAttack, env_decay: envDecay,
            env_sustain: envSustain, env_release: envRelease
        )
    }

    static func preset(_ name: String) -> OpenSynthSettings {
        var s = OpenSynthSettings()
        switch name {
        case "Reese Bass":
            s.wavetable1 = 3; s.wavetable2 = 0; s.wtPos1 = 0.65; s.osc2Semitones = -12
            s.unisonVoices = 5; s.unisonDetune = 0.55; s.subLevel = 0.65
            s.filterCutoff = 0.34; s.filterRes = 0.38; s.lfoRateHz = 0.65; s.lfoToCutoff = 0.24; s.drive = 0.45
        case "Glass 808":
            s.wavetable1 = 0; s.wavetable2 = 2; s.wtPos1 = 0.12; s.fmAmount = 0.22
            s.unisonVoices = 1; s.subLevel = 0.85; s.filterCutoff = 0.36; s.drive = 0.55
            s.envAttack = 0.003; s.envDecay = 0.55; s.envSustain = 0.15; s.envRelease = 0.18
        case "Future Pluck":
            s.wavetable1 = 2; s.wavetable2 = 0; s.wtPos1 = 0.48; s.fmAmount = 0.32
            s.unisonVoices = 4; s.unisonDetune = 0.28; s.filterCutoff = 0.42; s.envToFilter = 0.72
            s.envAttack = 0.003; s.envDecay = 0.16; s.envSustain = 0.08; s.envRelease = 0.18
        case "Lush Pad":
            s.wavetable1 = 1; s.wavetable2 = 3; s.wtPos1 = 0.40; s.osc2Semitones = 7
            s.unisonVoices = 5; s.unisonDetune = 0.42; s.filterCutoff = 0.54; s.lfoRateHz = 0.4; s.lfoToWtPos = 0.45
            s.envAttack = 0.26; s.envDecay = 0.50; s.envSustain = 0.78; s.envRelease = 0.65
        case "Electric Keys":
            s.wavetable1 = 2; s.wavetable2 = 0; s.wtPos1 = 0.22; s.fmAmount = 0.44
            s.unisonVoices = 2; s.unisonDetune = 0.12; s.filterCutoff = 0.62; s.envDecay = 0.45; s.envSustain = 0.24
        default: // Hyper Lead
            s.wavetable1 = 3; s.wavetable2 = 1; s.wtPos1 = 0.72; s.fmAmount = 0.20
            s.unisonVoices = 5; s.unisonDetune = 0.38; s.filterCutoff = 0.78; s.drive = 0.30
        }
        return s
    }
}

struct DrumPadModel: Identifiable, Equatable {
    let index: Int // 0..15 (MIDI 36..51)
    var id: Int { index }
    var name: String
    var samplePath: String? = nil
    var volume: Float = 0.90
    var pan: Float = 0.0
    var pitchSemitones: Float = 0.0
    var cutGroup: Int = 0
}

struct SliceRegionModel: Identifiable, Equatable {
    let index: Int
    var id: Int { index }
    var startNorm: Float
    var endNorm: Float
    var pitchSemitones: Float = 0.0
}

struct ChannelModel: Identifiable {
    let id = UUID()
    var name: String
    var type: ChannelTypeOption
    var color: Color
    var muted: Bool = false
    var soloed: Bool = false
    var volume: Float = 0.85
    var pan: Float = 0.0
    var mixerTrack: Int = 1
    var stepLength: Int = 16 // 16, 32, or 64 (per-channel polyrhythm)
    var cutGroup: Int = 0    // 0 = off, 1..16
    var cutByGroup: Int = 0  // 0 = off, 1..16
    var swingMix: Float = 1.0

    var samplePath: String? = nil
    var sampleName: String = "No Sample"
    var samplePeaks: [Float] = []

    var samplerSettings = SamplerSettings()
    var threeOscSettings = ThreeOscSettings()
    var openSynthSettings = OpenSynthSettings()
    var drumPads: [DrumPadModel] = (0..<16).map { DrumPadModel(index: $0, name: "Pad \($0 + 1)") }
    var sliceRegions: [SliceRegionModel] = (0..<8).map { i in
        SliceRegionModel(index: i, startNorm: Float(i) / 8.0, endNorm: Float(i + 1) / 8.0)
    }
    var layerChildIndices: Set<Int> = []
    var layerSplitZones: Bool = false

    // Per-pattern 64-step matrix (keyed by PatternItem.id)
    var patternSteps: [Int: [StepData]] = [:]

    // Phase 3: Per-pattern Piano Roll notes (keyed by PatternItem.id)
    var patternNotes: [Int: [PianoNoteModel]] = [:]

    func readNotes(for patternID: Int) -> [PianoNoteModel] {
        patternNotes[patternID] ?? []
    }

    var hasPianoNotesInPattern: (Int) -> Bool {
        { patID in !(patternNotes[patID]?.isEmpty ?? true) }
    }

    mutating func steps(for patternID: Int) -> [StepData] {
        if let existing = patternSteps[patternID], existing.count == 64 {
            return existing
        }
        let fresh = Array(repeating: StepData(), count: 64)
        patternSteps[patternID] = fresh
        return fresh
    }

    func readSteps(for patternID: Int) -> [StepData] {
        if let existing = patternSteps[patternID], existing.count == 64 {
            return existing
        }
        return Array(repeating: StepData(), count: 64)
    }

    var cutItself: Bool {
        cutGroup > 0 && cutGroup == cutByGroup
    }
}

/// Bjorklund / Euclidean rhythm generator (Advanced Fill in FL Studio).
func generateEuclideanRhythm(pulses: Int, steps: Int, rotation: Int = 0) -> [Bool] {
    guard steps > 0 else { return [] }
    let k = min(max(pulses, 0), steps)
    if k == 0 { return Array(repeating: false, count: steps) }
    if k == steps { return Array(repeating: true, count: steps) }

    var pattern = [Bool](repeating: false, count: steps)
    for i in 0..<steps {
        let bucket = (i * k) % steps
        if bucket < k {
            // Classic even spacing formula
            let prev = ((i - 1 + steps) * k) / steps
            let curr = (i * k) / steps
            if i == 0 || curr != prev {
                pattern[i] = true
            }
        }
    }
    // Verify exact pulse count using Bresenham distribution
    var exact = [Bool](repeating: false, count: steps)
    var acc = 0
    for i in 0..<steps {
        acc += k
        if acc >= steps {
            acc -= steps
            exact[i] = true
        }
    }
    // Rotate so beat 1 starts on step 0 unless rotated
    let firstOn = exact.firstIndex(of: true) ?? 0
    let shift = ((firstOn - rotation) % steps + steps) % steps
    return (0..<steps).map { exact[($0 + shift) % steps] }
}

func midiNoteName(_ midi: UInt8) -> String {
    let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    let note = names[Int(midi) % 12]
    let octave = (Int(midi) / 12) - 1
    return "\(note)\(octave)"
}
