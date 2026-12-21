#include "openroom_dsp.h"
#include "SampleBuffer.hpp"
#include "FactoryPack.hpp"
#include "WavWriter.hpp"
#include "MiniJson.hpp"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <string>
#include <vector>

namespace {

int gPassed = 0;
int gFailed = 0;

void expect(bool cond, const std::string& msg, int line) {
    if (cond) {
        ++gPassed;
    } else {
        ++gFailed;
        std::cerr << "FAIL [main.cpp:" << line << "] " << msg << "\n";
    }
}

#define EXPECT(cond, msg) expect((cond), (msg), __LINE__)

template <typename Fn>
void runTest(const std::string& name, Fn&& fn) {
    const int before = gFailed;
    fn();
    std::cout << (gFailed == before ? "  PASS: " : "  FAIL: ") << name << "\n";
}

float maxAbs(const std::vector<float>& v, size_t start = 0) {
    float m = 0.0f;
    for (size_t i = start; i < v.size(); ++i) m = std::max(m, std::fabs(v[i]));
    return m;
}

bool allFinite(const std::vector<float>& v) {
    for (float x : v) if (!std::isfinite(x)) return false;
    return true;
}

std::string makeTempWav(const std::string& name, double freq = 220.0, double durSec = 0.25, double sr = 48000.0, openroom::desktop::ExportFormat fmt = openroom::desktop::ExportFormat::Wav16) {
    const size_t frames = static_cast<size_t>(sr * durSec);
    std::vector<float> l(frames), r(frames);
    for (size_t i = 0; i < frames; ++i) {
        const float s = static_cast<float>(std::sin(6.28318530717958647692 * freq * static_cast<double>(i) / sr) * 0.8);
        l[i] = s;
        r[i] = s;
    }
    const auto p = std::filesystem::temp_directory_path() / name;
    const std::string pathStr = openroom::desktop::pathToUtf8(p);
    openroom::desktop::writeStereoWavFile(pathStr, l, r, sr, fmt);
    return pathStr;
}

// Writes a minimal big-endian 16-bit stereo AIFF file for testing portable AIFF decoder
std::string makeTempAiff(const std::string& name, double freq = 330.0, double durSec = 0.1) {
    const uint32_t sr = 48000;
    const uint32_t frames = static_cast<uint32_t>(sr * durSec);
    const uint32_t soundBytes = frames * 4;
    const uint32_t ssndSize = 8 + soundBytes;
    const uint32_t commSize = 18;
    const uint32_t formSize = 4 + (8 + commSize) + (8 + ssndSize);

    std::vector<uint8_t> out;
    auto push4 = [&](const char* s) { out.insert(out.end(), s, s + 4); };
    auto pushBE16 = [&](uint16_t v) { out.push_back(static_cast<uint8_t>(v >> 8)); out.push_back(static_cast<uint8_t>(v & 0xFF)); };
    auto pushBE32 = [&](uint32_t v) {
        out.push_back(static_cast<uint8_t>((v >> 24) & 0xFF));
        out.push_back(static_cast<uint8_t>((v >> 16) & 0xFF));
        out.push_back(static_cast<uint8_t>((v >> 8) & 0xFF));
        out.push_back(static_cast<uint8_t>(v & 0xFF));
    };

    push4("FORM"); pushBE32(formSize); push4("AIFF");
    push4("COMM"); pushBE32(commSize);
    pushBE16(2);      // stereo
    pushBE32(frames);
    pushBE16(16);     // 16-bit
    // 48000.0 in 80-bit IEEE 754 extended: exp = 16383 + 15 = 0x400E, mantissa = 0xBB80000000000000
    const uint8_t sr80[10] = {0x40, 0x0E, 0xBB, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00};
    out.insert(out.end(), sr80, sr80 + 10);

    push4("SSND"); pushBE32(ssndSize);
    pushBE32(0); pushBE32(0);
    for (uint32_t i = 0; i < frames; ++i) {
        const auto s = static_cast<int16_t>(std::sin(6.28318530717958647692 * freq * i / sr) * 26000.0);
        pushBE16(static_cast<uint16_t>(s));
        pushBE16(static_cast<uint16_t>(s));
    }

    const auto p = std::filesystem::temp_directory_path() / name;
    std::ofstream f(p, std::ios::binary | std::ios::trunc);
    f.write(reinterpret_cast<const char*>(out.data()), static_cast<std::streamsize>(out.size()));
    return openroom::desktop::pathToUtf8(p);
}

} // namespace

int main() {
    std::cout << "=== Open Room Cross-Platform C++20 Test Suite ===\n";

    runTest("Portable WAV (16/24/32f + 44.1->48k resample) & AIFF decoder", [] {
        const auto wav16 = makeTempWav("or_cpp_test_16.wav", 220.0, 0.15, 48000.0, openroom::desktop::ExportFormat::Wav16);
        const auto wav24 = makeTempWav("or_cpp_test_24.wav", 330.0, 0.15, 44100.0, openroom::desktop::ExportFormat::Wav24);
        const auto wav32f = makeTempWav("or_cpp_test_32f.wav", 440.0, 0.15, 48000.0, openroom::desktop::ExportFormat::Wav32Float);
        const auto aiff16 = makeTempAiff("or_cpp_test.aiff", 261.63, 0.12);

        auto b16 = openroom::decodeAudioFilePortable(wav16.c_str(), 48000.0);
        auto b24 = openroom::decodeAudioFilePortable(wav24.c_str(), 48000.0);
        auto b32 = openroom::decodeAudioFilePortable(wav32f.c_str(), 48000.0);
        auto baiff = openroom::decodeAudioFilePortable(aiff16.c_str(), 48000.0);

        EXPECT(b16 && b16->frameCount == 7200 && b16->maxAbsPeak() > 0.7f, "WAV 16-bit must decode accurately");
        EXPECT(b24 && b24->frameCount > 7000 && b24->frameCount < 7400 && b24->maxAbsPeak() > 0.7f, "WAV 24-bit 44.1kHz must resample cleanly to 48kHz");
        EXPECT(b32 && b32->frameCount == 7200 && b32->maxAbsPeak() > 0.7f, "WAV 32-bit float must decode accurately");
        EXPECT(baiff && baiff->frameCount == 5760 && baiff->maxAbsPeak() > 0.7f, "AIFF 16-bit big-endian must decode accurately");

        std::error_code ec;
        std::filesystem::remove(wav16, ec);
        std::filesystem::remove(wav24, ec);
        std::filesystem::remove(wav32f, ec);
        std::filesystem::remove(aiff16, ec);
    });

    runTest("Portable FactoryPack generates 8 decodable studio WAV samples", [] {
        const auto tmpRoot = std::filesystem::temp_directory_path() / "or_cpp_factory_test";
        std::error_code ec;
        std::filesystem::remove_all(tmpRoot, ec);
        const auto paths = openroom::desktop::ensureFactoryPack(tmpRoot);
        const std::string files[] = {
            paths.kick, paths.deepKick, paths.clap, paths.snare,
            paths.closedHat, paths.openHat, paths.sub808, paths.rimPerc
        };
        for (const auto& f : files) {
            auto buf = openroom::decodeAudioFilePortable(f.c_str(), 48000.0);
            EXPECT(buf && buf->frameCount > 1000 && buf->maxAbsPeak() > 0.1f, "Factory sample must decode: " + f);
        }
        std::filesystem::remove_all(tmpRoot, ec);
    });

    runTest("MiniJson parse & stringify round-trip", [] {
        const std::string raw = R"({"bpm":130.5,"playing":true,"name":"Open \"Room\"","arr":[1,2.5,false,null]})";
        openroom::json::Value v;
        EXPECT(openroom::json::parse(raw, v), "MiniJson must parse valid JSON");
        EXPECT(std::fabs(v.getNumber("bpm") - 130.5) < 1e-6, "bpm number match");
        EXPECT(v.getBool("playing") == true, "playing bool match");
        EXPECT(v.getString("name") == "Open \"Room\"", "escaped string match");
        EXPECT(v.get("arr") && v.get("arr")->asArray().size() == 4, "array length match");
        openroom::json::Value v2;
        EXPECT(openroom::json::parse(openroom::json::stringify(v), v2), "re-serialized JSON must parse cleanly");
        EXPECT(v2.getString("name") == "Open \"Room\"", "round-trip string match");
    });

    runTest("Metronome & Transport clock accuracy", [] {
        OREngine* eng = or_engine_create(48000.0, 256);
        EXPECT(eng != nullptr, "Engine created");
        EXPECT(or_engine_backend_name(eng) != nullptr, "Backend name non-null");

        or_engine_set_bpm(eng, 120.0);
        or_engine_set_time_signature(eng, 4, 4);
        or_engine_set_metronome_enabled(eng, true);
        or_engine_set_metronome_sound(eng, OR_METRO_WOODBLOCK);
        or_engine_set_playing(eng, true);

        std::vector<float> l(512), r(512);
        or_engine_render_offline(eng, l.data(), r.data(), 512);
        const float b1 = maxAbs(l);
        EXPECT(b1 > 0.1f && allFinite(l), "Downbeat audible & finite");

        std::vector<float> dl(23488), dr(23488);
        or_engine_render_offline(eng, dl.data(), dr.data(), 23488);
        or_engine_render_offline(eng, l.data(), r.data(), 512);
        EXPECT(maxAbs(l) > 0.05f && b1 > maxAbs(l), "Beat 2 triggers and downbeat is accented");
        const auto t = or_engine_get_telemetry(eng);
        EXPECT(t.bar == 1 && t.beat == 2, "Expected Bar 1 Beat 2");

        or_engine_stop_and_rewind(eng);
        or_engine_render_offline(eng, l.data(), r.data(), 256);
        const auto tReset = or_engine_get_telemetry(eng);
        EXPECT(!tReset.is_playing && tReset.sample_position == 0 && tReset.bar == 1 && tReset.beat == 1, "Rewind resets cleanly");
        or_engine_destroy(eng);
    });

    runTest("Sampler, Cut Groups, Swing & Audition via portable decoder", [] {
        const auto wav = makeTempWav("or_cpp_sampler.wav", 110.0, 0.35);
        OREngine* eng = or_engine_create(48000.0, 256);
        or_engine_set_metronome_enabled(eng, false);
        or_engine_set_channel_count(eng, 1);
        or_engine_set_channel_config(eng, 0, OR_CHAN_SAMPLER, false, false, 0.9f, 0.0f, 1, 16, 1, 1, 1.0f);
        EXPECT(or_engine_load_channel_sample(eng, 0, wav.c_str()), "Sampler loads WAV");

        float peaks[64]{};
        EXPECT(or_engine_get_channel_waveform(eng, 0, peaks, 64) == 64 && peaks[4] > 0.5f, "Waveform peaks computed");

        std::vector<float> l(1024), r(1024);
        or_engine_channel_note_on(eng, 0, 60, 0.9f);
        or_engine_render_offline(eng, l.data(), r.data(), 512);
        EXPECT(or_engine_get_telemetry(eng).active_voices == 1 && maxAbs(l) > 0.1f, "First voice plays");
        or_engine_channel_note_on(eng, 0, 63, 0.9f);
        or_engine_render_offline(eng, l.data(), r.data(), 512);
        EXPECT(or_engine_get_telemetry(eng).active_voices == 1, "Cut group chokes prior voice");

        EXPECT(or_engine_audition_file(eng, wav.c_str(), peaks, 64), "Audition loads WAV");
        or_engine_render_offline(eng, l.data(), r.data(), 1024);
        EXPECT(or_engine_get_telemetry(eng).audition_playing, "Audition active");
        or_engine_audition_stop(eng);
        or_engine_render_offline(eng, l.data(), r.data(), 256);
        EXPECT(!or_engine_get_telemetry(eng).audition_playing, "Audition stopped");

        or_engine_destroy(eng);
        std::error_code ec;
        std::filesystem::remove(wav, ec);
    });

    runTest("Piano Roll Slide Note glide (C4->C5) & Playlist SONG Automation", [] {
        OREngine* eng = or_engine_create(48000.0, 256);
        or_engine_set_bpm(eng, 120.0);
        or_engine_set_metronome_enabled(eng, false);
        or_engine_set_channel_count(eng, 1);
        or_engine_set_channel_config(eng, 0, OR_CHAN_THREE_OSC, false, false, 0.85f, 0.0f, 1, 16, 0, 0, 1.0f);

        ORPianoNote base{1, 0.0, 2.0, 60, 0.9f, 0.0f, 0.5f, 1.0f, 0.5f, 0.0f, 0, false, false, false};
        ORPianoNote slide{2, 0.5, 1.0, 72, 0.95f, 0.5f, 1.0f, 1.0f, 0.5f, 0.0f, 0, true, false, false};
        or_engine_clear_piano_notes(eng, 0);
        or_engine_add_piano_note(eng, 0, base);
        or_engine_add_piano_note(eng, 0, slide);
        or_engine_set_playing(eng, true);

        std::vector<float> l(18000), r(18000);
        or_engine_render_offline(eng, l.data(), r.data(), 6000);
        EXPECT(std::fabs(or_engine_get_channel_active_pitch(eng, 0) - 60.0) < 0.1, "Start pitch 60");
        or_engine_render_offline(eng, l.data(), r.data(), 18000);
        EXPECT(std::fabs(or_engine_get_channel_active_pitch(eng, 0) - 66.0) < 0.4, "Mid-slide pitch ~66");
        or_engine_render_offline(eng, l.data(), r.data(), 14400);
        EXPECT(std::fabs(or_engine_get_channel_active_pitch(eng, 0) - 72.0) < 0.2, "End pitch 72");
        or_engine_destroy(eng);
    });

    runTest("Mixer 126-track Sidechain Comp, Reverb, Open Synth, Gross Beat, Edison & Offline WAV Export", [] {
        OREngine* eng = or_engine_create(48000.0, 256);
        or_engine_set_bpm(eng, 130.0);
        or_engine_set_metronome_enabled(eng, false);
        or_engine_set_channel_count(eng, 2);
        or_engine_set_channel_config(eng, 0, OR_CHAN_THREE_OSC, false, false, 1.0f, 0.0f, 1, 16, 0, 0, 1.0f);
        or_engine_set_channel_config(eng, 1, OR_CHAN_OPEN_SYNTH, false, false, 0.9f, 0.0f, 2, 16, 0, 0, 1.0f);

        OROpenSynthParams os{2, 4, 0.45f, 0.65f, 0.55f, 12, 0.35f, 5, 0.4f, 0.4f, 0, 0.72f, 0.25f, 0.2f, 3.0f, 0.15f, 0.2f, 0.35f, 0.005f, 0.2f, 0.75f, 0.05f};
        or_engine_set_open_synth_params(eng, 1, os);

        ORMixerTrackParams ins1{1.0f, 0, 0, false, false, false, false, false, 0, 0, 0, 0};
        or_engine_set_mixer_track(eng, 1, ins1);
        or_engine_set_mixer_send(eng, 1, 0, 2, 1.0f, true);

        ORFXParams comp{};
        comp.type = OR_FX_COMP_LIMITER; comp.wet_dry = 1.0f; comp.comp_mode = 1;
        comp.comp_threshold_db = -24.0f; comp.comp_ratio = 8.0f; comp.comp_attack_ms = 2.0f; comp.comp_release_ms = 80.0f;
        comp.comp_use_sidechain = true;
        or_engine_set_mixer_fx_slot(eng, 2, 0, comp);

        ORFXParams rev{};
        rev.type = OR_FX_REVERB; rev.wet_dry = 0.6f; rev.rev_room_size = 0.85f; rev.rev_dampening = 0.25f; rev.rev_width = 1.0f; rev.rev_high_cut = 0.85f;
        or_engine_set_mixer_fx_slot(eng, 2, 1, rev);

        ORFXParams gb{};
        gb.type = OR_FX_GROSS_BEAT; gb.wet_dry = 1.0f; gb.gb_time_preset = 1; gb.gb_volume_preset = 2; gb.gb_time_mix = 0.8f; gb.gb_vol_mix = 0.8f;
        or_engine_set_mixer_fx_slot(eng, 0, 0, gb);

        or_engine_edison_set_recording(eng, true);
        or_engine_set_playing(eng, true);
        or_engine_channel_note_on(eng, 0, 60, 1.0f);
        or_engine_channel_note_on(eng, 1, 48, 0.9f);

        std::vector<float> l(4096), r(4096);
        or_engine_render_offline(eng, l.data(), r.data(), 4096);
        EXPECT(allFinite(l) && allFinite(r) && maxAbs(l) > 0.05f, "Master mix audible & finite");
        EXPECT(or_engine_get_fx_gain_reduction_db(eng, 2, 0) < -2.0f, "Sidechain compressor GR < -2 dB");

        float edL[8192]{}, edR[8192]{};
        EXPECT(or_engine_edison_drain(eng, edL, edR, 8192) == 4096, "Edison captured 4096 frames");
        or_engine_edison_set_recording(eng, false);

        // Offline WAV Export round-trip
        ORStepParams st{true, 60, 0.9f, 0.0f, 1.0f, 1.0f, 0.0f, 0.0f};
        or_engine_set_step(eng, 1, 0, st);
        or_engine_set_step(eng, 1, 4, st);
        const auto expPath = openroom::desktop::pathToUtf8(std::filesystem::temp_directory_path() / "or_cpp_export.wav");
        EXPECT(openroom::desktop::renderOfflineToWav(eng, expPath, 48000.0, 130.0, 4.0, 0.2, true, openroom::desktop::ExportFormat::Wav24), "Offline 24-bit WAV export succeeds");
        auto decoded = openroom::decodeAudioFilePortable(expPath.c_str(), 48000.0);
        EXPECT(decoded && decoded->frameCount > 40000 && decoded->maxAbsPeak() > 0.5f, "Exported WAV decodes back with normalized audio");

        std::error_code ec;
        std::filesystem::remove(expPath, ec);
        or_engine_destroy(eng);
    });

    runTest("RT Stress Profile (200x256 blocks, 24 voices + multi-FX < 5.33 ms budget)", [] {
        OREngine* eng = or_engine_create(48000.0, 256);
        or_engine_set_bpm(eng, 130.0);
        or_engine_set_channel_count(eng, 4);
        for (int ch = 0; ch < 4; ++ch) {
            or_engine_set_channel_config(eng, ch, (ch % 2 == 0) ? OR_CHAN_THREE_OSC : OR_CHAN_OPEN_SYNTH, false, false, 0.65f, 0.0f, ch + 1, 16, 0, 0, 1.0f);
        }
        ORFXParams rev{}; rev.type = OR_FX_REVERB; rev.wet_dry = 0.4f; rev.rev_room_size = 0.8f; rev.rev_width = 1.0f;
        ORFXParams dly{}; dly.type = OR_FX_DELAY; dly.wet_dry = 0.35f; dly.dly_beats = 0.5f; dly.dly_feedback = 0.45f; dly.dly_ping_pong = true;
        ORFXParams mod{}; mod.type = OR_FX_MODULATION; mod.wet_dry = 0.5f; mod.mod_rate_hz = 1.5f; mod.mod_depth = 0.6f;
        or_engine_set_mixer_fx_slot(eng, 1, 0, rev);
        or_engine_set_mixer_fx_slot(eng, 2, 0, dly);
        or_engine_set_mixer_fx_slot(eng, 3, 0, mod);

        const uint8_t notes[6] = {48, 55, 60, 64, 67, 72};
        for (int ch = 0; ch < 4; ++ch) for (uint8_t n : notes) or_engine_channel_note_on(eng, ch, n, 0.8f);

        std::vector<float> l(256), r(256);
        const auto t0 = std::chrono::steady_clock::now();
        bool finite = true;
        float peak = 0.0f;
        for (int i = 0; i < 200; ++i) {
            or_engine_render_offline(eng, l.data(), r.data(), 256);
            if (!allFinite(l)) finite = false;
            peak = std::max(peak, maxAbs(l));
        }
        const double elapsedMs = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
        const double avgBlockMs = elapsedMs / 200.0;
        std::printf("    [C++20 Stress] 24 voices + multi-FX: avg %.3f ms / 256-frame block (%.1fx realtime)\n", avgBlockMs, 5.3333 / std::max(0.001, avgBlockMs));
        EXPECT(finite && peak > 0.05f && avgBlockMs < 5.33, "Stress render stays finite and under 5.33 ms RT budget");
        or_engine_destroy(eng);
    });

    std::cout << "Result: " << gPassed << " assertions passed, " << gFailed << " failed.\n";
    return gFailed == 0 ? 0 : 1;
}
