#pragma once

#include <cmath>
#include <cstdint>
#include "include/openroom_dsp.h"

namespace openroom {

// Real-time safe synthesized metronome voice with 4 FL-inspired click timbres.
class MetronomeVoice {
public:
    void trigger(bool isAccent, ORMetronomeSound sound, double sampleRate) noexcept {
        active_ = true;
        accent_ = isAccent;
        sound_ = sound;
        sampleRate_ = sampleRate > 0.0 ? sampleRate : 48000.0;
        elapsedSamples_ = 0;
        phase_ = 0.0;
        phase2_ = 0.0;

        switch (sound_) {
            case OR_METRO_TICK:
                durationSamples_ = static_cast<uint32_t>(sampleRate_ * 0.032);
                baseFreq_ = isAccent ? 3200.0 : 2100.0;
                break;
            case OR_METRO_WOODBLOCK:
                durationSamples_ = static_cast<uint32_t>(sampleRate_ * 0.055);
                baseFreq_ = isAccent ? 1240.0 : 860.0;
                break;
            case OR_METRO_BEEP:
                durationSamples_ = static_cast<uint32_t>(sampleRate_ * 0.065);
                baseFreq_ = isAccent ? 1760.0 : 1174.66;
                break;
            case OR_METRO_RIM:
                durationSamples_ = static_cast<uint32_t>(sampleRate_ * 0.040);
                baseFreq_ = isAccent ? 1680.0 : 1120.0;
                break;
        }
    }

    bool isActive() const noexcept { return active_; }

    float nextSample() noexcept {
        if (!active_) return 0.0f;

        if (elapsedSamples_ >= durationSamples_) {
            active_ = false;
            return 0.0f;
        }

        const double t = static_cast<double>(elapsedSamples_) / static_cast<double>(durationSamples_);
        constexpr double kTwoPi = 6.28318530717958647692;

        // Smooth 0.5ms attack to avoid DC clicks, exponential decay
        const double attackSamples = sampleRate_ * 0.0005;
        const double attack = elapsedSamples_ < attackSamples
            ? static_cast<double>(elapsedSamples_) / (attackSamples > 1.0 ? attackSamples : 1.0)
            : 1.0;

        double sample = 0.0;
        switch (sound_) {
            case OR_METRO_TICK: {
                // Crisp percussive hi-tick: bright resonant pulse + filtered noise burst
                const double env = attack * std::exp(-t * 10.5);
                const double pitchDrop = baseFreq_ * (1.0 + 0.35 * std::exp(-t * 24.0));
                phase_ += kTwoPi * pitchDrop / sampleRate_;
                noiseState_ = noiseState_ * 1664525u + 1013904223u;
                const double noise = (static_cast<int32_t>(noiseState_) / 2147483648.0);
                sample = (0.72 * std::sin(phase_) + 0.28 * noise * std::exp(-t * 16.0)) * env;
                break;
            }
            case OR_METRO_WOODBLOCK: {
                // Resonant dual-mode woodblock
                const double env = attack * std::exp(-t * 7.5);
                phase_ += kTwoPi * baseFreq_ / sampleRate_;
                phase2_ += kTwoPi * (baseFreq_ * 2.71) / sampleRate_;
                sample = (0.78 * std::sin(phase_) + 0.22 * std::sin(phase2_) * std::exp(-t * 14.0)) * env;
                break;
            }
            case OR_METRO_BEEP: {
                // Clean studio sine + soft 2nd harmonic
                const double env = attack * std::exp(-t * 5.8);
                phase_ += kTwoPi * baseFreq_ / sampleRate_;
                sample = (0.88 * std::sin(phase_) + 0.12 * std::sin(phase_ * 2.0)) * env;
                break;
            }
            case OR_METRO_RIM: {
                // Tight rimshot transient
                const double env = attack * std::exp(-t * 9.5);
                const double freq = baseFreq_ * (1.0 + 0.55 * std::exp(-t * 30.0));
                phase_ += kTwoPi * freq / sampleRate_;
                phase2_ += kTwoPi * (freq * 1.48) / sampleRate_;
                sample = (0.65 * std::sin(phase_) + 0.35 * std::sin(phase2_)) * env;
                break;
            }
        }

        ++elapsedSamples_;
        const double gain = accent_ ? 0.85 : 0.55;
        return static_cast<float>(sample * gain);
    }

private:
    bool active_ = false;
    bool accent_ = false;
    ORMetronomeSound sound_ = OR_METRO_TICK;
    double sampleRate_ = 48000.0;
    uint32_t elapsedSamples_ = 0;
    uint32_t durationSamples_ = 1600;
    double baseFreq_ = 1200.0;
    double phase_ = 0.0;
    double phase2_ = 0.0;
    uint32_t noiseState_ = 0x12345678u;
};

} // namespace openroom
