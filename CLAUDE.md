# Open Room — Project Guide

- **Stack:** C++20 real-time audio engine (`Sources/OpenRoomDSP`) + SwiftUI/AppKit native macOS Glassmorphism UI (`Sources/OpenRoomApp`).
- **Audio thread rule:** ZERO heap allocations, ZERO mutexes/locks, ZERO ObjC/Swift calls inside `AudioEngine::processBlock` or `renderCallback`. Communicate strictly via `std::atomic` and `LockFreeRingBuffer`.
- **Commands:**
  - DSP tests: `swift run OpenRoomDSPTests`
  - Debug build: `swift build`
  - Universal Release `.app` + ad-hoc signed `.dmg`: `./scripts/build_dmg.sh`
  - Fast native-only `.dmg`: `./scripts/build_dmg.sh --native-only`
- **Code language:** English for code, comments, UI labels, filenames, and commits.
