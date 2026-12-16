#pragma once

#include <array>
#include <cmath>
#include <cstdint>

namespace openroom {

// Warm glass-pluck polyphonic preview synthesizer (16 voices, strictly RT-safe).
// Lets users play Typing-Keyboard-to-Piano immediately in Phase 1.
class PreviewSynth {
public:
    static constexpr int kMaxVoices = 16;

    void setSampleRate(double sr) noexcept {
        sampleRate_ = sr > 0.0 ? sr : 48000.0;
    }

    void noteOn(uint8_t midiNote, float velocity) noexcept {
        // Steal matching note or oldest voice
        int slot = -1;
        uint64_t oldestAge = UINT64_MAX;
        int oldestSlot = 0;

        for (int i = 0; i < kMaxVoices; ++i) {
            if (!voices_[i].active) {
                slot = i;
                break;
            }
            if (voices_[i].midiNote == midiNote) {
                slot = i;
                break;
            }
            if (voices_[i].age < oldestAge) {
                oldestAge = voices_[i].age;
                oldestSlot = i;
            }
        }
        if (slot < 0) slot = oldestSlot;

        Voice& v = voices_[slot];
        v.active = true;
        v.releasing = false;
        v.midiNote = midiNote;
        v.velocity = velocity > 0.0f ? (velocity < 1.0f ? velocity : 1.0f) : 0.8f;
        v.env = 0.0f;
        v.phase1 = 0.0;
        v.phase2 = 0.0;
        v.phaseSub = 0.0;
        v.filterState = 0.0f;
        v.age = ++ageCounter_;
    }

    void noteOff(uint8_t midiNote) noexcept {
        for (int i = 0; i < kMaxVoices; ++i) {
            if (voices_[i].active && voices_[i].midiNote == midiNote) {
                voices_[i].releasing = true;
            }
        }
    }

    void allNotesOff() noexcept {
        for (int i = 0; i < kMaxVoices; ++i) {
            voices_[i].releasing = true;
        }
    }

    int activeVoiceCount() const noexcept {
        int count = 0;
        for (int i = 0; i < kMaxVoices; ++i) {
            if (voices_[i].active) ++count;
        }
        return count;
    }

    void processSample(float masterPitchSemitones, float& outL, float& outR) noexcept {
        constexpr double kTwoPi = 6.28318530717958647692;
        const float attackRate = static_cast<float>(1.0 / (sampleRate_ * 0.008));  // 8ms attack
        const float decayRate = static_cast<float>(1.0 / (sampleRate_ * 0.35));    // 350ms decay
        const float releaseRate = static_cast<float>(1.0 / (sampleRate_ * 0.28));  // 280ms release

        float sumL = 0.0f;
        float sumR = 0.0f;

        for (int i = 0; i < kMaxVoices; ++i) {
            Voice& v = voices_[i];
            if (!v.active) continue;

            if (!v.releasing) {
                if (v.env < 1.0f && v.stage == 0) {
                    v.env += attackRate;
                    if (v.env >= 1.0f) {
                        v.env = 1.0f;
                        v.stage = 1;
                    }
                } else {
                    // Gentle sustain at 0.55
                    v.env += (0.55f - v.env) * decayRate;
                }
            } else {
                v.env -= releaseRate;
                if (v.env <= 0.0005f) {
                    v.active = false;
                    v.stage = 0;
                    continue;
                }
            }

            const double notePitch = static_cast<double>(v.midiNote) + static_cast<double>(masterPitchSemitones);
            const double freq = 440.0 * std::pow(2.0, (notePitch - 69.0) / 12.0);
            const double freqDetuned = freq * 1.0035; // Slight lush chorus detune

            v.phase1 += kTwoPi * freq / sampleRate_;
            v.phase2 += kTwoPi * freqDetuned / sampleRate_;
            v.phaseSub += kTwoPi * (freq * 0.5) / sampleRate_;
            if (v.phase1 > kTwoPi) v.phase1 -= kTwoPi;
            if (v.phase2 > kTwoPi) v.phase2 -= kTwoPi;
            if (v.phaseSub > kTwoPi) v.phaseSub -= kTwoPi;

            // Warm electric-glass timbre (fundamental + soft triangle harmonic + subtle sub)
            const float osc1 = static_cast<float>(std::sin(v.phase1) + 0.22 * std::sin(v.phase1 * 2.0) + 0.08 * std::sin(v.phase1 * 3.0));
            const float osc2 = static_cast<float>(std::sin(v.phase2) + 0.18 * std::sin(v.phase2 * 2.0));
            const float sub = static_cast<float>(std::sin(v.phaseSub)) * 0.25f;

            const float raw = (osc1 * 0.55f + osc2 * 0.45f + sub) * 0.24f;
            // Simple 1-pole low-pass warmth tied to envelope
            const float cutoff = 0.08f + 0.35f * v.env;
            v.filterState += cutoff * (raw - v.filterState);

            const float amp = v.filterState * v.env * v.velocity;
            // Slight stereo spread across voices
            const float pan = 0.5f + 0.18f * ((i % 2 == 0) ? -1.0f : 1.0f);
            sumL += amp * (1.0f - pan * 0.4f);
            sumR += amp * (0.6f + pan * 0.4f);
        }

        outL += sumL;
        outR += sumR;
    }

private:
    struct Voice {
        bool active = false;
        bool releasing = false;
        int stage = 0;
        uint8_t midiNote = 60;
        float velocity = 0.8f;
        float env = 0.0f;
        double phase1 = 0.0;
        double phase2 = 0.0;
        double phaseSub = 0.0;
        float filterState = 0.0f;
        uint64_t age = 0;
    };

    double sampleRate_ = 48000.0;
    uint64_t ageCounter_ = 0;
    std::array<Voice, kMaxVoices> voices_{};
};

} // namespace openroom
