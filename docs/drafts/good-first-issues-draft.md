> **[DRAFT — FOR REVIEW ONLY / NOT PUBLISHED]**
> These `good first issue` proposals were drafted directly from the `open-room` codebase (`v1.0.0`, commit `5955047`).
> **Do not auto-create:** review, edit, and manually open only the issues you approve.

# Proposed `good first issues` (Draft)

All labels below match existing labels in `taaytiamtony/open-room` (`good first issue`, `enhancement`, `accessibility`, `documentation`, `help wanted`).

---

## Draft Issue 1: GitHub Actions CI for macOS Build & DSP Tests

- **Proposed Labels:** `good first issue`, `enhancement`
- **Rationale:** There is currently no `.github/workflows/` directory, so contributors have no automated PR checks.

```markdown
Title: Add GitHub Actions CI workflow for macOS build and DSP tests

### Summary
The repository does not yet have a `.github/workflows/` CI configuration. Adding a basic macOS CI workflow will automatically verify pull requests by building the app and running the C++20 DSP test suite.

### Where to look
- `Package.swift`
- `Tests/OpenRoomDSPTests/main.swift`
- `README.md` (Build & Run commands)

### Proposed Scope
1. Create `.github/workflows/ci.yml` triggered on `push` to `main` and `pull_request`.
2. Run on `macos-15` (or `macos-14`) with:
   - `swift build`
   - `swift run OpenRoomDSPTests`
3. Optionally cache `.build` or verify `scripts/build_dmg.sh --native-only` in a separate/manual job.

### Acceptance Criteria
- [ ] Workflow runs cleanly on a GitHub-hosted macOS runner.
- [ ] Failing DSP assertions fail the CI check (non-zero exit code).
- [ ] Optionally add a CI status badge to `README.md`.
```

---

## Draft Issue 2: Remove Unused Phase 1 Views & Extract `PluginPickerOverlayView`

- **Proposed Labels:** `good first issue`, `enhancement`
- **Rationale:** Lines 1–583 of `Sources/OpenRoomApp/Views/PlaceholderModules.swift` (`ChannelRackModuleView`, `PlaylistModuleView`, `PianoRollModuleView`, `MixerModuleView`) are unused legacy Phase 1 preview stubs; only `PluginPickerOverlayView` (lines 586–698) is referenced (`Sources/OpenRoomApp/Views/MainWorkspaceView.swift`, line 33).

```markdown
Title: Remove unused Phase 1 preview views in PlaceholderModules.swift and extract PluginPickerOverlayView

### Summary
`Sources/OpenRoomApp/Views/PlaceholderModules.swift` still contains ~580 lines of legacy Phase 1 preview views (`ChannelRackModuleView`, `PlaylistModuleView`, `PianoRollModuleView`, `MixerModuleView`) that are no longer referenced anywhere in the app. Only `PluginPickerOverlayView` (lines 586–698) is still used by `MainWorkspaceView.swift`.

### Where to look
- `Sources/OpenRoomApp/Views/PlaceholderModules.swift`
- `Sources/OpenRoomApp/Views/MainWorkspaceView.swift` (line 33)

### Proposed Scope
1. Move `PluginPickerOverlayView` into its own file `Sources/OpenRoomApp/Views/PluginPickerOverlayView.swift`.
2. Delete `Sources/OpenRoomApp/Views/PlaceholderModules.swift`.
3. Verify no broken references remain and that F8 (Plugin Picker) still opens and inserts generators/effects normally.

### Acceptance Criteria
- [ ] `PlaceholderModules.swift` is deleted.
- [ ] `PluginPickerOverlayView` lives in its own file under `Sources/OpenRoomApp/Views/`.
- [ ] `swift build` and `swift run OpenRoomDSPTests` succeed without new warnings.
```

---

## Draft Issue 3: Add DSP Unit Tests for Parametric EQ 2, WaveShaper, and Delay 3

- **Proposed Labels:** `good first issue`, `enhancement`, `help wanted`
- **Rationale:** `Tests/OpenRoomDSPTests/main.swift` has no dedicated tests for `OR_FX_PARAMETRIC_EQ` or `OR_FX_WAVESHAPER`, and `OR_FX_DELAY` is only exercised inside the stress profile without verifying delayed echoes or ping-pong stereo behavior. Line 49 also still prints `Phase 1 + Phase 2`.

```markdown
Title: Add DSP unit tests for Parametric EQ 2, WaveShaper, and Delay 3

### Summary
`Tests/OpenRoomDSPTests/main.swift` currently covers Reverb, Sidechain Compression, Modulation, and Gross Beat, but `OR_FX_PARAMETRIC_EQ` and `OR_FX_WAVESHAPER` have no dedicated unit tests, and `OR_FX_DELAY` is only exercised inside the RT stress test without verifying delayed echo tails or ping-pong stereo behavior.

### Where to look
- `Tests/OpenRoomDSPTests/main.swift`
- `Sources/OpenRoomDSP/AudioEffects.hpp`
- `Sources/OpenRoomDSP/include/openroom_dsp.h` (`OR_FX_PARAMETRIC_EQ`, `OR_FX_WAVESHAPER`, `OR_FX_DELAY`)

### Proposed Scope
Add focused offline-render tests in `Tests/OpenRoomDSPTests/main.swift`:
1. **Parametric EQ 2**: verify finite output, bypass equivalence, and measurable energy change when boosting/cutting a frequency band.
2. **WaveShaper**: verify drive/saturation alters waveform amplitude/harmonics while remaining bounded and finite, and respects `bypass` / `wet_dry = 0`.
3. **Delay 3**: verify a short note produces delayed wet echoes after note-off and that `dly_ping_pong = true` creates L/R stereo difference.
4. Update the outdated test suite banner on line 49 (`Phase 1 + Phase 2`).

### Acceptance Criteria
- [ ] Dedicated tests for Parametric EQ 2, WaveShaper, and Delay 3 added.
- [ ] `swift run OpenRoomDSPTests` passes with 0 failures.
- [ ] No real-time audio-thread rules violated (no heap allocations or locks in DSP code).
```

---

## Draft Issue 4: Add VoiceOver Accessibility Labels to Core Controls

- **Proposed Labels:** `good first issue`, `accessibility`
- **Rationale:** The repository already has an `accessibility` label, yet there are currently zero `.accessibility*` modifiers across `Sources/`. Updating `GlassKnob` and `GlassIconButton` in `GlassControls.swift` improves VoiceOver support across the entire UI at once.

```markdown
Title: Add VoiceOver accessibility labels and adjustable actions to GlassKnob and GlassIconButton

### Summary
Core reusable controls in `Sources/OpenRoomApp/DesignSystem/GlassControls.swift` (`GlassKnob`, `GlassIconButton`, `GlassLED`) currently have no SwiftUI accessibility modifiers, making icon-only transport controls and rotary knobs unlabeled for VoiceOver users.

### Where to look
- `Sources/OpenRoomApp/DesignSystem/GlassControls.swift`
- `Sources/OpenRoomApp/Views/TopToolbarView.swift`

### Proposed Scope
1. In `GlassIconButton`: expose `tooltip` (or `label`) via `.accessibilityLabel(...)` and reflect `isActive` state via `.accessibilityAddTraits(.isSelected)` / `.accessibilityValue(...)`.
2. In `GlassKnob`: add `.accessibilityLabel(label)`, `.accessibilityValue(...)` using `valueFormatter`, and `.accessibilityAdjustableAction` for increment/decrement steps.
3. Add clear `.accessibilityLabel` to PAT/SONG mode buttons in `TopToolbarView.swift`.

### Acceptance Criteria
- [ ] Primary toolbar buttons and knobs announce meaningful labels and live values in macOS VoiceOver.
- [ ] No visual regressions to the matte slate UI.
```

---

## Draft Issue 5: Expand Piano Roll Scales & Chord Stamp Presets

- **Proposed Labels:** `good first issue`, `enhancement`
- **Rationale:** Self-contained Swift model additions in `Sources/OpenRoomApp/Models/PianoRollModels.swift` — an approachable entry point for musician-developers.

```markdown
Title: Expand MusicalScale and ChordStampType presets in Piano Roll

### Summary
`MusicalScale` (10 scales) and `ChordStampType` (11 chords) in `Sources/OpenRoomApp/Models/PianoRollModels.swift` cover the basics, but common modal scales and jazz/electronic chord extensions are missing.

### Where to look
- `Sources/OpenRoomApp/Models/PianoRollModels.swift` (`MusicalScale` lines 65–107, `ChordStampType` lines 109–139)

### Proposed Scope
1. Add additional scales to `MusicalScale` (e.g. `Lydian`, `Mixolydian`, `Locrian`, `Whole Tone`, `Diminished (Half-Whole)`, `Hirajoshi`).
2. Add additional chord stamps to `ChordStampType` (e.g. `Maj9`, `Min9`, `Dom9`, `m7b5 (Half-Dim)`, `Dim7`, `6th`, `m6`).
3. Verify each interval set maps cleanly in `contains(midi:root:)` and `snapMidi(_:root:)` and fits nicely in the Piano Roll toolbar menus.

### Acceptance Criteria
- [ ] New scales highlight and snap notes accurately across octaves.
- [ ] New chord stamps place expected MIDI intervals without overflowing `0...127`.
- [ ] `swift build` passes cleanly.
```

---

## Draft Issue 6: Register `.orp` File Association & Open Projects from Finder

- **Proposed Labels:** `good first issue`, `enhancement`
- **Rationale:** `Info.plist` generated by `scripts/build_dmg.sh` lacks `CFBundleDocumentTypes` for `.orp` files, `AppDelegate` does not implement `application(_:open:)`, and `AudioEngineBridge.swift` (lines 2343, 2358) uses deprecated `allowedFileTypes`.

```markdown
Title: Register .orp file association in Info.plist and handle opening projects from Finder

### Summary
Open Room saves projects as `.orp` archives, but `Info.plist` generated by `scripts/build_dmg.sh` does not declare `CFBundleDocumentTypes` / `UTExportedTypeDeclarations` for `.orp`, and `AppDelegate` does not handle `application(_:open:)`. Additionally, `NSSavePanel`/`NSOpenPanel` in `AudioEngineBridge.swift` still use deprecated `allowedFileTypes`.

### Where to look
- `scripts/build_dmg.sh` (lines 70–107, `Info.plist`)
- `Sources/OpenRoomApp/OpenRoomApp.swift` (`AppDelegate`)
- `Sources/OpenRoomApp/Bridge/AudioEngineBridge.swift` (lines 2340–2371)

### Proposed Scope
1. Add `CFBundleDocumentTypes` and `UTExportedTypeDeclarations` for the `.orp` extension (`com.openroom.project`) in `scripts/build_dmg.sh`.
2. Implement `application(_:open:)` in `AppDelegate` to load the opened `.orp` file via `AudioEngineBridge`.
3. Replace deprecated `allowedFileTypes` with `allowedContentTypes` (`UniformTypeIdentifiers`) in `saveProjectInteractive` and `loadProjectInteractive`.

### Acceptance Criteria
- [ ] Double-clicking a `.orp` file in Finder launches Open Room and loads the project.
- [ ] Save/Open dialogs work on macOS 14+ without deprecation warnings.
```

---

## Draft Issue 7: Sync Docs with v1.0.0 & Add `CONTRIBUTING.md` + Keyboard Shortcuts Reference

- **Proposed Labels:** `good first issue`, `documentation`
- **Rationale:** `docs/ARCHITECTURE.md` (line 25) still says `Phase 1 (Current)` and mentions `Glass UI shell`, `CLAUDE.md` still references `Glassmorphism UI`, and there is no `CONTRIBUTING.md` or consolidated keyboard shortcut table for shortcuts already implemented in `OpenRoomApp.swift`.

```markdown
Title: Update docs/ARCHITECTURE.md for v1.0.0 and add CONTRIBUTING.md + Keyboard Shortcuts reference

### Summary
Several documentation files still reference earlier development phases (`docs/ARCHITECTURE.md` marks Phase 1 as "Current" and mentions the old Glass UI shell), and new contributors do not yet have a `CONTRIBUTING.md` guide or a consolidated keyboard shortcuts table.

### Where to look
- `docs/ARCHITECTURE.md`
- `README.md`
- `CLAUDE.md`
- `Sources/OpenRoomApp/OpenRoomApp.swift` (keyboard shortcuts: Space, Esc, F5–F9, Option+F8, Option+U/S/A/R/Q, Cmd+L, Cmd+Z/Shift+Cmd+Z, Cmd+N/O/S/Shift+S/Shift+E/E/M/K/., typing keyboard piano)

### Proposed Scope
1. Update `docs/ARCHITECTURE.md` to reflect the completed v1.0.0 architecture and matte slate UI.
2. Add `CONTRIBUTING.md` covering prerequisites (macOS 14+, Swift 6), build/test commands (`swift run OpenRoomDSPTests`), and strict real-time audio-thread safety rules (zero allocations / zero locks).
3. Add a Keyboard Shortcuts table to `README.md` or `docs/SHORTCUTS.md`.

### Acceptance Criteria
- [ ] Documentation accurately matches v1.0.0 behavior and shortcuts.
- [ ] New contributors can follow `CONTRIBUTING.md` from clone to passing DSP tests.
```
