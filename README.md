# Open Room Project

Open-source (MIT) macOS DAW inspired by **FL Studio**, built with a clean matte dark-slate native macOS UI and a strictly real-time safe **C++20 CoreAudio DSP Engine**.

## Download (macOS Universal)

> **[Download OpenRoom-1.0.0-macOS-Universal.dmg](https://github.com/taaytiamtony/open-room/releases/download/v1.0.0/OpenRoom-1.0.0-macOS-Universal.dmg)** — v1.0.0 (~4.9 MB, Apple Silicon + Intel Universal) • [Release Notes](https://github.com/taaytiamtony/open-room/releases/tag/v1.0.0)

**Quick Install:**
1. Open the downloaded `.dmg` and drag **Open Room.app** into **Applications**.
2. Because this free open-source build is ad-hoc signed (not notarized with a paid Apple Developer account), macOS Gatekeeper may block the first launch:
   - Right-click **Open Room.app → Open** (on macOS Sequoia and later: **System Settings → Privacy & Security → Open Anyway**), or
   - Run once in Terminal:
     ```bash
     xattr -cr "/Applications/Open Room.app"
     ```

## Demo

> [!NOTE]
> **GIF demo (coming soon):** `docs/demo.gif` is not ready yet. Once recorded and added to `docs/demo.gif`, uncomment the preview line below.

<!-- ![Open Room DAW Demo](docs/demo.gif) -->

![Open Room DAW v1.0.0](docs/screenshot.png)

## macOS Requirements

- **Operating System:** macOS 14.0 (Sonoma) or later (`LSMinimumSystemVersion: 14.0`)
- **Architecture:** Apple Silicon (`arm64`) and Intel (`x86_64`) — distributed as a Universal binary
- **Audio & MIDI:** CoreAudio (uses the macOS default audio output device; target 256-frame buffer / ~5.3 ms @ 48 kHz) and CoreMIDI (USB, Bluetooth, and virtual IAC Bus inputs)
- **Code Signing:** Ad-hoc signed (`codesign --sign -`, not Apple-notarized); requires one-time Gatekeeper approval on first launch
- **Building from Source (optional):** Swift 6.0+ toolchain (`swift-tools-version: 6.0`) / Xcode Command Line Tools on macOS 14.0+

## Stack (Apple Silicon + Intel Universal)
- **Audio Engine (`OpenRoomDSP`)**: Pure C++20 over CoreAudio (`AudioUnit` HAL, target 256 frames / ~5.3 ms @ 48 kHz), lock-free SPSC ring buffers, zero heap allocations / zero locks on the audio thread.
- **UI Layer (`OpenRoomApp`)**: Native SwiftUI + AppKit + Metal-backed `Canvas` for 60/120 fps waveforms, meters, piano roll, and arrangement grids.
- **Distribution**: Free ad-hoc signed `.app` packaged into a Universal macOS `.dmg` (no paid Apple Developer account required).
- **License**: MIT.

## Implemented Phases
- **Phase 1:** Real-time CoreAudio C++20 engine, sample-accurate Transport (`Bar:Beat:Step`, `PPQ`), PAT/SONG, BPM/Tap Tempo, Time Signatures, Countdown, 4 Metronome clicks, lock-free Oscilloscope & Peak Meters, Open Room UI shell, Universal `.dmg` builder (`scripts/build_dmg.sh`).
- **Phase 2:** Real disk **Browser** with Factory Sample Pack (`OR_Punch_Kick`, `Glass_Clap`, `Closed/Open Hat`, `808 Sub`), custom user folders, Favorites, Drag & Drop, and single-click **Instant Sample Audition** with live waveform playhead; full **Channel Rack & Step Sequencer** (16/32/64 steps, polyrhythm, drag-painting, Fill 2/4/8, Euclidean Advanced Fill, Global Swing + Swing Mix, Cut/Cut-By Groups, slide-out **Graph Editor** for Velocity/Note Pitch/Pan/Release/Mod X/Fine Pitch/Shift); real-time C++20 **Sampler** (ExtAudioFile WAV/AIFF/FLAC/MP3/M4A, trim, reverse, normalize, DAHDSR, SVF filter) and **3xOsc** synthesizer (6 waveforms, Coarse/Fine/Pan/Detune/Invert, AM Ring Mod, presets).
- **Phase 3:** Full **Piano Roll** with C++20 exact-beat note engine & real-time **Slide Note** (pitch/velocity/pan glide) and **Porta** DSP on both Sampler (808 glides) and 3xOsc; Draw/Paint/Delete/Mute/Slice/Select/Chord Stamp tools, double-click Note Properties, Color Groups 1–16, **Ghost Channels**, **Scale Highlighting + Snap to Scale**, Top Minimap, Note Events lane (Velocity/Pan/Release/Mod X/Mod Y/Fine Pitch), Undo/Redo, and Piano Roll Tools (Chopper `⌥U`, Strum `⌥S`, Arpeggiator `⌥A`, Randomizer `⌥R`, Humanizer, Quantize `⌥Q`, Legato `⌘L`, Transpose, Flip H/V).
- **Phase 4:** Full **Playlist** arrangement & real-time C++20 **SONG** mode engine (expandable to 200+ tracks, **Pattern / Audio / Automation Clips**, left **Picker Panel**, Draw/Paint/Delete/Mute/Slip/Slice/Select tools, Audio Fade In/Out + automatic Crossfade + Gain + Reverse + Normalize + Time-Stretch rate, 8-curve **Automation Clips** driving Master Vol/Pitch/BPM/Filter live, clickable **Time Markers** & timeline seek, Browser Drag & Drop).
- **Phase 5:** Full 126-channel **Mixer** (`Master` + **125 Inserts** with Left/Center/Right docking, live stereo peak meters, Faders, Pan, Stereo Separation, Polarity Reverse, Swap L/R, built-in 3-Band Track EQ, **PDC**, **Sends & Sidechain** routing, **10 FX Slots/track** with Wet/Dry & Bypass) + 5 built-in C++20 FX with dedicated Plugin Windows: **Parametric EQ 2** (7 bands + live 16-band spectrum heatmap), **Compressor & Limiter** (Sidechain + live Gain Reduction graph), **Reverb 2**, **Delay 3** (Tempo-Synced Stereo & Ping-Pong), and **WaveShaper / Distortion**.
- **Phase 6:** Advanced Instruments, Creative FX & Studio Tools: **Open Synth** (Wavetable + FM + Unison 1–5 + Sub + Multi-Mode Filter + LFO + Drive + 6 presets), **Drum Pad Rack / FPC** (16 sample pads with drag & drop, per-pad pitch/gain/pan/choke), **Loop Slicer** (auto transient/grid slicing + `Dump → Piano Roll`), **Layer** (multi-channel unison & split-zone triggering), **Modulation FX** (Chorus / Flanger / Phaser), **Gross Beat** (beat-synced Time/Volume Modulator: Half-Time, Tape Stop, Stutter, Reverse, Scratch, Sidechain Pump, Trance Gate), **Edison** Audio Recorder & Editor (live Master capture, trim, fade, normalize, reverse, export to Playlist/Sampler), and **Studio Analyzers** (Vectorscope, Phase Correlation, Spectrometer, Momentary LUFS, Chromatic Tuner).
- **Phase 7:** Pro Ecosystem & I/O: **AUv2/AUv3 & VST3 Plugin Manager** (`AVAudioUnitComponentManager` + native AudioUnit editor window hosting + macOS VST3 bundle scanner), **CoreMIDI + MIDI Learn** (auto-connect USB/Bluetooth/IAC MIDI inputs, real-time CC knob mapping), **`.orp` Project Save / Load** (ZIP + JSON archive + automatic 5-minute backups), and deterministic **Offline Multi-Format Audio Export** (WAV 16/24/32-bit Float, FLAC, M4A AAC + **Split Mixer Tracks** stem export).
- **Phase 8 (`v1.0.0`):** Authentic minimalist matte FL Studio UI redesign (zero liquid glass, zero neon glow, zero blurred orbs, crisp 1px hardware slate chrome & classic steel-grey/terracotta step sequencer), real-time 24-voice + multi-FX stress profiling (< 5.33 ms RT budget), and Universal macOS `.dmg` release.

## Known Limitations

- **macOS Only & Ad-Hoc Signed:** Built exclusively for macOS 14.0+ (no Windows or Linux builds). The release `.dmg` is ad-hoc signed rather than Apple-notarized, so macOS Gatekeeper requires one-time manual approval on first launch.
- **External Plugins (AU / VST3):**
  - **AUv2 / AUv3:** Plugins are scanned, instantiated out-of-process, and opened in native floating macOS windows (`NSPanel`), but are not yet routed inline through the C++20 DSP mixer graph.
  - **VST3:** Bundles in `/Library/Audio/Plug-Ins/VST3` and `~/Library/Audio/Plug-Ins/VST3` are discovered and verified only; inline audio processing and native VST3 editor hosting are not yet implemented.
- **Audio Device Selection & External Input Recording:** Audio output always targets the macOS default system output device (`kAudioHardwarePropertyDefaultOutputDevice`). In-app audio device switching and live microphone / line-in recording are not yet implemented (**Edison** records from the internal Master output bus).
- **Project Save / Load (`.orp`):** Saving and loading restores transport/global settings, patterns, channels (steps, Piano Roll notes, and sample paths), MIDI Learn mappings, and the first 20 mixer tracks (`Master` + Inserts `1–19`), but does not yet restore Playlist clips/markers, mixer FX chains/parameters, or per-channel synth/sampler patch settings.
- **Fixed Real-Time DSP Pool Capacities:** To maintain zero allocations on the audio thread, the engine enforces fixed limits: up to 32 channels, 64 steps per channel, 512 Piano Roll notes per channel, 64 Playlist audio clips, 32 automation clips, 32 simultaneous built-in FX instances across the mixer, and manual PDC (up to 2,047 samples) on tracks `0–15` (`Master` + Inserts `1–15`).
- **Offline Audio Export Formats:** Supports WAV (16-bit, 24-bit, 32-bit Float), FLAC, and M4A (AAC) with optional Split Mixer Tracks; MP3 and OGG export are not included.

## Build & Run
```bash
# Run DSP unit tests
swift run OpenRoomDSPTests

# Build and run locally
swift run OpenRoom

# Build Universal Release .app & .dmg (Apple Silicon + Intel)
chmod +x scripts/build_dmg.sh
./scripts/build_dmg.sh

# Fast native-only .dmg build (current Mac architecture only)
./scripts/build_dmg.sh --native-only
```
