import Foundation
import Combine
import SwiftUI
import AppKit
import OpenRoomDSP
import Darwin

struct BrowserFileItem: Identifiable, Hashable {
    let id: String
    let name: String
    let url: URL
    let folderName: String
}

@MainActor
final class AudioEngineBridge: ObservableObject {
    // Transport & settings state
    @Published var isPlaying: Bool = false
    @Published var isEngineRunning: Bool = false
    @Published var isRecording: Bool = false
    @Published var transportMode: TransportMode = .pattern
    @Published var bpm: Double = 130.0
    @Published var timeSignature: TimeSignaturePreset = .fourFour
    @Published var metronomeEnabled: Bool = false
    @Published var metronomeSound: MetronomeSoundOption = .tick
    @Published var metronomeVolume: Float = 0.72
    @Published var countdownEnabled: Bool = false
    @Published var loopEnabled: Bool = true
    @Published var globalSwing: Float = 0.14
    @Published var masterVolume: Float = 0.85
    @Published var masterPitch: Float = 0.0
    @Published var typingKeyboardEnabled: Bool = true
    @Published var keyboardOctaveOffset: Int = 0

    // Live telemetry (updated at 60Hz from lock-free C++ atomics)
    @Published var bar: Int = 1
    @Published var beat: Int = 1
    @Published var step: Int = 1
    @Published var ppqPosition: Double = 0.0
    @Published var samplePosition: UInt64 = 0
    @Published var countdownBeatsLeft: Int = 0
    @Published var peakL: Float = 0.0
    @Published var peakR: Float = 0.0
    @Published var peakHoldL: Float = 0.0
    @Published var peakHoldR: Float = 0.0
    @Published var cpuLoadPercent: Float = 0.0
    @Published var activeVoices: Int = 0
    @Published var sampleRate: Double = 48000.0
    @Published var bufferFrames: UInt32 = 256
    @Published var latencyMs: Float = 5.33
    @Published var memoryMB: Double = 0.0
    @Published var scopeSamples: [Float] = Array(repeating: 0.0, count: 256)

    // Phase 2: Channel Rack, Step Sequencer & Graph Editor
    @Published var channels: [ChannelModel] = []
    @Published var selectedChannelID: UUID? = nil
    @Published var openInstrumentChannelID: UUID? = nil
    @Published var showGraphEditor: Bool = false
    @Published var graphEditorMode: GraphEditorMode = .velocity
    @Published var rackVisibleSteps: Int = 16 // 16, 32, or 64

    // Phase 3: Piano Roll State
    @Published var pianoRollTool: PianoRollTool = .draw
    @Published var pianoRollSnap: SnapResolution = .step
    @Published var pianoRollScaleRoot: Int = 0 // 0 = C
    @Published var pianoRollScale: MusicalScale = .naturalMinor
    @Published var pianoRollSnapToScale: Bool = false
    @Published var pianoRollShowGhosts: Bool = true
    @Published var pianoRollSlideMode: Bool = false
    @Published var pianoRollPortaMode: Bool = false
    @Published var pianoRollChordStamp: ChordStampType = .minor
    @Published var pianoRollColorGroup: UInt8 = 0
    @Published var pianoRollEventLane: NoteEventLane = .velocity
    @Published var selectedNoteIDs: Set<UUID> = []
    @Published var editingNoteID: UUID? = nil
    private var pianoUndoStack: [[Int: [PianoNoteModel]]] = []
    private var pianoRedoStack: [[Int: [PianoNoteModel]]] = []

    // Phase 4: Playlist Arrangement State (200+ track capable)
    @Published var playlistTracks: [PlaylistTrackModel] = []
    @Published var playlistClips: [PlaylistClipModel] = []
    @Published var timeMarkers: [TimeMarkerModel] = []
    @Published var playlistTool: PlaylistTool = .draw
    @Published var playlistSnap: SnapResolution = .beat
    @Published var showPlaylistPicker: Bool = true
    @Published var pickerCategory: PickerCategory = .all
    @Published var activeBrushClipKind: PlaylistClipKind = .pattern(patternID: 1)
    @Published var selectedPlaylistClipIDs: Set<UUID> = []
    @Published var editingPlaylistClipID: UUID? = nil

    // Phase 5: 126-Track Mixer (Master + 125 Inserts), Sends/Sidechain & Built-In FX
    @Published var mixerTracks: [MixerTrackModel] = []
    @Published var selectedMixerTrackIndex: Int = 0
    @Published var openFXEditor: OpenFXEditorRef? = nil
    @Published var mixerPeaksL: [Float] = Array(repeating: 0, count: 126)
    @Published var mixerPeaksR: [Float] = Array(repeating: 0, count: 126)
    @Published var spectrum16: [Float] = Array(repeating: 0, count: 16)
    @Published var fxGainReductionHistory: [Float] = Array(repeating: 0, count: 64)
    private var tmpPeaksL = [Float](repeating: 0, count: 126)
    private var tmpPeaksR = [Float](repeating: 0, count: 126)
    private var tmpSpec16 = [Float](repeating: 0, count: 16)

    // Phase 6: Edison Audio Recorder/Editor & Studio Analyzers (Wave Candy + Chromatic Tuner)
    @Published var showEdison: Bool = false
    @Published var edisonRecording: Bool = false
    @Published var edisonLeft: [Float] = []
    @Published var edisonRight: [Float] = []
    @Published var edisonPeaks: [Float] = []
    @Published var edisonSelStart: Double = 0.0
    @Published var edisonSelEnd: Double = 1.0

    @Published var showAnalyzers: Bool = false
    @Published var stereoScopeL: [Float] = Array(repeating: 0, count: 256)
    @Published var stereoScopeR: [Float] = Array(repeating: 0, count: 256)
    @Published var phaseCorrelation: Float = 1.0
    @Published var lufsMomentary: Float = -60.0
    @Published var tunerNoteName: String = "---"
    @Published var tunerCents: Float = 0.0
    @Published var tunerFreqHz: Float = 0.0
    private var tmpStereoL = [Float](repeating: 0, count: 512)
    private var tmpStereoR = [Float](repeating: 0, count: 512)
    private var tmpEdisonL = [Float](repeating: 0, count: 8192)
    private var tmpEdisonR = [Float](repeating: 0, count: 8192)

    // Phase 7: AU/VST3 Hosting, CoreMIDI + MIDI Learn, .orp Save/Load, Offline Audio Export
    @Published var showExportAudio: Bool = false
    @Published var showPluginManager: Bool = false
    @Published var showMIDISettings: Bool = false
    @Published var currentProjectURL: URL? = nil
    @Published var projectStatusMessage: String = "Untitled.orp"
    let pluginHost = PluginHostManager()
    let midiManager = CoreMIDIManager()
    private var autoBackupTimer: Timer?

    // Phase 2: Browser, Custom Folders, Favorites & Audition
    @Published var factoryFilesByFolder: [(folder: String, files: [BrowserFileItem])] = []
    @Published var customFolders: [URL] = []
    @Published var customFilesByFolder: [(folder: String, files: [BrowserFileItem])] = []
    @Published var favoriteSamplePaths: Set<String> = []
    @Published var auditionFileName: String? = nil
    @Published var auditionFilePath: String? = nil
    @Published var auditionPeaks: [Float] = []
    @Published var auditionPlaying: Bool = false
    @Published var auditionProgress: Float = 0.0

    // Workspace & Pattern state
    @Published var patterns: [PatternItem] = [
        PatternItem(id: 1, name: "Pattern 1 — Main Beat", color: OpenRoomTheme.amber),
        PatternItem(id: 2, name: "Pattern 2 — Lead & 808", color: OpenRoomTheme.cyan),
        PatternItem(id: 3, name: "Pattern 3 — Hi-Hat Roll", color: OpenRoomTheme.violet)
    ]
    @Published var selectedPatternID: Int = 1
    @Published var showBrowser: Bool = true
    @Published var showPluginPicker: Bool = false
    @Published var layoutMode: WorkspaceLayoutMode = .studioGrid
    @Published var visibleWindows: Set<StudioWindowID> = [.playlist, .channelRack, .pianoRoll, .mixer]
    @Published var activeWindow: StudioWindowID = .channelRack
    @Published var activeMidiNotes: Set<UInt8> = []

    private var engine: OpaquePointer?
    private var pollTimer: Timer?
    private var tapTimestamps: [Date] = []
    private var peakHoldTimerL: Int = 0
    private var peakHoldTimerR: Int = 0
    private var frameCounter: Int = 0
    private var tempScopeBuf = [Float](repeating: 0, count: 512)

    init() {
        engine = or_engine_create(48000.0, 256)
        syncGlobalParametersToEngine()
        setupFactoryPackAndStarterRack()
        setupMIDIBindings()
        if let engine {
            isEngineRunning = or_engine_start(engine)
        }
        memoryMB = Self.currentResidentMemoryMB()
        startTelemetryTimer()
        startAutoBackupTimer()
    }

    deinit {
        pollTimer?.invalidate()
        autoBackupTimer?.invalidate()
        if let engine {
            or_engine_stop(engine)
            or_engine_destroy(engine)
        }
    }

    private func setupFactoryPackAndStarterRack() {
        let starter = FactoryPackGenerator.ensureFactoryPacks()
        rescanBrowserFiles()

        // Create 6 studio starter channels: Kick, Clap, Closed Hat (Cut 2/2), Open Hat (Cut 2/2), 808 Sub (Cut 1/1), 3xOsc Lead
        var kick = ChannelModel(name: "OR Punch Kick", type: .sampler, color: OpenRoomTheme.amber, volume: 0.92, pan: 0.0, mixerTrack: 1)
        kick.samplePath = starter.kick.path
        kick.sampleName = starter.kick.lastPathComponent
        setPresetSteps(&kick, patternID: 1, activeIndices: [0, 4, 8, 12], velocity: 0.95)
        setPresetSteps(&kick, patternID: 2, activeIndices: [0, 3, 8, 10], velocity: 0.92)

        var clap = ChannelModel(name: "Glass Clap", type: .sampler, color: OpenRoomTheme.magenta, volume: 0.80, pan: 0.0, mixerTrack: 2)
        clap.samplePath = starter.clap.path
        clap.sampleName = starter.clap.lastPathComponent
        setPresetSteps(&clap, patternID: 1, activeIndices: [4, 12], velocity: 0.88)
        setPresetSteps(&clap, patternID: 2, activeIndices: [4, 12], velocity: 0.85)

        var closedHat = ChannelModel(name: "Closed Hat", type: .sampler, color: OpenRoomTheme.cyan, volume: 0.68, pan: -0.14, mixerTrack: 3, cutGroup: 2, cutByGroup: 2)
        closedHat.samplePath = starter.closedHat.path
        closedHat.sampleName = starter.closedHat.lastPathComponent
        setPresetSteps(&closedHat, patternID: 1, activeIndices: [0, 2, 4, 6, 8, 10, 12, 14, 15], velocity: 0.72)
        setPresetSteps(&closedHat, patternID: 3, activeIndices: Array(0..<16), velocity: 0.68)

        var openHat = ChannelModel(name: "Open Hat", type: .sampler, color: OpenRoomTheme.cyan.opacity(0.85), volume: 0.62, pan: 0.16, mixerTrack: 3, cutGroup: 2, cutByGroup: 2)
        openHat.samplePath = starter.openHat.path
        openHat.sampleName = starter.openHat.lastPathComponent
        setPresetSteps(&openHat, patternID: 1, activeIndices: [6, 14], velocity: 0.64)

        var sub808 = ChannelModel(name: "808 Sub Bass", type: .sampler, color: OpenRoomTheme.violet, volume: 0.86, pan: 0.0, mixerTrack: 4, cutGroup: 1, cutByGroup: 1)
        sub808.samplePath = starter.sub808.path
        sub808.sampleName = starter.sub808.lastPathComponent
        sub808.samplerSettings.envEnabled = true
        sub808.samplerSettings.envAttack = 0.004
        sub808.samplerSettings.envHold = 0.25
        sub808.samplerSettings.envDecay = 0.45
        sub808.samplerSettings.envSustain = 0.65
        sub808.samplerSettings.envRelease = 0.12
        var bassSteps = Array(repeating: StepData(), count: 64)
        for (idx, note) in [(0, UInt8(60)), (6, UInt8(63)), (10, UInt8(67)), (14, UInt8(65))] {
            bassSteps[idx].active = true
            bassSteps[idx].note = note
            bassSteps[idx].velocity = 0.90
        }
        sub808.patternSteps[1] = bassSteps
        sub808.patternSteps[2] = bassSteps
        // Phase 3 starter 808 Piano Roll line with an iconic FL Slide Note (C4 -> G4 glide!)
        sub808.patternNotes[1] = [
            PianoNoteModel(startBeat: 0.0, durationBeats: 1.5, midiNote: 60, velocity: 0.92, colorGroup: 0),
            PianoNoteModel(startBeat: 1.0, durationBeats: 0.45, midiNote: 67, velocity: 0.96, colorGroup: 0, isSlide: true),
            PianoNoteModel(startBeat: 1.5, durationBeats: 1.0, midiNote: 63, velocity: 0.88, colorGroup: 0),
            PianoNoteModel(startBeat: 2.5, durationBeats: 1.0, midiNote: 67, velocity: 0.90, colorGroup: 0),
            PianoNoteModel(startBeat: 3.5, durationBeats: 0.5, midiNote: 65, velocity: 0.84, colorGroup: 0)
        ]

        var synth = ChannelModel(name: "3xOsc Glass Lead", type: .threeOsc, color: OpenRoomTheme.emerald, volume: 0.66, pan: 0.0, mixerTrack: 5)
        synth.threeOscSettings = ThreeOscSettings.preset("Pluck Arp")
        var leadSteps = Array(repeating: StepData(), count: 64)
        for (idx, note) in [(0, UInt8(60)), (3, UInt8(63)), (6, UInt8(67)), (8, UInt8(70)), (11, UInt8(67)), (14, UInt8(63))] {
            leadSteps[idx].active = true
            leadSteps[idx].note = note
            leadSteps[idx].velocity = 0.78
        }
        synth.patternSteps[1] = leadSteps
        synth.patternSteps[2] = leadSteps
        // Phase 3 starter 3xOsc C Minor melodic chord + lead motif (with Ghost Channel visibility of 808!)
        synth.patternNotes[1] = [
            PianoNoteModel(startBeat: 0.0, durationBeats: 0.75, midiNote: 60, velocity: 0.82, colorGroup: 0),
            PianoNoteModel(startBeat: 0.0, durationBeats: 0.75, midiNote: 63, velocity: 0.74, colorGroup: 0),
            PianoNoteModel(startBeat: 0.0, durationBeats: 0.75, midiNote: 67, velocity: 0.78, colorGroup: 0),
            PianoNoteModel(startBeat: 0.75, durationBeats: 0.75, midiNote: 70, velocity: 0.86, colorGroup: 1),
            PianoNoteModel(startBeat: 1.5, durationBeats: 0.5, midiNote: 72, velocity: 0.92, colorGroup: 1),
            PianoNoteModel(startBeat: 2.0, durationBeats: 1.0, midiNote: 67, velocity: 0.80, colorGroup: 0),
            PianoNoteModel(startBeat: 2.0, durationBeats: 1.0, midiNote: 70, velocity: 0.75, colorGroup: 0),
            PianoNoteModel(startBeat: 3.0, durationBeats: 0.5, midiNote: 65, velocity: 0.84, colorGroup: 1),
            PianoNoteModel(startBeat: 3.5, durationBeats: 0.5, midiNote: 63, velocity: 0.78, colorGroup: 1)
        ]

        channels = [kick, clap, closedHat, openHat, sub808, synth]
        selectedChannelID = synth.id
        setupStarterMixer()
        syncAllChannelsToEngine()
        setupStarterPlaylistArrangement(starter: starter)
    }

    private func setupStarterMixer() {
        let namedInserts: [Int: (String, Color, MixerDockZone)] = [
            0: ("Master", OpenRoomTheme.amber, .left),
            1: ("Kick", OpenRoomTheme.amber, .center),
            2: ("Clap", OpenRoomTheme.magenta, .center),
            3: ("Hi-Hats", OpenRoomTheme.cyan, .center),
            4: ("808 Sub", OpenRoomTheme.violet, .center),
            5: ("3xOsc Lead", OpenRoomTheme.emerald, .center),
            6: ("Synth Bus", OpenRoomTheme.cyan, .center),
            7: ("Vocal", OpenRoomTheme.magenta, .center),
            8: ("Drum Bus", OpenRoomTheme.amber, .center),
            124: ("Reverb Bus", OpenRoomTheme.violet, .right),
            125: ("Delay Bus", OpenRoomTheme.emerald, .right)
        ]

        mixerTracks = (0..<126).map { i in
            let meta = namedInserts[i]
            return MixerTrackModel(
                index: i,
                name: meta?.0 ?? "Insert \(i)",
                color: meta?.1 ?? OpenRoomTheme.textSecondary,
                dockZone: meta?.2 ?? .center,
                volume: 0.85,
                routeToMaster: i != 0
            )
        }

        // Starter Pro Mastering & Mixing FX Chains:
        // Master Slot 0: Parametric EQ 2 (subtle air & sub polish)
        var masterEQ = FXSlotModel(type: .parametricEQ, bypass: false, wetDry: 1.0)
        masterEQ.eqBands[0].gainDb = 1.2
        masterEQ.eqBands[6].gainDb = 1.5
        mixerTracks[0].fxSlots[0] = masterEQ

        // Master Slot 1: Clean Mastering Limiter (-1.0 dB ceiling)
        var masterLim = FXSlotModel(type: .compLimiter, bypass: false, wetDry: 1.0)
        masterLim.compMode = 0 // Limiter
        masterLim.compThresholdDb = -1.0
        masterLim.compReleaseMs = 90.0
        mixerTracks[0].fxSlots[1] = masterLim

        // Insert 1 (Kick) -> Sidechain tap to Insert 4 (808 Sub)!
        mixerTracks[1].sends[0] = MixerSendModel(destTrack: 4, amount: 1.0, isSidechain: true)

        // Insert 4 (808 Sub): Tube WaveShaper + Kick-triggered Sidechain Compressor!
        var bassShape = FXSlotModel(type: .waveShaper, bypass: false, wetDry: 0.35)
        bassShape.wsMode = 2 // Tube warmth
        bassShape.wsDrive = 0.32
        mixerTracks[4].fxSlots[0] = bassShape

        var bassSC = FXSlotModel(type: .compLimiter, bypass: false, wetDry: 1.0)
        bassSC.compMode = 1 // Compressor
        bassSC.compThresholdDb = -16.0
        bassSC.compRatio = 6.0
        bassSC.compAttackMs = 4.0
        bassSC.compReleaseMs = 115.0
        bassSC.compUseSidechain = true
        mixerTracks[4].fxSlots[1] = bassSC

        // Insert 5 (3xOsc Lead): Subtle Delay 3 (1/8D Ping-Pong) + Send to Reverb Bus (124)
        var leadDelay = FXSlotModel(type: .delay, bypass: false, wetDry: 0.24)
        leadDelay.dlyBeats = 0.75
        leadDelay.dlyFeedback = 0.36
        leadDelay.dlyPingPong = true
        mixerTracks[5].fxSlots[0] = leadDelay
        mixerTracks[5].sends[0] = MixerSendModel(destTrack: 124, amount: 0.30, isSidechain: false)

        // Right-Docked FX Send Buses (124 Reverb Bus, 125 Delay Bus)
        mixerTracks[124].fxSlots[0] = FXSlotModel(type: .reverb, bypass: false, wetDry: 1.0)
        mixerTracks[125].fxSlots[0] = FXSlotModel(type: .delay, bypass: false, wetDry: 1.0)

        syncAllMixerToEngine()
    }

    func syncAllMixerToEngine() {
        guard let engine else { return }
        for i in 0..<mixerTracks.count {
            or_engine_set_mixer_track(engine, Int32(i), mixerTracks[i].toCParams())
            for s in 0..<4 {
                let send = mixerTracks[i].sends[s]
                or_engine_set_mixer_send(engine, Int32(i), Int32(s), Int32(send.destTrack), send.amount, send.isSidechain)
            }
            for f in 0..<10 {
                let slot = mixerTracks[i].fxSlots[f]
                if slot.type != .none {
                    or_engine_set_mixer_fx_slot(engine, Int32(i), Int32(f), slot.toCParams())
                }
            }
        }
    }

    private func setupStarterPlaylistArrangement(starter: FactoryPackGenerator.StarterPaths) {
        let trackSpecs: [(String, Color, PlaylistTrackMode)] = [
            ("Drums", OpenRoomTheme.amber, .instrument),
            ("Synth Lead", OpenRoomTheme.cyan, .instrument),
            ("808 Sub", OpenRoomTheme.violet, .instrument),
            ("Audio FX", OpenRoomTheme.magenta, .audio),
            ("Automation", OpenRoomTheme.emerald, .free),
            ("Track 6", OpenRoomTheme.cyan, .free),
            ("Track 7", OpenRoomTheme.amber, .free),
            ("Track 8", OpenRoomTheme.violet, .free)
        ]
        playlistTracks = trackSpecs.enumerated().map { idx, spec in
            PlaylistTrackModel(index: idx, name: spec.0, color: spec.1, mode: spec.2)
        }

        timeMarkers = [
            TimeMarkerModel(beat: 0.0, name: "Intro", color: OpenRoomTheme.cyan),
            TimeMarkerModel(beat: 8.0, name: "Drop", color: OpenRoomTheme.amber),
            TimeMarkerModel(beat: 24.0, name: "Bridge", color: OpenRoomTheme.violet)
        ]

        playlistClips = [
            PlaylistClipModel(trackIndex: 0, startBeat: 0.0, durationBeats: 4.0, title: "Pattern 1 — Main Beat", color: OpenRoomTheme.amber, kind: .pattern(patternID: 1)),
            PlaylistClipModel(trackIndex: 0, startBeat: 4.0, durationBeats: 4.0, title: "Pattern 1 — Main Beat", color: OpenRoomTheme.amber, kind: .pattern(patternID: 1)),
            PlaylistClipModel(trackIndex: 0, startBeat: 8.0, durationBeats: 8.0, title: "Pattern 1 — Main Beat", color: OpenRoomTheme.amber, kind: .pattern(patternID: 1)),
            PlaylistClipModel(trackIndex: 0, startBeat: 16.0, durationBeats: 8.0, title: "Pattern 2 — Lead & 808", color: OpenRoomTheme.cyan, kind: .pattern(patternID: 2)),
            PlaylistClipModel(trackIndex: 1, startBeat: 8.0, durationBeats: 8.0, title: "Pattern 2 — Lead & 808", color: OpenRoomTheme.cyan, kind: .pattern(patternID: 2)),
            PlaylistClipModel(trackIndex: 2, startBeat: 4.0, durationBeats: 4.0, title: "Pattern 3 — Hi-Hat Roll", color: OpenRoomTheme.violet, kind: .pattern(patternID: 3)),
            PlaylistClipModel(trackIndex: 2, startBeat: 24.0, durationBeats: 8.0, title: "Pattern 1 — Main Beat", color: OpenRoomTheme.violet, kind: .pattern(patternID: 1)),
            PlaylistClipModel(
                trackIndex: 3, startBeat: 6.0, durationBeats: 2.0,
                title: "OR_Open_Hat.wav (Riser)", color: OpenRoomTheme.magenta,
                kind: .audio(filePath: starter.openHat.path),
                fadeInBeats: 1.2, fadeOutBeats: 0.2, gain: 0.78, playbackRate: 0.65, reverse: true
            ),
            PlaylistClipModel(
                trackIndex: 4, startBeat: 0.0, durationBeats: 32.0,
                title: "Master Filter Cutoff (Auto)", color: OpenRoomTheme.emerald,
                kind: .automation(target: .channelFilter),
                autoMinRange: 0.25, autoMaxRange: 1.0,
                autoPoints: [
                    AutomationPointModel(beatOffset: 0.0, value: 0.30, tension: -0.2, curveMode: .singleCurve),
                    AutomationPointModel(beatOffset: 8.0, value: 1.0, tension: 0.0, curveMode: .doubleCurve),
                    AutomationPointModel(beatOffset: 24.0, value: 0.92, tension: 0.1, curveMode: .halfSine),
                    AutomationPointModel(beatOffset: 32.0, value: 0.45, tension: 0.0, curveMode: .singleCurve)
                ]
            )
        ]

        syncPlaylistToEngine()
    }

    private func setPresetSteps(_ ch: inout ChannelModel, patternID: Int, activeIndices: [Int], velocity: Float) {
        var arr = Array(repeating: StepData(), count: 64)
        for idx in activeIndices where idx < 64 {
            arr[idx].active = true
            arr[idx].velocity = velocity
        }
        ch.patternSteps[patternID] = arr
    }

    private func syncGlobalParametersToEngine() {
        guard let engine else { return }
        or_engine_set_bpm(engine, bpm)
        or_engine_set_time_signature(engine, timeSignature.numerator, timeSignature.denominator)
        or_engine_set_transport_mode(engine, ORTransportMode(rawValue: UInt32(transportMode.rawValue)))
        or_engine_set_loop_bars(engine, Int32(max(1, rackVisibleSteps / 16)))
        or_engine_set_swing(engine, globalSwing)
        or_engine_set_metronome_enabled(engine, metronomeEnabled)
        or_engine_set_metronome_sound(engine, ORMetronomeSound(rawValue: UInt32(metronomeSound.rawValue)))
        or_engine_set_metronome_volume(engine, metronomeVolume)
        or_engine_set_countdown_enabled(engine, countdownEnabled)
        or_engine_set_master_volume(engine, masterVolume)
        or_engine_set_master_pitch(engine, masterPitch)
    }

    func syncAllChannelsToEngine() {
        guard let engine else { return }
        or_engine_set_channel_count(engine, Int32(channels.count))

        for i in 0..<channels.count {
            syncChannelConfigToEngine(index: i)
            switch channels[i].type {
            case .sampler, .loopSlicer:
                if let path = channels[i].samplePath {
                    if or_engine_load_channel_sample(engine, Int32(i), path) {
                        var peaks = [Float](repeating: 0, count: 96)
                        let got = or_engine_get_channel_waveform(engine, Int32(i), &peaks, 96)
                        if got > 0 { channels[i].samplePeaks = peaks }
                    }
                }
                or_engine_set_sampler_params(engine, Int32(i), channels[i].samplerSettings.toCParams())
                if channels[i].type == .loopSlicer {
                    syncSlicerRegions(index: i)
                }
            case .threeOsc:
                or_engine_set_three_osc_params(engine, Int32(i), channels[i].threeOscSettings.toCParams())
            case .openSynth:
                or_engine_set_open_synth_params(engine, Int32(i), channels[i].openSynthSettings.toCParams())
            case .drumPadRack:
                for pad in channels[i].drumPads {
                    let path = pad.samplePath ?? ""
                    _ = path.withCString { cPath in
                        or_engine_load_drum_pad_sample(engine, Int32(i), Int32(pad.index), cPath, pad.volume, pad.pan, pad.pitchSemitones, Int32(pad.cutGroup))
                    }
                }
            case .layer:
                var mask: UInt32 = 0
                for childIdx in channels[i].layerChildIndices where childIdx >= 0 && childIdx < 32 {
                    mask |= (1 << UInt32(childIdx))
                }
                or_engine_set_layer_config(engine, Int32(i), mask, channels[i].layerSplitZones)
            }
            syncChannelStepsToEngine(index: i)
            syncChannelPianoNotesToEngine(index: i)
        }
        updatePatternLoopBars()
    }

    func syncSlicerRegions(index i: Int) {
        guard let engine, i >= 0 && i < channels.count else { return }
        let regs = channels[i].sliceRegions
        let starts = regs.map(\.startNorm)
        let ends = regs.map(\.endNorm)
        let pitches = regs.map(\.pitchSemitones)
        starts.withUnsafeBufferPointer { sPtr in
            ends.withUnsafeBufferPointer { ePtr in
                pitches.withUnsafeBufferPointer { pPtr in
                    or_engine_set_slicer_regions(engine, Int32(i), Int32(regs.count), sPtr.baseAddress, ePtr.baseAddress, pPtr.baseAddress)
                }
            }
        }
    }

    func syncChannelPianoNotesToEngine(index i: Int) {
        guard let engine, i >= 0, i < channels.count else { return }
        or_engine_clear_piano_notes(engine, Int32(i))
        let notes = channels[i].readNotes(for: selectedPatternID)
        for n in notes {
            or_engine_add_piano_note(engine, Int32(i), n.toCNote())
        }
        if !playlistClips.isEmpty {
            syncPlaylistToEngine()
        }
    }

    func syncChannelConfigToEngine(index i: Int) {
        guard let engine, i >= 0, i < channels.count else { return }
        let ch = channels[i]
        or_engine_set_channel_config(
            engine,
            Int32(i),
            ORChannelType(rawValue: UInt32(ch.type.rawValue)),
            ch.muted,
            ch.soloed,
            ch.volume,
            ch.pan,
            Int32(ch.mixerTrack),
            Int32(ch.stepLength),
            Int32(ch.cutGroup),
            Int32(ch.cutByGroup),
            ch.swingMix
        )
    }

    func syncChannelStepsToEngine(index i: Int) {
        guard let engine, i >= 0, i < channels.count else { return }
        let stepArr = channels[i].readSteps(for: selectedPatternID)
        for s in 0..<64 {
            or_engine_set_step(engine, Int32(i), Int32(s), stepArr[s].toCParams())
        }
    }

    private func updatePatternLoopBars() {
        guard let engine else { return }
        let maxSteps = channels.map(\.stepLength).max() ?? 16
        let maxNoteBeat = channels
            .flatMap { $0.readNotes(for: selectedPatternID) }
            .map(\.endBeat)
            .max() ?? 4.0
        let barsFromSteps = max(1, (max(maxSteps, rackVisibleSteps) + 15) / 16)
        let barsFromNotes = max(1, Int(ceil(maxNoteBeat / 4.0)))
        or_engine_set_loop_bars(engine, Int32(max(barsFromSteps, barsFromNotes)))
    }

    // MARK: - Telemetry Polling (60 Hz)

    private func startTelemetryTimer() {
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollTelemetry()
            }
        }
        if let pollTimer {
            RunLoop.main.add(pollTimer, forMode: .common)
        }
    }

    private func pollTelemetry() {
        guard let engine else { return }
        let t = or_engine_get_telemetry(engine)

        isPlaying = t.is_playing
        isEngineRunning = t.is_running
        bar = Int(t.bar)
        beat = Int(t.beat)
        step = Int(t.step)
        ppqPosition = t.ppq_position
        samplePosition = t.sample_position
        countdownBeatsLeft = Int(t.countdown_beats_left)
        peakL = t.peak_l
        peakR = t.peak_r
        cpuLoadPercent = t.cpu_load_percent
        activeVoices = Int(t.active_voices)
        sampleRate = t.sample_rate
        bufferFrames = t.buffer_frames
        latencyMs = t.latency_ms
        auditionPlaying = t.audition_playing
        auditionProgress = t.audition_progress

        if peakL >= peakHoldL {
            peakHoldL = peakL
            peakHoldTimerL = 36
        } else if peakHoldTimerL > 0 {
            peakHoldTimerL -= 1
        } else {
            peakHoldL *= 0.94
        }

        if peakR >= peakHoldR {
            peakHoldR = peakR
            peakHoldTimerR = 36
        } else if peakHoldTimerR > 0 {
            peakHoldTimerR -= 1
        } else {
            peakHoldR *= 0.94
        }

        let readCount = Int(or_engine_read_scope(engine, &tempScopeBuf, UInt32(tempScopeBuf.count)))
        if readCount > 0 {
            let targetCount = scopeSamples.count
            if readCount >= targetCount {
                scopeSamples = Array(tempScopeBuf[(readCount - targetCount)..<readCount])
            } else {
                scopeSamples.removeFirst(readCount)
                scopeSamples.append(contentsOf: tempScopeBuf[0..<readCount])
            }
        } else if !isPlaying && activeVoices == 0 {
            for i in 0..<scopeSamples.count {
                scopeSamples[i] *= 0.85
            }
        }

        frameCounter += 1
        if frameCounter % 30 == 0 {
            memoryMB = Self.currentResidentMemoryMB()
        }

        // Phase 5: Poll live 126-track Mixer peaks, 16-band spectrum & active Compressor GR
        or_engine_get_mixer_peaks(engine, &tmpPeaksL, &tmpPeaksR, 126)
        mixerPeaksL = tmpPeaksL
        mixerPeaksR = tmpPeaksR

        or_engine_get_spectrum_16(engine, &tmpSpec16)
        spectrum16 = tmpSpec16

        if let openFX = openFXEditor {
            let gr = or_engine_get_fx_gain_reduction_db(engine, Int32(openFX.trackIndex), Int32(openFX.slotIndex))
            fxGainReductionHistory.removeFirst()
            fxGainReductionHistory.append(gr)
        }

        // Phase 6: Poll Stereo Scope (Vectorscope, Phase Correlation, LUFS, Chromatic Tuner)
        let stCount = Int(or_engine_read_stereo_scope(engine, &tmpStereoL, &tmpStereoR, 512))
        if stCount > 0 {
            let target = stereoScopeL.count
            if stCount >= target {
                stereoScopeL = Array(tmpStereoL[(stCount - target)..<stCount])
                stereoScopeR = Array(tmpStereoR[(stCount - target)..<stCount])
            } else {
                stereoScopeL.removeFirst(stCount)
                stereoScopeR.removeFirst(stCount)
                stereoScopeL.append(contentsOf: tmpStereoL[0..<stCount])
                stereoScopeR.append(contentsOf: tmpStereoR[0..<stCount])
            }
            if showAnalyzers {
                computeLiveAnalyzerMetrics()
            }
        }

        // Phase 6: Drain Edison live recording buffer
        if edisonRecording {
            let drained = Int(or_engine_edison_drain(engine, &tmpEdisonL, &tmpEdisonR, 8192))
            if drained > 0 && edisonLeft.count < 48000 * 30 {
                edisonLeft.append(contentsOf: tmpEdisonL[0..<drained])
                edisonRight.append(contentsOf: tmpEdisonR[0..<drained])
                if frameCounter % 4 == 0 {
                    recomputeEdisonPeaks()
                }
            }
        }
    }

    // MARK: - Transport Actions

    func togglePlay() {
        guard let engine else { return }
        let next = !isPlaying
        isPlaying = next
        or_engine_set_playing(engine, next)
    }

    func stopTransport() {
        guard let engine else { return }
        isPlaying = false
        isRecording = false
        or_engine_stop_and_rewind(engine)
    }

    func toggleRecord() {
        isRecording.toggle()
        if isRecording && !isPlaying {
            togglePlay()
        }
    }

    func setBpm(_ newValue: Double) {
        let clamped = min(max(newValue, 20.0), 522.0)
        bpm = (clamped * 10.0).rounded() / 10.0
        if let engine { or_engine_set_bpm(engine, bpm) }
    }

    func tapTempo() {
        let now = Date()
        if let last = tapTimestamps.last, now.timeIntervalSince(last) > 2.0 {
            tapTimestamps.removeAll()
        }
        tapTimestamps.append(now)
        if tapTimestamps.count > 6 { tapTimestamps.removeFirst() }
        guard tapTimestamps.count >= 2 else { return }
        var sum: Double = 0
        for i in 1..<tapTimestamps.count {
            sum += tapTimestamps[i].timeIntervalSince(tapTimestamps[i - 1])
        }
        let avg = sum / Double(tapTimestamps.count - 1)
        if avg > 0.1 { setBpm(60.0 / avg) }
    }

    func setTimeSignature(_ preset: TimeSignaturePreset) {
        timeSignature = preset
        if let engine { or_engine_set_time_signature(engine, preset.numerator, preset.denominator) }
    }

    func setTransportMode(_ mode: TransportMode) {
        transportMode = mode
        if let engine { or_engine_set_transport_mode(engine, ORTransportMode(rawValue: UInt32(mode.rawValue))) }
    }

    func setGlobalSwing(_ swing: Float) {
        globalSwing = min(max(swing, 0.0), 1.0)
        if let engine { or_engine_set_swing(engine, globalSwing) }
    }

    func toggleMetronome() {
        metronomeEnabled.toggle()
        if let engine { or_engine_set_metronome_enabled(engine, metronomeEnabled) }
    }

    func setMetronomeSound(_ sound: MetronomeSoundOption) {
        metronomeSound = sound
        if let engine { or_engine_set_metronome_sound(engine, ORMetronomeSound(rawValue: UInt32(sound.rawValue))) }
    }

    func setCountdown(_ enabled: Bool) {
        countdownEnabled = enabled
        if let engine { or_engine_set_countdown_enabled(engine, enabled) }
    }

    func setMasterVolume(_ vol: Float) {
        masterVolume = min(max(vol, 0.0), 1.25)
        if let engine { or_engine_set_master_volume(engine, masterVolume) }
    }

    func setMasterPitch(_ semitones: Float) {
        masterPitch = min(max(semitones, -12.0), 12.0)
        if let engine { or_engine_set_master_pitch(engine, masterPitch) }
    }

    // MARK: - Channel Rack & Step Sequencer Operations

    func channelIndex(for id: UUID?) -> Int? {
        guard let id else { return nil }
        return channels.firstIndex(where: { $0.id == id })
    }

    func addChannel(type: ChannelTypeOption, sampleURL: URL? = nil, name: String? = nil) {
        guard channels.count < 32 else { return }
        let palette: [Color] = [OpenRoomTheme.amber, OpenRoomTheme.cyan, OpenRoomTheme.emerald, OpenRoomTheme.violet, OpenRoomTheme.magenta]
        let color = palette[channels.count % palette.count]
        let usedTracks = Set(channels.map(\.mixerTrack))
        let freeTrack = (1...125).first(where: { !usedTracks.contains($0) }) ?? (channels.count + 1)

        var ch = ChannelModel(
            name: name ?? (sampleURL?.deletingPathExtension().lastPathComponent ?? "\(type.title) \(channels.count + 1)"),
            type: type,
            color: color,
            mixerTrack: freeTrack,
            stepLength: rackVisibleSteps
        )
        if let sampleURL {
            ch.samplePath = sampleURL.path
            ch.sampleName = sampleURL.lastPathComponent
        } else if type == .loopSlicer {
            let starter = FactoryPackGenerator.ensureFactoryPacks()
            ch.samplePath = starter.sub808.path
            ch.sampleName = starter.sub808.lastPathComponent
        } else if type == .drumPadRack {
            let starter = FactoryPackGenerator.ensureFactoryPacks()
            let kit: [(String, URL, Int)] = [
                ("Kick", starter.kick, 0), ("Deep Kick", starter.kick, 0), ("Clap", starter.clap, 0), ("Snare", starter.snare, 0),
                ("Closed Hat", starter.closedHat, 2), ("Open Hat", starter.openHat, 2), ("808 C", starter.sub808, 1), ("Rim", starter.rimPerc, 0)
            ]
            for (idx, item) in kit.enumerated() {
                ch.drumPads[idx].name = item.0
                ch.drumPads[idx].samplePath = item.1.path
                ch.drumPads[idx].cutGroup = item.2
            }
        } else if type == .layer {
            ch.layerChildIndices = Set(channels.indices.prefix(2))
        }
        channels.append(ch)
        selectedChannelID = ch.id
        openInstrumentChannelID = ch.id
        syncAllChannelsToEngine()
    }

    func cloneChannel(id: UUID) {
        guard channels.count < 32, let idx = channelIndex(for: id) else { return }
        var copy = channels[idx]
        let newCh = ChannelModel(
            name: "\(copy.name) (Copy)",
            type: copy.type,
            color: copy.color,
            muted: copy.muted,
            soloed: false,
            volume: copy.volume,
            pan: copy.pan,
            mixerTrack: copy.mixerTrack,
            stepLength: copy.stepLength,
            cutGroup: copy.cutGroup,
            cutByGroup: copy.cutByGroup,
            swingMix: copy.swingMix,
            samplePath: copy.samplePath,
            sampleName: copy.sampleName,
            samplePeaks: copy.samplePeaks,
            samplerSettings: copy.samplerSettings,
            threeOscSettings: copy.threeOscSettings,
            patternSteps: copy.patternSteps
        )
        copy = newCh
        channels.insert(copy, at: idx + 1)
        selectedChannelID = copy.id
        syncAllChannelsToEngine()
    }

    func deleteChannel(id: UUID) {
        guard channels.count > 1, let idx = channelIndex(for: id) else { return }
        channels.remove(at: idx)
        if selectedChannelID == id { selectedChannelID = channels.first?.id }
        if openInstrumentChannelID == id { openInstrumentChannelID = nil }
        syncAllChannelsToEngine()
    }

    func replaceChannelType(id: UUID, newType: ChannelTypeOption) {
        guard let idx = channelIndex(for: id) else { return }
        channels[idx].type = newType
        if newType == .threeOsc && channels[idx].name.hasPrefix("Sampler") {
            channels[idx].name = "3xOsc"
        }
        syncAllChannelsToEngine()
    }

    func loadSample(url: URL, intoChannel id: UUID) {
        guard let idx = channelIndex(for: id) else { return }
        channels[idx].type = .sampler
        channels[idx].samplePath = url.path
        channels[idx].sampleName = url.lastPathComponent
        channels[idx].name = url.deletingPathExtension().lastPathComponent
        syncAllChannelsToEngine()
        // Audition loaded note briefly
        triggerChannelPreview(id: id)
    }

    func toggleMute(channelID: UUID) {
        guard let idx = channelIndex(for: channelID) else { return }
        channels[idx].muted.toggle()
        syncChannelConfigToEngine(index: idx)
    }

    func toggleSolo(channelID: UUID) {
        guard let idx = channelIndex(for: channelID) else { return }
        let turningOn = !channels[idx].soloed
        for i in 0..<channels.count {
            channels[i].soloed = (i == idx) ? turningOn : false
            syncChannelConfigToEngine(index: i)
        }
    }

    func updateChannelMix(channelID: UUID, volume: Float? = nil, pan: Float? = nil, mixerTrack: Int? = nil, stepLength: Int? = nil, cutGroup: Int? = nil, cutByGroup: Int? = nil, swingMix: Float? = nil) {
        guard let idx = channelIndex(for: channelID) else { return }
        if let volume { channels[idx].volume = min(max(volume, 0), 1.35) }
        if let pan { channels[idx].pan = min(max(pan, -1), 1) }
        if let mixerTrack { channels[idx].mixerTrack = min(max(mixerTrack, 0), 125) }
        if let stepLength {
            channels[idx].stepLength = min(max(stepLength, 1), 64)
            updatePatternLoopBars()
        }
        if let cutGroup { channels[idx].cutGroup = min(max(cutGroup, 0), 16) }
        if let cutByGroup { channels[idx].cutByGroup = min(max(cutByGroup, 0), 16) }
        if let swingMix { channels[idx].swingMix = min(max(swingMix, 0), 1) }
        syncChannelConfigToEngine(index: idx)
    }

    func toggleCutItself(channelID: UUID) {
        guard let idx = channelIndex(for: channelID) else { return }
        if channels[idx].cutItself {
            channels[idx].cutGroup = 0
            channels[idx].cutByGroup = 0
        } else {
            let group = min(16, idx + 1)
            channels[idx].cutGroup = group
            channels[idx].cutByGroup = group
        }
        syncChannelConfigToEngine(index: idx)
    }

    func setChannelColor(channelID: UUID, color: Color) {
        guard let idx = channelIndex(for: channelID) else { return }
        channels[idx].color = color
    }

    func renameChannel(channelID: UUID, newName: String) {
        guard let idx = channelIndex(for: channelID) else { return }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { channels[idx].name = trimmed }
    }

    func setStepActive(channelID: UUID, stepIndex: Int, active: Bool) {
        guard let idx = channelIndex(for: channelID), stepIndex >= 0, stepIndex < 64 else { return }
        var arr = channels[idx].steps(for: selectedPatternID)
        arr[stepIndex].active = active
        channels[idx].patternSteps[selectedPatternID] = arr
        if let engine {
            or_engine_set_step(engine, Int32(idx), Int32(stepIndex), arr[stepIndex].toCParams())
        }
    }

    func updateStepGraphValue(channelID: UUID, stepIndex: Int, mode: GraphEditorMode, normalizedValue: Float) {
        guard let idx = channelIndex(for: channelID), stepIndex >= 0, stepIndex < 64 else { return }
        var arr = channels[idx].steps(for: selectedPatternID)
        let n = min(max(normalizedValue, 0.0), 1.0)
        switch mode {
        case .velocity:
            arr[stepIndex].velocity = max(0.05, n)
        case .notePitch:
            // Map 0..1 across C3 (48) .. C6 (84)
            arr[stepIndex].note = UInt8(48 + Int((n * 36.0).rounded()))
        case .pan:
            arr[stepIndex].pan = n * 2.0 - 1.0
        case .release:
            arr[stepIndex].releaseScale = 0.2 + n * 2.3
        case .modX:
            arr[stepIndex].modX = max(0.05, n)
        case .finePitch:
            arr[stepIndex].finePitch = (n * 2.0 - 1.0) * 100.0
        case .shift:
            arr[stepIndex].shift = n * 0.92
        }
        channels[idx].patternSteps[selectedPatternID] = arr
        if let engine {
            or_engine_set_step(engine, Int32(idx), Int32(stepIndex), arr[stepIndex].toCParams())
        }
    }

    func fillSteps(channelID: UUID, every interval: Int) {
        guard let idx = channelIndex(for: channelID), interval > 0 else { return }
        var arr = channels[idx].steps(for: selectedPatternID)
        let len = channels[idx].stepLength
        for s in 0..<len {
            arr[s].active = (s % interval == 0)
        }
        channels[idx].patternSteps[selectedPatternID] = arr
        syncChannelStepsToEngine(index: idx)
    }

    func fillEuclidean(channelID: UUID, pulses: Int, rotation: Int = 0) {
        guard let idx = channelIndex(for: channelID) else { return }
        var arr = channels[idx].steps(for: selectedPatternID)
        let len = channels[idx].stepLength
        let bools = generateEuclideanRhythm(pulses: pulses, steps: len, rotation: rotation)
        for s in 0..<len {
            arr[s].active = bools[s]
        }
        channels[idx].patternSteps[selectedPatternID] = arr
        syncChannelStepsToEngine(index: idx)
    }

    func clearChannelSteps(channelID: UUID) {
        guard let idx = channelIndex(for: channelID) else { return }
        var arr = channels[idx].steps(for: selectedPatternID)
        for s in 0..<64 { arr[s].active = false }
        channels[idx].patternSteps[selectedPatternID] = arr
        syncChannelStepsToEngine(index: idx)
    }

    func updateSamplerSettings(channelID: UUID, _ mutate: (inout SamplerSettings) -> Void) {
        guard let idx = channelIndex(for: channelID) else { return }
        mutate(&channels[idx].samplerSettings)
        if let engine {
            or_engine_set_sampler_params(engine, Int32(idx), channels[idx].samplerSettings.toCParams())
        }
    }

    func updateThreeOscSettings(channelID: UUID, _ mutate: (inout ThreeOscSettings) -> Void) {
        guard let idx = channelIndex(for: channelID) else { return }
        mutate(&channels[idx].threeOscSettings)
        if let engine {
            or_engine_set_three_osc_params(engine, Int32(idx), channels[idx].threeOscSettings.toCParams())
        }
    }

    func triggerChannelPreview(id: UUID, midiNote: UInt8 = 60) {
        guard let idx = channelIndex(for: id), let engine else { return }
        or_engine_channel_note_on(engine, Int32(idx), midiNote, 0.88)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, let engine = self.engine else { return }
            or_engine_channel_note_off(engine, Int32(idx), midiNote)
        }
    }

    func setRackVisibleSteps(_ count: Int) {
        rackVisibleSteps = count
        for i in 0..<channels.count {
            if channels[i].stepLength < count {
                channels[i].stepLength = count
                syncChannelConfigToEngine(index: i)
            }
        }
        updatePatternLoopBars()
    }

    // MARK: - Live Keyboard / Piano Roll Routing (plays selected Channel Rack instrument!)

    func noteOn(_ midiNote: UInt8, velocity: Float = 0.85) {
        guard let engine else { return }
        activeMidiNotes.insert(midiNote)
        if let idx = channelIndex(for: selectedChannelID) {
            or_engine_channel_note_on(engine, Int32(idx), midiNote, velocity)
        } else {
            or_engine_note_on(engine, midiNote, velocity)
        }
    }

    func noteOff(_ midiNote: UInt8) {
        guard let engine else { return }
        activeMidiNotes.remove(midiNote)
        if let idx = channelIndex(for: selectedChannelID) {
            or_engine_channel_note_off(engine, Int32(idx), midiNote)
        } else {
            or_engine_note_off(engine, midiNote)
        }
    }

    func allNotesOff() {
        guard let engine else { return }
        activeMidiNotes.removeAll()
        or_engine_all_notes_off(engine)
    }

    // MARK: - Browser Disk Scanning, Custom Folders & Instant Sample Audition

    func rescanBrowserFiles() {
        let factoryRoot = FactoryPackGenerator.factoryRootURL
        factoryFilesByFolder = scanAudioDirectory(root: factoryRoot)

        var customGroups: [(folder: String, files: [BrowserFileItem])] = []
        for url in customFolders {
            let scanned = scanAudioDirectory(root: url)
            if scanned.isEmpty {
                customGroups.append((folder: url.lastPathComponent, files: []))
            } else {
                customGroups.append(contentsOf: scanned)
            }
        }
        customFilesByFolder = customGroups
    }

    func addCustomSampleFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Add Sample Folder"
        if panel.runModal() == .OK, let url = panel.url {
            if !customFolders.contains(url) {
                customFolders.append(url)
                rescanBrowserFiles()
            }
        }
    }

    func pickSampleFileForChannel(id: UUID) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.audio]
        panel.prompt = "Load Sample"
        if panel.runModal() == .OK, let url = panel.url {
            loadSample(url: url, intoChannel: id)
        }
    }

    func auditionSample(url: URL) {
        guard let engine else { return }
        var peaks = [Float](repeating: 0, count: 96)
        if or_engine_audition_file(engine, url.path, &peaks, 96) {
            auditionFileName = url.lastPathComponent
            auditionFilePath = url.path
            auditionPeaks = peaks
        }
    }

    func stopAudition() {
        guard let engine else { return }
        or_engine_audition_stop(engine)
    }

    func toggleFavorite(path: String) {
        if favoriteSamplePaths.contains(path) {
            favoriteSamplePaths.remove(path)
        } else {
            favoriteSamplePaths.insert(path)
        }
    }

    private func scanAudioDirectory(root: URL) -> [(folder: String, files: [BrowserFileItem])] {
        let fm = FileManager.default
        let exts: Set<String> = ["wav", "aif", "aiff", "flac", "mp3", "m4a", "caf", "ogg"]
        var grouped: [String: [BrowserFileItem]] = [:]

        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        for case let fileURL as URL in enumerator {
            let ext = fileURL.pathExtension.lowercased()
            guard exts.contains(ext) else { continue }
            let relFolder = fileURL.deletingLastPathComponent().path
                .replacingOccurrences(of: root.path, with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let folderLabel = relFolder.isEmpty ? root.lastPathComponent : relFolder
            let item = BrowserFileItem(
                id: fileURL.path,
                name: fileURL.lastPathComponent,
                url: fileURL,
                folderName: folderLabel
            )
            grouped[folderLabel, default: []].append(item)
        }

        return grouped.keys.sorted().map { key in
            (folder: key, files: (grouped[key] ?? []).sorted { $0.name < $1.name })
        }
    }

    // MARK: - Pattern & Window Management

    func selectPattern(_ id: Int) {
        selectedPatternID = id
        selectedNoteIDs.removeAll()
        for i in 0..<channels.count {
            syncChannelStepsToEngine(index: i)
            syncChannelPianoNotesToEngine(index: i)
        }
        updatePatternLoopBars()
    }

    func addPattern() {
        let nextID = (patterns.map(\.id).max() ?? 0) + 1
        let palette: [Color] = [OpenRoomTheme.amber, OpenRoomTheme.cyan, OpenRoomTheme.emerald, OpenRoomTheme.violet, OpenRoomTheme.magenta]
        let color = palette[(nextID - 1) % palette.count]
        patterns.append(PatternItem(id: nextID, name: "Pattern \(nextID)", color: color))
        selectPattern(nextID)
    }

    func cloneCurrentPattern() {
        let srcID = selectedPatternID
        let nextID = (patterns.map(\.id).max() ?? 0) + 1
        let srcName = patterns.first(where: { $0.id == srcID })?.name ?? "Pattern \(srcID)"
        let srcColor = patterns.first(where: { $0.id == srcID })?.color ?? OpenRoomTheme.cyan
        patterns.append(PatternItem(id: nextID, name: "\(srcName) (Clone)", color: srcColor))
        for i in 0..<channels.count {
            channels[i].patternSteps[nextID] = channels[i].readSteps(for: srcID)
            channels[i].patternNotes[nextID] = channels[i].readNotes(for: srcID).map { n in
                PianoNoteModel(
                    startBeat: n.startBeat, durationBeats: n.durationBeats, midiNote: n.midiNote,
                    velocity: n.velocity, pan: n.pan, releaseScale: n.releaseScale, modX: n.modX,
                    modY: n.modY, finePitchCents: n.finePitchCents, colorGroup: n.colorGroup,
                    isSlide: n.isSlide, isPorta: n.isPorta, muted: n.muted
                )
            }
        }
        selectPattern(nextID)
    }

    // MARK: - Phase 3: Piano Roll Operations & Undo/Redo

    var activePianoChannelIndex: Int? {
        channelIndex(for: selectedChannelID) ?? (channels.isEmpty ? nil : 0)
    }

    var activePianoChannel: ChannelModel? {
        guard let idx = activePianoChannelIndex else { return nil }
        return channels[idx]
    }

    var currentPianoNotes: [PianoNoteModel] {
        guard let idx = activePianoChannelIndex else { return [] }
        return channels[idx].readNotes(for: selectedPatternID)
    }

    func pushPianoUndoSnapshot() {
        guard let idx = activePianoChannelIndex else { return }
        pianoUndoStack.append([idx: channels[idx].readNotes(for: selectedPatternID)])
        if pianoUndoStack.count > 40 { pianoUndoStack.removeFirst() }
        pianoRedoStack.removeAll()
    }

    var canUndoPiano: Bool { !pianoUndoStack.isEmpty }
    var canRedoPiano: Bool { !pianoRedoStack.isEmpty }

    func undoPianoEdit() {
        guard let snap = pianoUndoStack.popLast(), let (idx, prevNotes) = snap.first, idx < channels.count else { return }
        pianoRedoStack.append([idx: channels[idx].readNotes(for: selectedPatternID)])
        channels[idx].patternNotes[selectedPatternID] = prevNotes
        syncChannelPianoNotesToEngine(index: idx)
        updatePatternLoopBars()
    }

    func redoPianoEdit() {
        guard let snap = pianoRedoStack.popLast(), let (idx, nextNotes) = snap.first, idx < channels.count else { return }
        pianoUndoStack.append([idx: channels[idx].readNotes(for: selectedPatternID)])
        channels[idx].patternNotes[selectedPatternID] = nextNotes
        syncChannelPianoNotesToEngine(index: idx)
        updatePatternLoopBars()
    }

    func setActiveChannelNotes(_ newNotes: [PianoNoteModel], recordUndo: Bool = true) {
        guard let idx = activePianoChannelIndex else { return }
        if recordUndo { pushPianoUndoSnapshot() }
        channels[idx].patternNotes[selectedPatternID] = newNotes
        syncChannelPianoNotesToEngine(index: idx)
        updatePatternLoopBars()
    }

    func addPianoNote(startBeat: Double, midiNote: UInt8, durationBeats: Double? = nil, recordUndo: Bool = true) {
        guard let idx = activePianoChannelIndex else { return }
        if recordUndo { pushPianoUndoSnapshot() }
        let finalMidi: UInt8 = pianoRollSnapToScale
            ? UInt8(pianoRollScale.snapMidi(Int(midiNote), root: pianoRollScaleRoot))
            : midiNote
        let dur = durationBeats ?? max(0.25, pianoRollSnap.beats > 0 ? pianoRollSnap.beats : 0.25)

        var notes = channels[idx].readNotes(for: selectedPatternID)
        if pianoRollTool == .stamp && !pianoRollSlideMode {
            for interval in pianoRollChordStamp.semitones {
                let m = min(max(Int(finalMidi) + interval, 24), 108)
                notes.append(PianoNoteModel(
                    startBeat: startBeat, durationBeats: dur, midiNote: UInt8(m),
                    velocity: 0.84, colorGroup: pianoRollColorGroup,
                    isSlide: false, isPorta: pianoRollPortaMode
                ))
            }
        } else {
            notes.append(PianoNoteModel(
                startBeat: startBeat, durationBeats: dur, midiNote: finalMidi,
                velocity: 0.86, colorGroup: pianoRollColorGroup,
                isSlide: pianoRollSlideMode, isPorta: pianoRollPortaMode
            ))
        }
        channels[idx].patternNotes[selectedPatternID] = notes
        syncChannelPianoNotesToEngine(index: idx)
        updatePatternLoopBars()
        if !pianoRollSlideMode {
            triggerChannelPreview(id: channels[idx].id, midiNote: finalMidi)
        }
    }

    func deletePianoNote(id: UUID, recordUndo: Bool = true) {
        guard let idx = activePianoChannelIndex else { return }
        var notes = channels[idx].readNotes(for: selectedPatternID)
        guard notes.contains(where: { $0.id == id }) else { return }
        if recordUndo { pushPianoUndoSnapshot() }
        notes.removeAll { $0.id == id }
        selectedNoteIDs.remove(id)
        channels[idx].patternNotes[selectedPatternID] = notes
        syncChannelPianoNotesToEngine(index: idx)
        updatePatternLoopBars()
    }

    func deleteSelectedNotes() {
        guard let idx = activePianoChannelIndex, !selectedNoteIDs.isEmpty else { return }
        pushPianoUndoSnapshot()
        var notes = channels[idx].readNotes(for: selectedPatternID)
        notes.removeAll { selectedNoteIDs.contains($0.id) }
        selectedNoteIDs.removeAll()
        channels[idx].patternNotes[selectedPatternID] = notes
        syncChannelPianoNotesToEngine(index: idx)
        updatePatternLoopBars()
    }

    func toggleMuteNote(id: UUID) {
        guard let idx = activePianoChannelIndex else { return }
        var notes = channels[idx].readNotes(for: selectedPatternID)
        guard let pos = notes.firstIndex(where: { $0.id == id }) else { return }
        pushPianoUndoSnapshot()
        notes[pos].muted.toggle()
        channels[idx].patternNotes[selectedPatternID] = notes
        syncChannelPianoNotesToEngine(index: idx)
    }

    func sliceNotes(atBeat beat: Double, onlyMidi: UInt8? = nil) {
        guard let idx = activePianoChannelIndex else { return }
        let notes = channels[idx].readNotes(for: selectedPatternID)
        var changed = false
        var out: [PianoNoteModel] = []
        for n in notes {
            let matchPitch = (onlyMidi == nil || onlyMidi == n.midiNote)
            if matchPitch && beat > n.startBeat + 0.04 && beat < n.endBeat - 0.04 {
                changed = true
                var left = n
                left.durationBeats = beat - n.startBeat
                let right = PianoNoteModel(
                    startBeat: beat, durationBeats: n.endBeat - beat, midiNote: n.midiNote,
                    velocity: n.velocity, pan: n.pan, releaseScale: n.releaseScale, modX: n.modX,
                    modY: n.modY, finePitchCents: n.finePitchCents, colorGroup: n.colorGroup,
                    isSlide: n.isSlide, isPorta: n.isPorta, muted: n.muted
                )
                out.append(left)
                out.append(right)
            } else {
                out.append(n)
            }
        }
        if changed {
            pushPianoUndoSnapshot()
            channels[idx].patternNotes[selectedPatternID] = out
            syncChannelPianoNotesToEngine(index: idx)
        }
    }

    func updateNote(id: UUID, recordUndo: Bool = false, _ mutate: (inout PianoNoteModel) -> Void) {
        guard let idx = activePianoChannelIndex else { return }
        var notes = channels[idx].readNotes(for: selectedPatternID)
        guard let pos = notes.firstIndex(where: { $0.id == id }) else { return }
        if recordUndo { pushPianoUndoSnapshot() }
        mutate(&notes[pos])
        channels[idx].patternNotes[selectedPatternID] = notes
        syncChannelPianoNotesToEngine(index: idx)
        updatePatternLoopBars()
    }

    func convertStepsToPianoRoll() {
        guard let idx = activePianoChannelIndex else { return }
        let steps = channels[idx].readSteps(for: selectedPatternID)
        let len = channels[idx].stepLength
        var notes: [PianoNoteModel] = []
        for s in 0..<len where steps[s].active {
            let cell = steps[s]
            notes.append(PianoNoteModel(
                startBeat: Double(s) * 0.25 + Double(cell.shift) * 0.25,
                durationBeats: 0.24,
                midiNote: cell.note,
                velocity: cell.velocity,
                pan: cell.pan,
                releaseScale: cell.releaseScale,
                modX: cell.modX,
                finePitchCents: cell.finePitch
            ))
        }
        setActiveChannelNotes(notes, recordUndo: true)
    }

    // Piano Roll Tools (Chopper, Strum, Arp, Quantize, Legato, Humanize, Randomize, Transpose, Flip)
    func applyPianoChopper(sliceBeats: Double = 0.125) {
        setActiveChannelNotes(PianoRollTransformations.chop(notes: currentPianoNotes, selectedIDs: selectedNoteIDs, sliceBeats: sliceBeats))
    }

    func applyPianoStrum(offsetBeats: Double = 0.045) {
        setActiveChannelNotes(PianoRollTransformations.strum(notes: currentPianoNotes, selectedIDs: selectedNoteIDs, offsetBeats: offsetBeats))
    }

    func applyPianoArpeggiator(stepBeats: Double = 0.25, descending: Bool = false) {
        setActiveChannelNotes(PianoRollTransformations.arpeggiate(notes: currentPianoNotes, selectedIDs: selectedNoteIDs, stepBeats: stepBeats, descending: descending))
    }

    func applyPianoQuantize() {
        let grid = pianoRollSnap.beats > 0 ? pianoRollSnap.beats : 0.25
        setActiveChannelNotes(PianoRollTransformations.quantize(notes: currentPianoNotes, selectedIDs: selectedNoteIDs, gridBeats: grid))
    }

    func applyPianoLegato() {
        let patBeats = Double(max(4, (rackVisibleSteps / 4)))
        setActiveChannelNotes(PianoRollTransformations.quickLegato(notes: currentPianoNotes, selectedIDs: selectedNoteIDs, patternLengthBeats: patBeats))
    }

    func applyPianoHumanize() {
        setActiveChannelNotes(PianoRollTransformations.humanize(notes: currentPianoNotes, selectedIDs: selectedNoteIDs))
    }

    func applyPianoRandomize(randomizePitch: Bool = false) {
        setActiveChannelNotes(PianoRollTransformations.randomize(
            notes: currentPianoNotes, selectedIDs: selectedNoteIDs,
            root: pianoRollScaleRoot, scale: pianoRollScale, randomizePitch: randomizePitch
        ))
    }

    func applyPianoTranspose(_ semitones: Int) {
        setActiveChannelNotes(PianoRollTransformations.transpose(notes: currentPianoNotes, selectedIDs: selectedNoteIDs, semitones: semitones))
    }

    func applyPianoFlip(horizontal: Bool) {
        setActiveChannelNotes(PianoRollTransformations.flip(notes: currentPianoNotes, selectedIDs: selectedNoteIDs, horizontal: horizontal))
    }

    // MARK: - Phase 4: Playlist Arrangement Sync & Editing

    func seekToBeat(_ beat: Double) {
        guard let engine else { return }
        or_engine_seek_beat(engine, max(0, beat))
    }

    func syncPlaylistToEngine() {
        guard let engine else { return }

        let anyTrackSolo = playlistTracks.contains(where: \.soloed)
        let maxEnd = playlistClips.map(\.endBeat).max() ?? 16.0
        let songBeats = max(16.0, ceil(maxEnd / 4.0) * 4.0)
        or_engine_set_song_length_beats(engine, songBeats)

        or_engine_clear_song_events(engine)
        or_engine_clear_audio_clips(engine)
        or_engine_clear_auto_clips(engine)

        var nextEventID: UInt32 = 50000

        for idx in playlistClips.indices {
            let clip = playlistClips[idx]
            guard !clip.muted else { continue }
            if clip.trackIndex < playlistTracks.count {
                let tr = playlistTracks[clip.trackIndex]
                if anyTrackSolo ? !tr.soloed : tr.muted { continue }
            }

            switch clip.kind {
            case .pattern(let patID):
                // Compile all active channels' Piano Roll notes or Step Sequencer hits for patID
                let patLenBeats = patternLengthBeats(patternID: patID)
                let reps = max(1, Int(ceil((clip.durationBeats + clip.offsetBeats) / patLenBeats)))

                for chIdx in 0..<channels.count {
                    let ch = channels[chIdx]
                    if ch.muted { continue }
                    let pianoNotes = ch.readNotes(for: patID)

                    for rep in 0..<reps {
                        let repBase = Double(rep) * patLenBeats - clip.offsetBeats
                        if !pianoNotes.isEmpty {
                            for n in pianoNotes where !n.muted {
                                let relStart = repBase + n.startBeat
                                guard relStart >= -1e-4 && relStart < clip.durationBeats - 1e-4 else { continue }
                                let clampedDur = min(n.durationBeats, clip.durationBeats - relStart)
                                nextEventID &+= 1
                                let ev = ORSongEvent(
                                    id: nextEventID,
                                    channel_index: Int32(chIdx),
                                    start_beat: clip.startBeat + max(0, relStart),
                                    duration_beats: max(0.03, clampedDur),
                                    midi_note: n.midiNote,
                                    velocity: n.velocity,
                                    pan: n.pan,
                                    release_scale: n.releaseScale,
                                    mod_x: n.modX,
                                    fine_pitch_cents: n.finePitchCents,
                                    color_group: n.colorGroup,
                                    is_slide: n.isSlide,
                                    is_porta: n.isPorta
                                )
                                or_engine_add_song_event(engine, ev)
                            }
                        } else {
                            let steps = ch.readSteps(for: patID)
                            let len = ch.stepLength
                            for s in 0..<len where steps[s].active {
                                let cell = steps[s]
                                let swingOffset = ((s & 1) != 0) ? Double(globalSwing * ch.swingMix * 0.66) * 0.25 : 0.0
                                let relStart = repBase + Double(s) * 0.25 + Double(cell.shift) * 0.25 + swingOffset
                                guard relStart >= -1e-4 && relStart < clip.durationBeats - 1e-4 else { continue }
                                nextEventID &+= 1
                                let ev = ORSongEvent(
                                    id: nextEventID,
                                    channel_index: Int32(chIdx),
                                    start_beat: clip.startBeat + max(0, relStart),
                                    duration_beats: ch.type == .threeOsc ? 0.21 : 0.25,
                                    midi_note: cell.note,
                                    velocity: cell.velocity,
                                    pan: cell.pan,
                                    release_scale: cell.releaseScale,
                                    mod_x: cell.modX,
                                    fine_pitch_cents: cell.finePitch,
                                    color_group: 0,
                                    is_slide: false,
                                    is_porta: false
                                )
                                or_engine_add_song_event(engine, ev)
                            }
                        }
                    }
                }

            case .audio(let filePath):
                // Detect overlap on same track for automatic crossfade!
                var effFadeIn = clip.fadeInBeats
                var effFadeOut = clip.fadeOutBeats
                for other in playlistClips where other.id != clip.id && !other.muted && other.trackIndex == clip.trackIndex {
                    if case .audio = other.kind {
                        if other.startBeat < clip.startBeat && other.endBeat > clip.startBeat {
                            effFadeIn = max(effFadeIn, min(clip.durationBeats * 0.5, other.endBeat - clip.startBeat))
                        }
                        if other.startBeat > clip.startBeat && other.startBeat < clip.endBeat {
                            effFadeOut = max(effFadeOut, min(clip.durationBeats * 0.5, clip.endBeat - other.startBeat))
                        }
                    }
                }

                var peaks = [Float](repeating: 0, count: 96)
                let ok = filePath.withCString { cPath -> Bool in
                    let desc = ORAudioClipDesc(
                        file_path: cPath,
                        start_beat: clip.startBeat,
                        duration_beats: clip.durationBeats,
                        offset_beats: clip.offsetBeats,
                        fade_in_beats: effFadeIn,
                        fade_out_beats: effFadeOut,
                        gain: clip.gain,
                        playback_rate: clip.playbackRate,
                        reverse: clip.reverse,
                        normalize: clip.normalize,
                        muted: clip.muted
                    )
                    return or_engine_add_audio_clip(engine, desc, &peaks, 96)
                }
                if ok && playlistClips[idx].waveformPeaks.isEmpty {
                    playlistClips[idx].waveformPeaks = peaks
                }

            case .automation(let target):
                let sortedPts = clip.autoPoints.sorted { $0.beatOffset < $1.beatOffset }
                var desc = ORAutoClipDesc()
                desc.target = target.rawValue
                desc.target_channel = Int32(activePianoChannelIndex ?? 0)
                desc.start_beat = clip.startBeat
                desc.duration_beats = clip.durationBeats
                desc.min_range = clip.autoMinRange
                desc.max_range = clip.autoMaxRange
                desc.muted = clip.muted
                desc.point_count = Int32(min(sortedPts.count, 32))
                withUnsafeMutableBytes(of: &desc.points) { rawBuf in
                    let typed = rawBuf.bindMemory(to: ORAutoPoint.self)
                    for pIdx in 0..<min(sortedPts.count, 32) {
                        let p = sortedPts[pIdx]
                        typed[pIdx] = ORAutoPoint(
                            beat_offset: p.beatOffset,
                            value: p.value,
                            tension: p.tension,
                            curve_mode: p.curveMode.rawValue
                        )
                    }
                }
                or_engine_add_auto_clip(engine, desc)
            }
        }
    }

    func patternLengthBeats(patternID: Int) -> Double {
        let maxNote = channels.flatMap { $0.readNotes(for: patternID) }.map(\.endBeat).max() ?? 0.0
        let maxSteps = channels.map(\.stepLength).max() ?? 16
        return max(4.0, max(ceil(maxNote / 4.0) * 4.0, Double(maxSteps) * 0.25))
    }

    func addPlaylistTracks(count: Int = 8) {
        let palette: [Color] = [OpenRoomTheme.amber, OpenRoomTheme.cyan, OpenRoomTheme.emerald, OpenRoomTheme.violet, OpenRoomTheme.magenta]
        let start = playlistTracks.count
        let target = min(250, start + count)
        for i in start..<target {
            playlistTracks.append(PlaylistTrackModel(index: i, name: "Track \(i + 1)", color: palette[i % palette.count]))
        }
    }

    func togglePlaylistTrackMute(index: Int) {
        guard index >= 0 && index < playlistTracks.count else { return }
        playlistTracks[index].muted.toggle()
        syncPlaylistToEngine()
    }

    func togglePlaylistTrackSolo(index: Int) {
        guard index >= 0 && index < playlistTracks.count else { return }
        let next = !playlistTracks[index].soloed
        for i in playlistTracks.indices {
            playlistTracks[i].soloed = (i == index) ? next : false
        }
        syncPlaylistToEngine()
    }

    func addPlaylistClip(trackIndex: Int, startBeat: Double, kind: PlaylistClipKind? = nil) {
        let clampedTrack = min(max(trackIndex, 0), max(0, playlistTracks.count - 1))
        let resolvedKind = kind ?? activeBrushClipKind
        let clip: PlaylistClipModel

        switch resolvedKind {
        case .pattern(let patID):
            let pat = patterns.first(where: { $0.id == patID })
            clip = PlaylistClipModel(
                trackIndex: clampedTrack,
                startBeat: startBeat,
                durationBeats: patternLengthBeats(patternID: patID),
                title: pat?.name ?? "Pattern \(patID)",
                color: pat?.color ?? OpenRoomTheme.amber,
                kind: .pattern(patternID: patID)
            )
        case .audio(let path):
            let url = URL(fileURLWithPath: path)
            clip = PlaylistClipModel(
                trackIndex: clampedTrack,
                startBeat: startBeat,
                durationBeats: 4.0,
                title: url.lastPathComponent,
                color: OpenRoomTheme.magenta,
                kind: .audio(filePath: path)
            )
        case .automation(let target):
            clip = PlaylistClipModel(
                trackIndex: clampedTrack,
                startBeat: startBeat,
                durationBeats: 8.0,
                title: "\(target.title) (Auto)",
                color: OpenRoomTheme.emerald,
                kind: .automation(target: target),
                autoMinRange: 0.0,
                autoMaxRange: 1.0,
                autoPoints: [
                    AutomationPointModel(beatOffset: 0.0, value: 0.25, curveMode: .singleCurve),
                    AutomationPointModel(beatOffset: 4.0, value: 0.85, curveMode: .doubleCurve),
                    AutomationPointModel(beatOffset: 8.0, value: 0.50, curveMode: .singleCurve)
                ]
            )
        }

        playlistClips.append(clip)
        selectedPlaylistClipIDs = [clip.id]
        syncPlaylistToEngine()
    }

    func updatePlaylistClip(id: UUID, _ mutate: (inout PlaylistClipModel) -> Void) {
        guard let idx = playlistClips.firstIndex(where: { $0.id == id }) else { return }
        mutate(&playlistClips[idx])
        syncPlaylistToEngine()
    }

    func deletePlaylistClip(id: UUID) {
        playlistClips.removeAll { $0.id == id }
        selectedPlaylistClipIDs.remove(id)
        syncPlaylistToEngine()
    }

    func slicePlaylistClips(atBeat beat: Double, trackIndex: Int? = nil) {
        var out: [PlaylistClipModel] = []
        var changed = false
        for clip in playlistClips {
            let matchTrack = (trackIndex == nil || trackIndex == clip.trackIndex)
            if matchTrack && beat > clip.startBeat + 0.125 && beat < clip.endBeat - 0.125 {
                changed = true
                let leftDur = beat - clip.startBeat
                let rightDur = clip.endBeat - beat
                var left = clip
                left.durationBeats = leftDur
                var right = PlaylistClipModel(
                    trackIndex: clip.trackIndex,
                    startBeat: beat,
                    durationBeats: rightDur,
                    offsetBeats: clip.offsetBeats + leftDur,
                    title: clip.title,
                    color: clip.color,
                    muted: clip.muted,
                    kind: clip.kind,
                    fadeInBeats: 0,
                    fadeOutBeats: clip.fadeOutBeats,
                    gain: clip.gain,
                    playbackRate: clip.playbackRate,
                    stretchMode: clip.stretchMode,
                    reverse: clip.reverse,
                    normalize: clip.normalize,
                    waveformPeaks: clip.waveformPeaks,
                    autoMinRange: clip.autoMinRange,
                    autoMaxRange: clip.autoMaxRange,
                    autoPoints: clip.autoPoints.compactMap { pt in
                        let shifted = pt.beatOffset - leftDur
                        return shifted >= 0 ? AutomationPointModel(beatOffset: shifted, value: pt.value, tension: pt.tension, curveMode: pt.curveMode) : nil
                    }
                )
                if case .automation = right.kind, right.autoPoints.isEmpty {
                    let val = clip.evaluateCurve(atRelBeat: leftDur)
                    right.autoPoints = [
                        AutomationPointModel(beatOffset: 0, value: val),
                        AutomationPointModel(beatOffset: rightDur, value: val)
                    ]
                }
                out.append(left)
                out.append(right)
            } else {
                out.append(clip)
            }
        }
        if changed {
            playlistClips = out
            syncPlaylistToEngine()
        }
    }

    func makeUniquePlaylistClip(id: UUID) {
        guard let idx = playlistClips.firstIndex(where: { $0.id == id }) else { return }
        let clip = playlistClips[idx]
        if case .pattern(let srcPatID) = clip.kind {
            let nextID = (patterns.map(\.id).max() ?? 0) + 1
            let srcName = patterns.first(where: { $0.id == srcPatID })?.name ?? "Pattern \(srcPatID)"
            patterns.append(PatternItem(id: nextID, name: "\(srcName) #\(nextID)", color: clip.color))
            for i in 0..<channels.count {
                channels[i].patternSteps[nextID] = channels[i].readSteps(for: srcPatID)
                channels[i].patternNotes[nextID] = channels[i].readNotes(for: srcPatID).map { n in
                    PianoNoteModel(
                        startBeat: n.startBeat, durationBeats: n.durationBeats, midiNote: n.midiNote,
                        velocity: n.velocity, pan: n.pan, releaseScale: n.releaseScale, modX: n.modX,
                        modY: n.modY, finePitchCents: n.finePitchCents, colorGroup: n.colorGroup,
                        isSlide: n.isSlide, isPorta: n.isPorta, muted: n.muted
                    )
                }
            }
            playlistClips[idx].kind = .pattern(patternID: nextID)
            playlistClips[idx].title = "\(srcName) #\(nextID)"
            syncPlaylistToEngine()
        }
    }

    func addTimeMarker(name: String, atBeat beat: Double) {
        let palette: [Color] = [OpenRoomTheme.amber, OpenRoomTheme.cyan, OpenRoomTheme.emerald, OpenRoomTheme.violet, OpenRoomTheme.magenta]
        let color = palette[timeMarkers.count % palette.count]
        timeMarkers.append(TimeMarkerModel(beat: max(0, beat), name: name, color: color))
        timeMarkers.sort { $0.beat < $1.beat }
    }

    // MARK: - Phase 5: Mixer Track, Routing/Sidechain & 10-Slot FX Operations

    func updateMixerTrack(_ trackIndex: Int, _ mutate: (inout MixerTrackModel) -> Void) {
        guard trackIndex >= 0 && trackIndex < mixerTracks.count else { return }
        mutate(&mixerTracks[trackIndex])
        if let engine {
            or_engine_set_mixer_track(engine, Int32(trackIndex), mixerTracks[trackIndex].toCParams())
        }
    }

    func toggleMixerSolo(_ trackIndex: Int) {
        guard trackIndex > 0 && trackIndex < mixerTracks.count else { return }
        let next = !mixerTracks[trackIndex].soloed
        for i in 1..<mixerTracks.count {
            mixerTracks[i].soloed = (i == trackIndex) ? next : false
            if let engine {
                or_engine_set_mixer_track(engine, Int32(i), mixerTracks[i].toCParams())
            }
        }
    }

    func setMixerSend(srcTrack: Int, sendSlot: Int, destTrack: Int, amount: Float, isSidechain: Bool) {
        guard srcTrack > 0 && srcTrack < mixerTracks.count && sendSlot >= 0 && sendSlot < 4 else { return }
        mixerTracks[srcTrack].sends[sendSlot] = MixerSendModel(destTrack: destTrack, amount: amount, isSidechain: isSidechain)
        if let engine {
            or_engine_set_mixer_send(engine, Int32(srcTrack), Int32(sendSlot), Int32(destTrack), amount, isSidechain)
        }
    }

    func addOrUpdateSend(srcTrack: Int, destTrack: Int, amount: Float, isSidechain: Bool) {
        guard srcTrack > 0 && srcTrack < mixerTracks.count && destTrack >= 0 && destTrack < mixerTracks.count && srcTrack != destTrack else { return }
        if let existing = mixerTracks[srcTrack].sends.firstIndex(where: { $0.destTrack == destTrack }) {
            setMixerSend(srcTrack: srcTrack, sendSlot: existing, destTrack: destTrack, amount: amount, isSidechain: isSidechain)
        } else if let free = mixerTracks[srcTrack].sends.firstIndex(where: { $0.destTrack < 0 }) {
            setMixerSend(srcTrack: srcTrack, sendSlot: free, destTrack: destTrack, amount: amount, isSidechain: isSidechain)
        }
    }

    func removeMixerSend(srcTrack: Int, sendSlot: Int) {
        setMixerSend(srcTrack: srcTrack, sendSlot: sendSlot, destTrack: -1, amount: 0, isSidechain: false)
    }

    func setMixerFXType(trackIndex: Int, slotIndex: Int, type: FXTypeOption) {
        guard trackIndex >= 0 && trackIndex < mixerTracks.count && slotIndex >= 0 && slotIndex < 10 else { return }
        var slot = FXSlotModel(type: type, bypass: false, wetDry: type == .reverb || type == .delay ? 0.35 : 1.0)
        if type == .compLimiter {
            slot.compMode = (trackIndex == 0) ? 0 : 1
        }
        mixerTracks[trackIndex].fxSlots[slotIndex] = slot
        if let engine {
            or_engine_set_mixer_fx_slot(engine, Int32(trackIndex), Int32(slotIndex), slot.toCParams())
        }
        if type != .none {
            openFXEditor = OpenFXEditorRef(trackIndex: trackIndex, slotIndex: slotIndex)
        } else if openFXEditor == OpenFXEditorRef(trackIndex: trackIndex, slotIndex: slotIndex) {
            openFXEditor = nil
        }
    }

    func updateMixerFXSlot(trackIndex: Int, slotIndex: Int, _ mutate: (inout FXSlotModel) -> Void) {
        guard trackIndex >= 0 && trackIndex < mixerTracks.count && slotIndex >= 0 && slotIndex < 10 else { return }
        mutate(&mixerTracks[trackIndex].fxSlots[slotIndex])
        if let engine {
            or_engine_set_mixer_fx_slot(engine, Int32(trackIndex), Int32(slotIndex), mixerTracks[trackIndex].fxSlots[slotIndex].toCParams())
        }
    }

    func moveMixerFXSlot(trackIndex: Int, from: Int, to: Int) {
        guard trackIndex >= 0 && trackIndex < mixerTracks.count && from >= 0 && from < 10 && to >= 0 && to < 10 && from != to else { return }
        mixerTracks[trackIndex].fxSlots.swapAt(from, to)
        if let engine {
            or_engine_swap_mixer_fx_slots(engine, Int32(trackIndex), Int32(from), Int32(to))
        }
    }

    func loadMixerTrackPreset(trackIndex: Int, presetName: String) {
        guard trackIndex >= 0 && trackIndex < mixerTracks.count else { return }
        for s in 0..<10 {
            setMixerFXType(trackIndex: trackIndex, slotIndex: s, type: .none)
        }
        switch presetName {
        case "Drum Punch":
            setMixerFXType(trackIndex: trackIndex, slotIndex: 0, type: .parametricEQ)
            updateMixerFXSlot(trackIndex: trackIndex, slotIndex: 0) { $0.eqBands[1].gainDb = 3.0; $0.eqBands[5].gainDb = 2.5 }
            setMixerFXType(trackIndex: trackIndex, slotIndex: 1, type: .compLimiter)
            updateMixerFXSlot(trackIndex: trackIndex, slotIndex: 1) { $0.compMode = 1; $0.compThresholdDb = -10; $0.compRatio = 4.0; $0.compAttackMs = 12 }
        case "808 Warmth":
            setMixerFXType(trackIndex: trackIndex, slotIndex: 0, type: .waveShaper)
            updateMixerFXSlot(trackIndex: trackIndex, slotIndex: 0) { $0.wsMode = 2; $0.wsDrive = 0.45; $0.wetDry = 0.45 }
            setMixerFXType(trackIndex: trackIndex, slotIndex: 1, type: .compLimiter)
            updateMixerFXSlot(trackIndex: trackIndex, slotIndex: 1) { $0.compMode = 1; $0.compThresholdDb = -16; $0.compRatio = 6; $0.compUseSidechain = true }
        case "Ambient Space":
            setMixerFXType(trackIndex: trackIndex, slotIndex: 0, type: .delay)
            updateMixerFXSlot(trackIndex: trackIndex, slotIndex: 0) { $0.dlyBeats = 0.75; $0.dlyFeedback = 0.45; $0.wetDry = 0.30 }
            setMixerFXType(trackIndex: trackIndex, slotIndex: 1, type: .reverb)
            updateMixerFXSlot(trackIndex: trackIndex, slotIndex: 1) { $0.revRoomSize = 0.85; $0.wetDry = 0.42 }
        case "Master Glue":
            setMixerFXType(trackIndex: trackIndex, slotIndex: 0, type: .parametricEQ)
            updateMixerFXSlot(trackIndex: trackIndex, slotIndex: 0) { $0.eqBands[0].gainDb = 1.5; $0.eqBands[6].gainDb = 1.8 }
            setMixerFXType(trackIndex: trackIndex, slotIndex: 1, type: .compLimiter)
            updateMixerFXSlot(trackIndex: trackIndex, slotIndex: 1) { $0.compMode = 0; $0.compThresholdDb = -1.0; $0.compReleaseMs = 80 }
        default:
            break
        }
        openFXEditor = nil
    }

    // MARK: - Phase 6: Open Synth, Drum Pad Rack, Loop Slicer, Layer, Edison & Analyzers

    func updateOpenSynthSettings(channelID: UUID, _ mutate: (inout OpenSynthSettings) -> Void) {
        guard let idx = channelIndex(for: channelID) else { return }
        mutate(&channels[idx].openSynthSettings)
        if let engine {
            or_engine_set_open_synth_params(engine, Int32(idx), channels[idx].openSynthSettings.toCParams())
        }
    }

    func updateDrumPad(channelID: UUID, padIndex: Int, sampleURL: URL? = nil, volume: Float? = nil, pan: Float? = nil, pitchSt: Float? = nil, cutGroup: Int? = nil) {
        guard let idx = channelIndex(for: channelID), padIndex >= 0 && padIndex < 16 else { return }
        if let sampleURL {
            channels[idx].drumPads[padIndex].samplePath = sampleURL.path
            channels[idx].drumPads[padIndex].name = sampleURL.deletingPathExtension().lastPathComponent
        }
        if let volume { channels[idx].drumPads[padIndex].volume = volume }
        if let pan { channels[idx].drumPads[padIndex].pan = pan }
        if let pitchSt { channels[idx].drumPads[padIndex].pitchSemitones = pitchSt }
        if let cutGroup { channels[idx].drumPads[padIndex].cutGroup = cutGroup }
        let pad = channels[idx].drumPads[padIndex]
        if let engine {
            _ = (pad.samplePath ?? "").withCString { cPath in
                or_engine_load_drum_pad_sample(engine, Int32(idx), Int32(padIndex), cPath, pad.volume, pad.pan, pad.pitchSemitones, Int32(pad.cutGroup))
            }
        }
    }

    func autoSliceChannel(channelID: UUID, count: Int) {
        guard let idx = channelIndex(for: channelID) else { return }
        let n = min(max(count, 2), 16)
        channels[idx].sliceRegions = (0..<n).map { i in
            SliceRegionModel(index: i, startNorm: Float(i) / Float(n), endNorm: Float(i + 1) / Float(n))
        }
        syncSlicerRegions(index: idx)
    }

    func updateSlicePitch(channelID: UUID, sliceIndex: Int, pitchSt: Float) {
        guard let idx = channelIndex(for: channelID), sliceIndex >= 0 && sliceIndex < channels[idx].sliceRegions.count else { return }
        channels[idx].sliceRegions[sliceIndex].pitchSemitones = pitchSt
        syncSlicerRegions(index: idx)
    }

    func dumpSlicesToPianoRoll(channelID: UUID) {
        guard let idx = channelIndex(for: channelID) else { return }
        selectedChannelID = channelID
        let count = channels[idx].sliceRegions.count
        let stepBeats = 4.0 / Double(max(1, count))
        let notes = (0..<count).map { s in
            PianoNoteModel(startBeat: Double(s) * stepBeats, durationBeats: stepBeats * 0.92, midiNote: UInt8(60 + s), velocity: 0.88)
        }
        setActiveChannelNotes(notes, recordUndo: true)
        visibleWindows.insert(.pianoRoll)
        activeWindow = .pianoRoll
    }

    func toggleLayerChild(layerChannelID: UUID, childIndex: Int) {
        guard let idx = channelIndex(for: layerChannelID), childIndex != idx else { return }
        if channels[idx].layerChildIndices.contains(childIndex) {
            channels[idx].layerChildIndices.remove(childIndex)
        } else {
            channels[idx].layerChildIndices.insert(childIndex)
        }
        syncLayerConfig(index: idx)
    }

    func setLayerSplitZones(layerChannelID: UUID, split: Bool) {
        guard let idx = channelIndex(for: layerChannelID) else { return }
        channels[idx].layerSplitZones = split
        syncLayerConfig(index: idx)
    }

    private func syncLayerConfig(index i: Int) {
        guard let engine, i >= 0 && i < channels.count else { return }
        var mask: UInt32 = 0
        for c in channels[i].layerChildIndices where c >= 0 && c < 32 { mask |= (1 << UInt32(c)) }
        or_engine_set_layer_config(engine, Int32(i), mask, channels[i].layerSplitZones)
    }

    // MARK: - Edison Recorder & Audio Editor

    func toggleEdisonRecording() {
        guard let engine else { return }
        if edisonRecording {
            edisonRecording = false
            or_engine_edison_set_recording(engine, false)
            let rem = Int(or_engine_edison_drain(engine, &tmpEdisonL, &tmpEdisonR, 8192))
            if rem > 0 {
                edisonLeft.append(contentsOf: tmpEdisonL[0..<rem])
                edisonRight.append(contentsOf: tmpEdisonR[0..<rem])
            }
            recomputeEdisonPeaks()
        } else {
            edisonLeft.removeAll()
            edisonRight.removeAll()
            edisonPeaks.removeAll()
            edisonSelStart = 0.0
            edisonSelEnd = 1.0
            edisonRecording = true
            or_engine_edison_set_recording(engine, true)
        }
    }

    func recomputeEdisonPeaks() {
        let n = edisonLeft.count
        guard n > 0 else { edisonPeaks = []; return }
        let bins = 128
        var out = [Float](repeating: 0, count: bins)
        let perBin = max(1, n / bins)
        for b in 0..<bins {
            let s = b * perBin
            let e = min(n, s + perBin)
            var pk: Float = 0
            for i in s..<e {
                let m = 0.5 * (abs(edisonLeft[i]) + abs(edisonRight[i]))
                if m > pk { pk = m }
            }
            out[b] = pk
        }
        edisonPeaks = out
    }

    func edisonTrimToSelection() {
        let n = edisonLeft.count
        guard n > 64 else { return }
        let i0 = max(0, min(n - 1, Int(edisonSelStart * Double(n))))
        let i1 = max(i0 + 32, min(n, Int(edisonSelEnd * Double(n))))
        edisonLeft = Array(edisonLeft[i0..<i1])
        edisonRight = Array(edisonRight[i0..<i1])
        edisonSelStart = 0; edisonSelEnd = 1
        recomputeEdisonPeaks()
    }

    func edisonNormalize() {
        let pk = max(edisonLeft.map(abs).max() ?? 0, edisonRight.map(abs).max() ?? 0)
        guard pk > 0.0005 else { return }
        let g: Float = 0.95 / pk
        for i in edisonLeft.indices { edisonLeft[i] *= g; edisonRight[i] *= g }
        recomputeEdisonPeaks()
    }

    func edisonFade(isIn: Bool) {
        let n = edisonLeft.count
        guard n > 64 else { return }
        let len = min(n, max(64, n / 4))
        for i in 0..<len {
            let t = Float(i) / Float(len)
            let idx = isIn ? i : (n - 1 - i)
            edisonLeft[idx] *= t
            edisonRight[idx] *= t
        }
        recomputeEdisonPeaks()
    }

    func edisonReverse() {
        edisonLeft.reverse()
        edisonRight.reverse()
        recomputeEdisonPeaks()
    }

    func edisonExportTo(destination: String) {
        guard !edisonLeft.isEmpty else { return }
        let dir = FactoryPackGenerator.factoryRootURL.deletingLastPathComponent().appendingPathComponent("Recorded", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("Edison_Take_\(Int(Date().timeIntervalSince1970)).wav")
        Self.writeFloatWav(url: url, left: edisonLeft, right: edisonRight, sampleRate: UInt32(sampleRate))
        rescanBrowserFiles()
        if destination == "sampler" {
            addChannel(type: .sampler, sampleURL: url)
        } else if destination == "playlist" {
            let trackIdx = min(3, max(0, playlistTracks.count - 1))
            addPlaylistClip(trackIndex: trackIdx, startBeat: playlistSnap.floorSnap(ppqPosition), kind: .audio(filePath: url.path))
        } else {
            auditionSample(url: url)
        }
    }

    static func writeFloatWav(url: URL, left: [Float], right: [Float], sampleRate: UInt32) {
        let frames = min(left.count, right.count)
        let dataSize = UInt32(frames * 4)
        var data = Data(capacity: Int(44 + dataSize))
        func put<T: FixedWidthInteger>(_ v: T) { var le = v.littleEndian; Swift.withUnsafeBytes(of: &le) { data.append(contentsOf: $0) } }
        data.append(contentsOf: "RIFF".utf8); put(UInt32(36 + dataSize))
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8); put(UInt32(16)); put(UInt16(1)); put(UInt16(2))
        put(sampleRate); put(sampleRate * 4); put(UInt16(4)); put(UInt16(16))
        data.append(contentsOf: "data".utf8); put(dataSize)
        for i in 0..<frames {
            put(Int16(max(-1, min(1, left[i])) * 32767.0))
            put(Int16(max(-1, min(1, right[i])) * 32767.0))
        }
        try? data.write(to: url, options: .atomic)
    }

    // MARK: - Live Analyzer Metrics (Phase Correlation, LUFS, Chromatic Tuner)

    private func computeLiveAnalyzerMetrics() {
        let n = min(stereoScopeL.count, stereoScopeR.count)
        guard n > 16 else { return }

        var sumLR: Double = 0, sumL2: Double = 0, sumR2: Double = 0, sumMono2: Double = 0
        for i in 0..<n {
            let l = Double(stereoScopeL[i]), r = Double(stereoScopeR[i])
            sumLR += l * r; sumL2 += l * l; sumR2 += r * r
            let m = 0.5 * (l + r)
            sumMono2 += m * m
        }
        let denom = sqrt(sumL2 * sumR2)
        phaseCorrelation = denom > 1e-7 ? Float(sumLR / denom) : 1.0

        let rms = sqrt(sumMono2 / Double(n))
        lufsMomentary = rms > 1e-5 ? Float(20.0 * log10(rms) - 0.691) : -60.0

        // Autocorrelation Chromatic Tuner (on 2x-decimated scope rate -> sampleRate / 2)
        guard rms > 0.015 else {
            tunerNoteName = "---"; tunerCents = 0; tunerFreqHz = 0
            return
        }
        let effSr = sampleRate * 0.5
        let minLag = max(8, Int(effSr / 1200.0))
        let maxLag = min(n / 2, Int(effSr / 55.0))
        var bestLag = 0
        var bestCorr: Double = 0
        for lag in minLag..<maxLag {
            var c: Double = 0
            for i in 0..<(n - lag) {
                let a = Double(stereoScopeL[i] + stereoScopeR[i])
                let b = Double(stereoScopeL[i + lag] + stereoScopeR[i + lag])
                c += a * b
            }
            if c > bestCorr { bestCorr = c; bestLag = lag }
        }
        if bestLag > 0 {
            let freq = effSr / Double(bestLag)
            let midiFloat = 69.0 + 12.0 * log2(freq / 440.0)
            let nearest = Int(midiFloat.rounded())
            if nearest >= 24 && nearest <= 108 {
                tunerFreqHz = Float(freq)
                tunerNoteName = midiNoteName(UInt8(nearest))
                tunerCents = Float((midiFloat - Double(nearest)) * 100.0)
            }
        }
    }

    func toggleWindow(_ id: StudioWindowID) {
        if visibleWindows.contains(id) {
            if activeWindow == id && visibleWindows.count > 1 {
                visibleWindows.remove(id)
            } else {
                activeWindow = id
            }
        } else {
            visibleWindows.insert(id)
            activeWindow = id
        }
    }

    var formattedTimecode: String {
        let totalSec = sampleRate > 0 ? Double(samplePosition) / sampleRate : 0.0
        let mins = Int(totalSec) / 60
        let secs = Int(totalSec) % 60
        let centis = Int((totalSec - floor(totalSec)) * 100.0)
        return String(format: "%02d:%02d.%02d", mins, secs, centis)
    }

    private static func currentResidentMemoryMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        let result: kern_return_t = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0.0 }
        return Double(info.resident_size) / (1024.0 * 1024.0)
    }

    // MARK: - Phase 7: CoreMIDI Bindings, .orp Save/Load + Auto-Backup, Offline Multi-Format Export

    private func setupMIDIBindings() {
        midiManager.onNoteOn = { [weak self] note, vel in
            self?.noteOn(note, velocity: vel)
        }
        midiManager.onNoteOff = { [weak self] note in
            self?.noteOff(note)
        }
        midiManager.onApplyTarget = { [weak self] target, norm in
            guard let self else { return }
            switch target {
            case .masterVolume:
                self.setMasterVolume(norm * 1.25)
            case .masterPitch:
                self.setMasterPitch((norm - 0.5) * 24.0)
            case .bpm:
                self.setBpm(60.0 + Double(norm) * 140.0)
            case .globalSwing:
                self.setGlobalSwing(norm)
            case .channelVolume:
                if let id = self.selectedChannelID {
                    self.updateChannelMix(channelID: id, volume: norm * 1.25)
                }
            case .channelPan:
                if let id = self.selectedChannelID {
                    self.updateChannelMix(channelID: id, pan: norm * 2.0 - 1.0)
                }
            case .mixerVolume:
                self.updateMixerTrack(self.selectedMixerTrackIndex) { $0.volume = norm * 1.25 }
            case .openSynthCutoff:
                if let id = self.selectedChannelID {
                    self.updateOpenSynthSettings(channelID: id) { $0.filterCutoff = max(0.05, norm) }
                }
            }
        }
    }

    private func startAutoBackupTimer() {
        autoBackupTimer = Timer.scheduledTimer(withTimeInterval: 300.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.performAutoBackup()
            }
        }
    }

    func performAutoBackup() {
        let doc = buildProjectDocument()
        if let url = ProjectSerializer.writeAutoBackup(doc) {
            projectStatusMessage = "Auto-backed up (\(url.lastPathComponent))"
        }
    }

    func buildProjectDocument() -> ORProjectDocument {
        let savedPatterns = patterns.map { ORProjectDocument.SavedPattern(id: $0.id, name: $0.name) }
        let savedChannels = channels.map { ch -> ORProjectDocument.SavedChannel in
            var sMap: [Int: [ORProjectDocument.SavedStep]] = [:]
            for (patID, arr) in ch.patternSteps {
                sMap[patID] = arr.map {
                    ORProjectDocument.SavedStep(
                        active: $0.active, note: $0.note, velocity: $0.velocity,
                        pan: $0.pan, releaseScale: $0.releaseScale, modX: $0.modX,
                        finePitch: $0.finePitch, shift: $0.shift
                    )
                }
            }
            var nMap: [Int: [ORProjectDocument.SavedPianoNote]] = [:]
            for (patID, arr) in ch.patternNotes {
                nMap[patID] = arr.map {
                    ORProjectDocument.SavedPianoNote(
                        startBeat: $0.startBeat, durationBeats: $0.durationBeats, midiNote: $0.midiNote,
                        velocity: $0.velocity, pan: $0.pan, releaseScale: $0.releaseScale,
                        modX: $0.modX, modY: $0.modY, finePitchCents: $0.finePitchCents,
                        colorGroup: Int($0.colorGroup), isSlide: $0.isSlide, isPorta: $0.isPorta, muted: $0.muted
                    )
                }
            }
            return ORProjectDocument.SavedChannel(
                name: ch.name, typeRaw: ch.type.rawValue, muted: ch.muted, soloed: ch.soloed,
                volume: ch.volume, pan: ch.pan, mixerTrack: ch.mixerTrack, stepLength: ch.stepLength,
                cutGroup: ch.cutGroup, cutByGroup: ch.cutByGroup, swingMix: ch.swingMix,
                samplePath: ch.samplePath, stepsByPattern: sMap, pianoNotesByPattern: nMap
            )
        }
        let savedClips = playlistClips.map { clip -> ORProjectDocument.SavedPlaylistClip in
            var kindRaw = "pattern"
            var patID: Int? = nil
            var audioPath: String? = nil
            switch clip.kind {
            case .pattern(let pid): kindRaw = "pattern"; patID = pid
            case .audio(let path): kindRaw = "audio"; audioPath = path
            case .automation(let target): kindRaw = "auto:\(target.rawValue)"
            }
            return ORProjectDocument.SavedPlaylistClip(
                kindRaw: kindRaw, title: clip.title, trackIndex: clip.trackIndex,
                startBeat: clip.startBeat, durationBeats: clip.durationBeats,
                patternID: patID, audioFilePath: audioPath, gain: clip.gain,
                fadeInBeats: clip.fadeInBeats, fadeOutBeats: clip.fadeOutBeats,
                playbackRate: clip.playbackRate, reverse: clip.reverse, muted: clip.muted
            )
        }
        let savedMarkers = timeMarkers.map { ORProjectDocument.SavedMarker(name: $0.name, beat: $0.beat) }
        let savedMixer = mixerTracks.prefix(20).map { t in
            ORProjectDocument.SavedMixerTrack(
                index: t.index, name: t.name, volume: t.volume, pan: t.pan,
                stereoSep: t.stereoSep, polarityInvert: t.polarityInvert, swapLR: t.swapLR,
                muted: t.muted, soloed: t.soloed, routeToMaster: t.routeToMaster,
                eqLowDB: t.eqLowDb, eqMidDB: t.eqMidDb, eqHighDB: t.eqHighDb, pdcMs: Float(t.pdcDelaySamples)
            )
        }
        return ORProjectDocument(
            savedAtISO: ISO8601DateFormatter().string(from: Date()),
            bpm: bpm,
            timeSignatureRaw: timeSignature.rawValue,
            globalSwing: globalSwing,
            masterVolume: masterVolume,
            masterPitch: masterPitch,
            transportModeRaw: transportMode.rawValue,
            selectedPatternID: selectedPatternID,
            rackVisibleSteps: rackVisibleSteps,
            patterns: savedPatterns,
            channels: savedChannels,
            playlistClips: savedClips,
            playlistMarkers: savedMarkers,
            mixerTracks: savedMixer,
            midiMappings: midiManager.mappings
        )
    }

    func applyProjectDocument(_ doc: ORProjectDocument) {
        stopTransport()
        setBpm(doc.bpm)
        if let ts = TimeSignaturePreset(rawValue: doc.timeSignatureRaw) { setTimeSignature(ts) }
        setGlobalSwing(doc.globalSwing)
        setMasterVolume(doc.masterVolume)
        setMasterPitch(doc.masterPitch)
        if let mode = TransportMode(rawValue: doc.transportModeRaw) { setTransportMode(mode) }
        rackVisibleSteps = doc.rackVisibleSteps
        midiManager.mappings = doc.midiMappings

        if !doc.patterns.isEmpty {
            let palette: [Color] = [OpenRoomTheme.amber, OpenRoomTheme.cyan, OpenRoomTheme.violet, OpenRoomTheme.emerald]
            patterns = doc.patterns.enumerated().map { idx, p in
                PatternItem(id: p.id, name: p.name, color: palette[idx % palette.count])
            }
        }
        selectedPatternID = doc.selectedPatternID

        if !doc.channels.isEmpty {
            let palette: [Color] = [OpenRoomTheme.amber, OpenRoomTheme.magenta, OpenRoomTheme.cyan, OpenRoomTheme.violet, OpenRoomTheme.emerald]
            channels = doc.channels.enumerated().map { idx, sc in
                var ch = ChannelModel(
                    name: sc.name,
                    type: ChannelTypeOption(rawValue: sc.typeRaw) ?? .sampler,
                    color: palette[idx % palette.count],
                    volume: sc.volume,
                    pan: sc.pan,
                    mixerTrack: sc.mixerTrack
                )
                ch.muted = sc.muted
                ch.soloed = sc.soloed
                ch.stepLength = sc.stepLength
                ch.cutGroup = sc.cutGroup
                ch.cutByGroup = sc.cutByGroup
                ch.swingMix = sc.swingMix
                ch.samplePath = sc.samplePath
                ch.sampleName = sc.samplePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "No sample loaded"
                for (patID, arr) in sc.stepsByPattern {
                    ch.patternSteps[patID] = arr.map {
                        StepData(active: $0.active, note: $0.note, velocity: $0.velocity, pan: $0.pan,
                                 releaseScale: $0.releaseScale, modX: $0.modX, finePitch: $0.finePitch, shift: $0.shift)
                    }
                }
                for (patID, arr) in sc.pianoNotesByPattern {
                    ch.patternNotes[patID] = arr.map {
                        PianoNoteModel(startBeat: $0.startBeat, durationBeats: $0.durationBeats, midiNote: $0.midiNote,
                                       velocity: $0.velocity, pan: $0.pan, releaseScale: $0.releaseScale,
                                       modX: $0.modX, modY: $0.modY, finePitchCents: $0.finePitchCents,
                                       colorGroup: UInt8($0.colorGroup), isSlide: $0.isSlide, isPorta: $0.isPorta, muted: $0.muted)
                    }
                }
                return ch
            }
            selectedChannelID = channels.first?.id
        }

        for st in doc.mixerTracks where st.index >= 0 && st.index < mixerTracks.count {
            mixerTracks[st.index].name = st.name
            mixerTracks[st.index].volume = st.volume
            mixerTracks[st.index].pan = st.pan
            mixerTracks[st.index].stereoSep = st.stereoSep
            mixerTracks[st.index].polarityInvert = st.polarityInvert
            mixerTracks[st.index].swapLR = st.swapLR
            mixerTracks[st.index].muted = st.muted
            mixerTracks[st.index].soloed = st.soloed
            mixerTracks[st.index].routeToMaster = st.routeToMaster
            mixerTracks[st.index].eqLowDb = st.eqLowDB
            mixerTracks[st.index].eqMidDb = st.eqMidDB
            mixerTracks[st.index].eqHighDb = st.eqHighDB
            mixerTracks[st.index].pdcDelaySamples = Int(st.pdcMs)
        }

        syncAllChannelsToEngine()
        syncAllMixerToEngine()
        syncPlaylistToEngine()
    }

    func saveProjectInteractive(saveAs: Bool = false) {
        if !saveAs, let existing = currentProjectURL {
            do {
                try ProjectSerializer.save(buildProjectDocument(), to: existing)
                projectStatusMessage = "Saved \(existing.lastPathComponent)"
            } catch {
                projectStatusMessage = "Save failed: \(error.localizedDescription)"
            }
            return
        }

        let panel = NSSavePanel()
        panel.title = "Save Open Room Project"
        panel.nameFieldStringValue = currentProjectURL?.lastPathComponent ?? "Untitled.orp"
        panel.allowedFileTypes = ["orp"]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try ProjectSerializer.save(buildProjectDocument(), to: url)
                currentProjectURL = url
                projectStatusMessage = "Saved \(url.lastPathComponent)"
            } catch {
                projectStatusMessage = "Save failed: \(error.localizedDescription)"
            }
        }
    }

    func loadProjectInteractive() {
        let panel = NSOpenPanel()
        panel.title = "Open Room Project (.orp)"
        panel.allowedFileTypes = ["orp", "json"]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let doc = try ProjectSerializer.load(from: url)
                applyProjectDocument(doc)
                currentProjectURL = url
                projectStatusMessage = "Loaded \(url.lastPathComponent)"
            } catch {
                projectStatusMessage = "Load failed: \(error.localizedDescription)"
            }
        }
    }

    func exportAudioInteractive(options: AudioExportOptions, completion: @escaping (String) -> Void) {
        guard let engine else {
            completion("Audio engine not initialized")
            return
        }

        let panel = NSSavePanel()
        panel.title = options.splitMixerTracks ? "Export Split Mixer Stems (Base Name)" : "Export Audio"
        panel.nameFieldStringValue = "OpenRoom_Mix.\(options.format.fileExtension)"
        panel.allowedFileTypes = [options.format.fileExtension]
        guard panel.runModal() == .OK, let targetURL = panel.url else {
            completion("Export cancelled")
            return
        }

        let wasRunning = isEngineRunning
        if wasRunning { or_engine_stop(engine) }
        defer {
            if wasRunning { _ = or_engine_start(engine) }
        }

        do {
            if !options.splitMixerTracks {
                let rendered = AudioExporter.renderOfflineStereo(
                    enginePtr: engine,
                    sampleRate: sampleRate,
                    bpm: bpm,
                    durationBeats: options.durationBeats,
                    tailSeconds: options.tailSeconds,
                    normalize: options.normalize
                )
                try AudioExporter.writeAudioFile(
                    url: targetURL,
                    left: rendered.left,
                    right: rendered.right,
                    sampleRate: sampleRate,
                    format: options.format
                )
                completion("Exported \(targetURL.lastPathComponent) (\(rendered.left.count) frames)")
            } else {
                // Export Master + each active Mixer Insert track separately!
                let baseDir = targetURL.deletingLastPathComponent()
                let baseName = targetURL.deletingPathExtension().lastPathComponent
                let ext = options.format.fileExtension

                let activeTrackIndices = Array(Set(channels.map(\.mixerTrack).filter { $0 > 0 })).sorted()
                var exportedCount = 0

                // 1. Master stem
                let masterRender = AudioExporter.renderOfflineStereo(
                    enginePtr: engine, sampleRate: sampleRate, bpm: bpm,
                    durationBeats: options.durationBeats, tailSeconds: options.tailSeconds, normalize: options.normalize
                )
                try AudioExporter.writeAudioFile(
                    url: baseDir.appendingPathComponent("\(baseName)_00_Master.\(ext)"),
                    left: masterRender.left, right: masterRender.right,
                    sampleRate: sampleRate, format: options.format
                )
                exportedCount += 1

                // 2. Individual Mixer Track stems
                let savedSolos = mixerTracks.map(\.soloed)
                for trIdx in activeTrackIndices where trIdx < mixerTracks.count {
                    for i in 1..<mixerTracks.count {
                        mixerTracks[i].soloed = (i == trIdx)
                    }
                    syncAllMixerToEngine()
                    let stem = AudioExporter.renderOfflineStereo(
                        enginePtr: engine, sampleRate: sampleRate, bpm: bpm,
                        durationBeats: options.durationBeats, tailSeconds: options.tailSeconds, normalize: options.normalize
                    )
                    let safeName = mixerTracks[trIdx].name.replacingOccurrences(of: " ", with: "_")
                    let stemURL = baseDir.appendingPathComponent(String(format: "%@_%02d_%@.%@", baseName, trIdx, safeName, ext))
                    try AudioExporter.writeAudioFile(
                        url: stemURL, left: stem.left, right: stem.right,
                        sampleRate: sampleRate, format: options.format
                    )
                    exportedCount += 1
                }
                for i in 0..<mixerTracks.count { mixerTracks[i].soloed = savedSolos[i] }
                syncAllMixerToEngine()
                completion("Exported \(exportedCount) stems to \(baseDir.lastPathComponent)/")
            }
        } catch {
            completion("Export error: \(error.localizedDescription)")
        }
    }
}
