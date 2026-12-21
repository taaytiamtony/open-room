#include "include/openroom_dsp.h"
#include "AudioEngine.hpp"
#include <new>

struct OREngine {
    openroom::AudioEngine impl;
    OREngine(double sr, uint32_t frames) noexcept : impl(sr, frames) {}
};

extern "C" {

OREngine* or_engine_create(double initial_sample_rate, uint32_t preferred_buffer_frames) {
    return new (std::nothrow) OREngine(initial_sample_rate, preferred_buffer_frames);
}

void or_engine_destroy(OREngine* engine) {
    delete engine;
}

bool or_engine_start(OREngine* engine) {
    return engine ? engine->impl.start() : false;
}

void or_engine_stop(OREngine* engine) {
    if (engine) engine->impl.stop();
}

const char* or_engine_backend_name(OREngine* engine) {
    return engine ? engine->impl.backendName() : "Offline";
}

void or_engine_set_playing(OREngine* engine, bool playing) {
    if (engine) engine->impl.setPlaying(playing);
}

void or_engine_stop_and_rewind(OREngine* engine) {
    if (engine) engine->impl.stopAndRewind();
}

void or_engine_seek_beat(OREngine* engine, double beat) {
    if (engine) engine->impl.seekBeat(beat);
}

void or_engine_set_bpm(OREngine* engine, double bpm) {
    if (engine) engine->impl.setBpm(bpm);
}

void or_engine_set_time_signature(OREngine* engine, int32_t numerator, int32_t denominator) {
    if (engine) engine->impl.setTimeSignature(numerator, denominator);
}

void or_engine_set_transport_mode(OREngine* engine, ORTransportMode mode) {
    if (engine) engine->impl.setTransportMode(mode);
}

void or_engine_set_loop_bars(OREngine* engine, int32_t bars) {
    if (engine) engine->impl.setLoopBars(bars);
}

void or_engine_set_countdown_enabled(OREngine* engine, bool enabled) {
    if (engine) engine->impl.setCountdownEnabled(enabled);
}

void or_engine_set_swing(OREngine* engine, float swing_amount) {
    if (engine) engine->impl.setSwing(swing_amount);
}

void or_engine_set_metronome_enabled(OREngine* engine, bool enabled) {
    if (engine) engine->impl.setMetronomeEnabled(enabled);
}

void or_engine_set_metronome_sound(OREngine* engine, ORMetronomeSound sound) {
    if (engine) engine->impl.setMetronomeSound(sound);
}

void or_engine_set_metronome_volume(OREngine* engine, float volume) {
    if (engine) engine->impl.setMetronomeVolume(volume);
}

void or_engine_set_master_volume(OREngine* engine, float volume) {
    if (engine) engine->impl.setMasterVolume(volume);
}

void or_engine_set_master_pitch(OREngine* engine, float semitones) {
    if (engine) engine->impl.setMasterPitch(semitones);
}

void or_engine_set_channel_count(OREngine* engine, int32_t count) {
    if (engine) engine->impl.setChannelCount(count);
}

void or_engine_set_channel_config(
    OREngine* engine,
    int32_t channel_index,
    ORChannelType type,
    bool muted,
    bool soloed,
    float volume,
    float pan,
    int32_t mixer_track,
    int32_t step_length,
    int32_t cut_group,
    int32_t cut_by_group,
    float swing_mix
) {
    if (engine) {
        engine->impl.setChannelConfig(
            channel_index, type, muted, soloed, volume, pan,
            mixer_track, step_length, cut_group, cut_by_group, swing_mix
        );
    }
}

void or_engine_set_step(OREngine* engine, int32_t channel_index, int32_t step_index, ORStepParams params) {
    if (engine) engine->impl.setStep(channel_index, step_index, params);
}

bool or_engine_load_channel_sample(OREngine* engine, int32_t channel_index, const char* file_path) {
    return engine ? engine->impl.loadChannelSample(channel_index, file_path) : false;
}

uint32_t or_engine_get_channel_waveform(OREngine* engine, int32_t channel_index, float* out_peaks, uint32_t num_bins) {
    return engine ? engine->impl.getChannelWaveform(channel_index, out_peaks, num_bins) : 0;
}

void or_engine_set_sampler_params(OREngine* engine, int32_t channel_index, ORSamplerParams params) {
    if (engine) engine->impl.setSamplerParams(channel_index, params);
}

void or_engine_set_three_osc_params(OREngine* engine, int32_t channel_index, ORThreeOscParams params) {
    if (engine) engine->impl.setThreeOscParams(channel_index, params);
}

void or_engine_set_open_synth_params(OREngine* engine, int32_t channel_index, OROpenSynthParams params) {
    if (engine) engine->impl.setOpenSynthParams(channel_index, params);
}

bool or_engine_load_drum_pad_sample(OREngine* engine, int32_t channel_index, int32_t pad_index, const char* file_path, float vol, float pan, float pitch_st, int32_t cut_group) {
    return engine ? engine->impl.loadDrumPadSample(channel_index, pad_index, file_path, vol, pan, pitch_st, cut_group) : false;
}

void or_engine_set_slicer_regions(OREngine* engine, int32_t channel_index, int32_t slice_count, const float* starts, const float* ends, const float* pitches) {
    if (engine) engine->impl.setSlicerRegions(channel_index, slice_count, starts, ends, pitches);
}

void or_engine_set_layer_config(OREngine* engine, int32_t channel_index, uint32_t child_mask, bool split_zones) {
    if (engine) engine->impl.setLayerConfig(channel_index, child_mask, split_zones);
}

uint32_t or_engine_read_stereo_scope(OREngine* engine, float* out_l, float* out_r, uint32_t max_samples) {
    return engine ? engine->impl.readStereoScope(out_l, out_r, max_samples) : 0;
}

void or_engine_edison_set_recording(OREngine* engine, bool recording) {
    if (engine) engine->impl.setEdisonRecording(recording);
}

uint32_t or_engine_edison_drain(OREngine* engine, float* out_l, float* out_r, uint32_t max_frames) {
    return engine ? engine->impl.drainEdison(out_l, out_r, max_frames) : 0;
}

void or_engine_clear_piano_notes(OREngine* engine, int32_t channel_index) {
    if (engine) engine->impl.clearPianoNotes(channel_index);
}

void or_engine_add_piano_note(OREngine* engine, int32_t channel_index, ORPianoNote note) {
    if (engine) engine->impl.addPianoNote(channel_index, note);
}

double or_engine_get_channel_active_pitch(OREngine* engine, int32_t channel_index) {
    return engine ? engine->impl.getChannelActivePitch(channel_index) : -1.0;
}

void or_engine_set_song_length_beats(OREngine* engine, double beats) {
    if (engine) engine->impl.setSongLengthBeats(beats);
}

void or_engine_clear_song_events(OREngine* engine) {
    if (engine) engine->impl.clearSongEvents();
}

void or_engine_add_song_event(OREngine* engine, ORSongEvent ev) {
    if (engine) engine->impl.addSongEvent(ev);
}

void or_engine_clear_audio_clips(OREngine* engine) {
    if (engine) engine->impl.clearAudioClips();
}

bool or_engine_add_audio_clip(OREngine* engine, ORAudioClipDesc desc, float* out_peaks, uint32_t num_bins) {
    return engine ? engine->impl.addAudioClip(desc, out_peaks, num_bins) : false;
}

void or_engine_clear_auto_clips(OREngine* engine) {
    if (engine) engine->impl.clearAutoClips();
}

void or_engine_add_auto_clip(OREngine* engine, ORAutoClipDesc desc) {
    if (engine) engine->impl.addAutoClip(desc);
}

void or_engine_set_mixer_track(OREngine* engine, int32_t track_index, ORMixerTrackParams params) {
    if (engine) engine->impl.setMixerTrack(track_index, params);
}

void or_engine_set_mixer_send(OREngine* engine, int32_t src_track, int32_t send_slot, int32_t dest_track, float amount, bool is_sidechain) {
    if (engine) engine->impl.setMixerSend(src_track, send_slot, dest_track, amount, is_sidechain);
}

void or_engine_set_mixer_fx_slot(OREngine* engine, int32_t track_index, int32_t fx_slot, ORFXParams params) {
    if (engine) engine->impl.setMixerFXSlot(track_index, fx_slot, params);
}

void or_engine_swap_mixer_fx_slots(OREngine* engine, int32_t track_index, int32_t slot_a, int32_t slot_b) {
    if (engine) engine->impl.swapMixerFXSlots(track_index, slot_a, slot_b);
}

void or_engine_get_mixer_peaks(OREngine* engine, float* out_l, float* out_r, uint32_t max_tracks) {
    if (engine) engine->impl.getMixerPeaks(out_l, out_r, max_tracks);
}

void or_engine_get_spectrum_16(OREngine* engine, float* out_16_bands) {
    if (engine) engine->impl.getSpectrum16(out_16_bands);
}

float or_engine_get_fx_gain_reduction_db(OREngine* engine, int32_t track_index, int32_t fx_slot) {
    return engine ? engine->impl.getFXGainReductionDb(track_index, fx_slot) : 0.0f;
}

void or_engine_channel_note_on(OREngine* engine, int32_t channel_index, uint8_t midi_note, float velocity) {
    if (engine) engine->impl.channelNoteOn(channel_index, midi_note, velocity);
}

void or_engine_channel_note_off(OREngine* engine, int32_t channel_index, uint8_t midi_note) {
    if (engine) engine->impl.channelNoteOff(channel_index, midi_note);
}

void or_engine_note_on(OREngine* engine, uint8_t midi_note, float velocity) {
    if (engine) engine->impl.noteOn(midi_note, velocity);
}

void or_engine_note_off(OREngine* engine, uint8_t midi_note) {
    if (engine) engine->impl.noteOff(midi_note);
}

void or_engine_all_notes_off(OREngine* engine) {
    if (engine) engine->impl.allNotesOff();
}

bool or_engine_audition_file(OREngine* engine, const char* file_path, float* out_peaks, uint32_t num_bins) {
    return engine ? engine->impl.auditionFile(file_path, out_peaks, num_bins) : false;
}

void or_engine_audition_stop(OREngine* engine) {
    if (engine) engine->impl.auditionStop();
}

ORTelemetry or_engine_get_telemetry(OREngine* engine) {
    if (!engine) {
        ORTelemetry empty{};
        return empty;
    }
    return engine->impl.getTelemetry();
}

uint32_t or_engine_read_scope(OREngine* engine, float* out_samples, uint32_t max_samples) {
    return engine ? engine->impl.readScope(out_samples, max_samples) : 0;
}

void or_engine_render_offline(OREngine* engine, float* out_l, float* out_r, uint32_t num_frames) {
    if (engine && out_l && out_r && num_frames > 0) {
        engine->impl.processBlock(out_l, out_r, num_frames);
    }
}

} // extern "C"
