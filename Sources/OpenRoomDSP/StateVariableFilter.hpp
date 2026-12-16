#pragma once

#include <algorithm>
#include <cmath>

namespace openroom {

// Zero-Delay Feedback (Cytomic) 2-pole State Variable Filter (strictly RT-safe).
class StateVariableFilter {
public:
    void reset() noexcept {
        ic1eq_ = 0.0f;
        ic2eq_ = 0.0f;
    }

    void setParams(float cutoffHz, float resonance, double sampleRate) noexcept {
        const double sr = sampleRate > 0.0 ? sampleRate : 48000.0;
        const float clampedCut = std::clamp(cutoffHz, 25.0f, static_cast<float>(sr * 0.45));
        const float clampedRes = std::clamp(resonance, 0.0f, 0.96f);

        constexpr double kPi = 3.14159265358979323846;
        g_ = static_cast<float>(std::tan(kPi * static_cast<double>(clampedCut) / sr));
        k_ = 2.0f - 1.92f * clampedRes;
        a1_ = 1.0f / (1.0f + g_ * (g_ + k_));
        a2_ = g_ * a1_;
        a3_ = g_ * a2_;
    }

    inline float processLP(float v0) noexcept {
        const float v3 = v0 - ic2eq_;
        const float v1 = a1_ * ic1eq_ + a2_ * v3;
        const float v2 = ic2eq_ + a2_ * ic1eq_ + a3_ * v3;
        ic1eq_ = 2.0f * v1 - ic1eq_;
        ic2eq_ = 2.0f * v2 - ic2eq_;
        return v2;
    }

private:
    float g_ = 0.5f;
    float k_ = 1.5f;
    float a1_ = 0.5f;
    float a2_ = 0.25f;
    float a3_ = 0.125f;
    float ic1eq_ = 0.0f;
    float ic2eq_ = 0.0f;
};

} // namespace openroom
