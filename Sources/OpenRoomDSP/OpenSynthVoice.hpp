#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include "DAHDSREnvelope.hpp"
#include "StateVariableFilter.hpp"

namespace openroom {

struct OpenSynthConfig {
    int32_t wavetable1 = 0;     // 0=AnalogGlass, 1=Formant, 2=FMBell, 3=SuperSaw
    int32_t wavetable2 = 1;
    float wtPos1 = 0.35f;       // [0..1] wavetable morph
    float wtPos2 = 0.50f;
    float osc2Mix = 0.45f;      // [0..1]
    int32_t osc2Semitones = 0;  // -24..+24
    float fmAmount = 0.15f;     // [0..1] Osc2 -> Osc1 FM
    int32_t unisonVoices = 3;   // 1..5
    float unisonDetune = 0.22f; // [0..1]
    float subLevel = 0.30f;     // [0..1]

    int32_t filterMode = 0;     // 0=LP, 1=HP, 2=BP, 3=Notch
    float filterCutoff = 0.68f; // [0..1]
    float filterRes = 0.28f;    // [0..0.92]
    float envToFilter = 0.38f;  // [-1..+1]

    float lfoRateHz = 2.4f;     // 0.1..16 Hz
    float lfoToCutoff = 0.12f;  // [0..1]
    float lfoToWtPos = 0.18f;   // [0..1]
    float drive = 0.18f;        // [0..1]

    DAHDSRParams envelope{0.0f, 0.012f, 0.01f, 0.32f, 0.58f, 0.28f, true};
};

// Modern Wavetable + FM + Unison + Mod-Matrix Synthesizer Voice (RT-safe, zero allocations).
class OpenSynthVoice {
public:
    static constexpr int kMaxUnison = 5;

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
        const OpenSynthConfig& cfg,
        double sampleRate,
        uint8_t colorGroup = 0,
        uint32_t noteInstanceId = 0
    ) noexcept {
        channelIndex_ = channelIndex;
        cutGroup_ = cutGroup;
        colorGroup_ = colorGroup;
        noteInstanceId_ = noteInstanceId;
        midiNote_ = midiNote;
        currentPitchSt_ = static_cast<double>(midiNote) + static_cast<double>(finePitchCents) / 100.0;
        velocity_ = std::clamp(velocity, 0.01f, 1.0f);
        stepPan_ = std::clamp(stepPan, -1.0f, 1.0f);
        modX_ = std::clamp(modX, 0.05f, 1.0f);
        autoGateSamples_ = autoGateSamples;
        elapsedSamples_ = 0;
        sr_ = sampleRate > 0.0 ? sampleRate : 48000.0;

        sliding_ = false;
        slideSamplesLeft_ = 0;

        // Spread initial unison phases for lush stereo without harsh comb pop
        for (int u = 0; u < kMaxUnison; ++u) {
            phase1_[u] = static_cast<double>(u) * 0.19;
            phase2_[u] = static_cast<double>(u) * 0.27;
        }
        subPhase_ = 0.0;
        lfoPhase_ = 0.0;

        svfL_.reset();
        svfR_.reset();

        DAHDSRParams env = cfg.envelope;
        env.enabled = true;
        env.releaseSec *= std::clamp(releaseScale, 0.2f, 3.0f);
        envelope_.trigger(env, sr_);
        active_ = true;
    }

    void startSlide(double targetPitchSt, float targetVel, float targetPan, uint32_t durationSamples) noexcept {
        if (!active_) return;
        const uint32_t dur = std::max<uint32_t>(1, durationSamples);
        sliding_ = true;
        slideSamplesLeft_ = dur;
        slidePitchDelta_ = (targetPitchSt - currentPitchSt_) / static_cast<double>(dur);
        slideVelDelta_ = (std::clamp(targetVel, 0.01f, 1.0f) - velocity_) / static_cast<float>(dur);
        slidePanDelta_ = (std::clamp(targetPan, -1.0f, 1.0f) - stepPan_) / static_cast<float>(dur);
    }

    void release() noexcept { if (active_) envelope_.noteOff(); }
    void choke() noexcept { if (active_) envelope_.fastChoke(); }

    bool isActive() const noexcept { return active_; }
    int channelIndex() const noexcept { return channelIndex_; }
    int cutGroup() const noexcept { return cutGroup_; }
    uint8_t colorGroup() const noexcept { return colorGroup_; }
    uint32_t noteInstanceId() const noexcept { return noteInstanceId_; }
    uint8_t midiNote() const noexcept { return midiNote_; }
    double currentPitchSemitones() const noexcept { return currentPitchSt_; }

    void processSample(float masterPitchSt, float channelVol, float channelPan, const OpenSynthConfig& cfg, float& outL, float& outR) noexcept {
        if (!active_) return;

        if (sliding_) {
            currentPitchSt_ += slidePitchDelta_;
            velocity_ = std::clamp(velocity_ + slideVelDelta_, 0.01f, 1.0f);
            stepPan_ = std::clamp(stepPan_ + slidePanDelta_, -1.0f, 1.0f);
            if (--slideSamplesLeft_ == 0) sliding_ = false;
        }

        if (autoGateSamples_ > 0) {
            ++elapsedSamples_;
            if (elapsedSamples_ == autoGateSamples_) envelope_.noteOff();
        }

        const float env = envelope_.nextSample();
        if (!envelope_.isActive()) {
            active_ = false;
            return;
        }

        constexpr double kTwoPi = 6.28318530717958647692;
        lfoPhase_ += kTwoPi * std::clamp(static_cast<double>(cfg.lfoRateHz), 0.1, 20.0) / sr_;
        if (lfoPhase_ > kTwoPi) lfoPhase_ -= kTwoPi;
        const float lfo = static_cast<float>(std::sin(lfoPhase_));

        const int voices = std::clamp(cfg.unisonVoices, 1, kMaxUnison);
        const float wt1 = std::clamp(cfg.wtPos1 + lfo * cfg.lfoToWtPos * 0.45f, 0.0f, 1.0f);
        const float wt2 = std::clamp(cfg.wtPos2, 0.0f, 1.0f);
        const double baseMidi = currentPitchSt_ + static_cast<double>(masterPitchSt);
        const double subFreq = 440.0 * std::pow(2.0, (baseMidi - 12.0 - 69.0) / 12.0);
        subPhase_ += subFreq / sr_;
        if (subPhase_ >= 1.0) subPhase_ -= std::floor(subPhase_);
        const float sub = static_cast<float>(std::sin(subPhase_ * kTwoPi)) * cfg.subLevel;

        float sumL = sub;
        float sumR = sub;
        const float invNorm = 1.0f / std::sqrt(static_cast<float>(voices));

        for (int u = 0; u < voices; ++u) {
            const float normIdx = (voices == 1) ? 0.0f : (static_cast<float>(u) / static_cast<float>(voices - 1) * 2.0f - 1.0f);
            const double detuneSt = static_cast<double>(normIdx * cfg.unisonDetune * 0.45f);
            const double f1 = 440.0 * std::pow(2.0, (baseMidi + detuneSt - 69.0) / 12.0);
            const double f2 = 440.0 * std::pow(2.0, (baseMidi + static_cast<double>(cfg.osc2Semitones) - detuneSt * 0.7 - 69.0) / 12.0);

            phase2_[u] += f2 / sr_;
            if (phase2_[u] >= 1.0) phase2_[u] -= std::floor(phase2_[u]);
            const float s2 = evalWavetable(cfg.wavetable2, wt2, phase2_[u]);

            // FM: Osc 2 modulates Osc 1 phase!
            phase1_[u] += f1 / sr_;
            if (phase1_[u] >= 1.0) phase1_[u] -= std::floor(phase1_[u]);
            double fmPh = phase1_[u] + static_cast<double>(s2 * cfg.fmAmount * 0.22f);
            fmPh -= std::floor(fmPh);
            const float s1 = evalWavetable(cfg.wavetable1, wt1, fmPh);

            const float sig = (s1 + s2 * cfg.osc2Mix) * 0.42f * invNorm;
            const float spread = normIdx * 0.55f;
            sumL += sig * (1.0f - spread * 0.45f);
            sumR += sig * (1.0f + spread * 0.45f);
        }

        // Modulated Multi-Mode Filter (Cutoff + Env->Filter + LFO->Cutoff + ModX)
        const float modCut = std::clamp(
            cfg.filterCutoff * modX_ + env * cfg.envToFilter * 0.45f + lfo * cfg.lfoToCutoff * 0.25f,
            0.02f, 1.0f
        );
        const float cutoffHz = 55.0f * std::pow(340.0f, modCut);
        svfL_.setParams(cutoffHz, cfg.filterRes, sr_);
        svfR_.setParams(cutoffHz, cfg.filterRes, sr_);

        float fL = processMultiMode(svfL_, sumL, cfg.filterMode);
        float fR = processMultiMode(svfR_, sumR, cfg.filterMode);

        // Built-in soft analog drive
        if (cfg.drive > 0.01f) {
            const float pre = 1.0f + cfg.drive * 3.5f;
            const float inv = 1.0f / std::tanh(pre);
            fL = std::tanh(fL * pre) * inv;
            fR = std::tanh(fR * pre) * inv;
        }

        const float totalGain = env * velocity_ * channelVol * 0.72f;
        const float pan = std::clamp(channelPan + stepPan_, -1.0f, 1.0f);
        const float angle = (pan + 1.0f) * 0.78539816339f;
        outL += fL * totalGain * std::cos(angle) * 1.41421356f;
        outR += fR * totalGain * std::sin(angle) * 1.41421356f;
    }

private:
    static inline float evalWavetable(int32_t bank, float pos, double ph) noexcept {
        constexpr double kTwoPi = 6.28318530717958647692;
        const double s1 = std::sin(ph * kTwoPi);
        const double saw = 2.0 * ph - 1.0;
        const double sqr = (ph < 0.5) ? 0.9 : -0.9;

        switch (bank) {
            case 0: { // Analog Glass: Sine -> Rich Harmonic -> Bright Saw
                const double h = std::sin(ph * kTwoPi * 2.0) * 0.45 + std::sin(ph * kTwoPi * 3.0) * 0.25;
                if (pos < 0.5f) {
                    const float t = pos * 2.0f;
                    return static_cast<float>(s1 * (1.0 - t) + (s1 + h) * 0.7 * t);
                } else {
                    const float t = (pos - 0.5f) * 2.0f;
                    return static_cast<float>((s1 + h) * 0.7 * (1.0 - t) + saw * t);
                }
            }
            case 1: { // Vocal Formant sweep
                const double fRatio = 2.0 + static_cast<double>(pos) * 7.0;
                const double formant = std::sin(ph * kTwoPi * fRatio) * (0.5 + 0.5 * std::cos(ph * kTwoPi));
                return static_cast<float>(0.55 * s1 + 0.45 * formant);
            }
            case 2: { // Digital FM Bell / Metallic
                const double mod = std::sin(ph * kTwoPi * (2.0 + pos * 4.0)) * (0.4 + pos * 1.8);
                return static_cast<float>(std::sin(ph * kTwoPi + mod));
            }
            default: { // SuperSaw / PWM Square morph
                const double pw = 0.15 + static_cast<double>(pos) * 0.70;
                const double pwm = (ph < pw) ? 0.85 : -0.85;
                return static_cast<float>(0.55 * saw + 0.45 * (pwm * 0.65 + sqr * 0.35));
            }
        }
    }

    static inline float processMultiMode(StateVariableFilter& svf, float in, int32_t mode) noexcept {
        const float lp = svf.processLP(in);
        switch (mode) {
            case 1: return in - lp;          // High-Pass
            case 2: return lp - (in * 0.35f);// Warm Band-Pass
            case 3: return in - 0.5f * lp;   // Soft Notch
            default: return lp;              // Low-Pass
        }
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

    std::array<double, kMaxUnison> phase1_{};
    std::array<double, kMaxUnison> phase2_{};
    double subPhase_ = 0.0;
    double lfoPhase_ = 0.0;

    bool sliding_ = false;
    uint32_t slideSamplesLeft_ = 0;
    double slidePitchDelta_ = 0.0;
    float slideVelDelta_ = 0.0f;
    float slidePanDelta_ = 0.0f;

    DAHDSREnvelope envelope_;
    StateVariableFilter svfL_;
    StateVariableFilter svfR_;
};

} // namespace openroom
