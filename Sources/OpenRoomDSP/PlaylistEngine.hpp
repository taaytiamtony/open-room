#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include "SampleBuffer.hpp"

namespace openroom {

static constexpr int kMaxSongEvents = 4096;
static constexpr int kMaxAudioClips = 64;
static constexpr int kMaxAutoClips = 32;
static constexpr int kMaxAutoPoints = 32;

enum class AutomationCurveMode : int32_t {
    SingleCurve = 0,
    DoubleCurve = 1,
    Hold = 2,
    Stairs = 3,
    SmoothStairs = 4,
    Pulse = 5,
    Wave = 6,
    HalfSine = 7
};

enum class AutomationTarget : int32_t {
    MasterVolume = 0,
    MasterPitch = 1,
    TempoBPM = 2,
    ChannelFilter = 3
};

struct SongScheduledEvent {
    uint32_t id = 0;
    int32_t channelIndex = 0;
    double startBeat = 0.0;
    double durationBeats = 0.25;
    uint8_t midiNote = 60;
    float velocity = 0.85f;
    float pan = 0.0f;
    float releaseScale = 1.0f;
    float modX = 1.0f;
    float finePitchCents = 0.0f;
    uint8_t colorGroup = 0;
    bool isSlide = false;
    bool isPorta = false;
};

struct PlaylistAudioClipDSP {
    bool active = false;
    bool muted = false;
    const SampleBuffer* sample = nullptr;
    double startBeat = 0.0;
    double durationBeats = 4.0;
    double offsetBeats = 0.0;       // Slip offset inside sample (in beats)
    double fadeInBeats = 0.0;
    double fadeOutBeats = 0.0;
    float gain = 1.0f;
    float playbackRate = 1.0f;      // Time-stretch / resample rate
    bool reverse = false;
    bool normalize = false;
    float normGain = 1.0f;
};

struct AutoPointDSP {
    double beatOffset = 0.0; // Relative to clip start [0..durationBeats]
    float value = 0.5f;      // Normalized [0..1]
    float tension = 0.0f;    // [-1..1] curve bend
    AutomationCurveMode mode = AutomationCurveMode::SingleCurve;
};

struct PlaylistAutoClipDSP {
    bool active = false;
    bool muted = false;
    AutomationTarget target = AutomationTarget::MasterVolume;
    int32_t targetChannel = 0;
    double startBeat = 0.0;
    double durationBeats = 4.0;
    float minRange = 0.0f;
    float maxRange = 1.0f;
    int32_t pointCount = 0;
    std::array<AutoPointDSP, kMaxAutoPoints> points{};
};

struct AutomationOutputs {
    bool hasMasterVol = false;
    float masterVol = 0.85f;
    bool hasMasterPitch = false;
    float masterPitch = 0.0f;
    bool hasBpm = false;
    double bpm = 130.0;
    bool hasFilterMod = false;
    float filterMod = 1.0f;
};

// Strictly real-time safe Playlist SONG mode playback engine (zero allocations, zero locks).
class PlaylistEngine {
public:
    void setSampleRate(double sr) noexcept {
        sr_ = sr > 0.0 ? sr : 48000.0;
    }

    void setSongLengthBeats(double beats) noexcept {
        songLengthBeats_ = std::max(4.0, beats);
    }

    double songLengthBeats() const noexcept { return songLengthBeats_; }

    void clearSongEvents() noexcept { songEventCount_ = 0; }
    void addSongEvent(const SongScheduledEvent& ev) noexcept {
        if (songEventCount_ < kMaxSongEvents) {
            songEvents_[songEventCount_++] = ev;
        }
    }

    void clearAudioClips() noexcept { audioClipCount_ = 0; }
    void addAudioClip(const PlaylistAudioClipDSP& clip) noexcept {
        if (audioClipCount_ < kMaxAudioClips) {
            PlaylistAudioClipDSP c = clip;
            c.normGain = 1.0f;
            if (c.normalize && c.sample && c.sample->frameCount > 0) {
                const float pk = c.sample->maxAbsPeak();
                if (pk > 0.001f) c.normGain = 0.95f / pk;
            }
            audioClips_[audioClipCount_++] = c;
        }
    }

    void clearAutoClips() noexcept { autoClipCount_ = 0; }
    void addAutoClip(const PlaylistAutoClipDSP& clip) noexcept {
        if (autoClipCount_ < kMaxAutoClips) {
            autoClips_[autoClipCount_++] = clip;
        }
    }

    int songEventCount() const noexcept { return songEventCount_; }
    const SongScheduledEvent& songEvent(int i) const noexcept { return songEvents_[i]; }

    // Render all active Playlist Audio Clips at current song beatPhase (RT-safe!)
    void renderAudioClips(double beatPhase, double bpm, float& outL, float& outR) const noexcept {
        const double secPerBeat = 60.0 / std::max(20.0, bpm);

        for (int i = 0; i < audioClipCount_; ++i) {
            const auto& clip = audioClips_[i];
            if (!clip.active || clip.muted || !clip.sample || clip.sample->frameCount == 0) continue;

            const double endBeat = clip.startBeat + clip.durationBeats;
            if (beatPhase < clip.startBeat || beatPhase >= endBeat) continue;

            const double relBeat = beatPhase - clip.startBeat;
            const double sampleTimeSec = (relBeat + clip.offsetBeats) * secPerBeat * static_cast<double>(clip.playbackRate);
            double framePos = sampleTimeSec * clip.sample->sampleRate;

            if (clip.reverse) {
                framePos = static_cast<double>(clip.sample->frameCount - 1) - framePos;
            }

            if (framePos < 0.0 || framePos >= static_cast<double>(clip.sample->frameCount - 1)) continue;

            const uint32_t i0 = static_cast<uint32_t>(framePos);
            const uint32_t i1 = std::min(i0 + 1, clip.sample->frameCount - 1);
            const float frac = static_cast<float>(framePos - static_cast<double>(i0));

            const float sL = clip.sample->left[i0] + frac * (clip.sample->left[i1] - clip.sample->left[i0]);
            const float sR = clip.sample->right[i0] + frac * (clip.sample->right[i1] - clip.sample->right[i0]);

            // Smooth Fade-In / Fade-Out envelope (also acts as automatic crossfade on overlaps!)
            float fade = 1.0f;
            if (clip.fadeInBeats > 0.001 && relBeat < clip.fadeInBeats) {
                const float t = static_cast<float>(relBeat / clip.fadeInBeats);
                fade *= std::sin(t * 1.57079632679f); // Equal-power sine ramp
            }
            const double remBeat = endBeat - beatPhase;
            if (clip.fadeOutBeats > 0.001 && remBeat < clip.fadeOutBeats) {
                const float t = static_cast<float>(remBeat / clip.fadeOutBeats);
                fade *= std::sin(t * 1.57079632679f);
            }

            const float g = clip.gain * clip.normGain * fade;
            outL += sL * g;
            outR += sR * g;
        }
    }

    // Evaluate all active Automation Clips at beatPhase
    AutomationOutputs evaluateAutomation(double beatPhase) const noexcept {
        AutomationOutputs out{};
        for (int i = 0; i < autoClipCount_; ++i) {
            const auto& clip = autoClips_[i];
            if (!clip.active || clip.muted || clip.pointCount <= 0) continue;
            const double endBeat = clip.startBeat + clip.durationBeats;
            if (beatPhase < clip.startBeat || beatPhase > endBeat) continue;

            const double rel = beatPhase - clip.startBeat;
            const float norm = evalClipCurve(clip, rel);
            const float mapped = clip.minRange + norm * (clip.maxRange - clip.minRange);

            switch (clip.target) {
                case AutomationTarget::MasterVolume:
                    out.hasMasterVol = true;
                    out.masterVol = std::clamp(mapped, 0.0f, 1.35f);
                    break;
                case AutomationTarget::MasterPitch:
                    out.hasMasterPitch = true;
                    out.masterPitch = std::clamp((mapped * 2.0f - 1.0f) * 12.0f, -12.0f, 12.0f);
                    break;
                case AutomationTarget::TempoBPM:
                    out.hasBpm = true;
                    out.bpm = std::clamp(60.0 + static_cast<double>(mapped) * 140.0, 20.0, 522.0);
                    break;
                case AutomationTarget::ChannelFilter:
                    out.hasFilterMod = true;
                    out.filterMod = std::clamp(mapped, 0.05f, 1.0f);
                    break;
            }
        }
        return out;
    }

private:
    static float evalClipCurve(const PlaylistAutoClipDSP& clip, double relBeat) noexcept {
        if (clip.pointCount == 1) return clip.points[0].value;
        if (relBeat <= clip.points[0].beatOffset) return clip.points[0].value;
        if (relBeat >= clip.points[clip.pointCount - 1].beatOffset) return clip.points[clip.pointCount - 1].value;

        // Find enclosing segment
        int seg = 0;
        for (int i = 0; i < clip.pointCount - 1; ++i) {
            if (relBeat >= clip.points[i].beatOffset && relBeat <= clip.points[i + 1].beatOffset) {
                seg = i;
                break;
            }
        }

        const auto& p0 = clip.points[seg];
        const auto& p1 = clip.points[seg + 1];
        const double span = std::max(1e-6, p1.beatOffset - p0.beatOffset);
        const double t = std::clamp((relBeat - p0.beatOffset) / span, 0.0, 1.0);
        constexpr double kPi = 3.14159265358979323846;

        double shaped = t;
        switch (p0.mode) {
            case AutomationCurveMode::SingleCurve: {
                const double power = std::pow(2.0, static_cast<double>(p0.tension) * 2.2);
                shaped = std::pow(t, power);
                break;
            }
            case AutomationCurveMode::DoubleCurve: {
                // Smooth S-curve
                shaped = t * t * (3.0 - 2.0 * t);
                break;
            }
            case AutomationCurveMode::Hold:
                return p0.value;
            case AutomationCurveMode::Stairs:
                shaped = std::floor(t * 4.0) / 4.0;
                break;
            case AutomationCurveMode::SmoothStairs: {
                const double s = t * 4.0;
                const double idx = std::floor(s);
                const double frac = s - idx;
                const double smooth = frac * frac * (3.0 - 2.0 * frac);
                shaped = (idx + smooth) / 4.0;
                break;
            }
            case AutomationCurveMode::Pulse:
                return (std::fmod(t * 4.0, 1.0) < 0.5) ? p1.value : p0.value;
            case AutomationCurveMode::Wave:
                shaped = 0.5 - 0.5 * std::cos(t * kPi * 4.0);
                break;
            case AutomationCurveMode::HalfSine:
                shaped = std::sin(t * kPi * 0.5);
                break;
        }

        return static_cast<float>(p0.value + (p1.value - p0.value) * shaped);
    }

    double sr_ = 48000.0;
    double songLengthBeats_ = 32.0; // 8 bars default
    int songEventCount_ = 0;
    int audioClipCount_ = 0;
    int autoClipCount_ = 0;
    std::array<SongScheduledEvent, kMaxSongEvents> songEvents_{};
    std::array<PlaylistAudioClipDSP, kMaxAudioClips> audioClips_{};
    std::array<PlaylistAutoClipDSP, kMaxAutoClips> autoClips_{};
};

} // namespace openroom
