# Open Room Architecture & Real-Time Audio Design

## 1. Real-Time Threading Model

```
┌──────────────────────────────────────────────────────────────────────┐
│  Main / UI Thread (SwiftUI + AppKit NSVisualEffectView + Metal 120Hz) │
│  - Transport UI, Channel Rack, Piano Roll, Playlist, Mixer            │
│  - Reads atomic ORTelemetry snapshot @ 60Hz                           │
│  - Drains SPSC scopeRing_ for Oscilloscope / Peak Meters              │
└───────────────┬─────────────────────────────────────────▲─────────────┘
                │ std::atomic params                      │ lock-free
                │ + SPSC commandQueue_ (NoteOn/Off/Seek)  │ telemetry &
                ▼                                         │ scopeRing_
┌──────────────────────────────────────────────────────────────────────┐
│  CoreAudio HAL Real-Time Thread (C++20 OpenRoomDSP, < 6 ms latency)   │
│  - ZERO heap allocations (no new/malloc/std::vector growth)           │
│  - ZERO mutexes / locks / ObjC / Swift runtime calls                  │
│  - Sample-accurate PPQ transport clock + Metronome + Synths + Mixer   │
└──────────────────────────────────────────────────────────────────────┘
```

## 2. Roadmap Across 8 Phases

- **Phase 1 (Current):** Repo structure, C++20 CoreAudio RT-safe engine, lock-free SPSC ring buffers, Transport/Metronome/Countdown/Tap Tempo, Typing-Keyboard-to-Piano preview synth, Open Room Glass UI shell, Universal `.app` + ad-hoc `.dmg` builder (`scripts/build_dmg.sh`).
- **Phase 2:** Browser with real disk scanning & instant sample audition, full Channel Rack & Step Sequencer (Graph Editor, Swing, Cut Groups, Euclidean Fill), Sampler & 3xOsc in C++20.
- **Phase 3:** Full Piano Roll (Draw/Paint/Slice/Mute/Select, Velocity/Pan/Release/Fine Pitch lanes, Slide & Porta notes, Ghost Channels, Scale Highlighting, Chopper/Strum/Arp/Randomizer/Quantize).
- **Phase 4:** Full Playlist (200+ tracks, Pattern/Audio/Automation clips, Fade/Crossfade, Time-stretching, Slip/Slice, Time Markers, Picker Panel).
- **Phase 5:** 125-channel Mixer with routing/sends/sidechain, 10 FX slots, PDC, and built-in DSP FX (Parametric EQ 2, Limiter/Compressor, Reverb 2, Delay 3, WaveShaper).
- **Phase 6:** Advanced instruments & utilities (Open Synth Wavetable+FM, Drum Pad Rack, Loop Slicer, Gross Beat time/volume modulator, Edison recorder/editor, Analyzers).
- **Phase 7:** AUv2/AUv3 & VST3 plugin hosting, CoreMIDI + MIDI Learn, `.orp` project save/load (ZIP+JSON), offline multi-format export (WAV/FLAC/MP3/OGG + Split Mixer Tracks).
- **Phase 8:** Real-time audio profiling, stress testing, UI polish, and release `OpenRoom.dmg`.
