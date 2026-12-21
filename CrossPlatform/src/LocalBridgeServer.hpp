#pragma once

#include "openroom_dsp.h"
#include "MiniJson.hpp"
#include "FactoryPack.hpp"
#include "WavWriter.hpp"
#include "MidiInput.hpp"
#include "PluginScanner.hpp"

#include <algorithm>
#include <atomic>
#include <cctype>
#include <cmath>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <mutex>
#include <random>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

#if defined(_WIN32)
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <winsock2.h>
#include <ws2tcpip.h>
#else
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>
#endif

namespace openroom::desktop {

class LocalBridgeServer {
public:
    LocalBridgeServer(
        OREngine* engine,
        std::filesystem::path uiDir,
        FactoryStarterPaths factoryPaths,
        MidiInputManager& midi,
        std::vector<DiscoveredPlugin> plugins
    )
        : engine_(engine),
          uiDir_(std::move(uiDir)),
          factoryPaths_(std::move(factoryPaths)),
          midi_(midi),
          plugins_(std::move(plugins)),
          sessionToken_(generateToken()) {}

    ~LocalBridgeServer() { stop(); }

    bool start(uint16_t preferredPort = 0) {
#if defined(_WIN32)
        WSADATA wsa{};
        if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) return false;
        wsaStarted_ = true;
#endif
        listenSock_ = ::socket(AF_INET, SOCK_STREAM, 0);
        if (listenSock_ == kInvalidSocket) return false;

        int reuse = 1;
        ::setsockopt(listenSock_, SOL_SOCKET, SO_REUSEADDR, reinterpret_cast<const char*>(&reuse), sizeof(reuse));

        sockaddr_in addr{};
        addr.sin_family = AF_INET;
        addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK); // Strictly 127.0.0.1!
        addr.sin_port = htons(preferredPort);

        if (::bind(listenSock_, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) != 0) {
            closeSocket(listenSock_);
            listenSock_ = kInvalidSocket;
            return false;
        }

        if (::listen(listenSock_, 32) != 0) {
            closeSocket(listenSock_);
            listenSock_ = kInvalidSocket;
            return false;
        }

        sockaddr_in bound{};
#if defined(_WIN32)
        int boundLen = sizeof(bound);
#else
        socklen_t boundLen = sizeof(bound);
#endif
        if (::getsockname(listenSock_, reinterpret_cast<sockaddr*>(&bound), &boundLen) == 0) {
            port_ = ntohs(bound.sin_port);
        }

        running_.store(true, std::memory_order_release);
        acceptThread_ = std::thread([this]() { acceptLoop(); });
        return true;
    }

    void stop() {
        running_.store(false, std::memory_order_release);
        if (listenSock_ != kInvalidSocket) {
            closeSocket(listenSock_);
            listenSock_ = kInvalidSocket;
        }
        if (acceptThread_.joinable()) {
            acceptThread_.join();
        }
#if defined(_WIN32)
        if (wsaStarted_) {
            WSACleanup();
            wsaStarted_ = false;
        }
#endif
    }

    uint16_t port() const noexcept { return port_; }
    const std::string& token() const noexcept { return sessionToken_; }
    std::string baseUrl() const { return "http://127.0.0.1:" + std::to_string(port_); }

private:
#if defined(_WIN32)
    using SocketHandle = SOCKET;
    static constexpr SocketHandle kInvalidSocket = INVALID_SOCKET;
    static void closeSocket(SocketHandle s) { if (s != INVALID_SOCKET) ::closesocket(s); }
    bool wsaStarted_ = false;
#else
    using SocketHandle = int;
    static constexpr SocketHandle kInvalidSocket = -1;
    static void closeSocket(SocketHandle s) { if (s >= 0) ::close(s); }
#endif

    static std::string generateToken() {
        std::random_device rd;
        std::mt19937_64 gen(rd());
        std::uniform_int_distribution<uint64_t> dist;
        char buf[33];
        std::snprintf(buf, sizeof(buf), "%016llx%016llx",
                      static_cast<unsigned long long>(dist(gen)),
                      static_cast<unsigned long long>(dist(gen)));
        return std::string(buf, 32);
    }

    static std::string osName() {
#if defined(_WIN32)
        return "Windows";
#elif defined(__linux__)
        return "Linux";
#elif defined(__APPLE__)
        return "macOS";
#else
        return "Unknown";
#endif
    }

    struct HttpRequest {
        std::string method;
        std::string path;
        std::string query;
        std::map<std::string, std::string> headers;
        std::string body;
    };

    static std::string toLower(std::string s) {
        for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        return s;
    }

    static std::string trim(const std::string& s) {
        size_t b = 0;
        while (b < s.size() && (s[b] == ' ' || s[b] == '\t' || s[b] == '\r' || s[b] == '\n')) ++b;
        size_t e = s.size();
        while (e > b && (s[e - 1] == ' ' || s[e - 1] == '\t' || s[e - 1] == '\r' || s[e - 1] == '\n')) --e;
        return s.substr(b, e - b);
    }

    static bool readHttpRequest(SocketHandle sock, HttpRequest& req) {
        std::string raw;
        raw.reserve(4096);
        char buf[4096];
        size_t headerEnd = std::string::npos;
        size_t contentLength = 0;

        while (true) {
            const int n = static_cast<int>(::recv(sock, buf, sizeof(buf), 0));
            if (n <= 0) break;
            raw.append(buf, static_cast<size_t>(n));
            if (headerEnd == std::string::npos) {
                headerEnd = raw.find("\r\n\r\n");
                if (headerEnd != std::string::npos) {
                    const std::string hdrBlock = raw.substr(0, headerEnd);
                    std::istringstream iss(hdrBlock);
                    std::string line;
                    if (!std::getline(iss, line)) return false;
                    std::istringstream rl(line);
                    std::string target;
                    rl >> req.method >> target;
                    const auto qpos = target.find('?');
                    if (qpos != std::string::npos) {
                        req.path = target.substr(0, qpos);
                        req.query = target.substr(qpos + 1);
                    } else {
                        req.path = target;
                    }
                    while (std::getline(iss, line)) {
                        const auto colon = line.find(':');
                        if (colon != std::string::npos) {
                            const std::string k = toLower(trim(line.substr(0, colon)));
                            const std::string v = trim(line.substr(colon + 1));
                            req.headers[k] = v;
                            if (k == "content-length") {
                                contentLength = static_cast<size_t>(std::strtoull(v.c_str(), nullptr, 10));
                            }
                        }
                    }
                    if (contentLength > 32 * 1024 * 1024) return false;
                }
            }
            if (headerEnd != std::string::npos && raw.size() >= headerEnd + 4 + contentLength) {
                req.body = raw.substr(headerEnd + 4, contentLength);
                return true;
            }
            if (raw.size() > 64 * 1024 && headerEnd == std::string::npos) return false;
        }
        return false;
    }

    static void sendResponse(SocketHandle sock, int status, const std::string& statusText,
                             const std::string& contentType, const std::string& body) {
        std::ostringstream oss;
        oss << "HTTP/1.1 " << status << " " << statusText << "\r\n"
            << "Content-Type: " << contentType << "\r\n"
            << "Content-Length: " << body.size() << "\r\n"
            << "Cache-Control: no-store\r\n"
            << "Connection: close\r\n\r\n";
        const std::string hdr = oss.str();
        auto sendAll = [&](const char* data, size_t len) {
            size_t sent = 0;
            while (sent < len) {
                const int n = static_cast<int>(::send(sock, data + sent, static_cast<int>(len - sent), 0));
                if (n <= 0) break;
                sent += static_cast<size_t>(n);
            }
        };
        sendAll(hdr.data(), hdr.size());
        if (!body.empty()) sendAll(body.data(), body.size());
    }

    void acceptLoop() {
        while (running_.load(std::memory_order_acquire)) {
            sockaddr_in cli{};
#if defined(_WIN32)
            int cliLen = sizeof(cli);
#else
            socklen_t cliLen = sizeof(cli);
#endif
            SocketHandle client = ::accept(listenSock_, reinterpret_cast<sockaddr*>(&cli), &cliLen);
            if (client == kInvalidSocket) {
                if (!running_.load(std::memory_order_acquire)) break;
                continue;
            }
            handleClient(client);
            closeSocket(client);
        }
    }

    static std::string readFileText(const std::filesystem::path& p) {
        std::ifstream f(p, std::ios::binary);
        if (!f.is_open()) return {};
        std::ostringstream ss;
        ss << f.rdbuf();
        return ss.str();
    }

    void handleClient(SocketHandle sock) {
        HttpRequest req;
        if (!readHttpRequest(sock, req)) return;

        // Serve static UI assets
        if (req.method == "GET" && (req.path == "/" || req.path == "/index.html")) {
            std::string html = readFileText(uiDir_ / "index.html");
            if (html.empty()) {
                sendResponse(sock, 500, "Internal Server Error", "text/plain", "UI assets not found in " + pathToUtf8(uiDir_));
                return;
            }
            const std::string needle = "__OPENROOM_SESSION_TOKEN__";
            size_t pos = html.find(needle);
            while (pos != std::string::npos) {
                html.replace(pos, needle.size(), sessionToken_);
                pos = html.find(needle, pos + sessionToken_.size());
            }
            sendResponse(sock, 200, "OK", "text/html; charset=utf-8", html);
            return;
        }
        if (req.method == "GET" && req.path == "/styles.css") {
            sendResponse(sock, 200, "OK", "text/css; charset=utf-8", readFileText(uiDir_ / "styles.css"));
            return;
        }
        if (req.method == "GET" && req.path == "/app.js") {
            sendResponse(sock, 200, "OK", "application/javascript; charset=utf-8", readFileText(uiDir_ / "app.js"));
            return;
        }

        // All /api/* routes require session token authentication
        if (req.path.rfind("/api/", 0) == 0) {
            auto it = req.headers.find("x-openroom-token");
            if (it == req.headers.end() || it->second != sessionToken_) {
                sendResponse(sock, 401, "Unauthorized", "application/json", "{\"error\":\"invalid token\"}");
                return;
            }
            std::lock_guard<std::mutex> lock(apiMutex_);
            handleApi(sock, req);
            return;
        }

        sendResponse(sock, 404, "Not Found", "application/json", "{\"error\":\"not found\"}");
    }

    static json::Value okJson(json::Object extra = {}) {
        extra["ok"] = true;
        return json::Value(std::move(extra));
    }

    static json::Value errJson(const std::string& msg) {
        return json::Object{{"ok", false}, {"error", msg}};
    }

    static int parseQueryInt(const std::string& query, const std::string& key, int def = 0) {
        const std::string pat = key + "=";
        const auto pos = query.find(pat);
        if (pos == std::string::npos) return def;
        return std::atoi(query.c_str() + pos + pat.size());
    }

    void handleApi(SocketHandle sock, const HttpRequest& req) {
        auto reply = [&](const json::Value& v, int code = 200) {
            sendResponse(sock, code, code == 200 ? "OK" : "Bad Request", "application/json", json::stringify(v));
        };

        if (req.method == "GET" && req.path == "/api/state") {
            const ORTelemetry t = or_engine_get_telemetry(engine_);
            json::Array midiArr;
            for (const auto& d : midi_.connectedDevices()) midiArr.emplace_back(d);

            json::Array plugArr;
            for (const auto& p : plugins_) {
                plugArr.push_back(json::Object{
                    {"name", p.name}, {"format", p.format}, {"path", p.path}, {"status", p.status}
                });
            }

            json::Object factory{
                {"rootDir", factoryPaths_.rootDir},
                {"kick", factoryPaths_.kick},
                {"deepKick", factoryPaths_.deepKick},
                {"clap", factoryPaths_.clap},
                {"snare", factoryPaths_.snare},
                {"closedHat", factoryPaths_.closedHat},
                {"openHat", factoryPaths_.openHat},
                {"sub808", factoryPaths_.sub808},
                {"rimPerc", factoryPaths_.rimPerc}
            };

            reply(json::Object{
                {"ok", true},
                {"version", "1.0.0"},
                {"os", osName()},
                {"backend", std::string(or_engine_backend_name(engine_))},
                {"isRunning", t.is_running},
                {"sampleRate", t.sample_rate},
                {"bufferFrames", static_cast<int>(t.buffer_frames)},
                {"latencyMs", t.latency_ms},
                {"dataDir", pathToUtf8(appDataRootDir())},
                {"factory", std::move(factory)},
                {"midiDevices", std::move(midiArr)},
                {"midiLastEvent", midi_.lastEventSummary()},
                {"plugins", std::move(plugArr)}
            });
            return;
        }

        if (req.method == "GET" && req.path == "/api/telemetry") {
            const ORTelemetry t = or_engine_get_telemetry(engine_);

            float scopeBuf[256]{};
            const uint32_t scopeN = or_engine_read_scope(engine_, scopeBuf, 256);
            json::Array scopeArr;
            scopeArr.reserve(scopeN);
            for (uint32_t i = 0; i < scopeN; ++i) scopeArr.emplace_back(scopeBuf[i]);

            float stL[128]{}, stR[128]{};
            const uint32_t stN = or_engine_read_stereo_scope(engine_, stL, stR, 128);
            json::Array stereoLArr, stereoRArr;
            stereoLArr.reserve(stN);
            stereoRArr.reserve(stN);
            for (uint32_t i = 0; i < stN; ++i) {
                stereoLArr.emplace_back(stL[i]);
                stereoRArr.emplace_back(stR[i]);
            }

            float mixL[32]{}, mixR[32]{};
            or_engine_get_mixer_peaks(engine_, mixL, mixR, 32);
            json::Array mL, mR;
            for (int i = 0; i < 32; ++i) {
                mL.emplace_back(mixL[i]);
                mR.emplace_back(mixR[i]);
            }

            float spec[16]{};
            or_engine_get_spectrum_16(engine_, spec);
            json::Array specArr;
            for (int i = 0; i < 16; ++i) specArr.emplace_back(spec[i]);

            reply(json::Object{
                {"ok", true},
                {"isPlaying", t.is_playing},
                {"isRunning", t.is_running},
                {"backend", std::string(or_engine_backend_name(engine_))},
                {"countdownLeft", t.countdown_beats_left},
                {"samplePos", static_cast<double>(t.sample_position)},
                {"ppq", t.ppq_position},
                {"bar", t.bar},
                {"beat", t.beat},
                {"step", t.step},
                {"bpm", t.bpm},
                {"timeSigNum", t.time_sig_num},
                {"timeSigDen", t.time_sig_den},
                {"peakL", t.peak_l},
                {"peakR", t.peak_r},
                {"cpu", t.cpu_load_percent},
                {"activeVoices", t.active_voices},
                {"sampleRate", t.sample_rate},
                {"bufferFrames", static_cast<int>(t.buffer_frames)},
                {"latencyMs", t.latency_ms},
                {"auditionPlaying", t.audition_playing},
                {"auditionProgress", t.audition_progress},
                {"midiLastEvent", midi_.lastEventSummary()},
                {"scope", std::move(scopeArr)},
                {"stereoL", std::move(stereoLArr)},
                {"stereoR", std::move(stereoRArr)},
                {"mixerPeaksL", std::move(mL)},
                {"mixerPeaksR", std::move(mR)},
                {"spectrum16", std::move(specArr)}
            });
            return;
        }

        if (req.method == "GET" && req.path == "/api/mixer/gr") {
            const int track = parseQueryInt(req.query, "track", 0);
            const int slot = parseQueryInt(req.query, "slot", 0);
            reply(json::Object{{"ok", true}, {"grDb", or_engine_get_fx_gain_reduction_db(engine_, track, slot)}});
            return;
        }

        // POST endpoints parse JSON body
        json::Value body;
        if (!req.body.empty() && !json::parse(req.body, body)) {
            reply(errJson("invalid json"), 400);
            return;
        }

        if (req.path == "/api/transport") {
            if (body.get("playing")) or_engine_set_playing(engine_, body.getBool("playing"));
            if (body.getBool("stopRewind", false)) or_engine_stop_and_rewind(engine_);
            if (body.get("seekBeat")) or_engine_seek_beat(engine_, body.getNumber("seekBeat"));
            if (body.get("bpm")) or_engine_set_bpm(engine_, body.getNumber("bpm", 130.0));
            if (body.get("timeSigNum") || body.get("timeSigDen")) {
                or_engine_set_time_signature(engine_, body.getInt("timeSigNum", 4), body.getInt("timeSigDen", 4));
            }
            if (body.get("mode")) {
                or_engine_set_transport_mode(engine_, body.getInt("mode", 0) == 1 ? OR_MODE_SONG : OR_MODE_PATTERN);
            }
            if (body.get("loopBars")) or_engine_set_loop_bars(engine_, body.getInt("loopBars", 1));
            if (body.get("countdown")) or_engine_set_countdown_enabled(engine_, body.getBool("countdown"));
            if (body.get("swing")) or_engine_set_swing(engine_, body.getFloat("swing", 0.0f));
            if (body.get("metronomeEnabled")) or_engine_set_metronome_enabled(engine_, body.getBool("metronomeEnabled"));
            if (body.get("metronomeSound")) or_engine_set_metronome_sound(engine_, static_cast<ORMetronomeSound>(body.getInt("metronomeSound", 0)));
            if (body.get("metronomeVolume")) or_engine_set_metronome_volume(engine_, body.getFloat("metronomeVolume", 0.75f));
            if (body.get("masterVolume")) or_engine_set_master_volume(engine_, body.getFloat("masterVolume", 0.85f));
            if (body.get("masterPitch")) or_engine_set_master_pitch(engine_, body.getFloat("masterPitch", 0.0f));
            if (body.getBool("allNotesOff", false)) or_engine_all_notes_off(engine_);
            reply(okJson());
            return;
        }

        if (req.path == "/api/channel/count") {
            or_engine_set_channel_count(engine_, body.getInt("count", 0));
            reply(okJson());
            return;
        }

        if (req.path == "/api/channel/config") {
            or_engine_set_channel_config(
                engine_,
                body.getInt("channel", 0),
                static_cast<ORChannelType>(body.getInt("type", 0)),
                body.getBool("muted", false),
                body.getBool("soloed", false),
                body.getFloat("volume", 0.85f),
                body.getFloat("pan", 0.0f),
                body.getInt("mixerTrack", 0),
                body.getInt("stepLength", 16),
                body.getInt("cutGroup", 0),
                body.getInt("cutByGroup", 0),
                body.getFloat("swingMix", 1.0f)
            );
            reply(okJson());
            return;
        }

        if (req.path == "/api/channel/step") {
            ORStepParams st{};
            st.active = body.getBool("active", false);
            st.note = static_cast<uint8_t>(std::clamp(body.getInt("note", 60), 0, 127));
            st.velocity = body.getFloat("velocity", 0.85f);
            st.pan = body.getFloat("pan", 0.0f);
            st.release_scale = body.getFloat("releaseScale", 1.0f);
            st.mod_x = body.getFloat("modX", 1.0f);
            st.fine_pitch = body.getFloat("finePitch", 0.0f);
            st.shift = body.getFloat("shift", 0.0f);
            or_engine_set_step(engine_, body.getInt("channel", 0), body.getInt("step", 0), st);
            reply(okJson());
            return;
        }

        if (req.path == "/api/channel/load-sample") {
            const int ch = body.getInt("channel", 0);
            const std::string path = body.getString("path");
            const bool loaded = or_engine_load_channel_sample(engine_, ch, path.c_str());
            json::Array peaksArr;
            if (loaded) {
                float peaks[64]{};
                const uint32_t n = or_engine_get_channel_waveform(engine_, ch, peaks, 64);
                for (uint32_t i = 0; i < n; ++i) peaksArr.emplace_back(peaks[i]);
            }
            reply(json::Object{{"ok", loaded}, {"peaks", std::move(peaksArr)}});
            return;
        }

        if (req.path == "/api/channel/sampler") {
            ORSamplerParams p{};
            p.trim_start = body.getFloat("trimStart", 0.0f);
            p.trim_end = body.getFloat("trimEnd", 1.0f);
            p.reverse = body.getBool("reverse", false);
            p.normalize = body.getBool("normalize", false);
            p.filter_cutoff = body.getFloat("filterCutoff", 1.0f);
            p.filter_res = body.getFloat("filterRes", 0.0f);
            p.env_enabled = body.getBool("envEnabled", false);
            p.env_delay = body.getFloat("envDelay", 0.0f);
            p.env_attack = body.getFloat("envAttack", 0.005f);
            p.env_hold = body.getFloat("envHold", 0.0f);
            p.env_decay = body.getFloat("envDecay", 0.25f);
            p.env_sustain = body.getFloat("envSustain", 0.7f);
            p.env_release = body.getFloat("envRelease", 0.15f);
            or_engine_set_sampler_params(engine_, body.getInt("channel", 0), p);
            reply(okJson());
            return;
        }

        if (req.path == "/api/channel/three-osc") {
            auto parseOsc = [&](const std::string& key) -> OROscUnitParams {
                OROscUnitParams u{};
                if (const auto* o = body.get(key)) {
                    u.waveform = o->getInt("waveform", 3);
                    u.coarse_semitones = o->getInt("coarse", 0);
                    u.fine_cents = o->getFloat("fine", 0.0f);
                    u.mix_level = o->getFloat("mix", 0.5f);
                    u.pan = o->getFloat("pan", 0.0f);
                    u.phase_offset = o->getFloat("phase", 0.0f);
                    u.stereo_detune = o->getFloat("detune", 0.0f);
                    u.invert_phase = o->getBool("invert", false);
                }
                return u;
            };
            ORThreeOscParams p{};
            p.osc1 = parseOsc("osc1");
            p.osc2 = parseOsc("osc2");
            p.osc3 = parseOsc("osc3");
            p.am_osc3 = body.getBool("amOsc3", false);
            p.filter_cutoff = body.getFloat("filterCutoff", 0.85f);
            p.filter_res = body.getFloat("filterRes", 0.15f);
            p.env_delay = body.getFloat("envDelay", 0.0f);
            p.env_attack = body.getFloat("envAttack", 0.005f);
            p.env_hold = body.getFloat("envHold", 0.0f);
            p.env_decay = body.getFloat("envDecay", 0.2f);
            p.env_sustain = body.getFloat("envSustain", 0.7f);
            p.env_release = body.getFloat("envRelease", 0.12f);
            or_engine_set_three_osc_params(engine_, body.getInt("channel", 0), p);
            reply(okJson());
            return;
        }

        if (req.path == "/api/channel/open-synth") {
            OROpenSynthParams p{};
            p.wavetable1 = body.getInt("wavetable1", 0);
            p.wavetable2 = body.getInt("wavetable2", 1);
            p.wt_pos1 = body.getFloat("wtPos1", 0.25f);
            p.wt_pos2 = body.getFloat("wtPos2", 0.5f);
            p.osc2_mix = body.getFloat("osc2Mix", 0.45f);
            p.osc2_semitones = body.getInt("osc2Semitones", 0);
            p.fm_amount = body.getFloat("fmAmount", 0.15f);
            p.unison_voices = body.getInt("unisonVoices", 3);
            p.unison_detune = body.getFloat("unisonDetune", 0.25f);
            p.sub_level = body.getFloat("subLevel", 0.3f);
            p.filter_mode = body.getInt("filterMode", 0);
            p.filter_cutoff = body.getFloat("filterCutoff", 0.78f);
            p.filter_res = body.getFloat("filterRes", 0.2f);
            p.env_to_filter = body.getFloat("envToFilter", 0.25f);
            p.lfo_rate_hz = body.getFloat("lfoRateHz", 2.0f);
            p.lfo_to_cutoff = body.getFloat("lfoToCutoff", 0.1f);
            p.lfo_to_wt_pos = body.getFloat("lfoToWtPos", 0.15f);
            p.drive = body.getFloat("drive", 0.2f);
            p.env_attack = body.getFloat("envAttack", 0.008f);
            p.env_decay = body.getFloat("envDecay", 0.25f);
            p.env_sustain = body.getFloat("envSustain", 0.72f);
            p.env_release = body.getFloat("envRelease", 0.18f);
            or_engine_set_open_synth_params(engine_, body.getInt("channel", 0), p);
            reply(okJson());
            return;
        }

        if (req.path == "/api/channel/drum-pad") {
            const bool ok = or_engine_load_drum_pad_sample(
                engine_,
                body.getInt("channel", 0),
                body.getInt("pad", 0),
                body.getString("path").c_str(),
                body.getFloat("volume", 0.9f),
                body.getFloat("pan", 0.0f),
                body.getFloat("pitchSt", 0.0f),
                body.getInt("cutGroup", 0)
            );
            reply(json::Object{{"ok", ok}});
            return;
        }

        if (req.path == "/api/channel/slicer") {
            std::vector<float> starts, ends, pitches;
            if (const auto* arr = body.get("slices"); arr && arr->isArray()) {
                for (const auto& s : arr->asArray()) {
                    starts.push_back(s.getFloat("start", 0.0f));
                    ends.push_back(s.getFloat("end", 1.0f));
                    pitches.push_back(s.getFloat("pitch", 0.0f));
                }
            }
            or_engine_set_slicer_regions(
                engine_,
                body.getInt("channel", 0),
                static_cast<int32_t>(starts.size()),
                starts.empty() ? nullptr : starts.data(),
                ends.empty() ? nullptr : ends.data(),
                pitches.empty() ? nullptr : pitches.data()
            );
            reply(okJson());
            return;
        }

        if (req.path == "/api/channel/layer") {
            or_engine_set_layer_config(
                engine_,
                body.getInt("channel", 0),
                static_cast<uint32_t>(body.getInt("childMask", 0)),
                body.getBool("splitZones", false)
            );
            reply(okJson());
            return;
        }

        if (req.path == "/api/channel/note-on") {
            const int ch = body.getInt("channel", -1);
            const auto note = static_cast<uint8_t>(std::clamp(body.getInt("note", 60), 0, 127));
            const float vel = body.getFloat("velocity", 0.85f);
            if (ch >= 0) or_engine_channel_note_on(engine_, ch, note, vel);
            else or_engine_note_on(engine_, note, vel);
            reply(okJson());
            return;
        }

        if (req.path == "/api/channel/note-off") {
            const int ch = body.getInt("channel", -1);
            const auto note = static_cast<uint8_t>(std::clamp(body.getInt("note", 60), 0, 127));
            if (ch >= 0) or_engine_channel_note_off(engine_, ch, note);
            else or_engine_note_off(engine_, note);
            reply(okJson());
            return;
        }

        if (req.path == "/api/pianoroll/sync") {
            const int ch = body.getInt("channel", 0);
            or_engine_clear_piano_notes(engine_, ch);
            if (const auto* arr = body.get("notes"); arr && arr->isArray()) {
                uint32_t autoId = 1;
                for (const auto& n : arr->asArray()) {
                    ORPianoNote pn{};
                    pn.id = static_cast<uint32_t>(n.getInt("id", static_cast<int>(autoId++)));
                    pn.start_beat = n.getNumber("startBeat", 0.0);
                    pn.duration_beats = n.getNumber("durationBeats", 0.25);
                    pn.midi_note = static_cast<uint8_t>(std::clamp(n.getInt("midiNote", 60), 0, 127));
                    pn.velocity = n.getFloat("velocity", 0.85f);
                    pn.pan = n.getFloat("pan", 0.0f);
                    pn.release_scale = n.getFloat("releaseScale", 1.0f);
                    pn.mod_x = n.getFloat("modX", 1.0f);
                    pn.mod_y = n.getFloat("modY", 0.5f);
                    pn.fine_pitch_cents = n.getFloat("finePitchCents", 0.0f);
                    pn.color_group = static_cast<uint8_t>(std::clamp(n.getInt("colorGroup", 0), 0, 15));
                    pn.is_slide = n.getBool("isSlide", false);
                    pn.is_porta = n.getBool("isPorta", false);
                    pn.muted = n.getBool("muted", false);
                    or_engine_add_piano_note(engine_, ch, pn);
                }
            }
            reply(okJson());
            return;
        }

        if (req.path == "/api/playlist/sync") {
            or_engine_set_song_length_beats(engine_, body.getNumber("songLengthBeats", 16.0));
            or_engine_clear_song_events(engine_);
            if (const auto* evs = body.get("songEvents"); evs && evs->isArray()) {
                uint32_t id = 1;
                for (const auto& e : evs->asArray()) {
                    ORSongEvent se{};
                    se.id = static_cast<uint32_t>(e.getInt("id", static_cast<int>(id++)));
                    se.channel_index = e.getInt("channel", 0);
                    se.start_beat = e.getNumber("startBeat", 0.0);
                    se.duration_beats = e.getNumber("durationBeats", 0.25);
                    se.midi_note = static_cast<uint8_t>(std::clamp(e.getInt("midiNote", 60), 0, 127));
                    se.velocity = e.getFloat("velocity", 0.85f);
                    se.pan = e.getFloat("pan", 0.0f);
                    se.release_scale = e.getFloat("releaseScale", 1.0f);
                    se.mod_x = e.getFloat("modX", 1.0f);
                    se.fine_pitch_cents = e.getFloat("finePitchCents", 0.0f);
                    se.color_group = static_cast<uint8_t>(std::clamp(e.getInt("colorGroup", 0), 0, 15));
                    se.is_slide = e.getBool("isSlide", false);
                    se.is_porta = e.getBool("isPorta", false);
                    or_engine_add_song_event(engine_, se);
                }
            }
            or_engine_clear_audio_clips(engine_);
            if (const auto* clips = body.get("audioClips"); clips && clips->isArray()) {
                for (const auto& c : clips->asArray()) {
                    const std::string path = c.getString("path");
                    ORAudioClipDesc d{};
                    d.file_path = path.c_str();
                    d.start_beat = c.getNumber("startBeat", 0.0);
                    d.duration_beats = c.getNumber("durationBeats", 4.0);
                    d.offset_beats = c.getNumber("offsetBeats", 0.0);
                    d.fade_in_beats = c.getNumber("fadeInBeats", 0.0);
                    d.fade_out_beats = c.getNumber("fadeOutBeats", 0.0);
                    d.gain = c.getFloat("gain", 1.0f);
                    d.playback_rate = c.getFloat("playbackRate", 1.0f);
                    d.reverse = c.getBool("reverse", false);
                    d.normalize = c.getBool("normalize", false);
                    d.muted = c.getBool("muted", false);
                    or_engine_add_audio_clip(engine_, d, nullptr, 0);
                }
            }
            or_engine_clear_auto_clips(engine_);
            if (const auto* autos = body.get("autoClips"); autos && autos->isArray()) {
                for (const auto& a : autos->asArray()) {
                    ORAutoClipDesc d{};
                    d.target = a.getInt("target", 0);
                    d.target_channel = a.getInt("targetChannel", 0);
                    d.start_beat = a.getNumber("startBeat", 0.0);
                    d.duration_beats = a.getNumber("durationBeats", 4.0);
                    d.min_range = a.getFloat("minRange", 0.0f);
                    d.max_range = a.getFloat("maxRange", 1.0f);
                    d.muted = a.getBool("muted", false);
                    if (const auto* pts = a.get("points"); pts && pts->isArray()) {
                        int idx = 0;
                        for (const auto& pt : pts->asArray()) {
                            if (idx >= 32) break;
                            d.points[idx].beat_offset = pt.getNumber("beatOffset", 0.0);
                            d.points[idx].value = pt.getFloat("value", 0.5f);
                            d.points[idx].tension = pt.getFloat("tension", 0.0f);
                            d.points[idx].curve_mode = pt.getInt("curveMode", 0);
                            ++idx;
                        }
                        d.point_count = idx;
                    }
                    or_engine_add_auto_clip(engine_, d);
                }
            }
            reply(okJson());
            return;
        }

        if (req.path == "/api/mixer/track") {
            ORMixerTrackParams p{};
            p.volume = body.getFloat("volume", 0.85f);
            p.pan = body.getFloat("pan", 0.0f);
            p.stereo_sep = body.getFloat("stereoSep", 0.0f);
            p.polarity_invert = body.getBool("polarityInvert", false);
            p.swap_lr = body.getBool("swapLR", false);
            p.muted = body.getBool("muted", false);
            p.soloed = body.getBool("soloed", false);
            p.route_to_master = body.getBool("routeToMaster", true);
            p.eq_low_db = body.getFloat("eqLowDb", 0.0f);
            p.eq_mid_db = body.getFloat("eqMidDb", 0.0f);
            p.eq_high_db = body.getFloat("eqHighDb", 0.0f);
            p.pdc_delay_samples = body.getInt("pdcSamples", 0);
            or_engine_set_mixer_track(engine_, body.getInt("track", 0), p);
            reply(okJson());
            return;
        }

        if (req.path == "/api/mixer/send") {
            or_engine_set_mixer_send(
                engine_,
                body.getInt("srcTrack", 1),
                body.getInt("sendSlot", 0),
                body.getInt("destTrack", 0),
                body.getFloat("amount", 0.0f),
                body.getBool("isSidechain", false)
            );
            reply(okJson());
            return;
        }

        if (req.path == "/api/mixer/fx") {
            ORFXParams fx{};
            fx.type = static_cast<ORFXType>(body.getInt("type", 0));
            fx.bypass = body.getBool("bypass", false);
            fx.wet_dry = body.getFloat("wetDry", 1.0f);
            if (const auto* bands = body.get("eqBands"); bands && bands->isArray()) {
                int i = 0;
                for (const auto& b : bands->asArray()) {
                    if (i >= 7) break;
                    fx.eq_bands[i].type = b.getInt("type", 0);
                    fx.eq_bands[i].freq_hz = b.getFloat("freqHz", 1000.0f);
                    fx.eq_bands[i].gain_db = b.getFloat("gainDb", 0.0f);
                    fx.eq_bands[i].q = b.getFloat("q", 1.0f);
                    fx.eq_bands[i].enabled = b.getBool("enabled", true);
                    ++i;
                }
            }
            fx.comp_threshold_db = body.getFloat("compThresholdDb", -12.0f);
            fx.comp_ratio = body.getFloat("compRatio", 4.0f);
            fx.comp_attack_ms = body.getFloat("compAttackMs", 5.0f);
            fx.comp_release_ms = body.getFloat("compReleaseMs", 80.0f);
            fx.comp_makeup_db = body.getFloat("compMakeupDb", 0.0f);
            fx.comp_mode = body.getInt("compMode", 1);
            fx.comp_use_sidechain = body.getBool("compUseSidechain", false);
            fx.rev_room_size = body.getFloat("revRoomSize", 0.65f);
            fx.rev_dampening = body.getFloat("revDampening", 0.35f);
            fx.rev_pre_delay_ms = body.getFloat("revPreDelayMs", 12.0f);
            fx.rev_width = body.getFloat("revWidth", 0.9f);
            fx.rev_high_cut = body.getFloat("revHighCut", 0.8f);
            fx.dly_beats = body.getFloat("dlyBeats", 0.5f);
            fx.dly_feedback = body.getFloat("dlyFeedback", 0.42f);
            fx.dly_filter_cutoff = body.getFloat("dlyFilterCutoff", 0.7f);
            fx.dly_drive = body.getFloat("dlyDrive", 0.1f);
            fx.dly_wow_depth = body.getFloat("dlyWowDepth", 0.05f);
            fx.dly_ping_pong = body.getBool("dlyPingPong", true);
            fx.ws_mode = body.getInt("wsMode", 0);
            fx.ws_drive = body.getFloat("wsDrive", 0.45f);
            fx.ws_crush_bits = body.getFloat("wsCrushBits", 8.0f);
            fx.ws_output_gain = body.getFloat("wsOutputGain", 0.85f);
            fx.mod_mode = body.getInt("modMode", 0);
            fx.mod_rate_hz = body.getFloat("modRateHz", 1.2f);
            fx.mod_depth = body.getFloat("modDepth", 0.5f);
            fx.mod_feedback = body.getFloat("modFeedback", 0.25f);
            fx.mod_stereo_spread = body.getFloat("modStereoSpread", 0.7f);
            fx.gb_time_preset = body.getInt("gbTimePreset", 0);
            fx.gb_volume_preset = body.getInt("gbVolumePreset", 0);
            fx.gb_time_mix = body.getFloat("gbTimeMix", 1.0f);
            fx.gb_vol_mix = body.getFloat("gbVolMix", 1.0f);
            or_engine_set_mixer_fx_slot(engine_, body.getInt("track", 0), body.getInt("slot", 0), fx);
            reply(okJson());
            return;
        }

        if (req.path == "/api/mixer/swap-fx") {
            or_engine_swap_mixer_fx_slots(engine_, body.getInt("track", 0), body.getInt("slotA", 0), body.getInt("slotB", 1));
            reply(okJson());
            return;
        }

        if (req.path == "/api/audition/start") {
            float peaks[64]{};
            const bool ok = or_engine_audition_file(engine_, body.getString("path").c_str(), peaks, 64);
            json::Array pArr;
            if (ok) {
                for (float v : peaks) pArr.emplace_back(v);
            }
            reply(json::Object{{"ok", ok}, {"peaks", std::move(pArr)}});
            return;
        }

        if (req.path == "/api/audition/stop") {
            or_engine_audition_stop(engine_);
            reply(okJson());
            return;
        }

        if (req.path == "/api/edison/record") {
            const bool rec = body.getBool("recording", false);
            if (rec) {
                edisonL_.clear();
                edisonR_.clear();
            }
            or_engine_edison_set_recording(engine_, rec);
            reply(okJson());
            return;
        }

        if (req.path == "/api/edison/drain") {
            float bufL[8192]{}, bufR[8192]{};
            const uint32_t n = or_engine_edison_drain(engine_, bufL, bufR, 8192);
            if (n > 0 && edisonL_.size() < 48000 * 60) {
                edisonL_.insert(edisonL_.end(), bufL, bufL + n);
                edisonR_.insert(edisonR_.end(), bufR, bufR + n);
            }
            json::Array peaks;
            constexpr int kBins = 128;
            if (!edisonL_.empty()) {
                const double step = static_cast<double>(edisonL_.size()) / kBins;
                for (int b = 0; b < kBins; ++b) {
                    const size_t s = static_cast<size_t>(b * step);
                    const size_t e = std::min(edisonL_.size(), std::max(s + 1, static_cast<size_t>((b + 1) * step)));
                    float pk = 0.0f;
                    for (size_t i = s; i < e; ++i) pk = std::max(pk, 0.5f * (std::fabs(edisonL_[i]) + std::fabs(edisonR_[i])));
                    peaks.emplace_back(pk);
                }
            }
            reply(json::Object{
                {"ok", true},
                {"frames", static_cast<double>(edisonL_.size())},
                {"peaks", std::move(peaks)}
            });
            return;
        }

        if (req.path == "/api/edison/save") {
            std::string outPath = body.getString("path");
            if (outPath.empty()) {
                outPath = pathToUtf8(appDataRootDir() / "Recordings" / "Edison_Take.wav");
            }
            const double sr = or_engine_get_telemetry(engine_).sample_rate;
            const bool ok = writeStereoWavFile(outPath, edisonL_, edisonR_, sr > 0 ? sr : 48000.0, ExportFormat::Wav24);
            reply(json::Object{{"ok", ok}, {"path", outPath}});
            return;
        }

        if (req.path == "/api/browser/scan") {
            namespace fs = std::filesystem;
            const std::string dirStr = body.getString("dir", factoryPaths_.rootDir);
            const fs::path root = utf8ToPath(dirStr);
            json::Array files;
            std::error_code ec;
            if (fs::exists(root, ec) && fs::is_directory(root, ec)) {
                for (auto it = fs::recursive_directory_iterator(root, fs::directory_options::skip_permission_denied, ec);
                     it != fs::recursive_directory_iterator(); it.increment(ec)) {
                    if (ec || files.size() >= 500) break;
                    if (!it->is_regular_file(ec)) continue;
                    std::string ext = toLower(it->path().extension().string());
                    if (ext == ".wav" || ext == ".aif" || ext == ".aiff" || ext == ".flac" || ext == ".mp3" || ext == ".m4a" || ext == ".ogg") {
                        const auto relParent = fs::relative(it->path().parent_path(), root, ec);
                        files.push_back(json::Object{
                            {"name", pathToUtf8(it->path().filename())},
                            {"path", pathToUtf8(it->path())},
                            {"folder", relParent.empty() || relParent == "." ? pathToUtf8(root.filename()) : pathToUtf8(relParent)}
                        });
                    }
                }
            }
            reply(json::Object{{"ok", true}, {"root", dirStr}, {"files", std::move(files)}});
            return;
        }

        if (req.path == "/api/project/save") {
            std::string outPath = body.getString("path");
            if (outPath.empty()) {
                outPath = pathToUtf8(appDataRootDir() / "Projects" / "Untitled.orp");
            }
            const auto* doc = body.get("document");
            if (!doc) {
                reply(errJson("missing document"), 400);
                return;
            }
            const auto fsPath = utf8ToPath(outPath);
            if (fsPath.has_parent_path()) {
                std::error_code ec;
                std::filesystem::create_directories(fsPath.parent_path(), ec);
            }
            std::ofstream f(fsPath, std::ios::binary | std::ios::trunc);
            if (!f.is_open()) {
                reply(errJson("unable to write project file"), 500);
                return;
            }
            const std::string serialized = json::stringify(*doc);
            f.write(serialized.data(), static_cast<std::streamsize>(serialized.size()));
            reply(json::Object{{"ok", f.good()}, {"path", outPath}});
            return;
        }

        if (req.path == "/api/project/load") {
            const std::string inPath = body.getString("path");
            std::string raw = readFileText(utf8ToPath(inPath));
            if (raw.empty()) {
                reply(errJson("file not found or empty"), 400);
                return;
            }
            json::Value doc;
            if (!json::parse(raw, doc)) {
                reply(errJson("unsupported or invalid .orp JSON (ZIP-packed .orp should be unzipped to project.json first)"), 400);
                return;
            }
            reply(json::Object{{"ok", true}, {"path", inPath}, {"document", std::move(doc)}});
            return;
        }

        if (req.path == "/api/export") {
            std::string outPath = body.getString("path");
            if (outPath.empty()) {
                outPath = pathToUtf8(appDataRootDir() / "Exports" / "OpenRoom_Mix.wav");
            }
            const std::string fmtStr = body.getString("format", "wav24");
            ExportFormat fmt = ExportFormat::Wav24;
            if (fmtStr == "wav16") fmt = ExportFormat::Wav16;
            else if (fmtStr == "wav32f") fmt = ExportFormat::Wav32Float;

            const ORTelemetry t = or_engine_get_telemetry(engine_);
            const double sr = body.getNumber("sampleRate", t.sample_rate > 0 ? t.sample_rate : 48000.0);
            const double bpm = body.getNumber("bpm", t.bpm > 0 ? t.bpm : 130.0);
            const double durationBeats = body.getNumber("durationBeats", 16.0);
            const double tailSeconds = body.getNumber("tailSeconds", 1.5);
            const bool normalize = body.getBool("normalize", false);

            const bool wasRunning = t.is_running;
            if (wasRunning) or_engine_stop(engine_);
            const bool ok = renderOfflineToWav(engine_, outPath, sr, bpm, durationBeats, tailSeconds, normalize, fmt);
            if (wasRunning) or_engine_start(engine_);

            uint64_t fileBytes = 0;
            std::error_code ec;
            if (ok) fileBytes = std::filesystem::file_size(utf8ToPath(outPath), ec);
            reply(json::Object{{"ok", ok}, {"path", outPath}, {"bytes", static_cast<double>(fileBytes)}});
            return;
        }

        if (req.path == "/api/midi/refresh") {
            midi_.refreshDevices();
            json::Array arr;
            for (const auto& d : midi_.connectedDevices()) arr.emplace_back(d);
            reply(json::Object{{"ok", true}, {"devices", std::move(arr)}, {"lastEvent", midi_.lastEventSummary()}});
            return;
        }

        if (req.path == "/api/plugins/scan") {
            plugins_ = scanExternalPlugins();
            json::Array arr;
            for (const auto& p : plugins_) {
                arr.push_back(json::Object{{"name", p.name}, {"format", p.format}, {"path", p.path}, {"status", p.status}});
            }
            reply(json::Object{{"ok", true}, {"plugins", std::move(arr)}});
            return;
        }

        reply(errJson("unknown api endpoint: " + req.path), 404);
    }

    OREngine* engine_ = nullptr;
    std::filesystem::path uiDir_;
    FactoryStarterPaths factoryPaths_;
    MidiInputManager& midi_;
    std::vector<DiscoveredPlugin> plugins_;
    std::string sessionToken_;

    SocketHandle listenSock_ = kInvalidSocket;
    uint16_t port_ = 0;
    std::atomic<bool> running_{false};
    std::thread acceptThread_;
    std::mutex apiMutex_;
    std::vector<float> edisonL_;
    std::vector<float> edisonR_;
};

} // namespace openroom::desktop
