#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>

namespace openroom {

enum class FXType : int32_t {
    None = 0,
    ParametricEQ = 1,
    CompLimiter = 2,
    Reverb = 3,
    Delay = 4,
    WaveShaper = 5,
    Modulation = 6,
    GrossBeat = 7
};

enum class BiquadType : int32_t {
    Peak = 0,
    LowShelf = 1,
    HighShelf = 2,
    LowPass = 3,
    HighPass = 4,
    BandPass = 5,
    Notch = 6
};

// Strictly RT-safe Stereo Biquad Filter (Audio EQ Cookbook)
class StereoBiquad {
public:
    void reset() noexcept {
        x1L_ = x2L_ = y1L_ = y2L_ = 0.0f;
        x1R_ = x2R_ = y1R_ = y2R_ = 0.0f;
    }

    void setCoeffs(BiquadType type, float freqHz, float gainDb, float q, double sampleRate) noexcept {
        const double sr = sampleRate > 0.0 ? sampleRate : 48000.0;
        const double f0 = std::clamp(static_cast<double>(freqHz), 20.0, sr * 0.46);
        const double Q = std::clamp(static_cast<double>(q), 0.15, 18.0);
        const double A = std::pow(10.0, static_cast<double>(gainDb) / 40.0);
        constexpr double kTwoPi = 6.28318530717958647692;
        const double w0 = kTwoPi * f0 / sr;
        const double cosW0 = std::cos(w0);
        const double sinW0 = std::sin(w0);
        const double alpha = sinW0 / (2.0 * Q);

        double b0 = 1.0, b1 = 0.0, b2 = 0.0, a0 = 1.0, a1 = 0.0, a2 = 0.0;

        switch (type) {
            case BiquadType::Peak:
                b0 = 1.0 + alpha * A;
                b1 = -2.0 * cosW0;
                b2 = 1.0 - alpha * A;
                a0 = 1.0 + alpha / A;
                a1 = -2.0 * cosW0;
                a2 = 1.0 - alpha / A;
                break;
            case BiquadType::LowShelf: {
                const double sq = 2.0 * std::sqrt(A) * alpha;
                b0 = A * ((A + 1.0) - (A - 1.0) * cosW0 + sq);
                b1 = 2.0 * A * ((A - 1.0) - (A + 1.0) * cosW0);
                b2 = A * ((A + 1.0) - (A - 1.0) * cosW0 - sq);
                a0 = (A + 1.0) + (A - 1.0) * cosW0 + sq;
                a1 = -2.0 * ((A - 1.0) + (A + 1.0) * cosW0);
                a2 = (A + 1.0) + (A - 1.0) * cosW0 - sq;
                break;
            }
            case BiquadType::HighShelf: {
                const double sq = 2.0 * std::sqrt(A) * alpha;
                b0 = A * ((A + 1.0) + (A - 1.0) * cosW0 + sq);
                b1 = -2.0 * A * ((A - 1.0) + (A + 1.0) * cosW0);
                b2 = A * ((A + 1.0) + (A - 1.0) * cosW0 - sq);
                a0 = (A + 1.0) - (A - 1.0) * cosW0 + sq;
                a1 = 2.0 * ((A - 1.0) - (A + 1.0) * cosW0);
                a2 = (A + 1.0) - (A - 1.0) * cosW0 - sq;
                break;
            }
            case BiquadType::LowPass:
                b0 = (1.0 - cosW0) * 0.5;
                b1 = 1.0 - cosW0;
                b2 = (1.0 - cosW0) * 0.5;
                a0 = 1.0 + alpha;
                a1 = -2.0 * cosW0;
                a2 = 1.0 - alpha;
                break;
            case BiquadType::HighPass:
                b0 = (1.0 + cosW0) * 0.5;
                b1 = -(1.0 + cosW0);
                b2 = (1.0 + cosW0) * 0.5;
                a0 = 1.0 + alpha;
                a1 = -2.0 * cosW0;
                a2 = 1.0 - alpha;
                break;
            case BiquadType::BandPass:
                b0 = alpha;
                b1 = 0.0;
                b2 = -alpha;
                a0 = 1.0 + alpha;
                a1 = -2.0 * cosW0;
                a2 = 1.0 - alpha;
                break;
            case BiquadType::Notch:
                b0 = 1.0;
                b1 = -2.0 * cosW0;
                b2 = 1.0;
                a0 = 1.0 + alpha;
                a1 = -2.0 * cosW0;
                a2 = 1.0 - alpha;
                break;
        }

        const double invA0 = 1.0 / (std::fabs(a0) > 1e-12 ? a0 : 1.0);
        b0_ = static_cast<float>(b0 * invA0);
        b1_ = static_cast<float>(b1 * invA0);
        b2_ = static_cast<float>(b2 * invA0);
        a1_ = static_cast<float>(a1 * invA0);
        a2_ = static_cast<float>(a2 * invA0);
    }

    inline void process(float& l, float& r) noexcept {
        const float outL = b0_ * l + b1_ * x1L_ + b2_ * x2L_ - a1_ * y1L_ - a2_ * y2L_;
        x2L_ = x1L_; x1L_ = l;
        y2L_ = y1L_; y1L_ = outL;
        l = outL;

        const float outR = b0_ * r + b1_ * x1R_ + b2_ * x2R_ - a1_ * y1R_ - a2_ * y2R_;
        x2R_ = x1R_; x1R_ = r;
        y2R_ = y1R_; y1R_ = outR;
        r = outR;
    }

private:
    float b0_ = 1.0f, b1_ = 0.0f, b2_ = 0.0f, a1_ = 0.0f, a2_ = 0.0f;
    float x1L_ = 0.0f, x2L_ = 0.0f, y1L_ = 0.0f, y2L_ = 0.0f;
    float x1R_ = 0.0f, x2R_ = 0.0f, y1R_ = 0.0f, y2R_ = 0.0f;
};

// 1. Parametric EQ 2 (7-Band Stereo Parametric Equalizer)
struct EQBandParams {
    BiquadType type = BiquadType::Peak;
    float freqHz = 1000.0f;
    float gainDb = 0.0f;
    float q = 1.0f;
    bool enabled = true;
};

class ParametricEQ2FX {
public:
    void reset() noexcept {
        for (auto& b : bands_) b.reset();
    }

    void configure(const std::array<EQBandParams, 7>& params, double sampleRate) noexcept {
        params_ = params;
        for (int i = 0; i < 7; ++i) {
            bands_[i].setCoeffs(params[i].type, params[i].freqHz, params[i].gainDb, params[i].q, sampleRate);
        }
    }

    inline void process(float& l, float& r) noexcept {
        for (int i = 0; i < 7; ++i) {
            if (!params_[i].enabled) continue;
            if (params_[i].type == BiquadType::Peak && std::fabs(params_[i].gainDb) < 0.02f) continue;
            bands_[i].process(l, r);
        }
    }

private:
    std::array<EQBandParams, 7> params_{};
    std::array<StereoBiquad, 7> bands_{};
};

// 2. Compressor & Limiter (with Sidechain input & live Gain Reduction telemetry)
class CompLimiterFX {
public:
    float thresholdDb = -6.0f;
    float ratio = 4.0f;       // 1..20 (Limiter uses >= 18)
    float attackMs = 8.0f;
    float releaseMs = 110.0f;
    float makeupDb = 0.0f;
    int32_t mode = 0;         // 0=Limiter, 1=Compressor, 2=SoftClip
    bool useSidechain = false;

    void reset() noexcept {
        env_ = 0.0f;
        lastGainReductionDb_ = 0.0f;
    }

    float lastGainReductionDb() const noexcept { return lastGainReductionDb_; }

    inline void process(float& l, float& r, float scL, float scR, double sampleRate) noexcept {
        const double sr = sampleRate > 0.0 ? sampleRate : 48000.0;
        const float makeup = std::pow(10.0f, makeupDb / 20.0f);

        if (mode == 2) {
            // Soft Clipper / Saturator
            const float threshLin = std::pow(10.0f, std::clamp(thresholdDb, -24.0f, 0.0f) / 20.0f);
            const float invT = 1.0f / std::max(0.05f, threshLin);
            const float rawPeak = std::max(std::fabs(l), std::fabs(r));
            l = std::tanh(l * invT) * threshLin * makeup;
            r = std::tanh(r * invT) * threshLin * makeup;
            const float outPeak = std::max(std::fabs(l), std::fabs(r));
            lastGainReductionDb_ = (rawPeak > 0.001f && outPeak < rawPeak)
                ? 20.0f * std::log10(outPeak / rawPeak) : 0.0f;
            return;
        }

        const float detL = useSidechain ? scL : l;
        const float detR = useSidechain ? scR : r;
        const float detector = std::max(std::fabs(detL), std::fabs(detR));

        const float attCoeff = std::exp(-1.0f / static_cast<float>(std::max(0.0005, (attackMs * 0.001) * sr)));
        const float relCoeff = std::exp(-1.0f / static_cast<float>(std::max(0.005, (releaseMs * 0.001) * sr)));

        if (detector > env_) {
            env_ = attCoeff * env_ + (1.0f - attCoeff) * detector;
        } else {
            env_ = relCoeff * env_ + (1.0f - relCoeff) * detector;
        }

        const float envDb = 20.0f * std::log10(std::max(env_, 1e-6f));
        const float effRatio = (mode == 0) ? 24.0f : std::max(1.0f, ratio);

        float grDb = 0.0f;
        if (envDb > thresholdDb) {
            const float over = envDb - thresholdDb;
            grDb = -(over - (over / effRatio));
        }

        lastGainReductionDb_ = grDb;
        const float gain = std::pow(10.0f, (grDb + makeupDb) / 20.0f);
        l *= gain;
        r *= gain;
    }

private:
    float env_ = 0.0f;
    float lastGainReductionDb_ = 0.0f;
};

// 3. Reverb 2 (Algorithmic Freeverb/Schroeder Stereo Reverb — fixed-size RT-safe buffers)
class Reverb2FX {
public:
    float roomSize = 0.72f;   // 0..0.96
    float dampening = 0.35f;  // 0..0.95
    float preDelayMs = 14.0f; // 0..100 ms
    float width = 0.85f;      // 0..1
    float highCut = 0.78f;    // 0..1

    void reset() noexcept {
        for (auto& c : combBufL_) c.fill(0.0f);
        for (auto& c : combBufR_) c.fill(0.0f);
        for (auto& a : apBufL_) a.fill(0.0f);
        for (auto& a : apBufR_) a.fill(0.0f);
        preDelayBufL_.fill(0.0f);
        preDelayBufR_.fill(0.0f);
        combFilterL_.fill(0.0f);
        combFilterR_.fill(0.0f);
        combIdxL_.fill(0);
        combIdxR_.fill(0);
        apIdxL_.fill(0);
        apIdxR_.fill(0);
        preIdx_ = 0;
        lpL_ = lpR_ = 0.0f;
    }

    inline void process(float& l, float& r, double sampleRate) noexcept {
        const double sr = sampleRate > 0.0 ? sampleRate : 48000.0;
        const int preSamples = std::clamp(static_cast<int>((preDelayMs * 0.001) * sr), 1, kPreDelayMax - 1);

        // Pre-delay
        const int readPre = (preIdx_ - preSamples + kPreDelayMax) % kPreDelayMax;
        const float inL = preDelayBufL_[readPre];
        const float inR = preDelayBufR_[readPre];
        preDelayBufL_[preIdx_] = l;
        preDelayBufR_[preIdx_] = r;
        preIdx_ = (preIdx_ + 1) % kPreDelayMax;

        const float monoIn = (inL + inR) * 0.25f;
        const float fb = std::clamp(0.55f + roomSize * 0.40f, 0.2f, 0.96f);
        const float damp1 = std::clamp(dampening * 0.75f, 0.0f, 0.88f);
        const float damp2 = 1.0f - damp1;

        float accL = 0.0f;
        float accR = 0.0f;

        // 4 parallel damped comb filters per channel (stereo-spread prime lengths)
        for (int c = 0; c < 4; ++c) {
            const int lenL = kCombLensL[c];
            int& idxL = combIdxL_[c];
            const float outL = combBufL_[c][idxL];
            combFilterL_[c] = outL * damp2 + combFilterL_[c] * damp1;
            combBufL_[c][idxL] = monoIn + combFilterL_[c] * fb;
            if (++idxL >= lenL) idxL = 0;
            accL += outL;

            const int lenR = kCombLensR[c];
            int& idxR = combIdxR_[c];
            const float outR = combBufR_[c][idxR];
            combFilterR_[c] = outR * damp2 + combFilterR_[c] * damp1;
            combBufR_[c][idxR] = monoIn + combFilterR_[c] * fb;
            if (++idxR >= lenR) idxR = 0;
            accR += outR;
        }

        // 2 series allpass diffusers per channel
        for (int a = 0; a < 2; ++a) {
            const int lenL = kApLensL[a];
            int& idxL = apIdxL_[a];
            const float bufOutL = apBufL_[a][idxL];
            apBufL_[a][idxL] = accL + bufOutL * 0.5f;
            accL = bufOutL - accL * 0.5f;
            if (++idxL >= lenL) idxL = 0;

            const int lenR = kApLensR[a];
            int& idxR = apIdxR_[a];
            const float bufOutR = apBufR_[a][idxR];
            apBufR_[a][idxR] = accR + bufOutR * 0.5f;
            accR = bufOutR - accR * 0.5f;
            if (++idxR >= lenR) idxR = 0;
        }

        // High-cut tone warmth
        const float lpAlpha = std::clamp(0.08f + highCut * 0.85f, 0.05f, 0.98f);
        lpL_ += lpAlpha * (accL - lpL_);
        lpR_ += lpAlpha * (accR - lpR_);

        // Stereo width M/S matrix
        const float mid = 0.5f * (lpL_ + lpR_);
        const float side = 0.5f * (lpL_ - lpR_) * std::clamp(width * 1.4f, 0.0f, 1.8f);
        l = mid + side;
        r = mid - side;
    }

private:
    static constexpr int kPreDelayMax = 4800; // 100ms @ 48kHz
    static constexpr int kCombMax = 2048;
    static constexpr int kApMax = 640;
    static constexpr int kCombLensL[4] = {1116, 1277, 1422, 1617};
    static constexpr int kCombLensR[4] = {1139, 1301, 1445, 1640};
    static constexpr int kApLensL[2] = {556, 341};
    static constexpr int kApLensR[2] = {579, 364};

    std::array<std::array<float, kCombMax>, 4> combBufL_{};
    std::array<std::array<float, kCombMax>, 4> combBufR_{};
    std::array<std::array<float, kApMax>, 2> apBufL_{};
    std::array<std::array<float, kApMax>, 2> apBufR_{};
    std::array<float, kPreDelayMax> preDelayBufL_{};
    std::array<float, kPreDelayMax> preDelayBufR_{};
    std::array<float, 4> combFilterL_{};
    std::array<float, 4> combFilterR_{};
    std::array<int, 4> combIdxL_{};
    std::array<int, 4> combIdxR_{};
    std::array<int, 2> apIdxL_{};
    std::array<int, 2> apIdxR_{};
    int preIdx_ = 0;
    float lpL_ = 0.0f, lpR_ = 0.0f;
};

// 4. Delay 3 (Tempo-Synced Stereo & Ping-Pong Delay with Filter, Drive, and Wow/Flutter)
class Delay3FX {
public:
    float delayBeats = 0.75f;  // e.g. 0.5=1/8, 0.75=1/8D, 1.0=1/4
    float feedback = 0.42f;    // 0..0.92
    float filterCutoff = 0.68f;// 0..1
    float drive = 0.15f;       // 0..1
    float wowDepth = 0.08f;    // 0..1
    bool pingPong = true;

    void reset() noexcept {
        bufL_.fill(0.0f);
        bufR_.fill(0.0f);
        writeIdx_ = 0;
        lpL_ = lpR_ = 0.0f;
        lfoPhase_ = 0.0;
    }

    inline void process(float& l, float& r, double bpm, double sampleRate) noexcept {
        const double sr = sampleRate > 0.0 ? sampleRate : 48000.0;
        const double secPerBeat = 60.0 / std::max(20.0, bpm);
        const double baseDelay = std::clamp(static_cast<double>(delayBeats) * secPerBeat * sr, 32.0, static_cast<double>(kMaxDelaySamples - 64));

        // Subtle analog tape Wow/Flutter LFO
        lfoPhase_ += 6.28318530717958647692 * 1.35 / sr;
        if (lfoPhase_ > 6.28318530717958647692) lfoPhase_ -= 6.28318530717958647692;
        const double modSamples = std::sin(lfoPhase_) * static_cast<double>(wowDepth) * 18.0;
        const double dSamples = std::clamp(baseDelay + modSamples, 16.0, static_cast<double>(kMaxDelaySamples - 4));

        const double readPos = static_cast<double>(writeIdx_) - dSamples + static_cast<double>(kMaxDelaySamples);
        const int i0 = static_cast<int>(readPos) % kMaxDelaySamples;
        const int i1 = (i0 + 1) % kMaxDelaySamples;
        const float frac = static_cast<float>(readPos - std::floor(readPos));

        float tapL = bufL_[i0] + frac * (bufL_[i1] - bufL_[i0]);
        float tapR = bufR_[i0] + frac * (bufR_[i1] - bufR_[i0]);

        // Feedback tone filter + soft tape drive
        const float alpha = std::clamp(0.04f + filterCutoff * 0.90f, 0.03f, 0.98f);
        lpL_ += alpha * (tapL - lpL_);
        lpR_ += alpha * (tapR - lpR_);

        const float sat = 1.0f + drive * 2.5f;
        const float fbL = std::tanh(lpL_ * sat) / std::tanh(sat) * std::clamp(feedback, 0.0f, 0.92f);
        const float fbR = std::tanh(lpR_ * sat) / std::tanh(sat) * std::clamp(feedback, 0.0f, 0.92f);

        if (pingPong) {
            bufL_[writeIdx_] = 0.5f * (l + r) + fbR;
            bufR_[writeIdx_] = fbL;
        } else {
            bufL_[writeIdx_] = l + fbL;
            bufR_[writeIdx_] = r + fbR;
        }

        writeIdx_ = (writeIdx_ + 1) % kMaxDelaySamples;
        l = lpL_;
        r = lpR_;
    }

private:
    static constexpr int kMaxDelaySamples = 96000; // 2.0 sec @ 48 kHz
    std::array<float, kMaxDelaySamples> bufL_{};
    std::array<float, kMaxDelaySamples> bufR_{};
    int writeIdx_ = 0;
    float lpL_ = 0.0f, lpR_ = 0.0f;
    double lfoPhase_ = 0.0;
};

// 5. WaveShaper / Distortion (Soft Clip, Overdrive, Tube, Bitcrusher, Foldback)
class WaveShaperFX {
public:
    int32_t mode = 0;        // 0=SoftClip, 1=Overdrive, 2=Tube, 3=Bitcrusher, 4=Foldback
    float drive = 0.45f;     // 0..1
    float crushBits = 16.0f; // 2..16
    float outputGain = 0.85f;// 0..1.5

    void reset() noexcept {}

    inline void process(float& l, float& r) noexcept {
        const float pre = 1.0f + drive * 11.0f;
        l = shape(l * pre) * outputGain;
        r = shape(r * pre) * outputGain;
    }

private:
    inline float shape(float x) const noexcept {
        switch (mode) {
            case 0: // Smooth Soft Clip
                return std::tanh(x);
            case 1: // Hard Overdrive
                return std::clamp(x * 0.85f, -0.92f, 0.92f);
            case 2: // Asymmetric Tube Warmth
                return (x >= 0.0f) ? std::tanh(x * 1.15f) : (std::tanh(x * 0.80f) * 0.92f);
            case 3: { // Bitcrusher
                const float levels = std::pow(2.0f, std::clamp(crushBits, 2.0f, 16.0f));
                return std::round(std::clamp(x, -1.0f, 1.0f) * levels) / levels;
            }
            case 4: { // Wavefolder
                float v = std::clamp(x, -4.0f, 4.0f);
                while (v > 1.0f || v < -1.0f) {
                    if (v > 1.0f) v = 2.0f - v;
                    if (v < -1.0f) v = -2.0f - v;
                }
                return v;
            }
            default:
                return std::tanh(x);
        }
    }
};

// 6. Modulation FX (Chorus / Flanger / Phaser — RT-safe stereo modulated delay & allpass)
class ModulationFX {
public:
    int32_t mode = 0;        // 0=Chorus, 1=Flanger, 2=Phaser
    float rateHz = 0.85f;    // 0.05..8 Hz
    float depth = 0.55f;     // 0..1
    float feedback = 0.35f;  // 0..0.88
    float stereoSpread = 0.7f;

    void reset() noexcept {
        bufL_.fill(0.0f);
        bufR_.fill(0.0f);
        writeIdx_ = 0;
        lfoPhase_ = 0.0;
        apL_.fill(0.0f);
        apR_.fill(0.0f);
    }

    inline void process(float& l, float& r, double sampleRate) noexcept {
        const double sr = sampleRate > 0.0 ? sampleRate : 48000.0;
        constexpr double kTwoPi = 6.28318530717958647692;
        lfoPhase_ += kTwoPi * std::clamp(static_cast<double>(rateHz), 0.05, 10.0) / sr;
        if (lfoPhase_ > kTwoPi) lfoPhase_ -= kTwoPi;

        const float lfoL = static_cast<float>(0.5 + 0.5 * std::sin(lfoPhase_));
        const float lfoR = static_cast<float>(0.5 + 0.5 * std::sin(lfoPhase_ + static_cast<double>(stereoSpread) * 1.5707963));

        if (mode == 2) {
            // 4-stage Stereo Phaser (swept 1st-order allpass chain)
            const float aL = 0.15f + lfoL * depth * 0.72f;
            const float aR = 0.15f + lfoR * depth * 0.72f;
            float xL = l + apL_[3] * feedback * 0.6f;
            float xR = r + apR_[3] * feedback * 0.6f;
            for (int s = 0; s < 4; ++s) {
                const float yL = -aL * xL + apL_[s];
                apL_[s] = xL + aL * yL;
                xL = yL;

                const float yR = -aR * xR + apR_[s];
                apR_[s] = xR + aR * yR;
                xR = yR;
            }
            l = 0.5f * (l + xL);
            r = 0.5f * (r + xR);
            return;
        }

        // Chorus (base 14ms ± 6ms) or Flanger (base 1.2ms ± 2.8ms)
        const double baseMs = (mode == 0) ? 14.0 : 1.2;
        const double sweepMs = (mode == 0) ? 6.5 : 3.2;
        const double dL = std::clamp((baseMs + lfoL * depth * sweepMs) * 0.001 * sr, 2.0, static_cast<double>(kBufLen - 4));
        const double dR = std::clamp((baseMs + lfoR * depth * sweepMs) * 0.001 * sr, 2.0, static_cast<double>(kBufLen - 4));

        const float tapL = readFrac(bufL_, dL);
        const float tapR = readFrac(bufR_, dR);
        const float fb = (mode == 1) ? std::clamp(feedback, 0.0f, 0.85f) : (feedback * 0.25f);

        bufL_[writeIdx_] = std::tanh(l + tapL * fb);
        bufR_[writeIdx_] = std::tanh(r + tapR * fb);
        writeIdx_ = (writeIdx_ + 1) % kBufLen;

        l = 0.55f * l + 0.55f * tapL;
        r = 0.55f * r + 0.55f * tapR;
    }

private:
    static constexpr int kBufLen = 2048;
    inline float readFrac(const std::array<float, kBufLen>& buf, double delay) const noexcept {
        const double pos = static_cast<double>(writeIdx_) - delay + static_cast<double>(kBufLen);
        const int i0 = static_cast<int>(pos) % kBufLen;
        const int i1 = (i0 + 1) % kBufLen;
        const float f = static_cast<float>(pos - std::floor(pos));
        return buf[i0] + f * (buf[i1] - buf[i0]);
    }

    std::array<float, kBufLen> bufL_{};
    std::array<float, kBufLen> bufR_{};
    int writeIdx_ = 0;
    double lfoPhase_ = 0.0;
    std::array<float, 4> apL_{};
    std::array<float, 4> apR_{};
};

// 7. Time / Volume Modulator (Gross Beat — beat-synced Half-Time, Tape Stop, Stutter, Reverse, Sidechain Pump, Trance Gate!)
class GrossBeatFX {
public:
    int32_t timePreset = 0;   // 0=Off, 1=Half-Time, 2=Tape Stop, 3=Stutter 1/8, 4=Reverse Beat, 5=Scratch
    int32_t volumePreset = 0; // 0=Off, 1=Sidechain Pump 1/4, 2=Trance Gate 1/16, 3=Off-Beat Duck, 4=Pulse Tremolo
    float timeMix = 1.0f;
    float volMix = 1.0f;

    void reset() noexcept {
        ringL_.fill(0.0f);
        ringR_.fill(0.0f);
        writeIdx_ = 0;
    }

    inline void process(float& l, float& r, double beatPhase, double bpm, double sampleRate) noexcept {
        const double sr = sampleRate > 0.0 ? sampleRate : 48000.0;
        const double samplesPerBeat = (60.0 / std::max(20.0, bpm)) * sr;
        const double barFrac = std::fmod(std::max(0.0, beatPhase), 4.0) / 4.0; // [0..1) over 1 bar
        const double beatFrac = std::fmod(std::max(0.0, beatPhase), 1.0);      // [0..1) over 1 beat

        ringL_[writeIdx_] = l;
        ringR_[writeIdx_] = r;

        float tL = l;
        float tR = r;

        if (timePreset > 0) {
            double delaySamples = 0.0;
            switch (timePreset) {
                case 1: // Iconic Half-Time (reads at 0.5x speed across 2-beat window!)
                    delaySamples = std::fmod(std::max(0.0, beatPhase), 2.0) * 0.5 * samplesPerBeat;
                    break;
                case 2: // Tape Stop (gradual quadratic slow-down over the last 2 beats of the bar)
                    if (barFrac >= 0.5) {
                        const double u = (barFrac - 0.5) * 2.0;
                        delaySamples = (u * u) * 1.8 * samplesPerBeat;
                    }
                    break;
                case 3: // Stutter 1/8 repeat
                    delaySamples = (beatFrac >= 0.5) ? (0.5 * samplesPerBeat) : 0.0;
                    break;
                case 4: // Reverse Beat
                    delaySamples = std::min(beatFrac * 1.95 * samplesPerBeat, static_cast<double>(kRingSize - 8));
                    break;
                case 5: { // Vinyl Scratch LFO
                    const double s = 0.5 - 0.5 * std::cos(beatFrac * 6.283185307 * 2.0);
                    delaySamples = s * 0.35 * samplesPerBeat;
                    break;
                }
            }
            const double clamped = std::clamp(delaySamples, 0.0, static_cast<double>(kRingSize - 4));
            const double readPos = static_cast<double>(writeIdx_) - clamped + static_cast<double>(kRingSize);
            const int i0 = static_cast<int>(readPos) % kRingSize;
            const int i1 = (i0 + 1) % kRingSize;
            const float f = static_cast<float>(readPos - std::floor(readPos));
            const float wetL = ringL_[i0] + f * (ringL_[i1] - ringL_[i0]);
            const float wetR = ringR_[i0] + f * (ringR_[i1] - ringR_[i0]);
            tL = l + (wetL - l) * std::clamp(timeMix, 0.0f, 1.0f);
            tR = r + (wetR - r) * std::clamp(timeMix, 0.0f, 1.0f);
        }

        writeIdx_ = (writeIdx_ + 1) % kRingSize;

        // Volume Modulator Envelope
        float volGain = 1.0f;
        switch (volumePreset) {
            case 1: // Classic 1/4 Sidechain Pump
                volGain = static_cast<float>(std::pow(beatFrac, 0.45));
                break;
            case 2: { // Trance Gate 1/16
                const double sixteenth = std::fmod(beatFrac * 4.0, 1.0);
                volGain = (sixteenth < 0.55) ? 1.0f : 0.08f;
                break;
            }
            case 3: // Off-Beat Duck
                volGain = (beatFrac > 0.45 && beatFrac < 0.72) ? 0.12f : 1.0f;
                break;
            case 4: // Pulse Tremolo
                volGain = static_cast<float>(0.55 + 0.45 * std::sin(beatFrac * 6.283185307 * 2.0));
                break;
            default:
                volGain = 1.0f;
                break;
        }
        const float finalGain = 1.0f + (volGain - 1.0f) * std::clamp(volMix, 0.0f, 1.0f);
        l = tL * finalGain;
        r = tR * finalGain;
    }

private:
    static constexpr int kRingSize = 131072; // ~2.7 sec @ 48 kHz
    std::array<float, kRingSize> ringL_{};
    std::array<float, kRingSize> ringR_{};
    int writeIdx_ = 0;
};

// Poolable FX Unit wrapper (zero heap allocation on audio thread!)
struct FXPoolUnit {
    bool inUse = false;
    FXType type = FXType::None;
    ParametricEQ2FX eq;
    CompLimiterFX comp;
    Reverb2FX reverb;
    Delay3FX delay;
    WaveShaperFX shaper;
    ModulationFX mod;
    GrossBeatFX grossBeat;

    void resetAll() noexcept {
        eq.reset();
        comp.reset();
        reverb.reset();
        delay.reset();
        shaper.reset();
        mod.reset();
        grossBeat.reset();
    }
};

} // namespace openroom
