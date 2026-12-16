# Open Room Project

Open-source macOS DAW inspired by **FL Studio**, built with a clean matte dark-slate native macOS UI and a strictly real-time safe **C++20 CoreAudio DSP Engine**.

![Open Room DAW v1.0.0](docs/screenshot.png)

## Stack (Apple Silicon + Intel Universal)
- **Audio Engine (`OpenRoomDSP`)**: Pure C++20 over CoreAudio (`AudioUnit` HAL, target 256 frames / ~5.3 ms @ 48 kHz), lock-free SPSC ring buffers, zero heap allocations / zero locks on the audio thread.
- **UI Layer (`OpenRoomApp`)**: Native SwiftUI + AppKit + Metal-backed `Canvas` for 60/120 fps waveforms, meters, piano roll, and arrangement grids.
- **Distribution**: Free ad-hoc signed `.app` packaged into a Universal macOS `.dmg` (no paid Apple Developer account required).
- **License**: MIT.

## Implemented Phases
- **Phase 1:** Real-time CoreAudio C++20 engine, sample-accurate Transport (`Bar:Beat:Step`, `PPQ`), PAT/SONG, BPM/Tap Tempo, Time Signatures, Countdown, 4 Metronome clicks, lock-free Oscilloscope & Peak Meters, Open Room Glass UI shell, Universal `.dmg` builder (`scripts/build_dmg.sh`).
- **Phase 2:** Real disk **Browser** with Factory Sample Pack (`OR_Punch_Kick`, `Glass_Clap`, `Closed/Open Hat`, `808 Sub`), custom user folders, Favorites, Drag & Drop, and single-click **Instant Sample Audition** with live waveform playhead; full **Channel Rack & Step Sequencer** (16/32/64 steps, polyrhythm, drag-painting, Fill 2/4/8, Euclidean Advanced Fill, Global Swing + Swing Mix, Cut/Cut-By Groups, slide-out **Graph Editor** for Velocity/Note Pitch/Pan/Release/Mod X/Fine Pitch/Shift); real-time C++20 **Sampler** (ExtAudioFile WAV/AIFF/FLAC/MP3/M4A, trim, reverse, normalize, DAHDSR, SVF filter) and **3xOsc** synthesizer (6 waveforms, Coarse/Fine/Pan/Detune/Invert, AM Ring Mod, presets).
- **Phase 3:** Full **Piano Roll** with C++20 exact-beat note engine & real-time **Slide Note** (pitch/velocity/pan glide) and **Porta** DSP on both Sampler (808 glides) and 3xOsc; Draw/Paint/Delete/Mute/Slice/Select/Chord Stamp tools, double-click Note Properties, Color Groups 1–16, **Ghost Channels**, **Scale Highlighting + Snap to Scale**, Top Minimap, Note Events lane (Velocity/Pan/Release/Mod X/Mod Y/Fine Pitch), Undo/Redo, and Piano Roll Tools (Chopper `⌥U`, Strum `⌥S`, Arpeggiator `⌥A`, Randomizer `⌥R`, Humanizer, Quantize `⌥Q`, Legato `⌘L`, Transpose, Flip H/V).
- **Phase 4:** Full **Playlist** arrangement & real-time C++20 **SONG** mode engine (expandable to 200+ tracks, **Pattern / Audio / Automation Clips**, left **Picker Panel**, Draw/Paint/Delete/Mute/Slip/Slice/Select tools, Audio Fade In/Out + automatic Crossfade + Gain + Reverse + Normalize + Time-Stretch rate, 8-curve **Automation Clips** driving Master Vol/Pitch/BPM/Filter live, clickable **Time Markers** & timeline seek, Browser Drag & Drop).
- **Phase 5:** Full 126-channel **Mixer** (`Master` + **125 Inserts** with Left/Center/Right docking, live stereo peak meters, Glass Faders, Pan, Stereo Separation, Polarity Reverse, Swap L/R, built-in 3-Band Track EQ, **PDC**, **Sends & Sidechain** routing, **10 FX Slots/track** with Wet/Dry & Bypass) + 5 built-in C++20 FX with dedicated Glass Plugin Windows: **Parametric EQ 2** (7 bands + live 16-band spectrum heatmap), **Compressor & Limiter** (Sidechain + live Gain Reduction graph), **Reverb 2**, **Delay 3** (Tempo-Synced Stereo & Ping-Pong), and **WaveShaper / Distortion**.
- **Phase 6:** Advanced Instruments, Creative FX & Studio Tools: **Open Synth** (Wavetable + FM + Unison 1–5 + Sub + Multi-Mode Filter + LFO + Drive + 6 presets), **Drum Pad Rack / FPC** (16 sample pads with drag & drop, per-pad pitch/gain/pan/choke), **Loop Slicer** (auto transient/grid slicing + `Dump → Piano Roll`), **Layer** (multi-channel unison & split-zone triggering), **Modulation FX** (Chorus / Flanger / Phaser), **Gross Beat** (beat-synced Time/Volume Modulator: Half-Time, Tape Stop, Stutter, Reverse, Scratch, Sidechain Pump, Trance Gate), **Edison** Audio Recorder & Editor (live Master capture, trim, fade, normalize, reverse, export to Playlist/Sampler), and **Studio Analyzers** (Vectorscope, Phase Correlation, Spectrometer, Momentary LUFS, Chromatic Tuner).
- **Phase 7:** Pro Ecosystem & I/O: **AUv2/AUv3 & VST3 Plugin Manager** (`AVAudioUnitComponentManager` + native AudioUnit editor window hosting + macOS VST3 bundle scanner), **CoreMIDI + MIDI Learn** (auto-connect USB/Bluetooth/IAC MIDI inputs, real-time CC knob mapping), **`.orp` Project Save / Load** (ZIP + JSON archive + automatic 5-minute backups), and deterministic **Offline Multi-Format Audio Export** (WAV 16/24/32-bit Float, FLAC, M4A AAC + **Split Mixer Tracks** stem export).
- **Phase 8 (`v1.0.0`):** Authentic minimalist matte FL Studio UI redesign (zero liquid glass, zero neon glow, zero blurred orbs, crisp 1px hardware slate chrome & classic steel-grey/terracotta step sequencer), real-time 24-voice + multi-FX stress profiling (< 5.33 ms RT budget), and final Universal macOS release (`OpenRoom-1.0.0-macOS-Universal.dmg`).

## Build & Run
```bash
# Run DSP unit tests
swift run OpenRoomDSPTests

# Build and run locally
swift run OpenRoom

# Build Universal Release .app & .dmg (Apple Silicon + Intel)
chmod +x scripts/build_dmg.sh
./scripts/build_dmg.sh
```
