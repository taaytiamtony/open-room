#include "openroom_dsp.h"
#include "FactoryPack.hpp"
#include "MidiInput.hpp"
#include "PluginScanner.hpp"
#include "LocalBridgeServer.hpp"
#include "DesktopWindow.hpp"

#include <atomic>
#include <chrono>
#include <csignal>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <iostream>
#include <string>
#include <thread>

namespace {
std::atomic<bool> gShutdown{false};

void handleSignal(int) {
    gShutdown.store(true, std::memory_order_release);
}

std::filesystem::path resolveUiDirectory(const char* argv0, const std::string& explicitDir) {
    namespace fs = std::filesystem;
    std::error_code ec;
    if (!explicitDir.empty() && fs::exists(fs::path(explicitDir) / "index.html", ec)) {
        return fs::path(explicitDir);
    }
    if (argv0 && argv0[0] != '\0') {
        const fs::path exeDir = fs::weakly_canonical(fs::path(argv0), ec).parent_path();
        if (fs::exists(exeDir / "ui" / "index.html", ec)) return exeDir / "ui";
        if (fs::exists(exeDir / ".." / "CrossPlatform" / "ui" / "index.html", ec)) return exeDir / ".." / "CrossPlatform" / "ui";
        if (fs::exists(exeDir / ".." / "share" / "open-room" / "ui" / "index.html", ec)) return exeDir / ".." / "share" / "open-room" / "ui";
    }
    if (fs::exists(fs::current_path(ec) / "CrossPlatform" / "ui" / "index.html", ec)) {
        return fs::current_path(ec) / "CrossPlatform" / "ui";
    }
    if (fs::exists(fs::current_path(ec) / "ui" / "index.html", ec)) {
        return fs::current_path(ec) / "ui";
    }
    return fs::current_path(ec) / "CrossPlatform" / "ui";
}
} // namespace

int main(int argc, char** argv) {
    bool headless = false;
    bool noAudio = false;
    uint16_t port = 0;
    double sampleRate = 48000.0;
    uint32_t bufferFrames = 256;
    std::string uiDirArg;

    for (int i = 1; i < argc; ++i) {
        const std::string arg = argv[i];
        if (arg == "--headless" || arg == "--no-browser") {
            headless = true;
        } else if (arg == "--no-audio") {
            noAudio = true;
        } else if (arg == "--port" && i + 1 < argc) {
            port = static_cast<uint16_t>(std::atoi(argv[++i]));
        } else if (arg == "--sample-rate" && i + 1 < argc) {
            sampleRate = std::atof(argv[++i]);
        } else if (arg == "--buffer" && i + 1 < argc) {
            bufferFrames = static_cast<uint32_t>(std::atoi(argv[++i]));
        } else if (arg == "--ui-dir" && i + 1 < argc) {
            uiDirArg = argv[++i];
        } else if (arg == "--help" || arg == "-h") {
            std::cout
                << "Open Room DAW (Cross-Platform Desktop Host)\n"
                << "Usage: OpenRoomDesktop [options]\n"
                << "  --headless        Do not open a GUI window (print URL/token and wait)\n"
                << "  --no-audio        Keep audio engine in offline mode (for headless CI/tests)\n"
                << "  --port <N>        Bind loopback HTTP bridge to specific port (default: ephemeral)\n"
                << "  --sample-rate <R> Initial sample rate in Hz (default: 48000)\n"
                << "  --buffer <F>      Preferred audio buffer frames (default: 256)\n"
                << "  --ui-dir <PATH>   Path to CrossPlatform/ui directory\n";
            return 0;
        }
    }

    std::signal(SIGINT, handleSignal);
    std::signal(SIGTERM, handleSignal);

    OREngine* engine = or_engine_create(sampleRate, bufferFrames);
    if (!engine) {
        std::cerr << "[OpenRoom] Failed to initialize C++20 DSP engine.\n";
        return 1;
    }

    const auto factoryPaths = openroom::desktop::ensureFactoryPack();
    const auto plugins = openroom::desktop::scanExternalPlugins();

    openroom::desktop::MidiInputManager midi;
    midi.onNoteOn = [engine](uint8_t note, float vel) {
        or_engine_channel_note_on(engine, 0, note, vel);
    };
    midi.onNoteOff = [engine](uint8_t note) {
        or_engine_channel_note_off(engine, 0, note);
    };
    midi.refreshDevices();

    if (!noAudio) {
        if (!or_engine_start(engine)) {
            std::cerr << "[OpenRoom] Warning: audio output device could not start ("
                      << or_engine_backend_name(engine) << "). Running in offline mode.\n";
        }
    }

    const auto uiDir = resolveUiDirectory(argc > 0 ? argv[0] : nullptr, uiDirArg);
    openroom::desktop::LocalBridgeServer server(engine, uiDir, factoryPaths, midi, plugins);
    if (!server.start(port)) {
        std::cerr << "[OpenRoom] Failed to start loopback UI bridge on 127.0.0.1.\n";
        or_engine_stop(engine);
        or_engine_destroy(engine);
        return 1;
    }

    std::cout << "OPENROOM_READY url=" << server.baseUrl()
              << " token=" << server.token()
              << " backend=" << or_engine_backend_name(engine)
              << std::endl;

    bool handledByGuiLoop = false;
    if (!headless) {
        handledByGuiLoop = openroom::desktop::runDesktopWindow(server.baseUrl(), gShutdown);
    }

    if (!handledByGuiLoop) {
        while (!gShutdown.load(std::memory_order_acquire)) {
            std::this_thread::sleep_for(std::chrono::milliseconds(50));
        }
    }

    server.stop();
    midi.stop();
    or_engine_stop(engine);
    or_engine_destroy(engine);
    return 0;
}
