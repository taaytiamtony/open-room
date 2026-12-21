# Open Room DAW — Windows & Linux Cross-Platform Guide

Open Room shares a single **real-time safe C++20 DSP engine (`Sources/OpenRoomDSP`)** across macOS, Windows, and Linux:

| Layer | macOS | Windows (x64) | Linux (x64 / arm64) |
|---|---|---|---|
| **DSP Engine** | `OpenRoomDSP` (C++20) | `OpenRoomDSP` (C++20) | `OpenRoomDSP` (C++20) |
| **Audio Backend** | CoreAudio (`AudioUnit` HAL) | Native **WASAPI** (event-driven RT thread + `avrt.dll` Pro Audio) | Dynamic **ALSA / PipeWire** (`libasound.so.2`) + **PulseAudio** (`libpulse-simple.so.0`) fallback |
| **Sample Decoder** | AudioToolbox `ExtAudioFile` (WAV/AIFF/FLAC/MP3/M4A/CAF) | Zero-dependency C++20 **WAV** (8/16/24/32 PCM & 32/64 Float + resampler) + **AIFF** + optional `ffmpeg` CLI fallback (MP3/FLAC/M4A/OGG) | Zero-dependency C++20 **WAV** + **AIFF** + optional `ffmpeg` CLI fallback |
| **Desktop UI** | Native SwiftUI + AppKit (`Sources/OpenRoomApp`) | `OpenRoomDesktop` (in-process `OpenRoomDSP` + token-authenticated `127.0.0.1` bridge + Matte FL-Studio HTML5/Canvas UI in Edge/Chrome `--app` window) | `OpenRoomDesktop` (in-process `OpenRoomDSP` + native **GTK3 + WebKitGTK** window when `webkit2gtk` dev headers are present, or `--app` desktop window fallback) |
| **MIDI Input** | CoreMIDI | Native **WinMM** (`midiInOpen` / `winmm.lib`) | Linux ALSA RawMIDI discovery (`/dev/snd/midi*`) |
| **External Plugins** | AUv2/AUv3 hosting + VST3 scan | VST3 bundle scan (`Common Files\VST3`) | VST3 & LV2 bundle scan (`/usr/lib/vst3`, `~/.vst3`, `/usr/lib/lv2`, `~/.lv2`) |
| **Offline Export** | WAV 16/24/32f, FLAC, M4A | Deterministic C++20 **WAV 16 / 24 / 32-bit Float** | Deterministic C++20 **WAV 16 / 24 / 32-bit Float** |
| **Project Format** | `.orp` (ZIP+JSON or JSON `schemaVersion: 1`) | `.orp` (JSON `schemaVersion: 1`) | `.orp` (JSON `schemaVersion: 1`) |

## Building on Windows (x64)

### Prerequisites
- Visual Studio 2022 (Desktop Development with C++ / MSVC C++20)
- CMake 3.20+
- Optional: `ffmpeg.exe` on `PATH` for decoding MP3/FLAC/M4A/OGG samples

### Build, Test & Package
```powershell
./scripts/build_windows.ps1
```
Output: `dist/OpenRoom-1.0.0-Windows-x64.zip` (extract and run `OpenRoom.exe`).

## Building on Linux (Ubuntu / Debian / Arch / Fedora)

### Prerequisites
- `g++` (GCC 11+) or `clang++` (Clang 14+) with C++20 support
- `cmake` 3.20+ (optional — `scripts/build_linux.sh` can also compile directly with `g++`/`clang++`)
- Optional for embedded native window: `libwebkit2gtk-4.1-dev` (or `libwebkit2gtk-4.0-dev`) and `libgtk-3-dev`
- Audio runtime: PipeWire (`pipewire-alsa`), PulseAudio, or ALSA (`libasound2`)
- Optional: `ffmpeg` on `PATH` for decoding MP3/FLAC/M4A/OGG samples

### Build, Test & Package
```bash
chmod +x scripts/build_linux.sh
./scripts/build_linux.sh
```
Output: `dist/OpenRoom-1.0.0-Linux-<arch>.tar.gz` (extract and run `./open-room.sh`).

## CLI Flags (`OpenRoomDesktop`)
- `--headless` — Run the C++20 DSP + loopback UI server without launching a window (prints `OPENROOM_READY url=... token=...`).
- `--no-audio` — Keep audio engine in offline render mode (useful for headless CI tests).
- `--port <N>` — Bind loopback bridge (`127.0.0.1`) to a specific port (default: ephemeral port).
- `--sample-rate <HZ>` — Initial sample rate (default: `48000`).
- `--buffer <FRAMES>` — Preferred buffer size (default: `256`).
- `--ui-dir <PATH>` — Explicit path to `CrossPlatform/ui`.

## Security Notes
- The local UI bridge binds strictly to **`127.0.0.1`** (never exposed to LAN/internet).
- Every launch generates a random 128-bit session token injected into `index.html` and required via `X-OpenRoom-Token` on all `/api/*` endpoints.
- Optional `ffmpeg` sample decoding uses direct `CreateProcessW` / `execvp` argument arrays (no shell invocation).
