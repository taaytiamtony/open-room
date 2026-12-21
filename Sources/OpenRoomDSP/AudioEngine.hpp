#pragma once

#if defined(__APPLE__)
#include <AudioToolbox/AudioToolbox.h>
#include <CoreAudio/CoreAudio.h>
#endif

#include <atomic>
#include <cstdint>
#include <memory>
#include <thread>
#include <vector>
#include "include/openroom_dsp.h"
#include "LockFreeRingBuffer.hpp"
#include "MetronomeVoice.hpp"
#include "PreviewSynth.hpp"
#include "SampleBuffer.hpp"
#include "StepSequencer.hpp"
#include "PlaylistEngine.hpp"
#include "MixerEngine.hpp"

namespace openroom {

enum class EngineCmdType : uint8_t {
    PreviewNoteOn = 1,
    PreviewNoteOff = 2,
    AllNotesOff = 3,
    Rewind = 4,
    SetChannelCount = 5,
    SetChannelConfig = 6,
    SetStep = 7,
    SetChannelSample = 8,
    SetSamplerParams = 9,
    SetThreeOscParams = 10,
    ChannelNoteOn = 11,
    ChannelNoteOff = 12,
    AuditionStart = 13,
    AuditionStop = 14,
    ClearPianoNotes = 15,
    AddPianoNote = 16,
    SeekBeat = 17,
    SetSongLength = 18,
    ClearSongEvents = 19,
    AddSongEvent = 20,
    ClearAudioClips = 21,
    AddAudioClip = 22,
    ClearAutoClips = 23,
    AddAutoClip = 24,
    SetMixerTrack = 25,
    SetMixerSend = 26,
    SetMixerFXSlot = 27,
    SwapMixerFXSlots = 28,
    SetOpenSynthParams = 29,
    SetDrumPad = 30,
    SetSlicerRegions = 31,
    SetLayerConfig = 32
};

struct EngineCommand {
    EngineCmdType type = EngineCmdType::Rewind;
    int32_t channelIndex = 0;
    int32_t stepIndex = 0;
    uint8_t note = 60;
    float velocity = 0.85f;

    // Channel config payload
    ORChannelType channelType = OR_CHAN_SAMPLER;
    bool muted = false;
    bool soloed = false;
    float volume = 0.85f;
    float pan = 0.0f;
    int32_t mixerTrack = 1;
    int32_t stepLength = 16;
    int32_t cutGroup = 0;
    int32_t cutByGroup = 0;
    float swingMix = 1.0f;

    // Step / Generator payloads
    ORStepParams stepParams{};
    ORSamplerParams samplerParams{};
    ORThreeOscParams threeOscParams{};
    OROpenSynthParams openSynthParams{};
    std::array<SliceRegion, 16> slicerRegions{};
    uint32_t auxMask = 0;
    float auxFloat2 = 0.0f;
    float auxFloat3 = 0.0f;
    ORPianoNote pianoNote{};
    ORSongEvent songEvent{};
    PlaylistAudioClipDSP audioClip{};
    PlaylistAutoClipDSP autoClip{};
    ORMixerTrackParams mixerTrackParams{};
    ORFXParams fxParams{};
    int32_t auxIntA = 0;
    int32_t auxIntB = 0;
    float auxFloat = 0.0f;
    bool auxBool = false;
    double doublePayload = 0.0;
    const SampleBuffer* samplePtr = nullptr;
};

class AudioEngine {
public:
    AudioEngine(double initialSampleRate, uint32_t preferredBufferFrames) noexcept;
    ~AudioEngine() noexcept;

    bool start() noexcept;
    void stop() noexcept;
    const char* backendName() const noexcept;

    // Transport & Global Controls
    void setPlaying(bool playing) noexcept;
    void stopAndRewind() noexcept;
    void seekBeat(double beat) noexcept;
    void setBpm(double bpm) noexcept;
    void setTimeSignature(int32_t num, int32_t den) noexcept;
    void setTransportMode(ORTransportMode mode) noexcept;
    void setLoopBars(int32_t bars) noexcept;
    void setCountdownEnabled(bool enabled) noexcept;
    void setSwing(float swingAmount) noexcept;

    void setMetronomeEnabled(bool enabled) noexcept;
    void setMetronomeSound(ORMetronomeSound sound) noexcept;
    void setMetronomeVolume(float volume) noexcept;

    void setMasterVolume(float volume) noexcept;
    void setMasterPitch(float semitones) noexcept;

    // Channel Rack & Step Sequencer (UI thread)
    void setChannelCount(int32_t count) noexcept;
    void setChannelConfig(
        int32_t channelIndex,
        ORChannelType type,
        bool muted,
        bool soloed,
        float volume,
        float pan,
        int32_t mixerTrack,
        int32_t stepLength,
        int32_t cutGroup,
        int32_t cutByGroup,
        float swingMix
    ) noexcept;
    void setStep(int32_t channelIndex, int32_t stepIndex, ORStepParams params) noexcept;
    bool loadChannelSample(int32_t channelIndex, const char* filePath);
    uint32_t getChannelWaveform(int32_t channelIndex, float* outPeaks, uint32_t numBins) const noexcept;
    void setSamplerParams(int32_t channelIndex, ORSamplerParams params) noexcept;
    void setThreeOscParams(int32_t channelIndex, ORThreeOscParams params) noexcept;
    void setOpenSynthParams(int32_t channelIndex, OROpenSynthParams params) noexcept;
    bool loadDrumPadSample(int32_t channelIndex, int32_t padIndex, const char* filePath, float vol, float pan, float pitchSt, int32_t cutGroup);
    void setSlicerRegions(int32_t channelIndex, int32_t sliceCount, const float* starts, const float* ends, const float* pitches) noexcept;
    void setLayerConfig(int32_t channelIndex, uint32_t childMask, bool splitZones) noexcept;
    uint32_t readStereoScope(float* outL, float* outR, uint32_t maxSamples) noexcept;
    void setEdisonRecording(bool recording) noexcept;
    uint32_t drainEdison(float* outL, float* outR, uint32_t maxFrames) noexcept;
    void clearPianoNotes(int32_t channelIndex) noexcept;
    void addPianoNote(int32_t channelIndex, ORPianoNote note) noexcept;
    double getChannelActivePitch(int32_t channelIndex) const noexcept;

    // Playlist SONG Mode (Phase 4)
    void setSongLengthBeats(double beats) noexcept;
    void clearSongEvents() noexcept;
    void addSongEvent(ORSongEvent ev) noexcept;
    void clearAudioClips() noexcept;
    bool addAudioClip(ORAudioClipDesc desc, float* outPeaks, uint32_t numBins);
    void clearAutoClips() noexcept;
    void addAutoClip(ORAutoClipDesc desc) noexcept;

    // Mixer & Built-In FX (Phase 5)
    void setMixerTrack(int32_t trackIndex, ORMixerTrackParams params) noexcept;
    void setMixerSend(int32_t srcTrack, int32_t sendSlot, int32_t destTrack, float amount, bool isSidechain) noexcept;
    void setMixerFXSlot(int32_t trackIndex, int32_t fxSlot, ORFXParams params) noexcept;
    void swapMixerFXSlots(int32_t trackIndex, int32_t slotA, int32_t slotB) noexcept;
    void getMixerPeaks(float* outL, float* outR, uint32_t maxTracks) const noexcept;
    void getSpectrum16(float* out16) const noexcept;
    float getFXGainReductionDb(int32_t trackIndex, int32_t fxSlot) const noexcept;

    void channelNoteOn(int32_t channelIndex, uint8_t midiNote, float velocity) noexcept;
    void channelNoteOff(int32_t channelIndex, uint8_t midiNote) noexcept;

    void noteOn(uint8_t midiNote, float velocity) noexcept;
    void noteOff(uint8_t midiNote) noexcept;
    void allNotesOff() noexcept;

    bool auditionFile(const char* filePath, float* outPeaks, uint32_t numBins);
    void auditionStop() noexcept;

    // Telemetry & Scope
    ORTelemetry getTelemetry() const noexcept;
    uint32_t readScope(float* outSamples, uint32_t maxSamples) noexcept;

    // RT-safe core render
    void processBlock(float* outL, float* outR, uint32_t numFrames) noexcept;

private:
#if defined(__APPLE__)
    static OSStatus renderCallback(
        void* inRefCon,
        AudioUnitRenderActionFlags* ioActionFlags,
        const AudioTimeStamp* ioTimeStamp,
        UInt32 inBusNumber,
        UInt32 inNumberFrames,
        AudioBufferList* ioData
    ) noexcept;

    void configureLowLatencyDevice() noexcept;
    AudioUnit outputUnit_ = nullptr;
#else
    void audioThreadLoop() noexcept;
    std::thread audioThread_;
    std::atomic<bool> stopRequested_{false};
    std::vector<float> rtScratchL_;
    std::vector<float> rtScratchR_;
    std::vector<float> rtInterleaved_;
    std::atomic<const char*> activeBackendName_{"Offline"};
#endif

    void applyCommand(const EngineCommand& cmd) noexcept;

    std::atomic<bool> isRunning_{false};

    // Lock-free parameters
    std::atomic<bool> isPlaying_{false};
    std::atomic<double> bpm_{130.0};
    std::atomic<int32_t> timeSigNum_{4};
    std::atomic<int32_t> timeSigDen_{4};
    std::atomic<int32_t> transportMode_{OR_MODE_PATTERN};
    std::atomic<int32_t> loopBars_{1};
    std::atomic<bool> countdownEnabled_{false};
    std::atomic<float> swingAmount_{0.0f};

    std::atomic<bool> metronomeEnabled_{false};
    std::atomic<int32_t> metronomeSound_{OR_METRO_TICK};
    std::atomic<float> metronomeVolume_{0.75f};

    std::atomic<float> masterVolume_{0.85f};
    std::atomic<float> masterPitch_{0.0f};

    // Audio-thread-owned state
    double sampleRate_ = 48000.0;
    uint32_t bufferFrames_ = 256;
    uint64_t samplePosition_ = 0;
    double beatPhase_ = 0.0;
    int64_t lastTriggeredBeatIndex_ = -1;
    bool wasPlayingLastBlock_ = false;
    int32_t countdownBeatsRemaining_ = 0;
    double countdownPhase_ = 0.0;
    float smoothedMasterVol_ = 0.85f;

    MetronomeVoice metronomeVoice_;
    PreviewSynth previewSynth_;
    SequencerEngine sequencer_;
    PlaylistEngine playlist_;
    MixerEngine mixer_;
    double songPrevBeatPhase_ = -1.0;

    // UI-thread-owned sample lifetime pool (never touched by audio thread)
    std::vector<std::shared_ptr<SampleBuffer>> sampleRetainPool_;
    std::array<std::shared_ptr<SampleBuffer>, kMaxChannels> uiChannelSamples_{};

    // Wait-free SPSC queues (large command queue for full pattern switches)
    LockFreeRingBuffer<EngineCommand, 4096> commandQueue_;
    LockFreeRingBuffer<float, 8192> scopeRing_;
    LockFreeRingBuffer<float, 8192> stereoScopeL_;
    LockFreeRingBuffer<float, 8192> stereoScopeR_;
    std::atomic<bool> edisonRecording_{false};
    LockFreeRingBuffer<float, 65536> edisonRingL_;
    LockFreeRingBuffer<float, 65536> edisonRingR_;

    // Atomic telemetry
    std::atomic<uint64_t> telemSamplePos_{0};
    std::atomic<double> telemPpqPos_{0.0};
    std::atomic<int32_t> telemBar_{1};
    std::atomic<int32_t> telemBeat_{1};
    std::atomic<int32_t> telemStep_{1};
    std::atomic<int32_t> telemCountdownLeft_{0};
    std::atomic<float> telemPeakL_{0.0f};
    std::atomic<float> telemPeakR_{0.0f};
    std::atomic<float> telemCpuPercent_{0.0f};
    std::atomic<int32_t> telemActiveVoices_{0};
    std::atomic<double> telemSampleRate_{48000.0};
    std::atomic<uint32_t> telemBufferFrames_{256};
    std::atomic<bool> telemAuditionPlaying_{false};
    std::atomic<float> telemAuditionProgress_{0.0f};
};

} // namespace openroom
