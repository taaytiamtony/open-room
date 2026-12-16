#pragma once

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdint>
#include "AudioEffects.hpp"

namespace openroom {

static constexpr int kNumMixerTracks = 126; // 0 = Master, 1..125 = Inserts
static constexpr int kFxSlotsPerTrack = 10;
static constexpr int kMaxSendsPerTrack = 4;
static constexpr int kMaxFxPoolUnits = 32;
static constexpr int kMaxPdcSamples = 2048;

struct MixerSendSlot {
    int32_t destTrack = -1; // 0..125 (-1 = unused)
    float amount = 0.0f;    // 0..1.25
    bool isSidechain = false;
};

struct MixerFxSlot {
    FXType type = FXType::None;
    int32_t poolIndex = -1;
    bool bypass = false;
    float wetDry = 1.0f;
};

struct MixerTrackStrip {
    float volume = 0.85f;
    float pan = 0.0f;
    float stereoSep = 0.0f; // -1 (Mono) .. 0 (Default) .. +1 (Wide)
    bool polarityInvert = false;
    bool swapLR = false;
    bool muted = false;
    bool soloed = false;
    bool routeToMaster = true;

    // Built-in 3-Band Track EQ (Low 120Hz, Mid 1.2kHz, High 8.5kHz)
    float eqLowDb = 0.0f;
    float eqMidDb = 0.0f;
    float eqHighDb = 0.0f;
    StereoBiquad eqLow;
    StereoBiquad eqMid;
    StereoBiquad eqHigh;

    // Manual/Auto PDC delay line
    int32_t pdcDelaySamples = 0;
    int32_t pdcWriteIdx = 0;

    std::array<MixerSendSlot, kMaxSendsPerTrack> sends{};
    std::array<MixerFxSlot, kFxSlotsPerTrack> fxSlots{};

    // Per-sample bus accumulators
    float busL = 0.0f;
    float busR = 0.0f;
    float sidechainL = 0.0f;
    float sidechainR = 0.0f;
    float blockPeakL = 0.0f;
    float blockPeakR = 0.0f;
};

// Strictly real-time safe 126-Track Mixer (Master + 125 Inserts) with Sends, Sidechain,
// 3-Band Track EQ, 10 FX Slots/track, PDC, and 32-band Master Spectrum Analyzer!
class MixerEngine {
public:
    MixerEngine() noexcept {
        for (int i = 0; i < kNumMixerTracks; ++i) {
            tracks_[i].routeToMaster = (i != 0);
            updateTrackEQ(i, 48000.0);
        }
        for (int i = 0; i < kNumMixerTracks; ++i) {
            peakL_[i].store(0.0f, std::memory_order_relaxed);
            peakR_[i].store(0.0f, std::memory_order_relaxed);
        }
        for (auto& b : spectrumBands_) b.store(0.0f, std::memory_order_relaxed);
        initSpectrumFilters(48000.0);
    }

    void setSampleRate(double sr) noexcept {
        sr_ = sr > 0.0 ? sr : 48000.0;
        for (int i = 0; i < kNumMixerTracks; ++i) {
            updateTrackEQ(i, sr_);
        }
        initSpectrumFilters(sr_);
    }

    void updateTrackEQ(int trackIdx, double sr) noexcept {
        if (trackIdx < 0 || trackIdx >= kNumMixerTracks) return;
        auto& t = tracks_[trackIdx];
        t.eqLow.setCoeffs(BiquadType::LowShelf, 120.0f, t.eqLowDb, 0.707f, sr);
        t.eqMid.setCoeffs(BiquadType::Peak, 1200.0f, t.eqMidDb, 0.9f, sr);
        t.eqHigh.setCoeffs(BiquadType::HighShelf, 8500.0f, t.eqHighDb, 0.707f, sr);
    }

    MixerTrackStrip& track(int idx) noexcept {
        return tracks_[std::clamp(idx, 0, kNumMixerTracks - 1)];
    }

    // Allocate or release an FX pool instance for (track, slot)
    int32_t setSlotFX(int trackIdx, int slotIdx, FXType type) noexcept {
        if (trackIdx < 0 || trackIdx >= kNumMixerTracks || slotIdx < 0 || slotIdx >= kFxSlotsPerTrack) return -1;
        auto& slot = tracks_[trackIdx].fxSlots[slotIdx];

        if (slot.poolIndex >= 0 && slot.poolIndex < kMaxFxPoolUnits) {
            if (slot.type == type) return slot.poolIndex; // Already allocated with matching type
            fxPool_[slot.poolIndex].inUse = false;
            fxPool_[slot.poolIndex].type = FXType::None;
            slot.poolIndex = -1;
        }

        slot.type = type;
        if (type == FXType::None) return -1;

        for (int p = 0; p < kMaxFxPoolUnits; ++p) {
            if (!fxPool_[p].inUse) {
                fxPool_[p].inUse = true;
                fxPool_[p].type = type;
                fxPool_[p].resetAll();
                slot.poolIndex = p;
                return p;
            }
        }
        return -1;
    }

    FXPoolUnit* getSlotUnit(int trackIdx, int slotIdx) noexcept {
        if (trackIdx < 0 || trackIdx >= kNumMixerTracks || slotIdx < 0 || slotIdx >= kFxSlotsPerTrack) return nullptr;
        const int p = tracks_[trackIdx].fxSlots[slotIdx].poolIndex;
        return (p >= 0 && p < kMaxFxPoolUnits) ? &fxPool_[p] : nullptr;
    }

    void swapSlots(int trackIdx, int slotA, int slotB) noexcept {
        if (trackIdx < 0 || trackIdx >= kNumMixerTracks) return;
        if (slotA < 0 || slotA >= kFxSlotsPerTrack || slotB < 0 || slotB >= kFxSlotsPerTrack) return;
        std::swap(tracks_[trackIdx].fxSlots[slotA], tracks_[trackIdx].fxSlots[slotB]);
    }

    // Begin block: zero block peaks and check if any Insert is soloed
    void beginBlock() noexcept {
        anyInsertSolo_ = false;
        for (int i = 0; i < kNumMixerTracks; ++i) {
            tracks_[i].blockPeakL = 0.0f;
            tracks_[i].blockPeakR = 0.0f;
            if (i > 0 && tracks_[i].soloed) anyInsertSolo_ = true;
        }
    }

    // Begin sample: clear all bus accumulators
    inline void clearSampleBuses() noexcept {
        for (int i = 0; i < kNumMixerTracks; ++i) {
            tracks_[i].busL = 0.0f;
            tracks_[i].busR = 0.0f;
            tracks_[i].sidechainL = 0.0f;
            tracks_[i].sidechainR = 0.0f;
        }
    }

    // Inject channel audio into its target Mixer Track (0..125)
    inline void addInput(int trackIdx, float l, float r) noexcept {
        const int idx = std::clamp(trackIdx, 0, kNumMixerTracks - 1);
        tracks_[idx].busL += l;
        tracks_[idx].busR += r;
    }

    // Process all 125 Inserts -> Sends/Sidechain -> Master (strictly RT-safe!)
    inline void processSample(double bpm, double beatPhase, float& masterOutL, float& masterOutR) noexcept {
        // Process Inserts 1..125 (in ascending index order so lower buses can send/sidechain to higher buses cleanly!)
        for (int i = 1; i < kNumMixerTracks; ++i) {
            auto& t = tracks_[i];

            // Fast skip completely silent insert with no active FX
            const bool hasAudio = (std::fabs(t.busL) > 1e-9f || std::fabs(t.busR) > 1e-9f);
            bool hasActiveFx = false;
            for (int s = 0; s < kFxSlotsPerTrack; ++s) {
                if (t.fxSlots[s].poolIndex >= 0 && !t.fxSlots[s].bypass) {
                    hasActiveFx = true;
                    break;
                }
            }
            if (!hasAudio && !hasActiveFx) continue;

            float l = t.busL;
            float r = t.busR;
            processTrackStrip(i, t, l, r, bpm, beatPhase);

            const bool audible = anyInsertSolo_ ? t.soloed : !t.muted;
            if (!audible) {
                l = 0.0f;
                r = 0.0f;
            }

            const float absL = std::fabs(l);
            const float absR = std::fabs(r);
            if (absL > t.blockPeakL) t.blockPeakL = absL;
            if (absR > t.blockPeakR) t.blockPeakR = absR;

            // Route to Master if enabled
            if (t.routeToMaster) {
                tracks_[0].busL += l;
                tracks_[0].busR += r;
            }

            // Process auxiliary Sends & Sidechain taps
            for (int k = 0; k < kMaxSendsPerTrack; ++k) {
                const auto& send = t.sends[k];
                if (send.destTrack < 0 || send.destTrack >= kNumMixerTracks || send.destTrack == i) continue;
                if (send.isSidechain) {
                    // Sidechain feeds control bus WITHOUT adding audible signal!
                    tracks_[send.destTrack].sidechainL += l * std::max(0.1f, send.amount);
                    tracks_[send.destTrack].sidechainR += r * std::max(0.1f, send.amount);
                } else if (send.amount > 0.001f) {
                    tracks_[send.destTrack].busL += l * send.amount;
                    tracks_[send.destTrack].busR += r * send.amount;
                }
            }
        }

        // Process Master (Track 0)
        auto& master = tracks_[0];
        float mL = master.busL;
        float mR = master.busR;
        processTrackStrip(0, master, mL, mR, bpm, beatPhase);
        if (master.muted) {
            mL = 0.0f;
            mR = 0.0f;
        }

        const float absML = std::fabs(mL);
        const float absMR = std::fabs(mR);
        if (absML > master.blockPeakL) master.blockPeakL = absML;
        if (absMR > master.blockPeakR) master.blockPeakR = absMR;

        // Feed 16-band real-time spectrum analyzer for Parametric EQ 2 heatmap!
        const float monoMaster = 0.5f * (mL + mR);
        for (int b = 0; b < 16; ++b) {
            float sl = monoMaster, sr = monoMaster;
            specFilters_[b].process(sl, sr);
            const float mag = std::fabs(sl);
            if (mag > specBlockPeaks_[b]) specBlockPeaks_[b] = mag;
        }

        masterOutL = mL;
        masterOutR = mR;
    }

    // End block: publish atomic peak meters & spectrum bands to UI
    void endBlock() noexcept {
        for (int i = 0; i < kNumMixerTracks; ++i) {
            const float pL = peakL_[i].load(std::memory_order_relaxed) * 0.86f;
            const float pR = peakR_[i].load(std::memory_order_relaxed) * 0.86f;
            peakL_[i].store(std::max(tracks_[i].blockPeakL, pL), std::memory_order_relaxed);
            peakR_[i].store(std::max(tracks_[i].blockPeakR, pR), std::memory_order_relaxed);
        }
        for (int b = 0; b < 16; ++b) {
            const float prev = spectrumBands_[b].load(std::memory_order_relaxed) * 0.82f;
            spectrumBands_[b].store(std::max(specBlockPeaks_[b], prev), std::memory_order_relaxed);
            specBlockPeaks_[b] = 0.0f;
        }
    }

    // Lock-free UI reads
    void getTrackPeaks(int trackIdx, float& outL, float& outR) const noexcept {
        if (trackIdx < 0 || trackIdx >= kNumMixerTracks) { outL = outR = 0.0f; return; }
        outL = peakL_[trackIdx].load(std::memory_order_relaxed);
        outR = peakR_[trackIdx].load(std::memory_order_relaxed);
    }

    void getSpectrum16(float* out16) const noexcept {
        if (!out16) return;
        for (int b = 0; b < 16; ++b) {
            out16[b] = spectrumBands_[b].load(std::memory_order_relaxed);
        }
    }

    float getSlotGainReductionDb(int trackIdx, int slotIdx) const noexcept {
        if (trackIdx < 0 || trackIdx >= kNumMixerTracks || slotIdx < 0 || slotIdx >= kFxSlotsPerTrack) return 0.0f;
        const int p = tracks_[trackIdx].fxSlots[slotIdx].poolIndex;
        if (p < 0 || p >= kMaxFxPoolUnits || fxPool_[p].type != FXType::CompLimiter) return 0.0f;
        return fxPool_[p].comp.lastGainReductionDb();
    }

private:
    inline void processTrackStrip(int trackIdx, MixerTrackStrip& t, float& l, float& r, double bpm, double beatPhase) noexcept {
        // 1. Polarity invert & Swap L/R
        if (t.polarityInvert) { l = -l; r = -r; }
        if (t.swapLR) { std::swap(l, r); }

        // 2. 10-Slot FX Chain (with per-slot Bypass & Wet/Dry Mix)
        for (int s = 0; s < kFxSlotsPerTrack; ++s) {
            const auto& slot = t.fxSlots[s];
            if (slot.poolIndex < 0 || slot.bypass || slot.type == FXType::None) continue;
            auto& unit = fxPool_[slot.poolIndex];

            const float dryL = l;
            const float dryR = r;
            float wetL = l;
            float wetR = r;

            switch (slot.type) {
                case FXType::ParametricEQ:
                    unit.eq.process(wetL, wetR);
                    break;
                case FXType::CompLimiter:
                    unit.comp.process(wetL, wetR, t.sidechainL, t.sidechainR, sr_);
                    break;
                case FXType::Reverb:
                    unit.reverb.process(wetL, wetR, sr_);
                    break;
                case FXType::Delay:
                    unit.delay.process(wetL, wetR, bpm, sr_);
                    break;
                case FXType::WaveShaper:
                    unit.shaper.process(wetL, wetR);
                    break;
                case FXType::Modulation:
                    unit.mod.process(wetL, wetR, sr_);
                    break;
                case FXType::GrossBeat:
                    unit.grossBeat.process(wetL, wetR, beatPhase, bpm, sr_);
                    break;
                case FXType::None:
                    break;
            }

            const float mix = std::clamp(slot.wetDry, 0.0f, 1.0f);
            l = dryL + (wetL - dryL) * mix;
            r = dryR + (wetR - dryR) * mix;
        }

        // 3. Built-in 3-Band Track EQ
        if (std::fabs(t.eqLowDb) > 0.05f) t.eqLow.process(l, r);
        if (std::fabs(t.eqMidDb) > 0.05f) t.eqMid.process(l, r);
        if (std::fabs(t.eqHighDb) > 0.05f) t.eqHigh.process(l, r);

        // 4. Stereo Separation (M/S width: -1 = Mono, 0 = Original, +1 = Wide)
        if (std::fabs(t.stereoSep) > 0.005f) {
            const float mid = 0.5f * (l + r);
            const float side = 0.5f * (l - r) * std::clamp(1.0f + t.stereoSep, 0.0f, 2.0f);
            l = mid + side;
            r = mid - side;
        }

        // 5. Track Fader Volume & Pan
        const float panAngle = (std::clamp(t.pan, -1.0f, 1.0f) + 1.0f) * 0.78539816339f;
        l *= t.volume * std::cos(panAngle) * 1.41421356f;
        r *= t.volume * std::sin(panAngle) * 1.41421356f;

        // 6. Optional PDC Delay Compensation (first 16 active tracks)
        if (t.pdcDelaySamples > 0 && trackIdx < 16) {
            const int d = std::min(t.pdcDelaySamples, kMaxPdcSamples - 1);
            const int readIdx = (t.pdcWriteIdx - d + kMaxPdcSamples) % kMaxPdcSamples;
            const float dL = pdcBufL_[trackIdx][readIdx];
            const float dR = pdcBufR_[trackIdx][readIdx];
            pdcBufL_[trackIdx][t.pdcWriteIdx] = l;
            pdcBufR_[trackIdx][t.pdcWriteIdx] = r;
            t.pdcWriteIdx = (t.pdcWriteIdx + 1) % kMaxPdcSamples;
            l = dL;
            r = dR;
        }
    }

    void initSpectrumFilters(double sr) noexcept {
        // 16 logarithmically spaced center frequencies 40 Hz .. 16 kHz
        static constexpr float kFreqs[16] = {
            40, 63, 95, 140, 210, 320, 480, 720,
            1080, 1600, 2400, 3600, 5400, 8000, 11800, 16000
        };
        for (int b = 0; b < 16; ++b) {
            specFilters_[b].reset();
            specFilters_[b].setCoeffs(BiquadType::BandPass, kFreqs[b], 0.0f, 2.4f, sr);
        }
    }

    double sr_ = 48000.0;
    bool anyInsertSolo_ = false;
    std::array<MixerTrackStrip, kNumMixerTracks> tracks_{};
    std::array<FXPoolUnit, kMaxFxPoolUnits> fxPool_{};
    std::array<std::array<float, kMaxPdcSamples>, 16> pdcBufL_{};
    std::array<std::array<float, kMaxPdcSamples>, 16> pdcBufR_{};

    std::array<std::atomic<float>, kNumMixerTracks> peakL_{};
    std::array<std::atomic<float>, kNumMixerTracks> peakR_{};
    std::array<StereoBiquad, 16> specFilters_{};
    std::array<float, 16> specBlockPeaks_{};
    std::array<std::atomic<float>, 16> spectrumBands_{};
};

} // namespace openroom
