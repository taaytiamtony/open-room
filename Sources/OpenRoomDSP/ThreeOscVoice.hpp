#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include "DAHDSREnvelope.hpp"
#include "StateVariableFilter.hpp"

namespace openroom {

enum class OscWaveform : int32_t {
    Sine = 0,
    Triangle = 1,
    Square = 2,
    Saw = 3,
    RoundedSaw = 4,
    Noise = 5
};

struct OscParams {
    OscWaveform waveform = OscWaveform::Saw;
    int32_t coarseSemitones = 0;
    float fineCents = 0.0f;
    float mixLevel = 0.5f;
    float pan = 0.0f;
    float phaseOffset = 0.0f;
    float stereoDetune = 0.0f;
    bool invertPhase = false;
};

struct ThreeOscConfig {
    std::array<OscParams, 3> osc{};
    bool amOsc3 = false;
    float filterCutoff = 0.72f;
    float filterRes = 0.22f;
    DAHDSRParams envelope{0.0f, 0.006f, 0.01f, 0.24f, 0.52f, 0.22f, true};

    static ThreeOscConfig defaultLead() noexcept {
        ThreeOscConfig c{};
        c.osc[0] = {OscWaveform::Saw, 0, 0.0f, 1.0f, -0.15f, 0.0f, 0.08f, false};
        c.osc[1] = {OscWaveform::Square, -12, 6.0f, 0.45f, 0.15f, 0.25f, -0.06f, false};
        c.osc[2] = {OscWaveform::Sine, -24, 0.0f, 0.35f, 0.0f, 0.0f, 0.0f, false};
        c.envelope.enabled = true;
        return c;
    }
};

// Classic FL Studio 3xOsc polyphonic subtractive synthesizer voice (RT-safe, with Slide Note glide).
class ThreeOscVoice {
public:
    void trigger(
        int channelIndex,
        int cutGroup,
        uint8_t midiNote,
        float velocity,
        float stepPan,
        float finePitchCents,
        float modX,
        float releaseScale,
        uint32_t autoGateSamples,
        const ThreeOscConfig& cfg,
        double sampleRate,
        uint8_t colorGroup = 0,
        uint32_t noteInstanceId = 0
    ) noexcept {
        channelIndex_ = channelIndex;
        cutGroup_ = cutGroup;
        colorGroup_ = colorGroup;
        noteInstanceId_ = noteInstanceId;
        midiNote_ = midiNote;
        currentPitchSt_ = static_cast<double>(midiNote) + (static_cast<double>(finePitchCents) / 100.0);
        velocity_ = std::clamp(velocity, 0.01f, 1.0f);
        stepPan_ = std::clamp(stepPan, -1.0f, 1.0f);
        modX_ = std::clamp(modX, 0.05f, 1.0f);
        autoGateSamples_ = autoGateSamples;
        elapsedSamples_ = 0;
        sr_ = sampleRate > 0.0 ? sampleRate : 48000.0;
        cfg_ = cfg;

        sliding_ = false;
        slideSamplesLeft_ = 0;

        for (int i = 0; i < 3; ++i) {
            phaseL_[i] = std::clamp(cfg.osc[i].phaseOffset, 0.0f, 1.0f);
            phaseR_[i] = std::clamp(cfg.osc[i].phaseOffset, 0.0f, 1.0f);
        }

        const float combinedCut = std::clamp(cfg.filterCutoff * modX_, 0.0f, 1.0f);
        const float cutoffHz = 65.0f * std::pow(300.0f, combinedCut);
        filterL_.reset();
        filterR_.reset();
        filterL_.setParams(cutoffHz, cfg.filterRes, sr_);
        filterR_.setParams(cutoffHz, cfg.filterRes, sr_);

        DAHDSRParams env = cfg.envelope;
        env.enabled = true;
        env.releaseSec *= std::clamp(releaseScale, 0.2f, 3.0f);
        envelope_.trigger(env, sr_);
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

    void processSample(float masterPitchSt, float channelVol, float channelPan, const ThreeOscConfig& liveCfg, float& outL, float& outR) noexcept {
        if (!active_) return;

        if (sliding_) {
            currentPitchSt_ += slidePitchDelta_;
            velocity_ = std::clamp(velocity_ + slideVelDelta_, 0.01f, 1.0f);
            stepPan_ = std::clamp(stepPan_ + slidePanDelta_, -1.0f, 1.0f);
            if (--slideSamplesLeft_ == 0) {
                sliding_ = false;
            }
        }

        if (autoGateSamples_ > 0) {
            ++elapsedSamples_;
            if (elapsedSamples_ == autoGateSamples_) {
                envelope_.noteOff();
            }
        }

        const float env = envelope_.nextSample();
        if (!envelope_.isActive()) {
            active_ = false;
            return;
        }

        const float combinedCut = std::clamp(liveCfg.filterCutoff * modX_, 0.0f, 1.0f);
        const float cutoffHz = 65.0f * std::pow(300.0f, combinedCut);
        filterL_.setParams(cutoffHz, liveCfg.filterRes, sr_);
        filterR_.setParams(cutoffHz, liveCfg.filterRes, sr_);

        const double baseMidi = currentPitchSt_ + static_cast<double>(masterPitchSt);

        float oscL[3]{};
        float oscR[3]{};

        for (int i = 0; i < 3; ++i) {
            const OscParams& op = liveCfg.osc[i];
            const double st = baseMidi + static_cast<double>(op.coarseSemitones) + (static_cast<double>(op.fineCents) / 100.0);
            const double det = static_cast<double>(op.stereoDetune) * 0.5;
            const double freqL = 440.0 * std::pow(2.0, (st - det - 69.0) / 12.0);
            const double freqR = 440.0 * std::pow(2.0, (st + det - 69.0) / 12.0);

            phaseL_[i] += freqL / sr_;
            phaseR_[i] += freqR / sr_;
            if (phaseL_[i] >= 1.0) phaseL_[i] -= std::floor(phaseL_[i]);
            if (phaseR_[i] >= 1.0) phaseR_[i] -= std::floor(phaseR_[i]);

            float sL = evalWaveform(op.waveform, phaseL_[i]);
            float sR = evalWaveform(op.waveform, phaseR_[i]);
            if (op.invertPhase) {
                sL = -sL;
                sR = -sR;
            }

            const float panAngle = (std::clamp(op.pan, -1.0f, 1.0f) + 1.0f) * 0.78539816339f;
            const float level = (i == 0) ? 1.0f : std::clamp(op.mixLevel, 0.0f, 1.0f);
            oscL[i] = sL * level * std::cos(panAngle) * 1.41421356f;
            oscR[i] = sR * level * std::sin(panAngle) * 1.41421356f;
        }

        float mixL = 0.0f;
        float mixR = 0.0f;
        if (liveCfg.amOsc3) {
            mixL = (oscL[0] + oscL[1]) * (0.5f + 0.5f * oscL[2]);
            mixR = (oscR[0] + oscR[1]) * (0.5f + 0.5f * oscR[2]);
        } else {
            mixL = oscL[0] + oscL[1] + oscL[2];
            mixR = oscR[0] + oscR[1] + oscR[2];
        }

        mixL = filterL_.processLP(mixL * 0.28f);
        mixR = filterR_.processLP(mixR * 0.28f);

        const float totalGain = env * velocity_ * channelVol;
        const float pan = std::clamp(channelPan + stepPan_, -1.0f, 1.0f);
        const float angle = (pan + 1.0f) * 0.78539816339f;
        outL += mixL * totalGain * std::cos(angle) * 1.41421356f;
        outR += mixR * totalGain * std::sin(angle) * 1.41421356f;
    }

private:
    inline float evalWaveform(OscWaveform wf, double ph) noexcept {
        constexpr double kTwoPi = 6.28318530717958647692;
        switch (wf) {
            case OscWaveform::Sine:
                return static_cast<float>(std::sin(ph * kTwoPi));
            case OscWaveform::Triangle:
                return static_cast<float>(1.0 - 4.0 * std::fabs(ph - 0.5));
            case OscWaveform::Square:
                return (ph < 0.5) ? 0.85f : -0.85f;
            case OscWaveform::Saw:
                return static_cast<float>(2.0 * ph - 1.0);
            case OscWaveform::RoundedSaw: {
                const double saw = 2.0 * ph - 1.0;
                const double sine = std::sin(ph * kTwoPi);
                return static_cast<float>(0.62 * saw + 0.38 * sine);
            }
            case OscWaveform::Noise: {
                noiseSeed_ = noiseSeed_ * 1664525u + 1013904223u;
                return static_cast<float>(static_cast<int32_t>(noiseSeed_) / 2147483648.0);
            }
        }
        return 0.0f;
    }

    bool active_ = false;
    int channelIndex_ = -1;
    int cutGroup_ = 0;
    uint8_t colorGroup_ = 0;
    uint32_t noteInstanceId_ = 0;
    uint8_t midiNote_ = 60;
    double currentPitchSt_ = 60.0;
    float velocity_ = 0.85f;
    float stepPan_ = 0.0f;
    float modX_ = 1.0f;
    uint32_t autoGateSamples_ = 0;
    uint32_t elapsedSamples_ = 0;
    double sr_ = 48000.0;
    ThreeOscConfig cfg_{};
    std::array<double, 3> phaseL_{};
    std::array<double, 3> phaseR_{};
    uint32_t noiseSeed_ = 0x51a7c3d1u;

    // Slide state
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
