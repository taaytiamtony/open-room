#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <string>
#include <utility>
#include <vector>

namespace openroom::desktop {

struct FactoryStarterPaths {
    std::string rootDir;
    std::string kick;
    std::string deepKick;
    std::string clap;
    std::string snare;
    std::string closedHat;
    std::string openHat;
    std::string sub808;
    std::string rimPerc;
};

inline std::filesystem::path appDataRootDir() {
#if defined(_WIN32)
    if (const char* appData = std::getenv("APPDATA"); appData && appData[0] != '\0') {
        return std::filesystem::path(appData) / "Open Room";
    }
    return std::filesystem::temp_directory_path() / "Open Room";
#elif defined(__APPLE__)
    if (const char* home = std::getenv("HOME"); home && home[0] != '\0') {
        return std::filesystem::path(home) / "Library" / "Application Support" / "Open Room";
    }
    return std::filesystem::temp_directory_path() / "Open Room";
#else
    if (const char* xdg = std::getenv("XDG_DATA_HOME"); xdg && xdg[0] != '\0') {
        return std::filesystem::path(xdg) / "open-room";
    }
    if (const char* home = std::getenv("HOME"); home && home[0] != '\0') {
        return std::filesystem::path(home) / ".local" / "share" / "open-room";
    }
    return std::filesystem::temp_directory_path() / "open-room";
#endif
}

inline std::string pathToUtf8(const std::filesystem::path& p) {
    const auto u8 = p.u8string();
    return std::string(reinterpret_cast<const char*>(u8.data()), u8.size());
}

inline std::filesystem::path utf8ToPath(const std::string& s) {
    return std::filesystem::path(std::u8string(reinterpret_cast<const char8_t*>(s.data()), s.size()));
}

namespace factory_detail {

constexpr double kSR = 48000.0;
constexpr double kTwoPi = 6.28318530717958647692;

inline void writeLE16(std::vector<uint8_t>& out, uint16_t v) {
    out.push_back(static_cast<uint8_t>(v & 0xFF));
    out.push_back(static_cast<uint8_t>((v >> 8) & 0xFF));
}

inline void writeLE32(std::vector<uint8_t>& out, uint32_t v) {
    out.push_back(static_cast<uint8_t>(v & 0xFF));
    out.push_back(static_cast<uint8_t>((v >> 8) & 0xFF));
    out.push_back(static_cast<uint8_t>((v >> 16) & 0xFF));
    out.push_back(static_cast<uint8_t>((v >> 24) & 0xFF));
}

inline bool writeStereoWav16(const std::filesystem::path& path, const std::vector<float>& left, const std::vector<float>& right) {
    const uint32_t numFrames = static_cast<uint32_t>(std::min(left.size(), right.size()));
    const uint32_t sr = static_cast<uint32_t>(kSR);
    const uint16_t channels = 2;
    const uint16_t bps = 16;
    const uint16_t blockAlign = channels * (bps / 8);
    const uint32_t byteRate = sr * blockAlign;
    const uint32_t dataSize = numFrames * blockAlign;
    const uint32_t riffSize = 36 + dataSize;

    std::vector<uint8_t> bytes;
    bytes.reserve(44 + dataSize);
    auto appendStr = [&](const char* s) {
        bytes.insert(bytes.end(), reinterpret_cast<const uint8_t*>(s), reinterpret_cast<const uint8_t*>(s) + 4);
    };
    appendStr("RIFF"); writeLE32(bytes, riffSize);
    appendStr("WAVE");
    appendStr("fmt "); writeLE32(bytes, 16);
    writeLE16(bytes, 1); writeLE16(bytes, channels); writeLE32(bytes, sr);
    writeLE32(bytes, byteRate); writeLE16(bytes, blockAlign); writeLE16(bytes, bps);
    appendStr("data"); writeLE32(bytes, dataSize);

    for (uint32_t i = 0; i < numFrames; ++i) {
        const auto sL = static_cast<int16_t>(std::clamp(left[i], -1.0f, 1.0f) * 32767.0f);
        const auto sR = static_cast<int16_t>(std::clamp(right[i], -1.0f, 1.0f) * 32767.0f);
        writeLE16(bytes, static_cast<uint16_t>(sL));
        writeLE16(bytes, static_cast<uint16_t>(sR));
    }

    std::ofstream f(path, std::ios::binary | std::ios::trunc);
    if (!f.is_open()) return false;
    f.write(reinterpret_cast<const char*>(bytes.data()), static_cast<std::streamsize>(bytes.size()));
    return f.good();
}

inline std::pair<std::vector<float>, std::vector<float>> synthKick(double duration, double startFreq, double endFreq, double punch) {
    const size_t count = static_cast<size_t>(duration * kSR);
    std::vector<float> l(count, 0.0f), r(count, 0.0f);
    double phase = 0.0;
    uint32_t seed = 0x1948A3F1u;
    for (size_t i = 0; i < count; ++i) {
        const double t = static_cast<double>(i) / kSR;
        const double freq = endFreq + (startFreq - endFreq) * std::exp(-t * 34.0);
        phase += kTwoPi * freq / kSR;
        const double body = std::sin(phase);
        const double ampEnv = std::min(1.0, t / 0.0015) * std::exp(-t * 8.2);
        seed = seed * 1664525u + 1013904223u;
        const double n = static_cast<double>(static_cast<int32_t>(seed)) / 2147483648.0;
        const double click = (std::sin(kTwoPi * 2400.0 * t) * 0.4 + n * 0.35) * std::exp(-t * 140.0) * punch;
        const float out = static_cast<float>(std::tanh((body * ampEnv * 1.45 + click) * 1.25) * 0.92);
        l[i] = out; r[i] = out;
    }
    return {std::move(l), std::move(r)};
}

inline std::pair<std::vector<float>, std::vector<float>> synthClap(double duration) {
    const size_t count = static_cast<size_t>(duration * kSR);
    std::vector<float> l(count, 0.0f), r(count, 0.0f);
    uint32_t seedL = 0x71A29311u, seedR = 0x391F02C7u;
    double hpL = 0.0, lpL = 0.0, hpR = 0.0, lpR = 0.0;
    const double taps[4] = {0.0, 0.011, 0.022, 0.034};
    for (size_t i = 0; i < count; ++i) {
        const double t = static_cast<double>(i) / kSR;
        double env = 0.0;
        for (int idx = 0; idx < 4; ++idx) {
            if (t >= taps[idx]) {
                const double dt = t - taps[idx];
                const double decay = (idx == 3) ? 14.5 : 85.0;
                const double weight = (idx == 3) ? 1.0 : 0.72;
                env += weight * std::exp(-dt * decay);
            }
        }
        seedL = seedL * 1664525u + 1013904223u;
        seedR = seedR * 1664525u + 1013904223u;
        const double nL = static_cast<double>(static_cast<int32_t>(seedL)) / 2147483648.0;
        const double nR = static_cast<double>(static_cast<int32_t>(seedR)) / 2147483648.0;
        lpL += 0.28 * (nL - lpL); hpL += 0.06 * (lpL - hpL);
        lpR += 0.28 * (nR - lpR); hpR += 0.06 * (lpR - hpR);
        l[i] = static_cast<float>(std::tanh((lpL - hpL) * 2.2 * env * 1.6) * 0.85);
        r[i] = static_cast<float>(std::tanh((lpR - hpR) * 2.2 * env * 1.6) * 0.85);
    }
    return {std::move(l), std::move(r)};
}

inline std::pair<std::vector<float>, std::vector<float>> synthSnare(double duration) {
    const size_t count = static_cast<size_t>(duration * kSR);
    std::vector<float> l(count, 0.0f), r(count, 0.0f);
    double phase = 0.0, prevN = 0.0;
    uint32_t seed = 0x55A19F03u;
    for (size_t i = 0; i < count; ++i) {
        const double t = static_cast<double>(i) / kSR;
        const double freq = 185.0 + 115.0 * std::exp(-t * 45.0);
        phase += kTwoPi * freq / kSR;
        const double body = std::sin(phase) * std::exp(-t * 18.0) * 0.65;
        seed = seed * 1664525u + 1013904223u;
        const double n = static_cast<double>(static_cast<int32_t>(seed)) / 2147483648.0;
        const double hp = n - prevN * 0.72;
        prevN = n;
        const double wires = hp * std::exp(-t * 16.0) * 0.85;
        const float out = static_cast<float>(std::tanh((body + wires) * 1.35) * 0.88);
        l[i] = out; r[i] = out;
    }
    return {std::move(l), std::move(r)};
}

inline std::pair<std::vector<float>, std::vector<float>> synthHiHat(double duration, double decay) {
    const size_t count = static_cast<size_t>(duration * kSR);
    std::vector<float> l(count, 0.0f), r(count, 0.0f);
    uint32_t seedL = 0xA419B2C3u, seedR = 0xF109C7D1u;
    double prevL = 0.0, prevR = 0.0;
    const double ratios[6] = {1.0, 1.342, 1.617, 1.926, 2.502, 2.663};
    for (size_t i = 0; i < count; ++i) {
        const double t = static_cast<double>(i) / kSR;
        double metal = 0.0;
        for (double ratio : ratios) {
            metal += std::sin(kTwoPi * 3100.0 * ratio * t) > 0.0 ? 1.0 : -1.0;
        }
        metal /= 6.0;
        seedL = seedL * 1664525u + 1013904223u;
        seedR = seedR * 1664525u + 1013904223u;
        const double nL = static_cast<double>(static_cast<int32_t>(seedL)) / 2147483648.0;
        const double nR = static_cast<double>(static_cast<int32_t>(seedR)) / 2147483648.0;
        const double rawL = 0.45 * metal + 0.55 * nL;
        const double rawR = 0.45 * metal + 0.55 * nR;
        const double hpL = rawL - prevL * 0.86;
        const double hpR = rawR - prevR * 0.86;
        prevL = rawL; prevR = rawR;
        const double env = std::min(1.0, t / 0.0008) * std::exp(-t * decay);
        l[i] = static_cast<float>(std::tanh(hpL * env * 1.4) * 0.72);
        r[i] = static_cast<float>(std::tanh(hpR * env * 1.4) * 0.72);
    }
    return {std::move(l), std::move(r)};
}

inline std::pair<std::vector<float>, std::vector<float>> synth808(double duration, double rootHz) {
    const size_t count = static_cast<size_t>(duration * kSR);
    std::vector<float> l(count, 0.0f), r(count, 0.0f);
    double phase = 0.0;
    for (size_t i = 0; i < count; ++i) {
        const double t = static_cast<double>(i) / kSR;
        const double pitchEnv = rootHz * (1.0 + 1.8 * std::exp(-t * 42.0));
        phase += kTwoPi * pitchEnv / kSR;
        const double fundamental = std::sin(phase);
        const double harmonic2 = std::sin(phase * 2.0) * 0.20;
        const double ampEnv = std::min(1.0, t / 0.004) * std::exp(-t * 2.4);
        const float out = static_cast<float>(std::tanh((fundamental + harmonic2) * 1.55) * ampEnv * 0.90);
        l[i] = out; r[i] = out;
    }
    return {std::move(l), std::move(r)};
}

inline std::pair<std::vector<float>, std::vector<float>> synthRim(double duration) {
    const size_t count = static_cast<size_t>(duration * kSR);
    std::vector<float> l(count, 0.0f), r(count, 0.0f);
    for (size_t i = 0; i < count; ++i) {
        const double t = static_cast<double>(i) / kSR;
        const double f1 = 1520.0 * (1.0 + 0.25 * std::exp(-t * 50.0));
        const double s = (0.65 * std::sin(kTwoPi * f1 * t) + 0.35 * std::sin(kTwoPi * 460.0 * t)) * std::exp(-t * 36.0);
        const float out = static_cast<float>(std::tanh(s * 1.5) * 0.80);
        l[i] = out; r[i] = out;
    }
    return {std::move(l), std::move(r)};
}

} // namespace factory_detail

inline FactoryStarterPaths ensureFactoryPack(const std::filesystem::path& overrideRoot = {}) {
    namespace fs = std::filesystem;
    const fs::path root = overrideRoot.empty() ? (appDataRootDir() / "FactoryPacks") : overrideRoot;
    const fs::path kicksDir = root / "Drums" / "Kicks";
    const fs::path clapsDir = root / "Drums" / "Claps & Snares";
    const fs::path hatsDir = root / "Drums" / "Hi-Hats";
    const fs::path bassDir = root / "808 & Sub Bass";
    const fs::path percDir = root / "Percussion";

    std::error_code ec;
    fs::create_directories(kicksDir, ec);
    fs::create_directories(clapsDir, ec);
    fs::create_directories(hatsDir, ec);
    fs::create_directories(bassDir, ec);
    fs::create_directories(percDir, ec);

    auto ensureFile = [&](const fs::path& p, auto genFn) {
        if (!fs::exists(p, ec)) {
            auto [l, r] = genFn();
            factory_detail::writeStereoWav16(p, l, r);
        }
        return pathToUtf8(p);
    };

    FactoryStarterPaths out;
    out.rootDir = pathToUtf8(root);
    out.kick = ensureFile(kicksDir / "OR_Punch_Kick.wav", [] { return factory_detail::synthKick(0.38, 175.0, 46.0, 0.85); });
    out.deepKick = ensureFile(kicksDir / "OR_Deep_Kick.wav", [] { return factory_detail::synthKick(0.46, 135.0, 38.0, 0.55); });
    out.clap = ensureFile(clapsDir / "OR_Glass_Clap.wav", [] { return factory_detail::synthClap(0.30); });
    out.snare = ensureFile(clapsDir / "OR_Crisp_Snare.wav", [] { return factory_detail::synthSnare(0.26); });
    out.closedHat = ensureFile(hatsDir / "OR_Closed_Hat.wav", [] { return factory_detail::synthHiHat(0.085, 44.0); });
    out.openHat = ensureFile(hatsDir / "OR_Open_Hat.wav", [] { return factory_detail::synthHiHat(0.48, 7.5); });
    out.sub808 = ensureFile(bassDir / "OR_Sub_808_C.wav", [] { return factory_detail::synth808(1.15, 65.4064); });
    out.rimPerc = ensureFile(percDir / "OR_Rim_Perc.wav", [] { return factory_detail::synthRim(0.14); });
    return out;
}

} // namespace openroom::desktop
