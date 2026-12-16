#pragma once

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdint>
#include "SamplerVoice.hpp"
#include "ThreeOscVoice.hpp"
#include "OpenSynthVoice.hpp"

namespace openroom {

static constexpr int kMaxChannels = 32;
static constexpr int kMaxSteps = 64;
static constexpr int kMaxPianoNotesPerChannel = 512;
static constexpr int kMaxSamplerVoices = 48;
static constexpr int kMaxThreeOscVoices = 32;
static constexpr int kMaxOpenSynthVoices = 24;

enum class ChannelGeneratorType : int32_t {
    Sampler = 0,
    ThreeOsc = 1,
    OpenSynth = 2,
    DrumPadRack = 3,
    LoopSlicer = 4,
    Layer = 5
};

struct DrumPadSlot {
    const SampleBuffer* sample = nullptr;
    float volume = 0.9f;
    float pan = 0.0f;
    float pitchSemitones = 0.0f;
    int32_t cutGroup = 0;
    int32_t mixerTrack = -1; // -1 = inherit channel track
};

struct SliceRegion {
    float startNorm = 0.0f;
    float endNorm = 1.0f;
    float pitchSemitones = 0.0f;
};

struct StepCell {
    bool active = false;
    uint8_t note = 60;
    float velocity = 0.85f;
    float pan = 0.0f;
    float release = 1.0f;
    float modX = 1.0f;
    float finePitch = 0.0f;
    float shift = 0.0f;
};

struct PianoRollNote {
    uint32_t id = 0;
    double startBeat = 0.0;
    double durationBeats = 0.25;
    uint8_t midiNote = 60;
    float velocity = 0.85f;
    float pan = 0.0f;
    float releaseScale = 1.0f;
    float modX = 1.0f;
    float modY = 0.5f;
    float finePitchCents = 0.0f;
    uint8_t colorGroup = 0; // 0..15 (MIDI/Slide color group)
    bool isSlide = false;
    bool isPorta = false;
    bool muted = false;
};

struct DelayedStepTrigger {
    bool active = false;
    uint32_t countdownSamples = 0;
    int channelIndex = 0;
    StepCell cell{};
    uint32_t stepDurationSamples = 6000;
};

struct ChannelRackSlot {
    ChannelGeneratorType type = ChannelGeneratorType::Sampler;
    bool enabled = false;
    bool muted = false;
    bool soloed = false;
    float volume = 0.85f;
    float pan = 0.0f;
    int32_t mixerTrack = 1;
    int32_t stepLength = 16;
    int32_t cutGroup = 0;
    int32_t cutByGroup = 0;
    float swingMix = 1.0f;

    const SampleBuffer* sample = nullptr;
    SamplerConfig samplerCfg{};
    ThreeOscConfig threeOscCfg = ThreeOscConfig::defaultLead();
    OpenSynthConfig openSynthCfg{};
    std::array<DrumPadSlot, 16> drumPads{};
    std::array<SliceRegion, 16> sliceRegions{};
    int32_t sliceCount = 8;
    uint32_t layerChildMask = 0; // Bitmask of child channel indices for Layer
    bool layerSplitZones = false;
    std::array<StepCell, kMaxSteps> steps{};

    // Phase 3: Full Piano Roll note bank per channel (strictly fixed-size, RT-safe)
    int32_t pianoNoteCount = 0;
    std::array<PianoRollNote, kMaxPianoNotesPerChannel> pianoNotes{};
    double lastPlayedPitchSt = 60.0; // For Porta note gliding
    bool hasLastPitch = false;
};

// Browser Instant Audition Voice (strictly RT-safe)
class AuditionVoice {
public:
    void start(const SampleBuffer* buf, double engineSr) noexcept {
        if (!buf || buf->frameCount == 0) {
            stop();
            return;
        }
        sample_ = buf;
        pos_ = 0.0;
        inc_ = buf->sampleRate / (engineSr > 0.0 ? engineSr : 48000.0);
        playing_ = true;
    }

    void stop() noexcept {
        playing_ = false;
        sample_ = nullptr;
        pos_ = 0.0;
    }

    bool isPlaying() const noexcept { return playing_; }

    float progress() const noexcept {
        if (!playing_ || !sample_ || sample_->frameCount == 0) return 0.0f;
        return std::clamp(static_cast<float>(pos_ / static_cast<double>(sample_->frameCount)), 0.0f, 1.0f);
    }

    void processSample(float& outL, float& outR) noexcept {
        if (!playing_ || !sample_) return;
        const uint32_t idx = static_cast<uint32_t>(pos_);
        if (idx >= sample_->frameCount) {
            stop();
            return;
        }
        const uint32_t i1 = std::min(idx + 1, sample_->frameCount - 1);
        const float frac = static_cast<float>(pos_ - static_cast<double>(idx));
        const float l = sample_->left[idx] + frac * (sample_->left[i1] - sample_->left[idx]);
        const float r = sample_->right[idx] + frac * (sample_->right[i1] - sample_->right[idx]);
        outL += l * 0.85f;
        outR += r * 0.85f;
        pos_ += inc_;
        if (pos_ >= static_cast<double>(sample_->frameCount)) {
            stop();
        }
    }

private:
    const SampleBuffer* sample_ = nullptr;
    double pos_ = 0.0;
    double inc_ = 1.0;
    bool playing_ = false;
};

// Core RT-safe Step Sequencer + Piano Roll + Polyphonic Sampler/3xOsc Voice Pool
class SequencerEngine {
public:
    SequencerEngine() noexcept = default;

    void setSampleRate(double sr) noexcept {
        sr_ = sr > 0.0 ? sr : 48000.0;
    }

    void resetTiming() noexcept {
        lastTriggeredStepIndex_ = -1;
        prevBeatPhase_ = -1.0;
        for (auto& d : delayedTriggers_) d.active = false;
    }

    void allNotesOff() noexcept {
        for (auto& v : samplerVoices_) v.release();
        for (auto& v : threeOscVoices_) v.release();
        for (auto& v : openSynthVoices_) v.release();
    }

    void chokeGroup(int cutByGroup) noexcept {
        if (cutByGroup <= 0) return;
        for (auto& v : samplerVoices_) {
            if (v.isActive() && v.cutGroup() == cutByGroup) v.choke();
        }
        for (auto& v : threeOscVoices_) {
            if (v.isActive() && v.cutGroup() == cutByGroup) v.choke();
        }
        for (auto& v : openSynthVoices_) {
            if (v.isActive() && v.cutGroup() == cutByGroup) v.choke();
        }
    }

    void triggerSlideNote(
        int chIdx,
        uint8_t colorGroup,
        double targetPitchSt,
        float targetVel,
        float targetPan,
        uint32_t durationSamples
    ) noexcept {
        for (auto& v : samplerVoices_) {
            if (v.isActive() && v.channelIndex() == chIdx && v.colorGroup() == colorGroup) {
                v.startSlide(targetPitchSt, targetVel, targetPan, durationSamples);
            }
        }
        for (auto& v : threeOscVoices_) {
            if (v.isActive() && v.channelIndex() == chIdx && v.colorGroup() == colorGroup) {
                v.startSlide(targetPitchSt, targetVel, targetPan, durationSamples);
            }
        }
        for (auto& v : openSynthVoices_) {
            if (v.isActive() && v.channelIndex() == chIdx && v.colorGroup() == colorGroup) {
                v.startSlide(targetPitchSt, targetVel, targetPan, durationSamples);
            }
        }
    }

    void triggerChannelVoice(
        int chIdx,
        uint8_t midiNote,
        float velocity,
        float stepPan,
        float finePitchCents,
        float modX,
        float releaseScale,
        uint32_t autoGateSamples,
        uint8_t colorGroup = 0,
        uint32_t noteInstanceId = 0,
        bool isPorta = false
    ) noexcept {
        if (chIdx < 0 || chIdx >= kMaxChannels) return;
        ChannelRackSlot& ch = channels_[chIdx];
        if (!ch.enabled) return;

        if (ch.cutByGroup > 0) {
            chokeGroup(ch.cutByGroup);
        }

        const double targetPitch = static_cast<double>(midiNote) + static_cast<double>(finePitchCents) / 100.0;
        const bool doPorta = isPorta && ch.hasLastPitch;
        const uint8_t startMidi = doPorta ? static_cast<uint8_t>(std::clamp(std::round(ch.lastPlayedPitchSt), 0.0, 127.0)) : midiNote;
        const float startFine = doPorta ? static_cast<float>((ch.lastPlayedPitchSt - static_cast<double>(startMidi)) * 100.0) : finePitchCents;
        const uint32_t portaSamples = static_cast<uint32_t>(sr_ * 0.065); // Crisp 65ms portamento glide

        if (ch.type == ChannelGeneratorType::Layer) {
            // Trigger all child channels in layerChildMask (with optional Split Children zones!)
            int childCount = 0;
            for (int c = 0; c < channelCount_; ++c) {
                if (c != chIdx && ((ch.layerChildMask >> c) & 1u)) ++childCount;
            }
            if (childCount == 0) return;
            int rank = 0;
            for (int c = 0; c < channelCount_; ++c) {
                if (c == chIdx || !((ch.layerChildMask >> c) & 1u)) continue;
                if (ch.layerSplitZones) {
                    const int zone = (static_cast<int>(midiNote) - 48) / std::max(1, 24 / childCount);
                    if (std::clamp(zone, 0, childCount - 1) != rank) { ++rank; continue; }
                }
                triggerChannelVoice(c, midiNote, velocity, stepPan, finePitchCents, modX, releaseScale, autoGateSamples, colorGroup, noteInstanceId, isPorta);
                ++rank;
            }
            return;
        }

        if (ch.type == ChannelGeneratorType::Sampler) {
            if (!ch.sample || ch.sample->frameCount == 0) return;
            SamplerVoice* slot = allocateSamplerVoice();
            slot->trigger(
                ch.sample, chIdx, ch.cutGroup, startMidi, velocity, stepPan,
                startFine, modX, releaseScale, ch.samplerCfg, sr_, colorGroup, noteInstanceId
            );
            if (doPorta) {
                slot->startSlide(targetPitch, velocity, stepPan, portaSamples);
            }
        } else if (ch.type == ChannelGeneratorType::DrumPadRack) {
            // 16 pads mapped to MIDI 36..51 (or wrapped mod 16 from C4=60 for convenience)
            const int padIdx = (midiNote >= 36 && midiNote < 52)
                ? static_cast<int>(midiNote - 36)
                : (static_cast<int>(midiNote) % 16);
            const DrumPadSlot& pad = ch.drumPads[padIdx];
            if (!pad.sample || pad.sample->frameCount == 0) return;
            if (pad.cutGroup > 0) chokeGroup(pad.cutGroup);
            SamplerVoice* slot = allocateSamplerVoice();
            const uint8_t padNote = static_cast<uint8_t>(std::clamp(60 + static_cast<int>(std::round(pad.pitchSemitones)), 24, 96));
            slot->trigger(
                pad.sample, chIdx, pad.cutGroup, padNote, velocity * pad.volume,
                std::clamp(stepPan + pad.pan, -1.0f, 1.0f), 0.0f, modX, releaseScale,
                ch.samplerCfg, sr_, colorGroup, noteInstanceId
            );
        } else if (ch.type == ChannelGeneratorType::LoopSlicer) {
            if (!ch.sample || ch.sample->frameCount == 0) return;
            const int sCount = std::clamp(ch.sliceCount, 1, 16);
            const int sliceIdx = std::clamp(static_cast<int>(midiNote) - 60, 0, sCount - 1);
            const SliceRegion& reg = ch.sliceRegions[sliceIdx];
            SamplerConfig sliceCfg = ch.samplerCfg;
            sliceCfg.trimStart = reg.startNorm;
            sliceCfg.trimEnd = std::max(reg.startNorm + 0.02f, reg.endNorm);
            SamplerVoice* slot = allocateSamplerVoice();
            const uint8_t sliceMidi = static_cast<uint8_t>(std::clamp(60 + static_cast<int>(std::round(reg.pitchSemitones)), 24, 96));
            slot->trigger(
                ch.sample, chIdx, ch.cutGroup, sliceMidi, velocity, stepPan,
                finePitchCents, modX, releaseScale, sliceCfg, sr_, colorGroup, noteInstanceId
            );
        } else if (ch.type == ChannelGeneratorType::OpenSynth) {
            OpenSynthVoice* slot = allocateOpenSynthVoice();
            slot->trigger(
                chIdx, ch.cutGroup, startMidi, velocity, stepPan,
                startFine, modX, releaseScale, autoGateSamples, ch.openSynthCfg, sr_, colorGroup, noteInstanceId
            );
            if (doPorta) {
                slot->startSlide(targetPitch, velocity, stepPan, portaSamples);
            }
        } else {
            ThreeOscVoice* slot = allocateThreeOscVoice();
            slot->trigger(
                chIdx, ch.cutGroup, startMidi, velocity, stepPan,
                startFine, modX, releaseScale, autoGateSamples, ch.threeOscCfg, sr_, colorGroup, noteInstanceId
            );
            if (doPorta) {
                slot->startSlide(targetPitch, velocity, stepPan, portaSamples);
            }
        }

        ch.lastPlayedPitchSt = targetPitch;
        ch.hasLastPitch = true;
    }

    void releaseNoteByInstance(int chIdx, uint32_t noteInstanceId) noexcept {
        for (auto& v : samplerVoices_) {
            if (v.isActive() && v.channelIndex() == chIdx && v.noteInstanceId() == noteInstanceId) v.release();
        }
        for (auto& v : threeOscVoices_) {
            if (v.isActive() && v.channelIndex() == chIdx && v.noteInstanceId() == noteInstanceId) v.release();
        }
        for (auto& v : openSynthVoices_) {
            if (v.isActive() && v.channelIndex() == chIdx && v.noteInstanceId() == noteInstanceId) v.release();
        }
    }

    void releaseChannelNote(int chIdx, uint8_t midiNote) noexcept {
        if (chIdx >= 0 && chIdx < channelCount_ && channels_[chIdx].type == ChannelGeneratorType::Layer) {
            for (int c = 0; c < channelCount_; ++c) {
                if (c != chIdx && ((channels_[chIdx].layerChildMask >> c) & 1u)) releaseChannelNote(c, midiNote);
            }
            return;
        }
        for (auto& v : samplerVoices_) {
            if (v.isActive() && v.channelIndex() == chIdx && v.midiNote() == midiNote) v.release();
        }
        for (auto& v : threeOscVoices_) {
            if (v.isActive() && v.channelIndex() == chIdx && v.midiNote() == midiNote) v.release();
        }
        for (auto& v : openSynthVoices_) {
            if (v.isActive() && v.channelIndex() == chIdx && v.midiNote() == midiNote) v.release();
        }
    }

    // Called per-sample when transport is actively playing
    void advanceTransport(double beatPhase, double beatsPerSample, double bpm, float globalSwing) noexcept {
        const double windowStart = (prevBeatPhase_ < 0.0 || prevBeatPhase_ > beatPhase + beatsPerSample) ? beatPhase : prevBeatPhase_;
        const double windowEnd = beatPhase + beatsPerSample;
        prevBeatPhase_ = windowEnd;

        bool anySolo = false;
        for (int c = 0; c < channelCount_; ++c) {
            if (channels_[c].enabled && channels_[c].soloed) {
                anySolo = true;
                break;
            }
        }

        // 1. Piano Roll exact-beat note & slide playback (for channels that contain Piano Roll notes)
        const double samplesPerBeat = (60.0 / std::max(20.0, bpm)) * sr_;
        for (int c = 0; c < channelCount_; ++c) {
            const ChannelRackSlot& ch = channels_[c];
            if (!ch.enabled || ch.pianoNoteCount <= 0) continue;
            if (anySolo ? !ch.soloed : ch.muted) continue;

            for (int n = 0; n < ch.pianoNoteCount; ++n) {
                const PianoRollNote& note = ch.pianoNotes[n];
                if (note.muted) continue;

                // Trigger Note-On or Slide-Start if startBeat falls in [windowStart, windowEnd)
                if (note.startBeat >= windowStart && note.startBeat < windowEnd) {
                    if (note.isSlide) {
                        const double targetPitch = static_cast<double>(note.midiNote) + static_cast<double>(note.finePitchCents) / 100.0;
                        const uint32_t slideDur = static_cast<uint32_t>(std::max(1.0, note.durationBeats * samplesPerBeat));
                        triggerSlideNote(c, note.colorGroup, targetPitch, note.velocity, note.pan, slideDur);
                    } else {
                        triggerChannelVoice(
                            c, note.midiNote, note.velocity, note.pan,
                            note.finePitchCents, note.modX, note.releaseScale,
                            0u, note.colorGroup, note.id, note.isPorta
                        );
                    }
                }

                // Trigger exact Note-Off at note end (non-slide notes)
                if (!note.isSlide) {
                    const double endBeat = note.startBeat + std::max(0.02, note.durationBeats);
                    if (endBeat >= windowStart && endBeat < windowEnd) {
                        releaseNoteByInstance(c, note.id);
                    }
                }
            }
        }

        // 2. Step Sequencer playback (for channels with NO Piano Roll notes)
        const int64_t globalStepIndex = static_cast<int64_t>(std::floor(beatPhase * 4.0));
        if (globalStepIndex != lastTriggeredStepIndex_) {
            lastTriggeredStepIndex_ = globalStepIndex;

            const double stepDurationSec = (60.0 / std::max(20.0, bpm)) * 0.25;
            const uint32_t stepSamples = static_cast<uint32_t>(std::max(64.0, stepDurationSec * sr_));
            const bool isOddStep = (globalStepIndex & 1) != 0;

            for (int c = 0; c < channelCount_; ++c) {
                const ChannelRackSlot& ch = channels_[c];
                if (!ch.enabled || ch.pianoNoteCount > 0) continue; // Piano Roll overrides step grid cleanly (FL behavior)
                if (anySolo ? !ch.soloed : ch.muted) continue;

                const int len = std::clamp(ch.stepLength, 1, kMaxSteps);
                const int localStep = static_cast<int>(globalStepIndex % len);
                const StepCell& cell = ch.steps[localStep];
                if (!cell.active) continue;

                float totalDelaySteps = std::clamp(cell.shift, 0.0f, 0.95f);
                if (isOddStep) {
                    totalDelaySteps += std::clamp(globalSwing, 0.0f, 1.0f) * std::clamp(ch.swingMix, 0.0f, 1.0f) * 0.66f;
                }

                const uint32_t delaySamples = static_cast<uint32_t>(totalDelaySteps * static_cast<float>(stepSamples));
                const uint32_t autoGate = (ch.type == ChannelGeneratorType::ThreeOsc)
                    ? static_cast<uint32_t>(stepSamples * 0.85f)
                    : 0u;

                if (delaySamples == 0) {
                    triggerChannelVoice(
                        c, cell.note, cell.velocity, cell.pan,
                        cell.finePitch, cell.modX, cell.release, autoGate
                    );
                } else {
                    scheduleDelayedTrigger(c, cell, delaySamples, autoGate);
                }
            }
        }

        for (auto& d : delayedTriggers_) {
            if (!d.active) continue;
            if (d.countdownSamples == 0) {
                d.active = false;
                triggerChannelVoice(
                    d.channelIndex, d.cell.note, d.cell.velocity, d.cell.pan,
                    d.cell.finePitch, d.cell.modX, d.cell.release, d.stepDurationSamples
                );
            } else {
                --d.countdownSamples;
            }
        }
    }

    void renderSample(float masterPitchSt, float& outL, float& outR) noexcept {
        for (auto& v : samplerVoices_) {
            if (!v.isActive()) continue;
            const int chIdx = v.channelIndex();
            const float vol = (chIdx >= 0 && chIdx < kMaxChannels) ? channels_[chIdx].volume : 0.85f;
            const float pan = (chIdx >= 0 && chIdx < kMaxChannels) ? channels_[chIdx].pan : 0.0f;
            v.processSample(masterPitchSt, vol, pan, outL, outR);
        }

        for (auto& v : threeOscVoices_) {
            if (!v.isActive()) continue;
            const int chIdx = v.channelIndex();
            const float vol = (chIdx >= 0 && chIdx < kMaxChannels) ? channels_[chIdx].volume : 0.85f;
            const float pan = (chIdx >= 0 && chIdx < kMaxChannels) ? channels_[chIdx].pan : 0.0f;
            const ThreeOscConfig& cfg = (chIdx >= 0 && chIdx < kMaxChannels)
                ? channels_[chIdx].threeOscCfg
                : defaultThreeOsc_;
            v.processSample(masterPitchSt, vol, pan, cfg, outL, outR);
        }

        audition_.processSample(outL, outR);
    }

    template <typename MixerSink>
    void renderSampleToMixer(float masterPitchSt, MixerSink& mixer, float& directL, float& directR) noexcept {
        for (auto& v : samplerVoices_) {
            if (!v.isActive()) continue;
            const int chIdx = v.channelIndex();
            const float vol = (chIdx >= 0 && chIdx < kMaxChannels) ? channels_[chIdx].volume : 0.85f;
            const float pan = (chIdx >= 0 && chIdx < kMaxChannels) ? channels_[chIdx].pan : 0.0f;
            const int tr = (chIdx >= 0 && chIdx < kMaxChannels) ? channels_[chIdx].mixerTrack : 0;
            float vl = 0.0f, vr = 0.0f;
            v.processSample(masterPitchSt, vol, pan, vl, vr);
            mixer.addInput(tr, vl, vr);
        }

        for (auto& v : threeOscVoices_) {
            if (!v.isActive()) continue;
            const int chIdx = v.channelIndex();
            const float vol = (chIdx >= 0 && chIdx < kMaxChannels) ? channels_[chIdx].volume : 0.85f;
            const float pan = (chIdx >= 0 && chIdx < kMaxChannels) ? channels_[chIdx].pan : 0.0f;
            const int tr = (chIdx >= 0 && chIdx < kMaxChannels) ? channels_[chIdx].mixerTrack : 0;
            const ThreeOscConfig& cfg = (chIdx >= 0 && chIdx < kMaxChannels)
                ? channels_[chIdx].threeOscCfg
                : defaultThreeOsc_;
            float vl = 0.0f, vr = 0.0f;
            v.processSample(masterPitchSt, vol, pan, cfg, vl, vr);
            mixer.addInput(tr, vl, vr);
        }

        for (auto& v : openSynthVoices_) {
            if (!v.isActive()) continue;
            const int chIdx = v.channelIndex();
            const float vol = (chIdx >= 0 && chIdx < kMaxChannels) ? channels_[chIdx].volume : 0.85f;
            const float pan = (chIdx >= 0 && chIdx < kMaxChannels) ? channels_[chIdx].pan : 0.0f;
            const int tr = (chIdx >= 0 && chIdx < kMaxChannels) ? channels_[chIdx].mixerTrack : 0;
            const OpenSynthConfig& cfg = (chIdx >= 0 && chIdx < kMaxChannels) ? channels_[chIdx].openSynthCfg : defaultOpenSynth_;
            float vl = 0.0f, vr = 0.0f;
            v.processSample(masterPitchSt, vol, pan, cfg, vl, vr);
            mixer.addInput(tr, vl, vr);
        }

        audition_.processSample(directL, directR);
    }

    int activeVoiceCount() const noexcept {
        int count = audition_.isPlaying() ? 1 : 0;
        for (const auto& v : samplerVoices_) if (v.isActive()) ++count;
        for (const auto& v : threeOscVoices_) if (v.isActive()) ++count;
        for (const auto& v : openSynthVoices_) if (v.isActive()) ++count;
        return count;
    }

    double firstActiveVoicePitch(int chIdx) const noexcept {
        for (const auto& v : samplerVoices_) {
            if (v.isActive() && v.channelIndex() == chIdx) return v.currentPitchSemitones();
        }
        for (const auto& v : threeOscVoices_) {
            if (v.isActive() && v.channelIndex() == chIdx) return v.currentPitchSemitones();
        }
        for (const auto& v : openSynthVoices_) {
            if (v.isActive() && v.channelIndex() == chIdx) return v.currentPitchSemitones();
        }
        return -1.0;
    }

    ChannelRackSlot& channel(int index) noexcept {
        return channels_[std::clamp(index, 0, kMaxChannels - 1)];
    }
    const ChannelRackSlot& channel(int index) const noexcept {
        return channels_[std::clamp(index, 0, kMaxChannels - 1)];
    }

    int channelCount() const noexcept { return channelCount_; }
    void setChannelCount(int count) noexcept {
        channelCount_ = std::clamp(count, 0, kMaxChannels);
        for (int i = 0; i < kMaxChannels; ++i) {
            channels_[i].enabled = (i < channelCount_);
        }
    }

    AuditionVoice& audition() noexcept { return audition_; }
    const AuditionVoice& audition() const noexcept { return audition_; }

private:
    SamplerVoice* allocateSamplerVoice() noexcept {
        for (auto& v : samplerVoices_) {
            if (!v.isActive()) return &v;
        }
        SamplerVoice* stolen = &samplerVoices_[samplerCursor_];
        samplerCursor_ = (samplerCursor_ + 1) % kMaxSamplerVoices;
        return stolen;
    }

    ThreeOscVoice* allocateThreeOscVoice() noexcept {
        for (auto& v : threeOscVoices_) {
            if (!v.isActive()) return &v;
        }
        ThreeOscVoice* stolen = &threeOscVoices_[threeOscCursor_];
        threeOscCursor_ = (threeOscCursor_ + 1) % kMaxThreeOscVoices;
        return stolen;
    }

    OpenSynthVoice* allocateOpenSynthVoice() noexcept {
        for (auto& v : openSynthVoices_) {
            if (!v.isActive()) return &v;
        }
        OpenSynthVoice* stolen = &openSynthVoices_[openSynthCursor_];
        openSynthCursor_ = (openSynthCursor_ + 1) % kMaxOpenSynthVoices;
        return stolen;
    }

    void scheduleDelayedTrigger(int chIdx, const StepCell& cell, uint32_t delaySamples, uint32_t gateSamples) noexcept {
        for (auto& d : delayedTriggers_) {
            if (!d.active) {
                d.active = true;
                d.channelIndex = chIdx;
                d.cell = cell;
                d.countdownSamples = delaySamples;
                d.stepDurationSamples = gateSamples;
                return;
            }
        }
    }

    double sr_ = 48000.0;
    int channelCount_ = 0;
    int64_t lastTriggeredStepIndex_ = -1;
    double prevBeatPhase_ = -1.0;
    std::array<ChannelRackSlot, kMaxChannels> channels_{};
    std::array<SamplerVoice, kMaxSamplerVoices> samplerVoices_{};
    std::array<ThreeOscVoice, kMaxThreeOscVoices> threeOscVoices_{};
    std::array<OpenSynthVoice, kMaxOpenSynthVoices> openSynthVoices_{};
    std::array<DelayedStepTrigger, 128> delayedTriggers_{};
    int samplerCursor_ = 0;
    int threeOscCursor_ = 0;
    int openSynthCursor_ = 0;
    ThreeOscConfig defaultThreeOsc_ = ThreeOscConfig::defaultLead();
    OpenSynthConfig defaultOpenSynth_{};
    AuditionVoice audition_{};
};

} // namespace openroom
