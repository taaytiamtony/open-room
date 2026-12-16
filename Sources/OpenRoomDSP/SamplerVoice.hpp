#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>
#include "SampleBuffer.hpp"
#include "DAHDSREnvelope.hpp"
#include "StateVariableFilter.hpp"

namespace openroom {

struct SamplerConfig {
    float trimStart = 0.0f;       // [0..0.95]
    float trimEnd = 1.0f;         // [0.05..1.0]
    bool reverse = false;
    bool normalize = false;
    float filterCutoff = 1.0f;    // [0..1]
    float filterRes = 0.08f;      // [0..0.95]
    DAHDSRParams envelope{};
};

// Real-time safe stereo Sampler voice with linear pitch interpolation, DAHDSR, SVF filter,
// Cut Group choking, and authentic FL Studio Slide Note pitch/velocity/pan gliding.
class SamplerVoice {
public:
    void trigger(
        const SampleBuffer* sample,
        int channelIndex,
        int cutGroup,
        uint8_t midiNote,
        float velocity,
        float stepPan,
        float finePitchCents,
        float modX,
        float releaseScale,
        const SamplerConfig& cfg,
        double engineSampleRate,
        uint8_t colorGroup = 0,
        uint32_t noteInstanceId = 0
    ) noexcept {
        if (!sample || sample->frameCount == 0) {
            active_ = false;
            return;
        }

        sample_ = sample;
        channelIndex_ = channelIndex;
        cutGroup_ = cutGroup;
        colorGroup_ = colorGroup;
        noteInstanceId_ = noteInstanceId;
        midiNote_ = midiNote;
        currentPitchSt_ = static_cast<double>(midiNote) + (static_cast<double>(finePitchCents) / 100.0);
        velocity_ = std::clamp(velocity, 0.01f, 1.0f);
        stepPan_ = std::clamp(stepPan, -1.0f, 1.0f);
        reverse_ = cfg.reverse;
        engineSr_ = engineSampleRate > 0.0 ? engineSampleRate : 48000.0;

        sliding_ = false;
        slideSamplesLeft_ = 0;

        const uint32_t total = sample->frameCount;
        startFrame_ = static_cast<uint32_t>(std::clamp(cfg.trimStart, 0.0f, 0.95f) * static_cast<float>(total));
        endFrame_ = static_cast<uint32_t>(std::clamp(cfg.trimEnd, cfg.trimStart + 0.02f, 1.0f) * static_cast<float>(total));
        if (endFrame_ <= startFrame_) endFrame_ = total;

        pos_ = reverse_ ? static_cast<double>(endFrame_ - 1) : static_cast<double>(startFrame_);
        srRatio_ = sample->sampleRate / engineSr_;
        recomputeIncrement();

        normGain_ = 1.0f;
        if (cfg.normalize) {
            const float peak = sample->maxAbsPeak();
            if (peak > 0.001f) normGain_ = 0.95f / peak;
        }

        const float combinedCut = std::clamp(cfg.filterCutoff * std::clamp(modX, 0.05f, 1.0f), 0.0f, 1.0f);
        const float cutoffHz = 55.0f * std::pow(360.0f, combinedCut);
        filterL_.reset();
        filterR_.reset();
        filterL_.setParams(cutoffHz, cfg.filterRes, engineSr_);
        filterR_.setParams(cutoffHz, cfg.filterRes, engineSr_);
        filterBypass_ = (combinedCut > 0.985f && cfg.filterRes < 0.12f);

        DAHDSRParams envParams = cfg.envelope;
        envParams.releaseSec *= std::clamp(releaseScale, 0.2f, 3.0f);
        envelope_.trigger(envParams, engineSr_);
        declickSamples_ = 0;
        active_ = true;
    }

    // Authentic FL Studio Slide Note glide (pitch + velocity + pan over slide duration)
    void startSlide(double targetPitchSt, float targetVel, float targetPan, uint32_t durationSamples) noexcept {
        if (!active_) return;
        const uint32_t dur = std::max<uint32_t>(1, durationSamples);
        sliding_ = true;
        slideSamplesLeft_ = dur;
        slidePitchDelta_ = (targetPitchSt - currentPitchSt_) / static_cast<double>(dur);
        slideVelDelta_ = (std::clamp(targetVel, 0.01f, 1.0f) - velocity_) / static_cast<float>(dur);
        slidePanDelta_ = (std::clamp(targetPan, -1.0f, 1.0f) - stepPan_) / static_cast<float>(dur);
    }

    void release() noexcept {
        if (active_) envelope_.noteOff();
    }

    void choke() noexcept {
        if (active_) envelope_.fastChoke();
    }

    bool isActive() const noexcept { return active_; }
    int channelIndex() const noexcept { return channelIndex_; }
    int cutGroup() const noexcept { return cutGroup_; }
    uint8_t colorGroup() const noexcept { return colorGroup_; }
    uint32_t noteInstanceId() const noexcept { return noteInstanceId_; }
    uint8_t midiNote() const noexcept { return midiNote_; }
    double currentPitchSemitones() const noexcept { return currentPitchSt_; }

    void processSample(float masterPitchSt, float channelVol, float channelPan, float& outL, float& outR) noexcept {
        if (!active_ || !sample_) return;

        if (sliding_) {
            currentPitchSt_ += slidePitchDelta_;
            velocity_ = std::clamp(velocity_ + slideVelDelta_, 0.01f, 1.0f);
            stepPan_ = std::clamp(stepPan_ + slidePanDelta_, -1.0f, 1.0f);
            recomputeIncrement();
            if (--slideSamplesLeft_ == 0) {
                sliding_ = false;
            }
        }

        const int64_t idx = static_cast<int64_t>(pos_);
        if (idx < static_cast<int64_t>(startFrame_) || idx >= static_cast<int64_t>(endFrame_)) {
            active_ = false;
            return;
        }

        const uint32_t i0 = static_cast<uint32_t>(idx);
        const uint32_t i1 = std::min(i0 + 1, endFrame_ - 1);
        const float frac = static_cast<float>(pos_ - static_cast<double>(idx));

        float sL = sample_->left[i0] + frac * (sample_->left[i1] - sample_->left[i0]);
        float sR = sample_->right[i0] + frac * (sample_->right[i1] - sample_->right[i0]);

        if (!filterBypass_) {
            sL = filterL_.processLP(sL);
            sR = filterR_.processLP(sR);
        }

        const float env = envelope_.nextSample();
        if (!envelope_.isActive()) {
            active_ = false;
            return;
        }

        float declick = 1.0f;
        if (declickSamples_ < 24) {
            declick = static_cast<float>(declickSamples_) / 24.0f;
            ++declickSamples_;
        }

        const float totalGain = env * velocity_ * channelVol * normGain_ * declick;
        const float pan = std::clamp(channelPan + stepPan_, -1.0f, 1.0f);
        const float angle = (pan + 1.0f) * 0.78539816339f;
        const float gainL = std::cos(angle) * 1.41421356f;
        const float gainR = std::sin(angle) * 1.41421356f;

        outL += sL * totalGain * gainL;
        outR += sR * totalGain * gainR;

        const double masterMult = (masterPitchSt == 0.0f) ? 1.0 : std::pow(2.0, static_cast<double>(masterPitchSt) / 12.0);
        const double inc = stepIncrement_ * masterMult;
        pos_ += reverse_ ? -inc : inc;

        if (reverse_ ? (pos_ < static_cast<double>(startFrame_)) : (pos_ >= static_cast<double>(endFrame_))) {
            active_ = false;
        }
    }

private:
    inline void recomputeIncrement() noexcept {
        const double pitchRatio = std::pow(2.0, (currentPitchSt_ - 60.0) / 12.0);
        stepIncrement_ = pitchRatio * srRatio_;
    }

    const SampleBuffer* sample_ = nullptr;
    bool active_ = false;
    int channelIndex_ = -1;
    int cutGroup_ = 0;
    uint8_t colorGroup_ = 0;
    uint32_t noteInstanceId_ = 0;
    uint8_t midiNote_ = 60;
    double currentPitchSt_ = 60.0;
    float velocity_ = 1.0f;
    float stepPan_ = 0.0f;
    bool reverse_ = false;
    double engineSr_ = 48000.0;
    double srRatio_ = 1.0;
    uint32_t startFrame_ = 0;
    uint32_t endFrame_ = 0;
    double pos_ = 0.0;
    double stepIncrement_ = 1.0;
    float normGain_ = 1.0f;
    uint32_t declickSamples_ = 0;
    bool filterBypass_ = true;

    bool sliding_ = false;
    uint32_t slideSamplesLeft_ = 0;
    double slidePitchDelta_ = 0.0;
    float slideVelDelta_ = 0.0f;
    float slidePanDelta_ = 0.0f;

    DAHDSREnvelope envelope_;
    StateVariableFilter filterL_;
    StateVariableFilter filterR_;
};

} // namespace openroom
