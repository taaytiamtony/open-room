#pragma once

#include "FactoryPack.hpp"
#include <cstdlib>
#include <filesystem>
#include <string>
#include <vector>

namespace openroom::desktop {

struct DiscoveredPlugin {
    std::string name;
    std::string format; // "VST3" or "LV2"
    std::string path;
    std::string status; // "Discovered (bundle scan)"
};

inline std::vector<DiscoveredPlugin> scanExternalPlugins() {
    namespace fs = std::filesystem;
    std::vector<std::pair<fs::path, std::string>> roots;

#if defined(_WIN32)
    roots.push_back({fs::path("C:\\Program Files\\Common Files\\VST3"), "VST3"});
    if (const char* localApp = std::getenv("LOCALAPPDATA"); localApp && localApp[0] != '\0') {
        roots.push_back({fs::path(localApp) / "Programs" / "Common" / "VST3", "VST3"});
    }
#elif defined(__linux__)
    roots.push_back({fs::path("/usr/lib/vst3"), "VST3"});
    roots.push_back({fs::path("/usr/local/lib/vst3"), "VST3"});
    roots.push_back({fs::path("/usr/lib/lv2"), "LV2"});
    if (const char* home = std::getenv("HOME"); home && home[0] != '\0') {
        roots.push_back({fs::path(home) / ".vst3", "VST3"});
        roots.push_back({fs::path(home) / ".lv2", "LV2"});
    }
#elif defined(__APPLE__)
    roots.push_back({fs::path("/Library/Audio/Plug-Ins/VST3"), "VST3"});
    if (const char* home = std::getenv("HOME"); home && home[0] != '\0') {
        roots.push_back({fs::path(home) / "Library" / "Audio" / "Plug-Ins" / "VST3", "VST3"});
    }
#endif

    std::vector<DiscoveredPlugin> out;
    std::error_code ec;
    for (const auto& [dir, fmt] : roots) {
        if (!fs::exists(dir, ec)) continue;
        const std::string wantExt = (fmt == "VST3") ? ".vst3" : ".lv2";
        for (const auto& entry : fs::directory_iterator(dir, ec)) {
            if (entry.path().extension() == wantExt) {
                DiscoveredPlugin p;
                p.name = pathToUtf8(entry.path().stem());
                p.format = fmt;
                p.path = pathToUtf8(entry.path());
                p.status = "Discovered (external DSP routing not yet inline)";
                out.push_back(std::move(p));
            }
        }
    }
    return out;
}

} // namespace openroom::desktop
