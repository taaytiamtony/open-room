---
status: draft
published: false
review_required: true
target_repo: https://github.com/taaytiamtony/open-room
---

# [DRAFT] План продвижения Open Room DAW и черновики публикаций (на согласование)

> [!IMPORTANT]
> **STATUS: DRAFT / ЧЕРНОВИК НА СОГЛАСОВАНИЕ.**
> **Ничего не опубликовано и не отправлено на внешние площадки.** Все площадки, ограничения и тексты ниже подготовлены исключительно для согласования. Все формулировки сверены с фактическим кодом репозитория [open-room](https://github.com/taaytiamtony/open-room) (тег `v1.0.0`).

---

## 1. Фактический аудит проекта и демо (что реально готово, а что нет)

### Что уже готово и подтверждено в репозитории
- **Репозиторий и лицензия:** [github.com/taaytiamtony/open-room](https://github.com/taaytiamtony/open-room), лицензия **MIT** ([LICENSE](../LICENSE)).
- **Релиз `v1.0.0`:** [releases/tag/v1.0.0](https://github.com/taaytiamtony/open-room/releases/tag/v1.0.0) с готовым бинарным артефактом `OpenRoom-1.0.0-macOS-Universal.dmg` (~5.1 МБ, Universal `arm64` + `x86_64`, macOS 14.0+).
- **Сборка из исходников и тесты:** `swift run OpenRoom`, `swift run OpenRoomDSPTests`, сборка DMG через [scripts/build_dmg.sh](../scripts/build_dmg.sh).
- **Статический скриншот:** [docs/screenshot.png](screenshot.png) — актуальный скриншот тёмного матового UI (Browser, Playlist, Channel Rack, Piano Roll, Mixer).
- **Реализованный стек и функции (подтверждено по коду):**
  - C++20 CoreAudio (`AudioUnit` HAL) движок `OpenRoomDSP` (цель 256 frames / ~5.3 мс @ 48 кГц, lock-free SPSC ring buffers, `-fno-exceptions`, без аллокаций и мьютексов в audio thread).
  - Нативный UI на SwiftUI + AppKit + Metal-backed `Canvas`.
  - Channel Rack / Step Sequencer (16/32/64 шага, polyrhythm, swing, Cut/Cut-By, Euclidean fill, Graph Editor).
  - Piano Roll (Slide/Porta notes, Chord Stamp, Ghost Channels, Scale Highlighting, Chopper/Strum/Arp/Randomizer/Quantize/Legato).
  - Playlist (SONG mode, Pattern / Audio / Automation clips, Picker Panel, Time Markers).
  - 126-канальный Mixer (Master + 125 Inserts, Sends/Sidechain, 10 FX slots, 3-band EQ, PDC) и встроенные C++20-эффекты (Parametric EQ 2, Compressor/Limiter, Reverb 2, Delay 3, WaveShaper, Modulation FX, Gross Beat).
  - Встроенные инструменты и утилиты: Sampler (`ExtAudioFile`), 3xOsc, Open Synth (Wavetable + FM + Unison), Drum Pad Rack (FPC), Loop Slicer, Layer, Edison, Studio Analyzers.
  - CoreMIDI-вход + MIDI Learn CC ([CoreMIDIManager.swift](../Sources/OpenRoomApp/Services/CoreMIDIManager.swift)).
  - Сохранение/загрузка проектов `.orp` (ZIP + JSON + автобэкапы, [ProjectSerializer.swift](../Sources/OpenRoomApp/Services/ProjectSerializer.swift)).
  - Офлайн-экспорт WAV (16/24/32-bit float), FLAC, M4A (AAC) + Split Mixer Tracks ([AudioExporter.swift](../Sources/OpenRoomApp/Services/AudioExporter.swift)).

### Критические ограничения и пробелы (НЕ выдумывать в постах!)
> [!WARNING]
> **1. Видео- или GIF-демо со звуком ещё НЕ записано.**
> В репозитории есть только статический скриншот [docs/screenshot.png](screenshot.png) и `.dmg`. Для площадок вроде Show HN, KVR, r/AudioProgramming, r/SwiftUI и r/macapps короткое видео (30–60 секунд со звуком) критически повышает доверие. В черновиках ниже места для демо явно помечены заглушкой `[NOT RECORDED YET ...]`.

> [!WARNING]
> **2. Внешние плагины AUv2/AUv3 и VST3 — НЕ полноценный inline-хостинг в микшере.**
> По коду [PluginHostManager.swift](../Sources/OpenRoomApp/Services/PluginHostManager.swift):
> - **AUv2/AUv3:** сканирует установленные Audio Units через `AVAudioUnitComponentManager`, инстанцирует выбранный AU и открывает его нативное окно (`NSPanel`), но `activeAudioUnit` пока не встроен в C++20 DSP-граф микшера.
> - **VST3:** выполняет только сканирование и проверку `.vst3`-бандлов в системных директориях, без загрузки/обработки аудио.
> **Вывод:** ни в одном посте нельзя обещать «полноценную поддержку VST3/AU в микшере». В черновиках это сформулировано честно (упор на встроенные C++20 инструменты/FX + честная пометка о текущем статусе AU/VST3).

> [!NOTE]
> **3. Ad-hoc подпись без Apple Notarization (Gatekeeper).**
> Релизный `.dmg` подписан ad-hoc (`codesign --sign -`, без платного Apple Developer ID). Пользователям macOS потребуется `Right-Click → Open` / `Privacy & Security → Open Anyway` или `xattr -cr "/Applications/Open Room.app"`.
> **Рекомендация до старта публикаций:** вынести краткий блок *«macOS Gatekeeper / Unsigned build»* прямо в верхнюю часть [README.md](../README.md) (сейчас он есть только в `HOW_TO_OPEN.txt` внутри DMG), а также обновить устаревшую строку `Phase 1 (Current)` в [docs/ARCHITECTURE.md](ARCHITECTURE.md) и уточнить формулировку по AU/VST3 в README — техническая аудитория HN и KVR сразу проверяет исходники.

### Что рекомендуется записать для демо (30–60 секунд со звуком)
1. **0:00–0:15:** Включить воспроизведение паттерна в Channel Rack (показать step sequencer + живой meter/oscilloscope + индикатор CPU/latency).
2. **0:15–0:30:** Открыть Piano Roll, нарисовать/сдвинуть ноту со Slide (808 glide) — слышный отклик в реальном времени.
3. **0:30–0:45:** Переключиться в Mixer, открыть Parametric EQ 2 или Gross Beat, покрутить параметр на лету.
4. **0:45–0:60:** Переключить PAT → SONG в Playlist, показать общую аранжировку и окно Export Audio.

---

## 2. Матрица площадок и проверенных правил

| Категория | Площадка | Статус / формат входа | Ключевые проверенные правила и ограничения |
|---|---|---|---|
| **Show HN** | **Hacker News (Show HN)**<br>`news.ycombinator.com/submit` | **Рекомендовано (Приоритет 1)** | Префикс строго `Show HN:`; прямая ссылка на GitHub (без лендингов/регистраций); проект должен запускаться прямо сейчас; без кликбейта и «просьб апвоутнуть»; автор обязан быть в комментариях и оставить стартовый комментарий с техдеталями и честными ограничениями (включая ad-hoc подпись). |
| **DAW / Audio Dev** | **KVR Audio — New Developer Product Announcements**<br>`kvraudio.com/forum` | **Рекомендовано (Приоритет 1)** | Новые разработчики **обязаны** публиковать анонс только в разделе *New Developer Product Announcements*. Публикация в *Hosts & Applications* или *DSP and Plugin Development* **запрещена** до ~12 месяцев активной истории на KVR. Нужна честная спецификация без завышенных обещаний. |
| **DAW / Audio Dev** | **r/AudioProgramming**<br>`reddit.com/r/AudioProgramming` | **Рекомендовано** | Прямой маркетинг/ссылки на скачивание в основной ленте запрещены. Два легальных пути: (А) **Weekly Self-Promo / Project Sharing Thread** для анонса; (Б) **основная лента** — только как глубокий технический разбор архитектуры (C++20 CoreAudio lock-free SPSC + SwiftUI) с раскрытием авторства. Строгая модерация low-effort/AI-постов. |
| **DAW / Audio Dev** | **The Audio Programmer Discord**<br>`#showcase` / `#projects` | **Рекомендовано** | Публиковать только в профильном showcase-канале; обязательно указать стек (C++20 / CoreAudio / SwiftUI), лицензию (MIT), контекст и какой фидбек нужен. Проверить закреплённые правила канала перед отправкой. |
| **macOS / Swift** | **r/SwiftUI**<br>`reddit.com/r/SwiftUI` | **Рекомендовано (Приоритет 1)** | **Rule 2:** разрешена публикация **только open-source приложений** с открытым кодом (GitHub). **Rule 1:** пост должен фокусироваться на реализации в SwiftUI (рендеринг `Canvas`/Metal, интеграция с C++20/AppKit), а не быть общим рекламным постом. |
| **macOS / Swift** | **r/MacOS**<br>`reddit.com/r/MacOS` | **Рекомендовано (только по субботам)** | **Developer Saturday:** самопродвижение разрешено **исключительно в субботу (00:00–23:59 UTC)**, не чаще 1 раза в неделю. В другие дни посты удаляются без предупреждения. Обязательно явное раскрытие авторства и содержательное описание. |
| **macOS / Swift** | **r/macapps**<br>`reddit.com/r/macapps` | **С осторожностью (проверить через Modmail)** | Префикс **`[OS]`** в заголовке, flair **`Free`**, обязательное раскрытие авторства, лимит **1 пост за 30 дней**, ссылка только на официальный GitHub. **Риск:** для внешних скачиваний в основной ленте часто требуют notarized binary + проверку доверия/возраста аккаунта (60+ дней / 200+ кармы для комментариев). С ad-hoc DMG лучше предварительно уточнить в Modmail. |
| **macOS / Swift** | **r/swift**<br>`reddit.com/r/swift` | **Условно (только при соблюдении Rule V)** | **Rule V (Self Promotion):** строго запрещено, если Reddit-аккаунту < 2 месяцев, в `r/swift` < 5 постов/комментариев или > 5% вашей активности — самопродвижение. **Rule I:** фокус строго на языке Swift (Swift/C++20 interop, SwiftPM, `@MainActor` + lock-free C ABI). |

### Площадки, которые проверены и **НЕ рекомендованы** (или требуют отдельного согласования)
- **Swift Forums — Community Showcase (`forums.swift.org`):** правила раздела **прямо запрещают** анонсы конечных приложений, написанных на Swift, если они не предоставляют переиспользуемый Swift API/библиотеку для разработчиков. (Имеет смысл только если отдельно вынести `OpenRoomDSP` как самостоятельный SwiftPM-пакет.)
- **r/WeAreTheMusicMakers** и **r/audioengineering:** практически нулевая толерантность к отдельным постам со своим софтом; только еженедельные треды (и то с риском удаления) либо предварительное разрешение через Modmail.
- **r/FL_Studio:** сабреддит посвящён исключительно FL Studio; промо сторонней DAW (даже вдохновлённой FL) рискует быть удалено за off-topic / self-promotion — без предварительного согласования в Modmail публиковать не стоит.
- **Gearspace:** запрещён «hit-and-run» маркетинг с нового аккаунта; для анонсов нужен либо статус активного участника, либо профильный раздел для разработчиков/новых продуктов.
- **r/opensource (бонусный вариант):** MIT `LICENSE` есть (Rule 4 соблюдён), но действует правило <10% самопродвижения (Rule 2) и жёсткий запрет на AI-generated проекты (Rule 3) — использовать только с активного аккаунта и при готовности отвечать за код.

---

## 3. Адресные черновики публикаций (на согласование)

> Все черновики написаны на английском языке под стандарты соответствующих международных площадок. В квадратных скобках `[...]` указаны места, куда нужно подставить демо/ссылку или уточнить детали перед публикацией.

---

### Черновик 1 — Hacker News (Show HN)

- **Куда:** `https://news.ycombinator.com/submit`
- **URL:** `https://github.com/taaytiamtony/open-room`
- **Когда публиковать:** будний день, ~14:00–17:00 UTC (утро в США), когда вы сможете 2–3 часа отвечать на комментарии.
- **Заголовок (без маркетинговых эпитетов):**
  ```text
  Show HN: Open Room – Open-source macOS DAW in C++20 CoreAudio and SwiftUI
  ```
- **Первый комментарий автора (опубликовать сразу после сабмита):**
  ```text
  Hi HN, I built Open Room, an open-source (MIT) macOS DAW inspired by FL Studio's pattern/playlist workflow, using a C++20 CoreAudio DSP engine and a native SwiftUI/AppKit interface.

  Repo: https://github.com/taaytiamtony/open-room
  Universal macOS DMG (v1.0.0, Apple Silicon + Intel, macOS 14+): https://github.com/taaytiamtony/open-room/releases/tag/v1.0.0
  [OPTIONAL — ADD LINK ONLY AFTER RECORDING: Short demo video with audio: <URL>]

  Architecture & design notes:
  - Audio engine (OpenRoomDSP): Pure C++20 compiled with -O3 -fno-exceptions over CoreAudio AudioUnit HAL, targeting 256 frames (~5.3 ms @ 48 kHz). UI-to-DSP communication uses atomics and lock-free SPSC ring buffers, avoiding heap allocations and locks on the real-time audio thread.
  - UI layer (OpenRoomApp): Native SwiftUI + AppKit + Metal-backed Canvas for waveforms, meters, piano roll, and playlist timelines.
  - What is implemented in v1.0.0:
    - Channel Rack / Step Sequencer (16/32/64 steps, polyrhythm, swing, Cut/Cut-By, Euclidean fill, Graph Editor)
    - Piano Roll with Slide/Porta notes on Sampler & 3xOsc, Chord Stamp, Ghost Channels, Scale Highlighting
    - Playlist (SONG mode, Pattern / Audio / Automation clips, time markers)
    - 126-channel Mixer (Master + 125 Inserts, Sends/Sidechain, 10 FX slots/track, built-in 3-band EQ, PDC)
    - Built-in C++20 instruments & FX: Sampler, 3xOsc, Open Synth (wavetable + FM), Drum Pad Rack, Loop Slicer, Layer, Parametric EQ 2, Compressor/Limiter, Reverb 2, Delay 3, WaveShaper, Modulation FX, Gross Beat, Edison, and analyzers
    - CoreMIDI input + MIDI Learn CC, .orp (ZIP+JSON) project save/load, offline export (WAV 16/24/32f, FLAC, M4A + split mixer stems)

  Honest caveats / what is NOT done yet:
  - Third-party plugin hosting: right now the Plugin Manager scans installed AUv2/AUv3 and VST3 bundles and can instantiate AU plugins with their native UI window, but full inline audio-graph routing for AU/VST3 inside the C++20 mixer is not wired up yet. Today's usable workflow is built around the native C++20 instruments and FX.
  - Gatekeeper / signing: the release .dmg is ad-hoc signed (no paid Apple Developer notarization yet), so macOS will show an unverified developer prompt. You can either build from source (`swift run OpenRoom`), use Right-Click -> Open / Privacy & Security -> Open Anyway, or run `xattr -cr "/Applications/Open Room.app"`.

  You can also run the DSP test suite directly with `swift run OpenRoomDSPTests`. I'd really appreciate technical feedback on the real-time audio engine, Swift/C++20 bridge, and macOS UX.
  ```

---

### Черновик 2 — KVR Audio (`New Developer Product Announcements`)

- **Куда:** KVR Audio Forum → **New Developer Product Announcements** *(не в Hosts & Applications и не в DSP and Plugin Development!)*.
- **Вложения:** прикрепить [docs/screenshot.png](screenshot.png) + `[ПРИЛОЖИТЬ ССЫЛКУ НА 45–60с ВИДЕО-ДЕМО СО ЗВУКОМ ПОСЛЕ ЗАПИСИ]`.
- **Заголовок темы:**
  ```text
  [Free / MIT] Open Room v1.0.0 – Open-Source macOS DAW (C++20 CoreAudio + SwiftUI)
  ```
- **Текст поста:**
  ```text
  Hi everyone,

  I'm releasing v1.0.0 of **Open Room**, a free, open-source (MIT) macOS DAW inspired by pattern-based FL-style workflows, built from scratch with a C++20 CoreAudio DSP engine and a native SwiftUI/AppKit interface.

  **GitHub Repository:** https://github.com/taaytiamtony/open-room
  **Universal macOS Download (v1.0.0):** https://github.com/taaytiamtony/open-room/releases/tag/v1.0.0
  **Demo Video:** [NOT RECORDED YET — add YouTube/Vimeo link before posting, or remove this line and rely on screenshot + DMG]

  [EMBED docs/screenshot.png]

  ### Key Specs & Included Features
  - **Platform:** macOS 14.0+ (Universal Binary: Apple Silicon arm64 + Intel x86_64)
  - **Audio Engine:** Pure C++20 CoreAudio (AudioUnit HAL), targeting 256 frames (~5.3 ms @ 48 kHz), lock-free SPSC ring buffers, zero allocations/locks on the audio thread
  - **Sequencing & Arrangement:** Channel Rack (16/32/64 steps, polyrhythm, swing, Cut/Cut-By, Graph Editor), Piano Roll (Slide & Porta notes, Ghost Channels, Scale Highlighting, Chord Stamp, Chopper/Strum/Arp), Playlist (Pattern, Audio, and Automation clips)
  - **Mixer:** Master + 125 Inserts, Sends/Sidechain, 10 FX slots per track, built-in 3-band track EQ, PDC
  - **Built-in Instruments & Tools:** Sampler (WAV/AIFF/FLAC/MP3/M4A via ExtAudioFile), 3xOsc, Open Synth (Wavetable + FM + Unison), Drum Pad Rack (16 pads), Loop Slicer, Layer, Edison audio recorder/editor, Analyzers (Vectorscope, Phase Correlation, Spectrometer, Momentary LUFS, Tuner)
  - **Built-in FX:** Parametric EQ 2, Compressor/Limiter, Reverb 2, Delay 3, WaveShaper, Modulation FX (Chorus/Flanger/Phaser), Gross Beat-style Time/Volume modulator
  - **I/O & Projects:** CoreMIDI input + MIDI Learn CC, `.orp` (ZIP+JSON) project files, offline export (WAV 16/24/32-bit float, FLAC, M4A AAC + Split Mixer Tracks)

  ### Current Limitations (Transparent Status)
  - **External Plugins (AU / VST3):** The Plugin Manager currently scans AUv2/AUv3 and VST3 bundles and can open native AudioUnit UI windows, **but full inline AU/VST3 audio routing inside the C++20 mixer chain is not implemented yet**. Right now it is best tested with its built-in C++20 instruments, sampler, and FX.
  - **macOS Gatekeeper:** Because this is a free MIT project without a paid Apple Developer certificate, the `.dmg` is ad-hoc signed. First launch requires Right-Click -> Open (or `Privacy & Security -> Open Anyway`, or `xattr -cr "/Applications/Open Room.app"`), or you can compile from source with `swift run OpenRoom`.

  Feedback, bug reports, and DSP/workflow suggestions are very welcome!
  ```

---

### Черновик 3 — r/AudioProgramming

Здесь два варианта — выберите один в зависимости от формата:

#### Вариант 3A — Комментарий в Weekly Self-Promo / Project Sharing Thread (безопасный вариант для анонса)
- **Куда:** закреплённый еженедельный тред *Self-Promo / Project Sharing* в `r/AudioProgramming`.
- **Текст:**
  ```text
  **Open Room (MIT, macOS 14+ Universal)** — an open-source macOS DAW I built with a real-time safe C++20 CoreAudio DSP engine and a native SwiftUI/AppKit UI, inspired by FL-style pattern/playlist workflows.

  - **Repo:** https://github.com/taaytiamtony/open-room
  - **Release (v1.0.0 Universal DMG):** https://github.com/taaytiamtony/open-room/releases/tag/v1.0.0
  - **Demo:** [NOT RECORDED YET — attach 30–60s video link with audio, or link directly to screenshot: https://github.com/taaytiamtony/open-room/blob/main/docs/screenshot.png]

  **Tech highlights:** Pure C++20 (`-O3 -fno-exceptions`) over CoreAudio AudioUnit HAL (256 frames / ~5.3 ms @ 48 kHz), lock-free SPSC command & scope ring buffers between SwiftUI and the audio callback, offline deterministic renderer + DSP test suite (`swift run OpenRoomDSPTests`), built-in Sampler/3xOsc/Wavetable+FM synth, 126-channel mixer, and built-in FX.

  **Honest caveats:** External AU/VST3 hosting is currently scanner + AU UI instantiation only (not yet routed inline into the C++20 mixer graph), and the `.dmg` is ad-hoc signed (`xattr -cr` or build via `swift run OpenRoom`).

  Would love code/architecture feedback on the C++20 DSP engine (`Sources/OpenRoomDSP`) and Swift bridge!
  ```

#### Вариант 3B — Пост в основную ленту (строго технический разбор, НЕ маркетинг)
- **Куда:** `r/AudioProgramming` (main feed).
- **Условие:** в тексте должен быть фокус на инженерной задаче и просьба о техническом ревью; раскрытие авторства обязательно.
- **Заголовок:**
  ```text
  Bridging a lock-free C++20 CoreAudio DSP engine to SwiftUI (open-source macOS DAW architecture review)
  ```
- **Текст:**
  ```text
  I've been building an open-source (MIT) macOS DAW called Open Room (disclosure: I'm the author) and just tagged v1.0.0. Before I tackle the next big milestone — inline AU/VST3 DSP graph routing — I'd love feedback from audio programmers here on my real-time threading and Swift-to-C++20 bridge architecture.

  Repo: https://github.com/taaytiamtony/open-room
  Architecture notes: https://github.com/taaytiamtony/open-room/blob/main/docs/ARCHITECTURE.md
  [OPTIONAL — ATTACH 30–45s AUDIO/UI DEMO CLIP ONCE RECORDED]

  ### Current architecture
  - **DSP Core (`Sources/OpenRoomDSP`):** Pure C++20 compiled with `-O3 -fno-exceptions` via SwiftPM, driving CoreAudio (`AudioUnit` HAL) at 256 frames (~5.33 ms @ 48 kHz).
  - **RT safety boundary:** No heap allocations, locks, ObjC, or Swift calls on the render thread. UI mutations are pushed through a lock-free SPSC `EngineCommand` ring buffer (`LockFreeRingBuffer.hpp`) and atomics; metering/oscilloscope samples drain back to SwiftUI via an SPSC scope ring + atomic telemetry snapshot polled at 60 Hz.
  - **C ABI Bridge (`openroom_dsp.h` / `AudioEngineBridge.swift`):** Thin C wrapper exposing engine lifecycle, commands, and deterministic offline rendering (`or_engine_render_offline`), which also powers the DSP unit tests (`swift run OpenRoomDSPTests`) and WAV/FLAC/M4A export.
  - **Built-in DSP:** Sampler (`ExtAudioFile`), 3xOsc, Wavetable+FM synth, 126-channel mixer with sends/sidechain/PDC, and built-in FX (Parametric EQ, Compressor/Limiter, Reverb, Delay, WaveShaper, Modulation, beat-synced Time/Volume modulator).

  ### What I'm looking for feedback on
  1. Right now `EngineCommand` is a single fat struct in the SPSC queue covering 30+ command types — curious how others handle large parameter payloads (like slicer regions or playlist clips) cleanly without heap traffic on the RT thread.
  2. Best practices for integrating out-of-process AUv3 / AUv2 render blocks into a custom C++20 HAL callback (currently `PluginHostManager.swift` scans AU/VST3 and opens native AU UIs, but audio isn't routed inline through the C++ mixer yet).

  *(Note: there is an ad-hoc signed Universal `.dmg` in Releases, or you can inspect/run tests directly via `swift run OpenRoomDSPTests` on macOS 14+.)*
  ```

---

### Черновик 4 — The Audio Programmer Discord (`#showcase` / `#projects`)

- **Куда:** The Audio Programmer Discord → канал `#showcase` (или `#projects`, сверить по закрепам сервера).
- **Вложение:** загрузить [docs/screenshot.png](screenshot.png) и `[ПРИЛОЖИТЬ КОРОТКОЕ MP4-ДЕМО СО ЗВУКОМ ПОСЛЕ ЗАПИСИ]`.
- **Текст:**
  ```text
  Hey everyone! Sharing **Open Room v1.0.0**, an open-source (MIT) macOS DAW I've been building from scratch (FL-style pattern/playlist workflow).

  **Stack:** Pure C++20 CoreAudio (`AudioUnit` HAL, 256 frames / ~5.3 ms @ 48 kHz, lock-free SPSC ring buffers, `-fno-exceptions`, no locks/allocs on the audio thread) + native SwiftUI / AppKit / Metal `Canvas` UI, packaged with SwiftPM.

  **What works today:**
  - Channel Rack (16/32/64 steps, polyrhythm, swing, Cut/Cut-By, Euclidean fill, Graph Editor)
  - Piano Roll (Slide/Porta notes, Ghost Channels, Scale Highlighting, Chord Stamp)
  - Playlist (Pattern / Audio / Automation clips), 126-channel Mixer (Sends/Sidechain, 10 FX slots, PDC)
  - Built-in C++20 instruments & FX (Sampler, 3xOsc, Open Synth WT+FM, FPC pads, Loop Slicer, EQ, Comp/Limiter, Reverb, Delay, WaveShaper, Gross Beat-style modulator, Edison, Analyzers)
  - CoreMIDI + MIDI Learn, `.orp` save/load, offline WAV/FLAC/M4A + stem export, DSP test suite (`swift run OpenRoomDSPTests`)

  **Honest WIP note:** AU/VST3 manager currently scans plugins and opens native AU UI windows, but inline third-party DSP routing in the C++ mixer is still ahead. Release `.dmg` is ad-hoc signed (`xattr -cr` or build from source).

  **Repo:** https://github.com/taaytiamtony/open-room
  Would love feedback on the C++20 RT architecture (`Sources/OpenRoomDSP`) and ideas for wiring AU/VST3 inline into the render graph!
  ```

---

### Черновик 5 — r/SwiftUI

- **Куда:** `r/SwiftUI` (обязателен открытый код по Rule 2 + фокус на SwiftUI по Rule 1).
- **Вложение:** прикрепить [docs/screenshot.png](screenshot.png) или `[ЗАГРУЗИТЬ 30–45с ВИДЕО-ДЕМО ПОСЛЕ ЗАПИСИ]`.
- **Заголовок:**
  ```text
  [Open Source] Building a native macOS DAW UI in SwiftUI + Metal Canvas bridged to a C++20 CoreAudio engine
  ```
- **Текст:**
  ```text
  I've been working on an open-source (MIT) macOS DAW called **Open Room** and just released v1.0.0 on GitHub:
  https://github.com/taaytiamtony/open-room

  Sharing it here because getting a dense, low-latency DAW interface (Channel Rack, Piano Roll, Playlist, 126-channel Mixer, live meters & oscilloscope) to stay responsive in **SwiftUI on macOS 14+** took a lot of iteration:

  ### SwiftUI / AppKit architecture highlights
  - **Metal-backed `Canvas` for dense timelines & meters:** Piano Roll grids, waveforms, oscilloscopes, and arrangement tracks render via `Canvas` instead of spawning thousands of individual SwiftUI views.
  - **Decoupled 60 Hz UI telemetry:** The C++20 CoreAudio engine runs completely lock-free on the real-time audio thread; SwiftUI never touches audio buffers directly and instead polls an atomic telemetry snapshot + drains an SPSC ring buffer into `AudioEngineBridge` (`ObservableObject`).
  - **SwiftPM multi-target setup (`Package.swift`):** `OpenRoomDSP` (C++20 target with C header `openroom_dsp.h`) + `OpenRoomApp` (SwiftUI/AppKit executable) + `OpenRoomDSPTests`, so anyone on macOS 14+ can run `swift run OpenRoom` with zero Xcode project files or external dependencies.
  - **Matte desktop chrome:** Moved away from heavy blur/glass effects in v1.0.0 to a flat 1px dark-slate layout for better readability and frame pacing.

  ### Honest caveats
  - The prebuilt Universal `.dmg` in Releases is ad-hoc signed (no paid Apple Developer account), so building from source (`swift run OpenRoom`) is the cleanest path for devs here, or `xattr -cr "/Applications/Open Room.app"` for the DMG.
  - Third-party AU/VST3 plugin scanning and native AU `NSPanel` UI hosting (`PluginHostManager.swift`) are implemented, but full inline audio-graph routing of third-party plugins into the C++ mixer is still ahead.

  [NOTE BEFORE POSTING: Attach `docs/screenshot.png` or a recorded SwiftUI interaction clip.]
  Happy to answer questions about SwiftUI performance, `Canvas`, AppKit interop, or SwiftPM + C++20 bridging!
  ```

---

### Черновик 6 — r/MacOS (**публиковать ТОЛЬКО в субботу UTC!**)

- **Куда:** `r/MacOS` — **строго в Developer Saturday (суббота, 00:00–23:59 UTC)**, не чаще 1 раза в неделю.
- **Вложение:** [docs/screenshot.png](screenshot.png) или `[ВИДЕО-ДЕМО ПОСЛЕ ЗАПИСИ]`.
- **Заголовок:**
  ```text
  [Developer Saturday] Open Room v1.0.0 – Free, open-source native macOS DAW (C++20 CoreAudio + SwiftUI)
  ```
- **Текст:**
  ```text
  *(Developer disclosure: I'm the author of Open Room.)*

  Hi r/MacOS! For Developer Saturday, I'm sharing **Open Room v1.0.0**, a free and open-source (MIT) native macOS Digital Audio Workstation inspired by FL Studio's pattern/playlist workflow.

  - **GitHub:** https://github.com/taaytiamtony/open-room
  - **Universal DMG (Apple Silicon + Intel, macOS 14+):** https://github.com/taaytiamtony/open-room/releases/tag/v1.0.0
  - **Demo:** [NOT RECORDED YET — add link or upload short screen recording with audio; otherwise attach docs/screenshot.png]

  ### Why I built it
  I wanted a lightweight, native macOS beatmaking & arrangement environment built directly on CoreAudio and SwiftUI (no Electron, no subscription, MIT-licensed, ~5 MB Universal DMG).

  ### What's included in v1.0.0
  - Real-time C++20 CoreAudio DSP engine (~5.3 ms buffer target @ 48 kHz)
  - Channel Rack / Step Sequencer, Piano Roll (with Slide/Porta notes), Playlist (Pattern, Audio, and Automation clips), and a 126-channel Mixer
  - Built-in instruments & FX: Sampler, 3xOsc, Open Synth (Wavetable + FM), Drum Pad Rack, Loop Slicer, Parametric EQ 2, Compressor/Limiter, Reverb, Delay, WaveShaper, Modulation FX, Gross Beat-style modulator, Edison recorder/editor, and analyzers
  - CoreMIDI + MIDI Learn, `.orp` project save/load, offline WAV / FLAC / M4A + stem export

  ### Important notes before trying
  - **Gatekeeper / ad-hoc signing:** Because this is an unpaid open-source project without an Apple Developer ID ($99/yr), macOS will warn on first launch. You can open it via `Right-Click -> Open` (or `System Settings -> Privacy & Security -> Open Anyway`), run `xattr -cr "/Applications/Open Room.app"`, or inspect and build from source with `swift run OpenRoom`.
  - **External AU/VST3 plugins:** The built-in Plugin Manager currently scans AU/VST3 plugins and opens native AU UIs, while full inline audio routing for external plugins in the mixer is still in progress — right now it's designed around its built-in instruments and FX.

  Feedback from macOS musicians and developers is very welcome!
  ```

---

### Черновик 7 — r/macapps (**проверить в Modmail до публикации!**)

- **Куда:** `r/macapps`
- **Flair:** `Free`
- **Правила:** префикс **`[OS]`** в заголовке обязателен; явное раскрытие авторства; официальная ссылка только на GitHub; лимит 1 пост в 30 дней.
- **Обязательная проверка перед постом:** из-за ad-hoc подписи (без Apple Notarization) и нового репозитория напишите коротко в Modmail `r/macapps` (*«Hi mods, I'd like to share my MIT open-source macOS DAW on GitHub. It's ad-hoc signed without Apple notarization — is an `[OS]` post with a GitHub link + Gatekeeper note allowed?»*), чтобы избежать автоудаления и 30/60-дневного кулдауна.
- **Заголовок:**
  ```text
  [OS] Open Room v1.0.0 – Open-source native macOS DAW inspired by FL Studio (C++20 CoreAudio + SwiftUI)
  ```
- **Текст:**
  ```text
  *(Disclosure: I'm the developer of Open Room.)*

  I built **Open Room**, a free, open-source (MIT) native macOS DAW inspired by FL Studio's workflow, using a C++20 CoreAudio engine and a native SwiftUI interface (~5.1 MB Universal DMG for Apple Silicon + Intel, macOS 14+).

  **GitHub & Source:** https://github.com/taaytiamtony/open-room
  **Releases (Universal DMG):** https://github.com/taaytiamtony/open-room/releases/tag/v1.0.0
  **Demo:** [NOT RECORDED YET — attach 30–60s video with audio or docs/screenshot.png]

  ### What it does
  - **Native & lightweight:** Built with CoreAudio + SwiftUI/Metal (no Electron, no accounts, no telemetry, 100% free & MIT).
  - **Full pattern-to-song workflow:** Channel Rack / Step Sequencer (16/32/64 steps, Euclidean fill, Graph Editor), Piano Roll (Slide/Porta notes, Ghost Channels, Scale Highlighting), Playlist (Pattern / Audio / Automation clips), and a 126-channel Mixer.
  - **Built-in instruments & FX:** Sampler, 3xOsc, Open Synth (Wavetable + FM), Drum Pad Rack, Loop Slicer, Parametric EQ 2, Compressor/Limiter, Reverb 2, Delay 3, WaveShaper, Modulation FX, Gross Beat-style time/volume modulator, Edison editor, and studio analyzers.
  - **I/O:** CoreMIDI + MIDI Learn, `.orp` project files, offline export (WAV 16/24/32f, FLAC, M4A + Split Mixer stems).

  ### Transparent caveats
  - **Ad-hoc signed (not notarized):** Since this is a free MIT project without a paid Apple Developer account, macOS Gatekeeper requires `Right-Click -> Open` / `Privacy & Security -> Open Anyway` or `xattr -cr "/Applications/Open Room.app"` (or build directly from source with `swift run OpenRoom`).
  - **Third-party plugins:** AU/VST3 scanning and native AU window preview are in place, but inline third-party plugin audio routing in the C++ mixer is not implemented yet.

  Would love any macOS UX or workflow feedback!
  ```

---

### Черновик 8 — r/swift (**ТОЛЬКО если аккаунт проходит Rule V!**)

- **Куда:** `r/swift`
- **Критическое ограничение Rule V:** **НЕ публиковать**, если вашему Reddit-аккаунту меньше 2 месяцев, в `r/swift` меньше 5 ваших постов/комментариев или доля самопродвижения > 5%.
- **Заголовок:**
  ```text
  Using SwiftPM to bridge a lock-free C++20 CoreAudio DSP engine to SwiftUI (Open Room DAW, MIT)
  ```
- **Текст:**
  ```text
  Sharing an open-source (MIT) macOS project I've been building — **Open Room**, a native macOS DAW structured as a multi-target Swift Package combining a pure C++20 CoreAudio target (`OpenRoomDSP`) with a SwiftUI/AppKit target (`OpenRoomApp`) and an offline DSP test runner (`OpenRoomDSPTests`).

  Repo: https://github.com/taaytiamtony/open-room
  `Package.swift`: https://github.com/taaytiamtony/open-room/blob/main/Package.swift
  [OPTIONAL — ATTACH SCREENSHOT docs/screenshot.png OR SHORT DEMO CLIP ONCE RECORDED]

  ### Interesting Swift-side takeaways from building this
  1. **Zero-Xcode SwiftPM layout:** Compiling C++20 (`-std=c++20 -O3 -fno-exceptions`) alongside Swift (`swiftLanguageMode(.v5)` under swift-tools-version 6.0) and linking `AudioToolbox`, `CoreAudio`, `Accelerate`, `AppKit`, `SwiftUI`, and `Metal` directly from `Package.swift` works cleanly for Universal (`arm64` + `x86_64`) builds via `swift build -c release --arch ...` + `lipo`.
  2. **Keeping Swift off the audio thread:** Because Swift/ObjC runtime calls aren't real-time safe, all DSP lives behind a thin C ABI (`openroom_dsp.h`), while `@MainActor` SwiftUI state pushes commands into a lock-free SPSC ring buffer and polls atomic telemetry snapshots at 60 Hz.
  3. **CoreMIDI + AVAudioUnit interop:** `CoreMIDIManager.swift` uses `MIDIInputPortCreateWithProtocol` (MIDI 1.0 UMP words) dispatching onto `@MainActor`; `PluginHostManager.swift` scans AUv2/AUv3 via `AVAudioUnitComponentManager` and opens native AU view controllers in an `NSPanel` *(note: inline third-party AU/VST3 audio routing into the C++ mixer isn't wired up yet)*.

  If anyone has experience migrating a large `@MainActor` + C-interop bridge like `AudioEngineBridge.swift` cleanly to strict Swift 6 concurrency mode without regressing UI latency, I'd love pointers!
  ```

---

## 4. Рекомендуемый порядок запуска (после согласования)

1. **Подготовка до публикаций (15–30 минут):**
   - Записать 30–60-секундное видео-демо со звуком (Channel Rack → Piano Roll Slide → Mixer FX → Playlist SONG mode) и добавить его ссылку/GIF в `README.md`.
   - Добавить блок про **ad-hoc подпись / Gatekeeper (`xattr -cr`)** и честную пометку по **текущему статусу AU/VST3** прямо в `README.md` (и убрать `Phase 1 (Current)` из `docs/ARCHITECTURE.md`).
2. **Волна 1 (техническая аудитория — лучший фидбек и первые звёзды):**
   - `r/SwiftUI` + The Audio Programmer Discord (`#showcase`) + `r/AudioProgramming` (Weekly Thread или тех-разбор).
3. **Волна 2 (массовый охват после полировки багов из Волны 1):**
   - **Show HN** (будний день 14:00–17:00 UTC) + **KVR Audio (`New Developer Product Announcements`)**.
4. **Волна 3 (macOS-сообщества):**
   - `r/MacOS` (строго в субботу UTC) + `r/macapps` (после подтверждения в Modmail) + `r/swift` (только при соблюдении Rule V).
