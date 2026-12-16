import SwiftUI
import OpenRoomDSP

enum MixerDockZone: Int, CaseIterable, Identifiable {
    case left = 0
    case center = 1
    case right = 2

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .left: return "Dock Left"
        case .center: return "Dock Center"
        case .right: return "Dock Right"
        }
    }
}

enum FXTypeOption: Int32, CaseIterable, Identifiable {
    case none = 0
    case parametricEQ = 1
    case compLimiter = 2
    case reverb = 3
    case delay = 4
    case waveShaper = 5
    case modulation = 6
    case grossBeat = 7

    var id: Int32 { rawValue }

    var title: String {
        switch self {
        case .none: return "Empty Slot"
        case .parametricEQ: return "Parametric EQ 2"
        case .compLimiter: return "Comp & Limiter"
        case .reverb: return "Reverb 2"
        case .delay: return "Delay 3"
        case .waveShaper: return "WaveShaper"
        case .modulation: return "Modulation FX"
        case .grossBeat: return "Gross Beat"
        }
    }

    var accentColor: Color {
        switch self {
        case .none: return OpenRoomTheme.textMuted
        case .parametricEQ: return OpenRoomTheme.cyan
        case .compLimiter: return OpenRoomTheme.amber
        case .reverb: return OpenRoomTheme.violet
        case .delay: return OpenRoomTheme.emerald
        case .waveShaper: return OpenRoomTheme.magenta
        case .modulation: return OpenRoomTheme.cyan
        case .grossBeat: return OpenRoomTheme.amber
        }
    }
}

enum BiquadTypeOption: Int32, CaseIterable, Identifiable {
    case peak = 0
    case lowShelf = 1
    case highShelf = 2
    case lowPass = 3
    case highPass = 4
    case bandPass = 5
    case notch = 6

    var id: Int32 { rawValue }
    var shortName: String {
        switch self {
        case .peak: return "Peak"
        case .lowShelf: return "LoSh"
        case .highShelf: return "HiSh"
        case .lowPass: return "LP"
        case .highPass: return "HP"
        case .bandPass: return "BP"
        case .notch: return "Notch"
        }
    }
}

struct EQBandModel: Equatable {
    var type: BiquadTypeOption
    var freqHz: Float
    var gainDb: Float
    var q: Float
    var enabled: Bool = true

    static func defaultSevenBands() -> [EQBandModel] {
        [
            EQBandModel(type: .lowShelf, freqHz: 55, gainDb: 0, q: 0.75),
            EQBandModel(type: .peak, freqHz: 140, gainDb: 0, q: 1.1),
            EQBandModel(type: .peak, freqHz: 400, gainDb: 0, q: 1.2),
            EQBandModel(type: .peak, freqHz: 1100, gainDb: 0, q: 1.1),
            EQBandModel(type: .peak, freqHz: 2800, gainDb: 0, q: 1.2),
            EQBandModel(type: .peak, freqHz: 6200, gainDb: 0, q: 1.0),
            EQBandModel(type: .highShelf, freqHz: 11500, gainDb: 0, q: 0.75)
        ]
    }
}

struct FXSlotModel: Identifiable, Equatable {
    let id = UUID()
    var type: FXTypeOption = .none
    var bypass: Bool = false
    var wetDry: Float = 1.0

    // 1. Parametric EQ 2
    var eqBands: [EQBandModel] = EQBandModel.defaultSevenBands()

    // 2. Compressor & Limiter
    var compThresholdDb: Float = -6.0
    var compRatio: Float = 4.0
    var compAttackMs: Float = 8.0
    var compReleaseMs: Float = 110.0
    var compMakeupDb: Float = 0.0
    var compMode: Int32 = 0 // 0=Limiter, 1=Compressor, 2=SoftClip
    var compUseSidechain: Bool = false

    // 3. Reverb 2
    var revRoomSize: Float = 0.72
    var revDampening: Float = 0.35
    var revPreDelayMs: Float = 14.0
    var revWidth: Float = 0.85
    var revHighCut: Float = 0.78

    // 4. Delay 3
    var dlyBeats: Float = 0.75 // 1/8D
    var dlyFeedback: Float = 0.38
    var dlyFilterCutoff: Float = 0.65
    var dlyDrive: Float = 0.14
    var dlyWowDepth: Float = 0.08
    var dlyPingPong: Bool = true

    // 5. WaveShaper
    var wsMode: Int32 = 0 // 0=SoftClip, 1=Overdrive, 2=Tube, 3=Bitcrush, 4=Foldback
    var wsDrive: Float = 0.35
    var wsCrushBits: Float = 12.0
    var wsOutputGain: Float = 0.85

    // 6. Modulation FX (Chorus / Flanger / Phaser)
    var modMode: Int32 = 0
    var modRateHz: Float = 0.85
    var modDepth: Float = 0.55
    var modFeedback: Float = 0.35
    var modStereoSpread: Float = 0.70

    // 7. Gross Beat (Time / Volume Modulator)
    var gbTimePreset: Int32 = 1 // Default Half-Time
    var gbVolumePreset: Int32 = 1 // Default Sidechain Pump
    var gbTimeMix: Float = 1.0
    var gbVolMix: Float = 1.0

    func toCParams() -> ORFXParams {
        var p = ORFXParams()
        p.type = ORFXType(rawValue: UInt32(type.rawValue))
        p.bypass = bypass
        p.wet_dry = wetDry

        withUnsafeMutableBytes(of: &p.eq_bands) { raw in
            let buf = raw.bindMemory(to: OREQBandDesc.self)
            for i in 0..<7 {
                let b = i < eqBands.count ? eqBands[i] : EQBandModel(type: .peak, freqHz: 1000, gainDb: 0, q: 1)
                buf[i] = OREQBandDesc(type: b.type.rawValue, freq_hz: b.freqHz, gain_db: b.gainDb, q: b.q, enabled: b.enabled)
            }
        }

        p.comp_threshold_db = compThresholdDb
        p.comp_ratio = compRatio
        p.comp_attack_ms = compAttackMs
        p.comp_release_ms = compReleaseMs
        p.comp_makeup_db = compMakeupDb
        p.comp_mode = compMode
        p.comp_use_sidechain = compUseSidechain

        p.rev_room_size = revRoomSize
        p.rev_dampening = revDampening
        p.rev_pre_delay_ms = revPreDelayMs
        p.rev_width = revWidth
        p.rev_high_cut = revHighCut

        p.dly_beats = dlyBeats
        p.dly_feedback = dlyFeedback
        p.dly_filter_cutoff = dlyFilterCutoff
        p.dly_drive = dlyDrive
        p.dly_wow_depth = dlyWowDepth
        p.dly_ping_pong = dlyPingPong

        p.ws_mode = wsMode
        p.ws_drive = wsDrive
        p.ws_crush_bits = wsCrushBits
        p.ws_output_gain = wsOutputGain

        p.mod_mode = modMode
        p.mod_rate_hz = modRateHz
        p.mod_depth = modDepth
        p.mod_feedback = modFeedback
        p.mod_stereo_spread = modStereoSpread

        p.gb_time_preset = gbTimePreset
        p.gb_volume_preset = gbVolumePreset
        p.gb_time_mix = gbTimeMix
        p.gb_vol_mix = gbVolMix
        return p
    }
}

struct MixerSendModel: Equatable {
    var destTrack: Int = -1 // -1 unused, 0..125
    var amount: Float = 0.5
    var isSidechain: Bool = false
}

struct MixerTrackModel: Identifiable {
    let index: Int // 0 = Master, 1..125 = Inserts
    var id: Int { index }
    var name: String
    var color: Color
    var dockZone: MixerDockZone
    var volume: Float = 0.85
    var pan: Float = 0.0
    var stereoSep: Float = 0.0 // -1 (Mono) .. +1 (Wide)
    var polarityInvert: Bool = false
    var swapLR: Bool = false
    var muted: Bool = false
    var soloed: Bool = false
    var routeToMaster: Bool = true
    var eqLowDb: Float = 0.0
    var eqMidDb: Float = 0.0
    var eqHighDb: Float = 0.0
    var pdcDelaySamples: Int = 0

    var sends: [MixerSendModel] = Array(repeating: MixerSendModel(), count: 4)
    var fxSlots: [FXSlotModel] = (0..<10).map { _ in FXSlotModel() }

    func toCParams() -> ORMixerTrackParams {
        ORMixerTrackParams(
            volume: volume,
            pan: pan,
            stereo_sep: stereoSep,
            polarity_invert: polarityInvert,
            swap_lr: swapLR,
            muted: muted,
            soloed: soloed,
            route_to_master: index == 0 ? false : routeToMaster,
            eq_low_db: eqLowDb,
            eq_mid_db: eqMidDb,
            eq_high_db: eqHighDb,
            pdc_delay_samples: Int32(pdcDelaySamples)
        )
    }
}

struct OpenFXEditorRef: Equatable {
    let trackIndex: Int
    let slotIndex: Int
}
