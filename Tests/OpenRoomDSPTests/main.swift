import Foundation
import OpenRoomDSP

var passed = 0
var failed = 0

func expect(_ condition: Bool, _ message: String, file: String = #fileID, line: Int = #line) {
    if condition {
        passed += 1
    } else {
        failed += 1
        fputs("FAIL [\(file):\(line)] \(message)\n", stderr)
    }
}

func runTest(_ name: String, _ body: () -> Void) {
    let beforeFail = failed
    body()
    if failed == beforeFail {
        print("  PASS: \(name)")
    } else {
        print("  FAIL: \(name)")
    }
}

func writeTestToneWav(path: String, freq: Double = 220.0, durationSec: Double = 0.25) {
    let sr: UInt32 = 48000
    let frames = Int(Double(sr) * durationSec)
    let dataSize = UInt32(frames * 4)
    var data = Data(capacity: Int(44 + dataSize))
    func appendLE<T: FixedWidthInteger>(_ v: T) {
        var le = v.littleEndian
        Swift.withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }
    data.append(contentsOf: "RIFF".utf8); appendLE(UInt32(36 + dataSize))
    data.append(contentsOf: "WAVE".utf8)
    data.append(contentsOf: "fmt ".utf8); appendLE(UInt32(16))
    appendLE(UInt16(1)); appendLE(UInt16(2)); appendLE(sr)
    appendLE(sr * 4); appendLE(UInt16(4)); appendLE(UInt16(16))
    data.append(contentsOf: "data".utf8); appendLE(dataSize)
    for i in 0..<frames {
        let s = sin(2.0 * Double.pi * freq * Double(i) / Double(sr)) * 0.8
        let q = Int16(s * 32767.0)
        appendLE(q); appendLE(q)
    }
    try? data.write(to: URL(fileURLWithPath: path))
}

print("=== Open Room DSP Test Suite (Phase 1 + Phase 2) ===")

runTest("Metronome produces sample-accurate downbeat & beat-2 transients") {
    guard let engine = or_engine_create(48000.0, 256) else { expect(false, "Engine nil"); return }
    defer { or_engine_destroy(engine) }

    or_engine_set_bpm(engine, 120.0)
    or_engine_set_time_signature(engine, 4, 4)
    or_engine_set_metronome_enabled(engine, true)
    or_engine_set_metronome_sound(engine, OR_METRO_WOODBLOCK)
    or_engine_set_playing(engine, true)

    var left = [Float](repeating: 0, count: 512)
    var right = [Float](repeating: 0, count: 512)
    or_engine_render_offline(engine, &left, &right, 512)

    let maxBeat1 = left.map(abs).max() ?? 0
    expect(maxBeat1 > 0.1, "Downbeat click must produce audible output")
    expect(left.allSatisfy { $0.isFinite }, "DSP output must never contain NaN/Inf")

    var dummyL = [Float](repeating: 0, count: 23488)
    var dummyR = [Float](repeating: 0, count: 23488)
    or_engine_render_offline(engine, &dummyL, &dummyR, 23488)

    or_engine_render_offline(engine, &left, &right, 512)
    let maxBeat2 = left.map(abs).max() ?? 0
    expect(maxBeat2 > 0.05, "Beat 2 click must trigger at 24,000 samples")
    expect(maxBeat1 > maxBeat2, "Downbeat accent should be louder than regular beat")

    let tAfter = or_engine_get_telemetry(engine)
    expect(tAfter.bar == 1 && tAfter.beat == 2, "Expected Bar 1 Beat 2")
}

runTest("Stop and rewind resets transport clock to 1:1:1") {
    guard let engine = or_engine_create(48000.0, 256) else { expect(false, "Engine nil"); return }
    defer { or_engine_destroy(engine) }

    or_engine_set_bpm(engine, 120.0)
    or_engine_set_playing(engine, true)
    var l = [Float](repeating: 0, count: 48000)
    var r = [Float](repeating: 0, count: 48000)
    or_engine_render_offline(engine, &l, &r, 48000)

    or_engine_stop_and_rewind(engine)
    or_engine_render_offline(engine, &l, &r, 256)

    let reset = or_engine_get_telemetry(engine)
    expect(!reset.is_playing && reset.sample_position == 0 && reset.bar == 1 && reset.beat == 1 && reset.step == 1, "Clock must reset cleanly")
}

runTest("Sampler loads WAV via ExtAudioFile, renders waveform peaks & plays steps") {
    let tmpWav = NSTemporaryDirectory() + "or_phase2_test_tone.wav"
    writeTestToneWav(path: tmpWav, freq: 110.0, durationSec: 0.35)
    defer { try? FileManager.default.removeItem(atPath: tmpWav) }

    guard let engine = or_engine_create(48000.0, 256) else { expect(false, "Engine nil"); return }
    defer { or_engine_destroy(engine) }

    or_engine_set_metronome_enabled(engine, false)
    or_engine_set_channel_count(engine, 1)
    or_engine_set_channel_config(engine, 0, OR_CHAN_SAMPLER, false, false, 0.9, 0.0, 1, 16, 1, 1, 1.0)
    let loaded = or_engine_load_channel_sample(engine, 0, tmpWav)
    expect(loaded, "ExtAudioFile must decode test WAV")

    var peaks = [Float](repeating: 0, count: 64)
    let gotBins = or_engine_get_channel_waveform(engine, 0, &peaks, 64)
    expect(gotBins == 64 && (peaks.max() ?? 0) > 0.5, "Waveform peak thumbnail must be non-zero")

    let stepOn = ORStepParams(active: true, note: 60, velocity: 0.95, pan: 0, release_scale: 1.0, mod_x: 1.0, fine_pitch: 0, shift: 0)
    or_engine_set_step(engine, 0, 0, stepOn)
    or_engine_set_playing(engine, true)

    var l = [Float](repeating: 0, count: 1024)
    var r = [Float](repeating: 0, count: 1024)
    or_engine_render_offline(engine, &l, &r, 1024)
    expect((l.map(abs).max() ?? 0) > 0.2, "Step 0 Sampler trigger must output decoded WAV audio")
}

runTest("Cut Group (Cut Itself) chokes prior voice cleanly") {
    let tmpWav = NSTemporaryDirectory() + "or_phase2_cut_test.wav"
    writeTestToneWav(path: tmpWav, freq: 65.4, durationSec: 0.8)
    defer { try? FileManager.default.removeItem(atPath: tmpWav) }

    guard let engine = or_engine_create(48000.0, 256) else { expect(false, "Engine nil"); return }
    defer { or_engine_destroy(engine) }

    or_engine_set_channel_count(engine, 1)
    or_engine_set_channel_config(engine, 0, OR_CHAN_SAMPLER, false, false, 0.9, 0.0, 1, 16, 1, 1, 1.0)
    expect(or_engine_load_channel_sample(engine, 0, tmpWav), "Loaded 808 test WAV")

    var l = [Float](repeating: 0, count: 512)
    var r = [Float](repeating: 0, count: 512)

    or_engine_channel_note_on(engine, 0, 60, 0.9)
    or_engine_render_offline(engine, &l, &r, 512)
    expect(or_engine_get_telemetry(engine).active_voices == 1, "First 808 voice active")

    // Trigger second 808 note in same Cut Group 1 -> first voice chokes within 3ms (144 samples)
    or_engine_channel_note_on(engine, 0, 63, 0.9)
    or_engine_render_offline(engine, &l, &r, 512)
    expect(or_engine_get_telemetry(engine).active_voices == 1, "Cut Group must choke previous voice down to 1 active voice")
}

runTest("3xOsc Synthesizer (with AM Ring Mod & SVF Filter) plays and releases cleanly") {
    guard let engine = or_engine_create(48000.0, 256) else { expect(false, "Engine nil"); return }
    defer { or_engine_destroy(engine) }

    or_engine_set_channel_count(engine, 1)
    or_engine_set_channel_config(engine, 0, OR_CHAN_THREE_OSC, false, false, 0.85, 0.0, 2, 16, 0, 0, 1.0)

    let o1 = OROscUnitParams(waveform: Int32(OR_OSC_SAW.rawValue), coarse_semitones: 0, fine_cents: 0, mix_level: 1.0, pan: -0.2, phase_offset: 0, stereo_detune: 0.05, invert_phase: false)
    let o2 = OROscUnitParams(waveform: Int32(OR_OSC_SQUARE.rawValue), coarse_semitones: -12, fine_cents: 5, mix_level: 0.5, pan: 0.2, phase_offset: 0.25, stereo_detune: -0.05, invert_phase: false)
    let o3 = OROscUnitParams(waveform: Int32(OR_OSC_SINE.rawValue), coarse_semitones: -24, fine_cents: 0, mix_level: 0.4, pan: 0, phase_offset: 0, stereo_detune: 0, invert_phase: false)
    let cfg = ORThreeOscParams(osc1: o1, osc2: o2, osc3: o3, am_osc3: true, filter_cutoff: 0.65, filter_res: 0.35, env_delay: 0, env_attack: 0.004, env_hold: 0, env_decay: 0.15, env_sustain: 0.6, env_release: 0.05)
    or_engine_set_three_osc_params(engine, 0, cfg)

    or_engine_channel_note_on(engine, 0, 60, 0.9)
    or_engine_channel_note_on(engine, 0, 67, 0.85)
    var l = [Float](repeating: 0, count: 1024)
    var r = [Float](repeating: 0, count: 1024)
    or_engine_render_offline(engine, &l, &r, 1024)

    expect((l.map(abs).max() ?? 0) > 0.05, "3xOsc must produce audible stereo synthesis")
    expect(l.allSatisfy { $0.isFinite }, "3xOsc output must be finite")
    expect(or_engine_get_telemetry(engine).active_voices == 2, "2 polyphonic 3xOsc voices active")

    or_engine_all_notes_off(engine)
    var tailL = [Float](repeating: 0, count: 12000)
    var tailR = [Float](repeating: 0, count: 12000)
    or_engine_render_offline(engine, &tailL, &tailR, 12000)
    expect(or_engine_get_telemetry(engine).active_voices == 0, "3xOsc voices must release to 0")
}

runTest("Swing & Graph Editor Shift delay even steps sample-accurately") {
    let tmpWav = NSTemporaryDirectory() + "or_phase2_swing_test.wav"
    writeTestToneWav(path: tmpWav, freq: 880.0, durationSec: 0.05)
    defer { try? FileManager.default.removeItem(atPath: tmpWav) }

    guard let engine = or_engine_create(48000.0, 256) else { expect(false, "Engine nil"); return }
    defer { or_engine_destroy(engine) }

    or_engine_set_bpm(engine, 120.0) // 1 step (16th) = 6,000 samples @ 48 kHz
    or_engine_set_metronome_enabled(engine, false)
    or_engine_set_swing(engine, 0.75) // Odd step index 1 delayed ~3,000 samples!
    or_engine_set_channel_count(engine, 1)
    or_engine_set_channel_config(engine, 0, OR_CHAN_SAMPLER, false, false, 0.9, 0.0, 1, 16, 0, 0, 1.0)
    expect(or_engine_load_channel_sample(engine, 0, tmpWav), "Loaded swing WAV")

    // Only activate step 1 (the 2nd 16th note, normally at sample 6,000)
    let step1 = ORStepParams(active: true, note: 60, velocity: 0.9, pan: 0, release_scale: 1.0, mod_x: 1.0, fine_pitch: 0, shift: 0)
    or_engine_set_step(engine, 0, 1, step1)
    or_engine_set_playing(engine, true)

    var l = [Float](repeating: 0, count: 12000)
    var r = [Float](repeating: 0, count: 12000)
    or_engine_render_offline(engine, &l, &r, 12000)

    let firstSoundIdx = l.firstIndex(where: { abs($0) > 0.02 }) ?? 0
    expect(firstSoundIdx > 7500, "75% Swing must delay step 1 past sample 7500 (actual onset: \(firstSoundIdx))")
}

runTest("Browser instant audition streams audio & updates progress telemetry") {
    let tmpWav = NSTemporaryDirectory() + "or_phase2_audition.wav"
    writeTestToneWav(path: tmpWav, freq: 440.0, durationSec: 0.2)
    defer { try? FileManager.default.removeItem(atPath: tmpWav) }

    guard let engine = or_engine_create(48000.0, 256) else { expect(false, "Engine nil"); return }
    defer { or_engine_destroy(engine) }

    var peaks = [Float](repeating: 0, count: 64)
    expect(or_engine_audition_file(engine, tmpWav, &peaks, 64), "Audition must decode WAV")

    var l = [Float](repeating: 0, count: 2400)
    var r = [Float](repeating: 0, count: 2400)
    or_engine_render_offline(engine, &l, &r, 2400)

    let t = or_engine_get_telemetry(engine)
    expect(t.audition_playing && t.audition_progress > 0.1, "Audition must be playing with >10% progress")
    expect((l.map(abs).max() ?? 0) > 0.1, "Audition must produce audio")

    or_engine_audition_stop(engine)
    or_engine_render_offline(engine, &l, &r, 256)
    expect(!or_engine_get_telemetry(engine).audition_playing, "Audition stop must silence voice")
}

runTest("Piano Roll plays exact beat note-on, Slide Note pitch glide (C4->C5), and note-off") {
    guard let engine = or_engine_create(48000.0, 256) else { expect(false, "Engine nil"); return }
    defer { or_engine_destroy(engine) }

    or_engine_set_bpm(engine, 120.0) // 24,000 samples per beat
    or_engine_set_metronome_enabled(engine, false)
    or_engine_set_channel_count(engine, 1)
    or_engine_set_channel_config(engine, 0, OR_CHAN_THREE_OSC, false, false, 0.85, 0.0, 1, 16, 0, 0, 1.0)

    // Base note: C4 (60) from beat 0.0 to 2.0
    let baseNote = ORPianoNote(
        id: 101, start_beat: 0.0, duration_beats: 2.0, midi_note: 60,
        velocity: 0.9, pan: 0, release_scale: 0.5, mod_x: 1.0, mod_y: 0.5,
        fine_pitch_cents: 0, color_group: 0, is_slide: false, is_porta: false, muted: false
    )
    // Slide note: glides active Group 0 voice from 60 -> 72 over beats 0.5 .. 1.5 (1 beat = 24,000 samples)
    let slideNote = ORPianoNote(
        id: 102, start_beat: 0.5, duration_beats: 1.0, midi_note: 72,
        velocity: 0.95, pan: 0.5, release_scale: 1.0, mod_x: 1.0, mod_y: 0.5,
        fine_pitch_cents: 0, color_group: 0, is_slide: true, is_porta: false, muted: false
    )
    // Muted note at beat 0.0 should NOT spawn a second voice
    let mutedNote = ORPianoNote(
        id: 103, start_beat: 0.0, duration_beats: 1.0, midi_note: 67,
        velocity: 0.9, pan: 0, release_scale: 1.0, mod_x: 1.0, mod_y: 0.5,
        fine_pitch_cents: 0, color_group: 0, is_slide: false, is_porta: false, muted: true
    )

    or_engine_clear_piano_notes(engine, 0)
    or_engine_add_piano_note(engine, 0, baseNote)
    or_engine_add_piano_note(engine, 0, slideNote)
    or_engine_add_piano_note(engine, 0, mutedNote)
    or_engine_set_playing(engine, true)

    // Render 0.25 beat (6,000 samples): base note active at pitch 60, muted note ignored (1 voice total)
    var l = [Float](repeating: 0, count: 6000)
    var r = [Float](repeating: 0, count: 6000)
    or_engine_render_offline(engine, &l, &r, 6000)
    expect(or_engine_get_telemetry(engine).active_voices == 1, "Muted note must be skipped (1 active voice)")
    let pitchStart = or_engine_get_channel_active_pitch(engine, 0)
    expect(abs(pitchStart - 60.0) < 0.05, "Pitch before slide must be 60.0 (got \(pitchStart))")

    // Render to beat 1.0 (additional 18,000 samples = halfway through slide 0.5..1.5 -> pitch ~66.0!)
    var l2 = [Float](repeating: 0, count: 18000)
    var r2 = [Float](repeating: 0, count: 18000)
    or_engine_render_offline(engine, &l2, &r2, 18000)
    let pitchMid = or_engine_get_channel_active_pitch(engine, 0)
    expect(abs(pitchMid - 66.0) < 0.35, "Mid-slide pitch must glide smoothly near 66.0 (got \(pitchMid))")

    // Render to beat 1.6 (additional 14,400 samples -> slide completed at 72.0!)
    var l3 = [Float](repeating: 0, count: 14400)
    var r3 = [Float](repeating: 0, count: 14400)
    or_engine_render_offline(engine, &l3, &r3, 14400)
    let pitchEnd = or_engine_get_channel_active_pitch(engine, 0)
    expect(abs(pitchEnd - 72.0) < 0.15, "Post-slide pitch must reach 72.0 (got \(pitchEnd))")
}

runTest("Playlist SONG mode plays Audio Clips with Fade-In & live Automation Clip modulation") {
    let tmpWav = NSTemporaryDirectory() + "or_phase4_playlist_clip.wav"
    writeTestToneWav(path: tmpWav, freq: 330.0, durationSec: 2.0)
    defer { try? FileManager.default.removeItem(atPath: tmpWav) }

    guard let engine = or_engine_create(48000.0, 256) else { expect(false, "Engine nil"); return }
    defer { or_engine_destroy(engine) }

    or_engine_set_bpm(engine, 120.0) // 24,000 samples / beat
    or_engine_set_metronome_enabled(engine, false)
    or_engine_set_transport_mode(engine, OR_MODE_SONG)
    or_engine_set_song_length_beats(engine, 8.0)

    // Add Audio Clip at beat 0..4 with 1.0 beat Fade-In
    var peaks = [Float](repeating: 0, count: 64)
    let added = tmpWav.withCString { cPath -> Bool in
        let desc = ORAudioClipDesc(
            file_path: cPath, start_beat: 0.0, duration_beats: 4.0, offset_beats: 0.0,
            fade_in_beats: 1.0, fade_out_beats: 0.0, gain: 1.0, playback_rate: 1.0,
            reverse: false, normalize: false, muted: false
        )
        return or_engine_add_audio_clip(engine, desc, &peaks, 64)
    }
    expect(added && (peaks.max() ?? 0) > 0.5, "Audio Clip must decode and compute waveform peaks")

    // Add Master Volume Automation Clip ramping from 0.10 at beat 0 to 1.00 at beat 2
    var autoDesc = ORAutoClipDesc()
    autoDesc.target = 0 // MasterVolume
    autoDesc.start_beat = 0.0
    autoDesc.duration_beats = 2.0
    autoDesc.min_range = 0.10
    autoDesc.max_range = 1.00
    autoDesc.muted = false
    autoDesc.point_count = 2
    withUnsafeMutableBytes(of: &autoDesc.points) { raw in
        let pts = raw.bindMemory(to: ORAutoPoint.self)
        pts[0] = ORAutoPoint(beat_offset: 0.0, value: 0.0, tension: 0.0, curve_mode: 0)
        pts[1] = ORAutoPoint(beat_offset: 2.0, value: 1.0, tension: 0.0, curve_mode: 0)
    }
    or_engine_add_auto_clip(engine, autoDesc)
    or_engine_set_playing(engine, true)

    // Block near beat 0.05 (very soft due to Fade-In + low Automation Vol)
    var lEarly = [Float](repeating: 0, count: 1024)
    var rEarly = [Float](repeating: 0, count: 1024)
    or_engine_render_offline(engine, &lEarly, &rEarly, 1024)
    let peakEarly = lEarly.map(abs).max() ?? 0

    // Seek directly to beat 1.8 (past fade-in + automation near max!)
    or_engine_seek_beat(engine, 1.8)
    var lLate = [Float](repeating: 0, count: 2048)
    var rLate = [Float](repeating: 0, count: 2048)
    or_engine_render_offline(engine, &lLate, &rLate, 2048)
    let peakLate = lLate.map(abs).max() ?? 0

    expect(peakLate > 0.4 && peakLate > peakEarly * 3.0, "SONG Audio Clip + Automation must ramp loudly from early (\(peakEarly)) to late (\(peakLate))")
}

runTest("Mixer 126-track routing, Sidechain Compression (GR), Reverb/Delay tails & 16-band Spectrum") {
    guard let engine = or_engine_create(48000.0, 256) else { expect(false, "Engine nil"); return }
    defer { or_engine_destroy(engine) }

    or_engine_set_metronome_enabled(engine, false)
    or_engine_set_channel_count(engine, 2)
    // Channel 0 (Trigger) -> Insert 1; Channel 1 (Bass) -> Insert 2
    or_engine_set_channel_config(engine, 0, OR_CHAN_THREE_OSC, false, false, 1.0, 0.0, 1, 16, 0, 0, 1.0)
    or_engine_set_channel_config(engine, 1, OR_CHAN_THREE_OSC, false, false, 0.9, 0.0, 2, 16, 0, 0, 1.0)

    // Route Insert 1 ONLY as Sidechain into Insert 2 (route_to_master = false!)
    let ins1Params = ORMixerTrackParams(
        volume: 1.0, pan: 0, stereo_sep: 0, polarity_invert: false, swap_lr: false,
        muted: false, soloed: false, route_to_master: false,
        eq_low_db: 0, eq_mid_db: 0, eq_high_db: 0, pdc_delay_samples: 0
    )
    or_engine_set_mixer_track(engine, 1, ins1Params)
    or_engine_set_mixer_send(engine, 1, 0, 2, 1.0, true) // Sidechain!

    // Put Sidechain Compressor in Insert 2 Slot 0, and Reverb 2 in Insert 2 Slot 1
    var compFX = ORFXParams()
    compFX.type = OR_FX_COMP_LIMITER
    compFX.bypass = false
    compFX.wet_dry = 1.0
    compFX.comp_mode = 1
    compFX.comp_threshold_db = -24.0
    compFX.comp_ratio = 8.0
    compFX.comp_attack_ms = 2.0
    compFX.comp_release_ms = 80.0
    compFX.comp_makeup_db = 0.0
    compFX.comp_use_sidechain = true
    or_engine_set_mixer_fx_slot(engine, 2, 0, compFX)

    var revFX = ORFXParams()
    revFX.type = OR_FX_REVERB
    revFX.bypass = false
    revFX.wet_dry = 0.65
    revFX.rev_room_size = 0.85
    revFX.rev_dampening = 0.25
    revFX.rev_pre_delay_ms = 2.0
    revFX.rev_width = 1.0
    revFX.rev_high_cut = 0.85
    or_engine_set_mixer_fx_slot(engine, 2, 1, revFX)

    // Trigger both channels so Insert 1 sidechains Insert 2!
    or_engine_channel_note_on(engine, 0, 60, 1.0)
    or_engine_channel_note_on(engine, 1, 48, 0.9)
    var l = [Float](repeating: 0, count: 4096)
    var r = [Float](repeating: 0, count: 4096)
    or_engine_render_offline(engine, &l, &r, 4096)

    let grDb = or_engine_get_fx_gain_reduction_db(engine, 2, 0)
    expect(grDb < -2.0, "Sidechain Compressor must show live gain reduction < -2 dB (got \(grDb) dB)")

    var peaksL = [Float](repeating: 0, count: 16)
    var peaksR = [Float](repeating: 0, count: 16)
    or_engine_get_mixer_peaks(engine, &peaksL, &peaksR, 16)
    expect(peaksL[0] > 0.05 && peaksL[2] > 0.05, "Master & Insert 2 peak meters must register audio")

    var spec = [Float](repeating: 0, count: 16)
    or_engine_get_spectrum_16(engine, &spec)
    expect((spec.max() ?? 0) > 0.01, "16-band Master spectrum analyzer must report spectral energy")

    // Stop all notes -> Reverb 2 tail must still produce audible decay!
    or_engine_all_notes_off(engine)
    var tailL = [Float](repeating: 0, count: 16000)
    var tailR = [Float](repeating: 0, count: 16000)
    or_engine_render_offline(engine, &tailL, &tailR, 16000)
    expect((tailL.suffix(4000).map(abs).max() ?? 0) > 0.005, "Reverb 2 must sustain wet tail after notes release")
}

runTest("Phase 6: Open Synth (Wavetable + FM + Unison + Drive) renders stereo polyphony") {
    guard let engine = or_engine_create(48000.0, 256) else { expect(false, "Engine nil"); return }
    defer { or_engine_destroy(engine) }

    or_engine_set_metronome_enabled(engine, false)
    or_engine_set_channel_count(engine, 1)
    or_engine_set_channel_config(engine, 0, OR_CHAN_OPEN_SYNTH, false, false, 0.9, 0.0, 0, 16, 0, 0, 1.0)

    let os = OROpenSynthParams(
        wavetable1: 2, wavetable2: 4, wt_pos1: 0.45, wt_pos2: 0.65, osc2_mix: 0.55,
        osc2_semitones: 12, fm_amount: 0.35, unison_voices: 5, unison_detune: 0.4,
        sub_level: 0.4, filter_mode: 0, filter_cutoff: 0.72, filter_res: 0.25,
        env_to_filter: 0.2, lfo_rate_hz: 3.0, lfo_to_cutoff: 0.15, lfo_to_wt_pos: 0.2,
        drive: 0.35, env_attack: 0.005, env_decay: 0.2, env_sustain: 0.75, env_release: 0.05
    )
    or_engine_set_open_synth_params(engine, 0, os)

    or_engine_channel_note_on(engine, 0, 60, 0.95)
    or_engine_channel_note_on(engine, 0, 67, 0.90)
    var l = [Float](repeating: 0, count: 2048)
    var r = [Float](repeating: 0, count: 2048)
    or_engine_render_offline(engine, &l, &r, 2048)

    expect((l.map(abs).max() ?? 0) > 0.08 && (r.map(abs).max() ?? 0) > 0.08, "Open Synth must render audible stereo audio")
    expect(l.allSatisfy { $0.isFinite } && r.allSatisfy { $0.isFinite }, "Open Synth output must be finite")
    // Verify stereo width from 5-voice Unison (L != R)
    let diff = zip(l, r).map { abs($0 - $1) }.max() ?? 0
    expect(diff > 0.01, "Open Synth 5-voice Unison must produce stereo spread (max |L-R| = \(diff))")

    or_engine_all_notes_off(engine)
    var relL = [Float](repeating: 0, count: 12000)
    var relR = [Float](repeating: 0, count: 12000)
    or_engine_render_offline(engine, &relL, &relR, 12000)
    expect(or_engine_get_telemetry(engine).active_voices == 0, "Open Synth voices must release cleanly to 0")
}

runTest("Phase 6: Drum Pad Rack (FPC), Loop Slicer & Layer multi-channel triggering") {
    let tmpWav = NSTemporaryDirectory() + "or_phase6_pad_loop.wav"
    writeTestToneWav(path: tmpWav, freq: 180.0, durationSec: 0.5)
    defer { try? FileManager.default.removeItem(atPath: tmpWav) }

    guard let engine = or_engine_create(48000.0, 256) else { expect(false, "Engine nil"); return }
    defer { or_engine_destroy(engine) }

    or_engine_set_metronome_enabled(engine, false)
    or_engine_set_channel_count(engine, 3)
    // Ch 0: Drum Pad Rack (FPC)
    or_engine_set_channel_config(engine, 0, OR_CHAN_DRUM_PAD, false, false, 0.9, 0.0, 0, 16, 0, 0, 1.0)
    let padOk = or_engine_load_drum_pad_sample(engine, 0, 0, tmpWav, 0.95, 0.0, 0.0, 1)
    expect(padOk, "Drum Pad Rack must load WAV into Pad 0")

    or_engine_channel_note_on(engine, 0, 36, 0.95) // Pad 0 = MIDI 36 (C2)
    var l = [Float](repeating: 0, count: 1024)
    var r = [Float](repeating: 0, count: 1024)
    or_engine_render_offline(engine, &l, &r, 1024)
    expect((l.map(abs).max() ?? 0) > 0.15, "Drum Pad Rack MIDI 36 must play Pad 0 sample")

    // Ch 1: Loop Slicer with 4 slices
    or_engine_set_channel_config(engine, 1, OR_CHAN_LOOP_SLICER, false, false, 0.9, 0.0, 0, 16, 0, 0, 1.0)
    expect(or_engine_load_channel_sample(engine, 1, tmpWav), "Loop Slicer must load WAV")
    let starts: [Float] = [0.0, 0.25, 0.5, 0.75]
    let ends: [Float] = [0.25, 0.5, 0.75, 1.0]
    let pitches: [Float] = [0.0, 2.0, -2.0, 5.0]
    or_engine_set_slicer_regions(engine, 1, 4, starts, ends, pitches)

    or_engine_all_notes_off(engine)
    or_engine_render_offline(engine, &l, &r, 512)
    or_engine_channel_note_on(engine, 1, 61, 0.9) // Slice #2
    or_engine_render_offline(engine, &l, &r, 1024)
    expect((l.map(abs).max() ?? 0) > 0.15, "Loop Slicer MIDI 61 must trigger Slice #2")

    // Ch 2: Layer triggering child Ch 1 (bit 1 -> mask 0b10 = 2)
    or_engine_set_channel_config(engine, 2, OR_CHAN_LAYER, false, false, 0.9, 0.0, 0, 16, 0, 0, 1.0)
    or_engine_set_layer_config(engine, 2, 2, false)
    or_engine_all_notes_off(engine)
    or_engine_render_offline(engine, &l, &r, 512)
    or_engine_channel_note_on(engine, 2, 60, 0.95)
    or_engine_render_offline(engine, &l, &r, 1024)
    expect((l.map(abs).max() ?? 0) > 0.15, "Layer channel must forward note to child channel 1")
}

runTest("Phase 6: Modulation FX, Gross Beat, Stereo Scope & Edison Master Recorder") {
    guard let engine = or_engine_create(48000.0, 256) else { expect(false, "Engine nil"); return }
    defer { or_engine_destroy(engine) }

    or_engine_set_bpm(engine, 120.0)
    or_engine_set_metronome_enabled(engine, false)
    or_engine_set_channel_count(engine, 1)
    or_engine_set_channel_config(engine, 0, OR_CHAN_OPEN_SYNTH, false, false, 0.9, 0.0, 0, 16, 0, 0, 1.0)

    // Add Modulation FX (Phaser) + Gross Beat (Half-Time + Trance Gate) on Master
    var modFX = ORFXParams()
    modFX.type = OR_FX_MODULATION
    modFX.bypass = false
    modFX.wet_dry = 0.65
    modFX.mod_mode = 2 // Phaser
    modFX.mod_rate_hz = 1.8
    modFX.mod_depth = 0.75
    modFX.mod_feedback = 0.45
    modFX.mod_stereo_spread = 0.8
    or_engine_set_mixer_fx_slot(engine, 0, 0, modFX)

    var gbFX = ORFXParams()
    gbFX.type = OR_FX_GROSS_BEAT
    gbFX.bypass = false
    gbFX.wet_dry = 1.0
    gbFX.gb_time_preset = 1   // Half-Time
    gbFX.gb_volume_preset = 2 // Trance Gate
    gbFX.gb_time_mix = 0.85
    gbFX.gb_vol_mix = 0.9
    or_engine_set_mixer_fx_slot(engine, 0, 1, gbFX)

    // Arm Edison Master recorder
    or_engine_edison_set_recording(engine, true)
    or_engine_set_playing(engine, true)
    or_engine_channel_note_on(engine, 0, 57, 0.95)

    var l = [Float](repeating: 0, count: 4096)
    var r = [Float](repeating: 0, count: 4096)
    or_engine_render_offline(engine, &l, &r, 4096)

    expect(l.allSatisfy { $0.isFinite } && r.allSatisfy { $0.isFinite }, "Modulation + Gross Beat output must be finite")
    expect((l.map(abs).max() ?? 0) > 0.05, "Master chain with Modulation + Gross Beat must pass audio")

    // Verify Stereo Scope ring buffer
    var scL = [Float](repeating: 0, count: 512)
    var scR = [Float](repeating: 0, count: 512)
    let scRead = or_engine_read_stereo_scope(engine, &scL, &scR, 512)
    expect(scRead > 0 && (scL.map(abs).max() ?? 0) > 0.01, "Stereo Scope ring buffer must feed Vectorscope/Tuner (\(scRead) frames)")

    // Verify Edison Master Recorder ring buffer
    var edL = [Float](repeating: 0, count: 8192)
    var edR = [Float](repeating: 0, count: 8192)
    let edRead = or_engine_edison_drain(engine, &edL, &edR, 8192)
    expect(edRead == 4096 && (edL.prefix(Int(edRead)).map(abs).max() ?? 0) > 0.05, "Edison must record exact 4096 frames from Master (got \(edRead))")
    or_engine_edison_set_recording(engine, false)
}

runTest("Phase 7 & 8: RT Stress & Offline Render Profiling (200x256 blocks, 24+ voices, multi-FX)") {
    guard let engine = or_engine_create(48000.0, 256) else { expect(false, "Engine nil"); return }
    defer { or_engine_destroy(engine) }

    or_engine_set_bpm(engine, 130.0)
    or_engine_set_metronome_enabled(engine, false)
    or_engine_set_channel_count(engine, 4)
    or_engine_set_channel_config(engine, 0, OR_CHAN_THREE_OSC, false, false, 0.7, 0.0, 1, 16, 0, 0, 1.0)
    or_engine_set_channel_config(engine, 1, OR_CHAN_OPEN_SYNTH, false, false, 0.7, 0.0, 2, 16, 0, 0, 1.0)
    or_engine_set_channel_config(engine, 2, OR_CHAN_THREE_OSC, false, false, 0.6, -0.3, 3, 16, 0, 0, 1.0)
    or_engine_set_channel_config(engine, 3, OR_CHAN_OPEN_SYNTH, false, false, 0.6, 0.3, 4, 16, 0, 0, 1.0)

    // Stack Reverb + Delay + Modulation + Gross Beat + Comp across Inserts 1..4 + Master
    var rev = ORFXParams(); rev.type = OR_FX_REVERB; rev.wet_dry = 0.4; rev.rev_room_size = 0.8; rev.rev_width = 1.0
    var dly = ORFXParams(); dly.type = OR_FX_DELAY; dly.wet_dry = 0.35; dly.dly_beats = 0.5; dly.dly_feedback = 0.45; dly.dly_ping_pong = true
    var mod = ORFXParams(); mod.type = OR_FX_MODULATION; mod.wet_dry = 0.5; mod.mod_mode = 0; mod.mod_rate_hz = 1.5; mod.mod_depth = 0.6
    var cmp = ORFXParams(); cmp.type = OR_FX_COMP_LIMITER; cmp.wet_dry = 1.0; cmp.comp_mode = 0; cmp.comp_threshold_db = -3.0; cmp.comp_ratio = 10.0; cmp.comp_attack_ms = 1.0; cmp.comp_release_ms = 50.0
    or_engine_set_mixer_fx_slot(engine, 1, 0, rev)
    or_engine_set_mixer_fx_slot(engine, 2, 0, dly)
    or_engine_set_mixer_fx_slot(engine, 3, 0, mod)
    or_engine_set_mixer_fx_slot(engine, 0, 0, cmp)

    // Trigger 24 polyphonic voices simultaneously
    for ch in Int32(0)..<4 {
        for n: UInt8 in [48, 55, 60, 64, 67, 72] {
            or_engine_channel_note_on(engine, ch, n, 0.8)
        }
    }

    var l = [Float](repeating: 0, count: 256)
    var r = [Float](repeating: 0, count: 256)
    let startTime = CFAbsoluteTimeGetCurrent()
    var allFinite = true
    var maxPeak: Float = 0

    for _ in 0..<200 {
        or_engine_render_offline(engine, &l, &r, 256)
        for v in l {
            if !v.isFinite { allFinite = false }
            let a = abs(v)
            if a > maxPeak { maxPeak = a }
        }
    }

    let elapsedSec = CFAbsoluteTimeGetCurrent() - startTime
    let audioSec = (200.0 * 256.0) / 48000.0 // 1.066s of audio
    let rtFactor = audioSec / max(0.0001, elapsedSec)
    let avgBlockMs = (elapsedSec / 200.0) * 1000.0
    print(String(format: "    [Stress Profile] 24 voices + 4 FX chains: avg %.3f ms / 256-frame block (%.1fx realtime)", avgBlockMs, rtFactor))

    expect(allFinite, "Stress render must produce 100% finite audio (zero NaN/Inf)")
    expect(maxPeak > 0.05, "Stress render must output audible polyphonic mix")
    expect(avgBlockMs < 5.33, "Average 256-frame block time must stay well under 5.33 ms RT budget (actual \(avgBlockMs) ms)")
}

print("Result: \(passed) assertions passed, \(failed) failed.")
exit(failed == 0 ? 0 : 1)
