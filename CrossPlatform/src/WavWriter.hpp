#pragma once

#include "openroom_dsp.h"
#include "FactoryPack.hpp"
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <string>
#include <vector>

namespace openroom::desktop {

enum class ExportFormat {
    Wav16,
    Wav24,
    Wav32Float
};

inline bool writeStereoWavFile(
    const std::string& utf8Path,
    const std::vector<float>& left,
    const std::vector<float>& right,
    double sampleRate,
    ExportFormat format
) {
    const uint32_t numFrames = static_cast<uint32_t>(std::min(left.size(), right.size()));
    if (numFrames == 0 || sampleRate <= 0.0) return false;

    const uint32_t sr = static_cast<uint32_t>(std::round(sampleRate));
    const uint16_t channels = 2;
    const uint16_t formatTag = (format == ExportFormat::Wav32Float) ? 3u : 1u;
    const uint16_t bitsPerSample = (format == ExportFormat::Wav16) ? 16u
                                 : (format == ExportFormat::Wav24) ? 24u : 32u;
    const uint16_t blockAlign = channels * (bitsPerSample / 8);
    const uint32_t byteRate = sr * blockAlign;
    const uint32_t dataSize = numFrames * blockAlign;
    const uint32_t riffSize = 36 + dataSize;

    std::vector<uint8_t> out;
    out.reserve(44 + dataSize);

    auto push4 = [&](const char* tag) {
        out.insert(out.end(), reinterpret_cast<const uint8_t*>(tag), reinterpret_cast<const uint8_t*>(tag) + 4);
    };
    auto push16 = [&](uint16_t v) {
        out.push_back(static_cast<uint8_t>(v & 0xFF));
        out.push_back(static_cast<uint8_t>((v >> 8) & 0xFF));
    };
    auto push32 = [&](uint32_t v) {
        out.push_back(static_cast<uint8_t>(v & 0xFF));
        out.push_back(static_cast<uint8_t>((v >> 8) & 0xFF));
        out.push_back(static_cast<uint8_t>((v >> 16) & 0xFF));
        out.push_back(static_cast<uint8_t>((v >> 24) & 0xFF));
    };

    push4("RIFF"); push32(riffSize);
    push4("WAVE");
    push4("fmt "); push32(16);
    push16(formatTag); push16(channels); push32(sr);
    push32(byteRate); push16(blockAlign); push16(bitsPerSample);
    push4("data"); push32(dataSize);

    for (uint32_t i = 0; i < numFrames; ++i) {
        const float samples[2] = {
            std::isfinite(left[i]) ? std::clamp(left[i], -1.0f, 1.0f) : 0.0f,
            std::isfinite(right[i]) ? std::clamp(right[i], -1.0f, 1.0f) : 0.0f
        };
        for (float s : samples) {
            if (format == ExportFormat::Wav16) {
                const auto q = static_cast<int16_t>(s * 32767.0f);
                push16(static_cast<uint16_t>(q));
            } else if (format == ExportFormat::Wav24) {
                const auto q = static_cast<int32_t>(std::clamp(static_cast<double>(s) * 8388607.0, -8388608.0, 8388607.0));
                out.push_back(static_cast<uint8_t>(q & 0xFF));
                out.push_back(static_cast<uint8_t>((q >> 8) & 0xFF));
                out.push_back(static_cast<uint8_t>((q >> 16) & 0xFF));
            } else {
                uint32_t bits = 0;
                std::memcpy(&bits, &s, sizeof(bits));
                push32(bits);
            }
        }
    }

    const auto fsPath = utf8ToPath(utf8Path);
    if (fsPath.has_parent_path()) {
        std::error_code ec;
        std::filesystem::create_directories(fsPath.parent_path(), ec);
    }
    std::ofstream f(fsPath, std::ios::binary | std::ios::trunc);
    if (!f.is_open()) return false;
    f.write(reinterpret_cast<const char*>(out.data()), static_cast<std::streamsize>(out.size()));
    return f.good();
}

inline bool renderOfflineToWav(
    OREngine* engine,
    const std::string& utf8Path,
    double sampleRate,
    double bpm,
    double durationBeats,
    double tailSeconds,
    bool normalize,
    ExportFormat format
) {
    if (!engine) return false;
    const double sr = sampleRate > 0.0 ? sampleRate : 48000.0;
    const double beatsPerSec = std::max(20.0, bpm) / 60.0;
    const size_t contentFrames = static_cast<size_t>((std::max(1.0, durationBeats) / beatsPerSec) * sr);
    const size_t tailFrames = static_cast<size_t>(std::max(0.0, tailSeconds) * sr);
    const size_t totalFrames = std::min<size_t>(static_cast<size_t>(sr * 600.0), std::max<size_t>(256, contentFrames + tailFrames));

    std::vector<float> left(totalFrames, 0.0f);
    std::vector<float> right(totalFrames, 0.0f);

    or_engine_stop_and_rewind(engine);
    or_engine_set_playing(engine, true);

    constexpr size_t kBlock = 1024;
    size_t offset = 0;
    bool stoppedForTail = false;
    while (offset < totalFrames) {
        if (!stoppedForTail && offset >= contentFrames) {
            or_engine_set_playing(engine, false);
            or_engine_all_notes_off(engine);
            stoppedForTail = true;
        }
        const uint32_t count = static_cast<uint32_t>(std::min(kBlock, totalFrames - offset));
        or_engine_render_offline(engine, left.data() + offset, right.data() + offset, count);
        offset += count;
    }
    or_engine_stop_and_rewind(engine);

    if (normalize) {
        float peak = 0.0f;
        for (size_t i = 0; i < totalFrames; ++i) {
            peak = std::max(peak, std::max(std::fabs(left[i]), std::fabs(right[i])));
        }
        if (peak > 0.0001f) {
            const float gain = 0.985f / peak;
            for (size_t i = 0; i < totalFrames; ++i) {
                left[i] *= gain;
                right[i] *= gain;
            }
        }
    }

    return writeStereoWavFile(utf8Path, left, right, sr, format);
}

} // namespace openroom::desktop
