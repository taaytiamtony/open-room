#pragma once

#include <algorithm>
#include <cstdint>

namespace openroom {

struct DAHDSRParams {
    float delaySec = 0.0f;
    float attackSec = 0.002f;
    float holdSec = 0.0f;
    float decaySec = 0.18f;
    float sustainLevel = 0.75f;
    float releaseSec = 0.12f;
    bool enabled = false;
};

// FL-style DAHDSR Envelope Generator (strictly RT-safe, zero allocations).
class DAHDSREnvelope {
public:
    enum class Stage : uint8_t { Idle, Delay, Attack, Hold, Decay, Sustain, Release };

    void trigger(const DAHDSRParams& p, double sampleRate) noexcept {
        params_ = p;
        sr_ = sampleRate > 0.0 ? sampleRate : 48000.0;
        value_ = 0.0f;
        stageSamples_ = 0;

        if (!p.enabled) {
            stage_ = Stage::Sustain;
            value_ = 1.0f;
            return;
        }

        if (p.delaySec > 0.0001f) {
            stage_ = Stage::Delay;
        } else if (p.attackSec > 0.0001f) {
            stage_ = Stage::Attack;
        } else {
            value_ = 1.0f;
            stage_ = (p.holdSec > 0.0001f) ? Stage::Hold : Stage::Decay;
        }
    }

    void noteOff() noexcept {
        if (stage_ == Stage::Idle || stage_ == Stage::Release) return;
        releaseStartValue_ = value_;
        stageSamples_ = 0;
        stage_ = Stage::Release;
    }

    void fastChoke() noexcept {
        // 3ms de-clicked choke for Cut Groups (808 / hi-hats)
        params_.releaseSec = 0.003f;
        params_.enabled = true;
        releaseStartValue_ = value_;
        stageSamples_ = 0;
        stage_ = Stage::Release;
    }

    bool isActive() const noexcept { return stage_ != Stage::Idle; }

    float nextSample() noexcept {
        if (stage_ == Stage::Idle) return 0.0f;
        if (!params_.enabled && stage_ != Stage::Release) return 1.0f;

        ++stageSamples_;

        switch (stage_) {
            case Stage::Delay: {
                const uint32_t target = static_cast<uint32_t>(params_.delaySec * sr_);
                value_ = 0.0f;
                if (stageSamples_ >= target) {
                    stageSamples_ = 0;
                    stage_ = (params_.attackSec > 0.0001f) ? Stage::Attack : Stage::Hold;
                    if (stage_ == Stage::Hold) value_ = 1.0f;
                }
                break;
            }
            case Stage::Attack: {
                const float target = std::max(1.0f, static_cast<float>(params_.attackSec * sr_));
                value_ = std::min(1.0f, static_cast<float>(stageSamples_) / target);
                if (value_ >= 1.0f) {
                    stageSamples_ = 0;
                    stage_ = (params_.holdSec > 0.0001f) ? Stage::Hold : Stage::Decay;
                }
                break;
            }
            case Stage::Hold: {
                const uint32_t target = static_cast<uint32_t>(params_.holdSec * sr_);
                value_ = 1.0f;
                if (stageSamples_ >= target) {
                    stageSamples_ = 0;
                    stage_ = Stage::Decay;
                }
                break;
            }
            case Stage::Decay: {
                const float target = std::max(1.0f, static_cast<float>(params_.decaySec * sr_));
                const float t = std::min(1.0f, static_cast<float>(stageSamples_) / target);
                value_ = 1.0f + (params_.sustainLevel - 1.0f) * t;
                if (t >= 1.0f) {
                    value_ = params_.sustainLevel;
                    stage_ = Stage::Sustain;
                }
                break;
            }
            case Stage::Sustain: {
                value_ = params_.sustainLevel;
                break;
            }
            case Stage::Release: {
                const float target = std::max(1.0f, static_cast<float>(std::max(0.002f, params_.releaseSec) * sr_));
                const float t = std::min(1.0f, static_cast<float>(stageSamples_) / target);
                value_ = releaseStartValue_ * (1.0f - t);
                if (t >= 1.0f || value_ <= 0.0002f) {
                    value_ = 0.0f;
                    stage_ = Stage::Idle;
                }
                break;
            }
            case Stage::Idle:
                return 0.0f;
        }
        return value_;
    }

private:
    DAHDSRParams params_{};
    double sr_ = 48000.0;
    Stage stage_ = Stage::Idle;
    uint32_t stageSamples_ = 0;
    float value_ = 0.0f;
    float releaseStartValue_ = 1.0f;
};

} // namespace openroom
