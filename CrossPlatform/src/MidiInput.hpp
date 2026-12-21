#pragma once

#include <atomic>
#include <cstdint>
#include <functional>
#include <mutex>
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
#include <windows.h>
#include <mmsystem.h>
#elif defined(__linux__)
#include <dlfcn.h>
#include <filesystem>
#endif

namespace openroom::desktop {

class MidiInputManager {
public:
    using NoteOnCallback = std::function<void(uint8_t note, float velocity)>;
    using NoteOffCallback = std::function<void(uint8_t note)>;
    using CCCallback = std::function<void(uint8_t cc, float value)>;

    NoteOnCallback onNoteOn;
    NoteOffCallback onNoteOff;
    CCCallback onControlChange;

    MidiInputManager() = default;
    ~MidiInputManager() { stop(); }

    void refreshDevices() {
        stop();
        std::lock_guard<std::mutex> lock(mu_);
        devices_.clear();
#if defined(_WIN32)
        const UINT count = midiInGetNumDevs();
        for (UINT i = 0; i < count; ++i) {
            MIDIINCAPSW caps{};
            if (midiInGetDevCapsW(i, &caps, sizeof(caps)) == MMSYSERR_NOERROR) {
                int len = WideCharToMultiByte(CP_UTF8, 0, caps.szPname, -1, nullptr, 0, nullptr, nullptr);
                std::string name(len > 1 ? static_cast<size_t>(len - 1) : 0, '\0');
                if (len > 1) WideCharToMultiByte(CP_UTF8, 0, caps.szPname, -1, name.data(), len, nullptr, nullptr);
                HMIDIIN handle = nullptr;
                if (midiInOpen(&handle, i, reinterpret_cast<DWORD_PTR>(&MidiInputManager::winMidiProc),
                               reinterpret_cast<DWORD_PTR>(this), CALLBACK_FUNCTION) == MMSYSERR_NOERROR && handle) {
                    midiInStart(handle);
                    winHandles_.push_back(handle);
                    devices_.push_back(name.empty() ? ("WinMM MIDI #" + std::to_string(i)) : name);
                }
            }
        }
        lastEvent_ = devices_.empty() ? "No Windows MIDI inputs detected" : ("Connected " + std::to_string(devices_.size()) + " WinMM MIDI device(s)");
#elif defined(__linux__)
        // Discover Linux RawMIDI devices under /dev/snd/midi* (or ALSA rawmidi)
        std::error_code ec;
        if (std::filesystem::exists("/dev/snd", ec)) {
            for (const auto& entry : std::filesystem::directory_iterator("/dev/snd", ec)) {
                const auto name = entry.path().filename().string();
                if (name.rfind("midi", 0) == 0) {
                    devices_.push_back("ALSA RawMIDI (" + name + ")");
                }
            }
        }
        lastEvent_ = devices_.empty() ? "No Linux MIDI inputs detected" : ("Found " + std::to_string(devices_.size()) + " ALSA MIDI device(s)");
#else
        lastEvent_ = "CoreMIDI handled by native macOS app";
#endif
    }

    void stop() {
#if defined(_WIN32)
        std::lock_guard<std::mutex> lock(mu_);
        for (HMIDIIN h : winHandles_) {
            midiInStop(h);
            midiInClose(h);
        }
        winHandles_.clear();
#endif
    }

    std::vector<std::string> connectedDevices() const {
        std::lock_guard<std::mutex> lock(mu_);
        return devices_;
    }

    std::string lastEventSummary() const {
        std::lock_guard<std::mutex> lock(mu_);
        return lastEvent_;
    }

    void handleShortMessage(uint8_t status, uint8_t data1, uint8_t data2) {
        const uint8_t kind = status & 0xF0;
        if (kind == 0x90 && data2 > 0) {
            setLastEvent("Note On #" + std::to_string(data1) + " vel " + std::to_string(data2));
            if (onNoteOn) onNoteOn(data1, static_cast<float>(data2) / 127.0f);
        } else if (kind == 0x80 || (kind == 0x90 && data2 == 0)) {
            setLastEvent("Note Off #" + std::to_string(data1));
            if (onNoteOff) onNoteOff(data1);
        } else if (kind == 0xB0) {
            setLastEvent("CC #" + std::to_string(data1) + " = " + std::to_string(data2));
            if (onControlChange) onControlChange(data1, static_cast<float>(data2) / 127.0f);
        }
    }

private:
    void setLastEvent(std::string s) {
        std::lock_guard<std::mutex> lock(mu_);
        lastEvent_ = std::move(s);
    }

#if defined(_WIN32)
    static void CALLBACK winMidiProc(HMIDIIN, UINT wMsg, DWORD_PTR dwInstance, DWORD_PTR dwParam1, DWORD_PTR) {
        if (wMsg != MIM_DATA || !dwInstance) return;
        auto* self = reinterpret_cast<MidiInputManager*>(dwInstance);
        const uint32_t msg = static_cast<uint32_t>(dwParam1);
        self->handleShortMessage(
            static_cast<uint8_t>(msg & 0xFF),
            static_cast<uint8_t>((msg >> 8) & 0xFF),
            static_cast<uint8_t>((msg >> 16) & 0xFF)
        );
    }
    std::vector<HMIDIIN> winHandles_;
#endif

    mutable std::mutex mu_;
    std::vector<std::string> devices_;
    std::string lastEvent_ = "MIDI ready";
};

} // namespace openroom::desktop
