#ifndef OPENROOM_DSP_H
#define OPENROOM_DSP_H

#include <stdint.h>
#include <stdbool.h>

#if defined(_WIN32) && defined(OPENROOM_DSP_SHARED)
  #if defined(OPENROOM_DSP_EXPORTS)
    #define OR_DSP_API __declspec(dllexport)
  #else
    #define OR_DSP_API __declspec(dllimport)
  #endif
#else
  #define OR_DSP_API
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef struct OREngine OREngine;

typedef enum ORTransportMode {
    OR_MODE_PATTERN = 0,
    OR_MODE_SONG = 1
} ORTransportMode;

typedef enum ORMetronomeSound {
    OR_METRO_TICK = 0,      // Crisp FL-style hi-hat / tick
    OR_METRO_WOODBLOCK = 1, // Warm pitched woodblock
    OR_METRO_BEEP = 2,      // Studio sine/triangle beep
    OR_METRO_RIM = 3        // Tight percussion rimshot
} ORMetronomeSound;

typedef enum ORChannelType {
    OR_CHAN_SAMPLER = 0,
    OR_CHAN_THREE_OSC = 1,
    OR_CHAN_OPEN_SYNTH = 2,
    OR_CHAN_DRUM_PAD = 3,
    OR_CHAN_LOOP_SLICER = 4,
    OR_CHAN_LAYER = 5
} ORChannelType;

typedef enum OROscWaveform {
    OR_OSC_SINE = 0,
    OR_OSC_TRIANGLE = 1,
    OR_OSC_SQUARE = 2,
    OR_OSC_SAW = 3,
    OR_OSC_ROUNDED_SAW = 4,
    OR_OSC_NOISE = 5
} OROscWaveform;

typedef struct ORStepParams {
    bool active;
    uint8_t note;         // MIDI note 0..127 (default 60)
    float velocity;       // [0..1]
    float pan;            // [-1..1]
    float release_scale;  // [0.2..2.5]
    float mod_x;          // [0..1] filter cutoff mod
    float fine_pitch;     // [-100..+100] cents
    float shift;          // [0..0.95] micro-timing delay in steps
} ORStepParams;

typedef struct ORSamplerParams {
    float trim_start;
    float trim_end;
    bool reverse;
    bool normalize;
    float filter_cutoff;
    float filter_res;
    bool env_enabled;
    float env_delay;
    float env_attack;
    float env_hold;
    float env_decay;
    float env_sustain;
    float env_release;
} ORSamplerParams;

typedef struct OROscUnitParams {
    int32_t waveform;
    int32_t coarse_semitones;
    float fine_cents;
    float mix_level;
    float pan;
    float phase_offset;
    float stereo_detune;
    bool invert_phase;
} OROscUnitParams;

typedef struct ORThreeOscParams {
    OROscUnitParams osc1;
    OROscUnitParams osc2;
    OROscUnitParams osc3;
    bool am_osc3;
    float filter_cutoff;
    float filter_res;
    float env_delay;
    float env_attack;
    float env_hold;
    float env_decay;
    float env_sustain;
    float env_release;
} ORThreeOscParams;

typedef struct ORPianoNote {
    uint32_t id;
    double start_beat;
    double duration_beats;
    uint8_t midi_note;
    float velocity;
    float pan;
    float release_scale;
    float mod_x;
    float mod_y;
    float fine_pitch_cents;
    uint8_t color_group;
    bool is_slide;
    bool is_porta;
    bool muted;
} ORPianoNote;

typedef struct ORSongEvent {
    uint32_t id;
    int32_t channel_index;
    double start_beat;
    double duration_beats;
    uint8_t midi_note;
    float velocity;
    float pan;
    float release_scale;
    float mod_x;
    float fine_pitch_cents;
    uint8_t color_group;
    bool is_slide;
    bool is_porta;
} ORSongEvent;

typedef struct ORAudioClipDesc {
    const char* file_path;
    double start_beat;
    double duration_beats;
    double offset_beats;
    double fade_in_beats;
    double fade_out_beats;
    float gain;
    float playback_rate;
    bool reverse;
    bool normalize;
    bool muted;
} ORAudioClipDesc;

typedef struct ORAutoPoint {
    double beat_offset;
    float value;
    float tension;
    int32_t curve_mode; // 0..7
} ORAutoPoint;

typedef struct ORAutoClipDesc {
    int32_t target;         // 0=MasterVol, 1=MasterPitch, 2=BPM, 3=ChannelFilter
    int32_t target_channel;
    double start_beat;
    double duration_beats;
    float min_range;
    float max_range;
    bool muted;
    int32_t point_count;
    ORAutoPoint points[32];
} ORAutoClipDesc;

typedef struct OROpenSynthParams {
    int32_t wavetable1;
    int32_t wavetable2;
    float wt_pos1;
    float wt_pos2;
    float osc2_mix;
    int32_t osc2_semitones;
    float fm_amount;
    int32_t unison_voices;
    float unison_detune;
    float sub_level;
    int32_t filter_mode;
    float filter_cutoff;
    float filter_res;
    float env_to_filter;
    float lfo_rate_hz;
    float lfo_to_cutoff;
    float lfo_to_wt_pos;
    float drive;
    float env_attack;
    float env_decay;
    float env_sustain;
    float env_release;
} OROpenSynthParams;

typedef enum ORFXType {
    OR_FX_NONE = 0,
    OR_FX_PARAMETRIC_EQ = 1,
    OR_FX_COMP_LIMITER = 2,
    OR_FX_REVERB = 3,
    OR_FX_DELAY = 4,
    OR_FX_WAVESHAPER = 5,
    OR_FX_MODULATION = 6,
    OR_FX_GROSS_BEAT = 7
} ORFXType;

typedef struct ORMixerTrackParams {
    float volume;
    float pan;
    float stereo_sep;
    bool polarity_invert;
    bool swap_lr;
    bool muted;
    bool soloed;
    bool route_to_master;
    float eq_low_db;
    float eq_mid_db;
    float eq_high_db;
    int32_t pdc_delay_samples;
} ORMixerTrackParams;

typedef struct OREQBandDesc {
    int32_t type; // 0=Peak,1=LowShelf,2=HighShelf,3=LP,4=HP,5=BP,6=Notch
    float freq_hz;
    float gain_db;
    float q;
    bool enabled;
} OREQBandDesc;

typedef struct ORFXParams {
    ORFXType type;
    bool bypass;
    float wet_dry;

    // Parametric EQ 2 (7 bands)
    OREQBandDesc eq_bands[7];

    // Compressor & Limiter
    float comp_threshold_db;
    float comp_ratio;
    float comp_attack_ms;
    float comp_release_ms;
    float comp_makeup_db;
    int32_t comp_mode; // 0=Limiter, 1=Comp, 2=SoftClip
    bool comp_use_sidechain;

    // Reverb 2
    float rev_room_size;
    float rev_dampening;
    float rev_pre_delay_ms;
    float rev_width;
    float rev_high_cut;

    // Delay 3
    float dly_beats;
    float dly_feedback;
    float dly_filter_cutoff;
    float dly_drive;
    float dly_wow_depth;
    bool dly_ping_pong;

    // WaveShaper / Distortion
    int32_t ws_mode; // 0=SoftClip, 1=Overdrive, 2=Tube, 3=Bitcrush, 4=Foldback
    float ws_drive;
    float ws_crush_bits;
    float ws_output_gain;

    // Modulation FX (Chorus / Flanger / Phaser)
    int32_t mod_mode; // 0=Chorus, 1=Flanger, 2=Phaser
    float mod_rate_hz;
    float mod_depth;
    float mod_feedback;
    float mod_stereo_spread;

    // Gross Beat (Time / Volume Modulator)
    int32_t gb_time_preset;   // 0..5
    int32_t gb_volume_preset; // 0..4
    float gb_time_mix;
    float gb_vol_mix;
} ORFXParams;

typedef struct ORTelemetry {
    bool is_playing;
    bool is_running;
    int32_t countdown_beats_left;
    uint64_t sample_position;
    double ppq_position;
    int32_t bar;
    int32_t beat;
    int32_t step;
    double bpm;
    int32_t time_sig_num;
    int32_t time_sig_den;
    float peak_l;
    float peak_r;
    float cpu_load_percent;
    int32_t active_voices;
    double sample_rate;
    uint32_t buffer_frames;
    float latency_ms;
    bool audition_playing;
    float audition_progress;
} ORTelemetry;

// Lifecycle
OR_DSP_API OREngine* or_engine_create(double initial_sample_rate, uint32_t preferred_buffer_frames);
OR_DSP_API void or_engine_destroy(OREngine* engine);
OR_DSP_API bool or_engine_start(OREngine* engine);
OR_DSP_API void or_engine_stop(OREngine* engine);
OR_DSP_API const char* or_engine_backend_name(OREngine* engine);

// Transport Controls
void or_engine_set_playing(OREngine* engine, bool playing);
void or_engine_stop_and_rewind(OREngine* engine);
void or_engine_seek_beat(OREngine* engine, double beat);
void or_engine_set_bpm(OREngine* engine, double bpm);
void or_engine_set_time_signature(OREngine* engine, int32_t numerator, int32_t denominator);
void or_engine_set_transport_mode(OREngine* engine, ORTransportMode mode);
void or_engine_set_loop_bars(OREngine* engine, int32_t bars);
void or_engine_set_countdown_enabled(OREngine* engine, bool enabled);
void or_engine_set_swing(OREngine* engine, float swing_amount);

// Metronome Controls
void or_engine_set_metronome_enabled(OREngine* engine, bool enabled);
void or_engine_set_metronome_sound(OREngine* engine, ORMetronomeSound sound);
void or_engine_set_metronome_volume(OREngine* engine, float volume);

// Master Controls
void or_engine_set_master_volume(OREngine* engine, float volume);
void or_engine_set_master_pitch(OREngine* engine, float semitones);

// Channel Rack & Step Sequencer (Phase 2)
void or_engine_set_channel_count(OREngine* engine, int32_t count);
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
);
void or_engine_set_step(OREngine* engine, int32_t channel_index, int32_t step_index, ORStepParams params);
bool or_engine_load_channel_sample(OREngine* engine, int32_t channel_index, const char* file_path);
uint32_t or_engine_get_channel_waveform(OREngine* engine, int32_t channel_index, float* out_peaks, uint32_t num_bins);
void or_engine_set_sampler_params(OREngine* engine, int32_t channel_index, ORSamplerParams params);
void or_engine_set_three_osc_params(OREngine* engine, int32_t channel_index, ORThreeOscParams params);

// Phase 6 Generators: Open Synth, Drum Pad Rack (FPC), Loop Slicer, Layer
void or_engine_set_open_synth_params(OREngine* engine, int32_t channel_index, OROpenSynthParams params);
bool or_engine_load_drum_pad_sample(OREngine* engine, int32_t channel_index, int32_t pad_index, const char* file_path, float vol, float pan, float pitch_st, int32_t cut_group);
void or_engine_set_slicer_regions(OREngine* engine, int32_t channel_index, int32_t slice_count, const float* starts, const float* ends, const float* pitches);
void or_engine_set_layer_config(OREngine* engine, int32_t channel_index, uint32_t child_mask, bool split_zones);

// Phase 6 Stereo Scope (for Vectorscope/Tuner/LUFS) & Edison Master Recorder Tap
uint32_t or_engine_read_stereo_scope(OREngine* engine, float* out_l, float* out_r, uint32_t max_samples);
void or_engine_edison_set_recording(OREngine* engine, bool recording);
uint32_t or_engine_edison_drain(OREngine* engine, float* out_l, float* out_r, uint32_t max_frames);

// Piano Roll Notes (Phase 3)
void or_engine_clear_piano_notes(OREngine* engine, int32_t channel_index);
void or_engine_add_piano_note(OREngine* engine, int32_t channel_index, ORPianoNote note);
double or_engine_get_channel_active_pitch(OREngine* engine, int32_t channel_index);

// Playlist & SONG Mode Arrangement (Phase 4)
void or_engine_set_song_length_beats(OREngine* engine, double beats);
void or_engine_clear_song_events(OREngine* engine);
void or_engine_add_song_event(OREngine* engine, ORSongEvent ev);
void or_engine_clear_audio_clips(OREngine* engine);
bool or_engine_add_audio_clip(OREngine* engine, ORAudioClipDesc desc, float* out_peaks, uint32_t num_bins);
void or_engine_clear_auto_clips(OREngine* engine);
void or_engine_add_auto_clip(OREngine* engine, ORAutoClipDesc desc);

// Play notes on a specific Channel Rack instrument (or fallback Preview Synth if channel < 0)
void or_engine_channel_note_on(OREngine* engine, int32_t channel_index, uint8_t midi_note, float velocity);
void or_engine_channel_note_off(OREngine* engine, int32_t channel_index, uint8_t midi_note);

// Legacy / Fallback Preview Synth
void or_engine_note_on(OREngine* engine, uint8_t midi_note, float velocity);
void or_engine_note_off(OREngine* engine, uint8_t midi_note);
void or_engine_all_notes_off(OREngine* engine);

// Browser Instant Sample Audition
bool or_engine_audition_file(OREngine* engine, const char* file_path, float* out_peaks, uint32_t num_bins);
void or_engine_audition_stop(OREngine* engine);

// Mixer (126 Tracks: Master + 125 Inserts), Sends/Sidechain, 10 FX Slots & Built-In FX (Phase 5)
void or_engine_set_mixer_track(OREngine* engine, int32_t track_index, ORMixerTrackParams params);
void or_engine_set_mixer_send(OREngine* engine, int32_t src_track, int32_t send_slot, int32_t dest_track, float amount, bool is_sidechain);
void or_engine_set_mixer_fx_slot(OREngine* engine, int32_t track_index, int32_t fx_slot, ORFXParams params);
void or_engine_swap_mixer_fx_slots(OREngine* engine, int32_t track_index, int32_t slot_a, int32_t slot_b);
void or_engine_get_mixer_peaks(OREngine* engine, float* out_l, float* out_r, uint32_t max_tracks);
void or_engine_get_spectrum_16(OREngine* engine, float* out_16_bands);
float or_engine_get_fx_gain_reduction_db(OREngine* engine, int32_t track_index, int32_t fx_slot);

// Telemetry & Oscilloscope
ORTelemetry or_engine_get_telemetry(OREngine* engine);
uint32_t or_engine_read_scope(OREngine* engine, float* out_samples, uint32_t max_samples);

// Offline deterministic render (for unit tests & audio export)
void or_engine_render_offline(OREngine* engine, float* out_l, float* out_r, uint32_t num_frames);

#ifdef __cplusplus
}
#endif

#endif // OPENROOM_DSP_H
