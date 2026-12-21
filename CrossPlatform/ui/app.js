(() => {
  "use strict";

  const TOKEN = window.__OPENROOM_TOKEN__ || "";
  const api = async (path, body = null, method = null) => {
    const opts = {
      method: method || (body !== null ? "POST" : "GET"),
      headers: { "X-OpenRoom-Token": TOKEN }
    };
    if (body !== null) {
      opts.headers["Content-Type"] = "application/json";
      opts.body = JSON.stringify(body);
    }
    const res = await fetch(path, opts);
    return res.json();
  };

  const CHANNEL_COLORS = ["#E5953A", "#A85A62", "#6FA3C7", "#7C6A99", "#89D343", "#C94A4A"];
  const CHANNEL_TYPES = ["Sampler", "3xOsc", "Open Synth", "Drum Pad", "Loop Slicer", "Layer"];
  const FX_NAMES = ["Empty", "Parametric EQ 2", "Comp / Limiter", "Reverb 2", "Delay 3", "WaveShaper", "Modulation FX", "Gross Beat"];

  const makeSteps = (len = 64) =>
    Array.from({ length: len }, () => ({
      active: false, note: 60, velocity: 0.85, pan: 0.0,
      releaseScale: 1.0, modX: 1.0, finePitch: 0.0, shift: 0.0
    }));

  const defaultFXSlot = () => ({
    type: 0, bypass: false, wetDry: 0.8,
    compThresholdDb: -12, compRatio: 4, compAttackMs: 5, compReleaseMs: 80, compMakeupDb: 0, compMode: 1, compUseSidechain: false,
    revRoomSize: 0.68, revDampening: 0.35, revPreDelayMs: 12, revWidth: 0.9, revHighCut: 0.8,
    dlyBeats: 0.5, dlyFeedback: 0.42, dlyFilterCutoff: 0.72, dlyDrive: 0.1, dlyWowDepth: 0.05, dlyPingPong: true,
    wsMode: 0, wsDrive: 0.45, wsCrushBits: 8, wsOutputGain: 0.85,
    modMode: 0, modRateHz: 1.4, modDepth: 0.55, modFeedback: 0.25, modStereoSpread: 0.75,
    gbTimePreset: 1, gbVolumePreset: 2, gbTimeMix: 0.85, gbVolMix: 0.85
  });

  const state = {
    os: "Desktop",
    backend: "Offline",
    dataDir: "",
    factory: {},
    midiDevices: [],
    plugins: [],
    isPlaying: false,
    mode: 0, // 0=PAT, 1=SONG
    bpm: 130,
    timeSigNum: 4,
    timeSigDen: 4,
    metronomeEnabled: false,
    metronomeSound: 0,
    countdown: false,
    swing: 0.14,
    masterVol: 0.85,
    masterPitch: 0,
    patterns: [
      { id: 1, name: "Pattern 1 — Main Beat" },
      { id: 2, name: "Pattern 2 — Lead & 808" },
      { id: 3, name: "Pattern 3 — Hi-Hat Roll" }
    ],
    selectedPatternId: 1,
    visibleSteps: 16,
    selectedChannelIdx: 0,
    channels: [],
    playlistClips: [
      { kind: "pat", patternId: 1, track: 0, startBeat: 0, durationBeats: 4, title: "Pattern 1" },
      { kind: "pat", patternId: 1, track: 0, startBeat: 4, durationBeats: 4, title: "Pattern 1" },
      { kind: "pat", patternId: 2, track: 1, startBeat: 8, durationBeats: 4, title: "Pattern 2" },
      { kind: "pat", patternId: 3, track: 2, startBeat: 12, durationBeats: 4, title: "Pattern 3" }
    ],
    plTool: "draw",
    prTool: "draw",
    prSlide: false,
    prPorta: false,
    mixerTracks: Array.from({ length: 126 }, (_, i) => ({
      index: i, name: i === 0 ? "Master" : `Insert ${i}`,
      volume: 0.85, pan: 0, stereoSep: 0, polarityInvert: false, swapLR: false,
      muted: false, soloed: false, routeToMaster: true,
      eqLowDb: 0, eqMidDb: 0, eqHighDb: 0, pdcSamples: 0,
      fxSlots: Array.from({ length: 10 }, defaultFXSlot)
    })),
    selectedMixerTrack: 0,
    visibleMixerCount: 16,
    browserFiles: [],
    auditionPath: null,
    auditionPeaks: [],
    telemetry: {
      bar: 1, beat: 1, step: 1, ppq: 0, peakL: 0, peakR: 0, cpu: 0, activeVoices: 0,
      sampleRate: 48000, bufferFrames: 256, latencyMs: 5.33,
      scope: [], stereoL: [], stereoR: [], mixerPeaksL: [], mixerPeaksR: [], spectrum16: []
    },
    tapTimes: [],
    activeModal: null,
    edisonRecording: false,
    edisonPeaks: []
  };

  const $ = (id) => document.getElementById(id);
  const setStatus = (msg) => { $("sb-status").textContent = msg; };

  function makeChannel(opts) {
    const ch = {
      name: opts.name || "Channel",
      type: opts.type ?? 0,
      color: opts.color || CHANNEL_COLORS[state.channels.length % CHANNEL_COLORS.length],
      muted: false, soloed: false,
      volume: opts.volume ?? 0.85, pan: opts.pan ?? 0.0,
      mixerTrack: opts.mixerTrack ?? 1, stepLength: 16,
      cutGroup: opts.cutGroup ?? 0, cutByGroup: opts.cutByGroup ?? 0, swingMix: 1.0,
      samplePath: opts.samplePath || "",
      stepsByPattern: { 1: makeSteps(), 2: makeSteps(), 3: makeSteps() },
      notesByPattern: { 1: [], 2: [], 3: [] },
      sampler: { trimStart: 0, trimEnd: 1, reverse: false, normalize: false, filterCutoff: 1, filterRes: 0, envEnabled: false, envAttack: 0.005, envDecay: 0.25, envSustain: 0.7, envRelease: 0.15 },
      threeOsc: {
        osc1: { waveform: 3, coarse: 0, fine: 0, mix: 1.0, pan: -0.15, detune: 0.05 },
        osc2: { waveform: 2, coarse: -12, fine: 4, mix: 0.45, pan: 0.15, detune: -0.05 },
        osc3: { waveform: 0, coarse: -24, fine: 0, mix: 0.35, pan: 0, detune: 0 },
        amOsc3: false, filterCutoff: 0.78, filterRes: 0.2, envAttack: 0.005, envDecay: 0.2, envSustain: 0.65, envRelease: 0.12
      },
      openSynth: {
        wavetable1: 2, wavetable2: 4, wtPos1: 0.4, wtPos2: 0.6, osc2Mix: 0.5, osc2Semitones: 12,
        fmAmount: 0.25, unisonVoices: 3, unisonDetune: 0.3, subLevel: 0.35, filterMode: 0,
        filterCutoff: 0.75, filterRes: 0.22, drive: 0.25, envAttack: 0.006, envDecay: 0.22, envSustain: 0.72, envRelease: 0.18
      }
    };
    return ch;
  }

  function setPresetSteps(ch, patId, indices, vel = 0.9) {
    if (!ch.stepsByPattern[patId]) ch.stepsByPattern[patId] = makeSteps();
    for (const idx of indices) {
      ch.stepsByPattern[patId][idx].active = true;
      ch.stepsByPattern[patId][idx].velocity = vel;
    }
  }

  async function syncChannelToEngine(idx) {
    const ch = state.channels[idx];
    if (!ch) return;
    await api("/api/channel/config", {
      channel: idx, type: ch.type, muted: ch.muted, soloed: ch.soloed,
      volume: ch.volume, pan: ch.pan, mixerTrack: ch.mixerTrack,
      stepLength: state.visibleSteps, cutGroup: ch.cutGroup, cutByGroup: ch.cutByGroup, swingMix: ch.swingMix
    });
    if (ch.type === 0 && ch.samplePath) {
      await api("/api/channel/load-sample", { channel: idx, path: ch.samplePath });
      await api("/api/channel/sampler", { channel: idx, ...ch.sampler });
    } else if (ch.type === 1) {
      await api("/api/channel/three-osc", { channel: idx, ...ch.threeOsc });
    } else if (ch.type === 2) {
      await api("/api/channel/open-synth", { channel: idx, ...ch.openSynth });
    }
    const steps = ch.stepsByPattern[state.selectedPatternId] || makeSteps();
    for (let s = 0; s < state.visibleSteps; s++) {
      await api("/api/channel/step", { channel: idx, step: s, ...steps[s] });
    }
    const notes = ch.notesByPattern[state.selectedPatternId] || [];
    await api("/api/pianoroll/sync", { channel: idx, notes });
  }

  async function syncAllChannelsToEngine() {
    await api("/api/channel/count", { count: state.channels.length });
    for (let i = 0; i < state.channels.length; i++) {
      await syncChannelToEngine(i);
    }
    await syncPlaylistToEngine();
  }

  async function syncPlaylistToEngine() {
    const songEvents = [];
    const audioClips = [];
    const autoClips = [];
    let maxBeat = 16;

    for (const clip of state.playlistClips) {
      maxBeat = Math.max(maxBeat, clip.startBeat + clip.durationBeats);
      if (clip.kind === "pat") {
        const patId = clip.patternId;
        state.channels.forEach((ch, chIdx) => {
          const notes = ch.notesByPattern[patId] || [];
          if (notes.length > 0) {
            for (const n of notes) {
              if (n.startBeat < clip.durationBeats) {
                songEvents.push({
                  channel: chIdx, startBeat: clip.startBeat + n.startBeat,
                  durationBeats: n.durationBeats, midiNote: n.midiNote, velocity: n.velocity,
                  pan: n.pan || 0, isSlide: !!n.isSlide, isPorta: !!n.isPorta
                });
              }
            }
          } else {
            const steps = ch.stepsByPattern[patId] || [];
            steps.forEach((st, sIdx) => {
              const b = sIdx * 0.25;
              if (st.active && b < clip.durationBeats) {
                songEvents.push({
                  channel: chIdx, startBeat: clip.startBeat + b,
                  durationBeats: 0.22, midiNote: st.note, velocity: st.velocity, pan: st.pan
                });
              }
            });
          }
        });
      } else if (clip.kind === "audio" && clip.audioPath) {
        audioClips.push({
          path: clip.audioPath, startBeat: clip.startBeat, durationBeats: clip.durationBeats,
          gain: 1.0, playbackRate: 1.0, fadeInBeats: 0.05, fadeOutBeats: 0.05
        });
      } else if (clip.kind === "auto") {
        autoClips.push({
          target: clip.autoTarget ?? 0, targetChannel: 0,
          startBeat: clip.startBeat, durationBeats: clip.durationBeats,
          minRange: clip.autoTarget === 2 ? 90 : 0.2,
          maxRange: clip.autoTarget === 2 ? 155 : 1.0,
          points: [
            { beatOffset: 0, value: 0.2, tension: 0, curveMode: 0 },
            { beatOffset: clip.durationBeats * 0.5, value: 1.0, tension: 0, curveMode: 0 },
            { beatOffset: clip.durationBeats, value: 0.6, tension: 0, curveMode: 0 }
          ]
        });
      }
    }

    await api("/api/playlist/sync", { songLengthBeats: maxBeat, songEvents, audioClips, autoClips });
    $("pl-sub").textContent = `${state.playlistClips.length} Clips • ${state.mode === 1 ? "SONG" : "PAT"}`;
  }

  // ---------- Renderers ----------

  function renderPatternSelector() {
    const sel = $("sel-pattern");
    sel.innerHTML = "";
    for (const p of state.patterns) {
      const opt = document.createElement("option");
      opt.value = String(p.id);
      opt.textContent = p.name;
      if (p.id === state.selectedPatternId) opt.selected = true;
      sel.appendChild(opt);
    }
    $("cr-sub").textContent = `Pattern ${state.selectedPatternId} • ${state.channels.length} Ch`;
  }

  function renderChannelRack() {
    const container = $("rack-rows");
    container.innerHTML = "";
    const activeStep = state.isPlaying ? (state.telemetry.step - 1) % state.visibleSteps : -1;

    state.channels.forEach((ch, idx) => {
      const row = document.createElement("div");
      row.className = "cr-row" + (idx === state.selectedChannelIdx ? " selected" : "");

      const mute = document.createElement("button");
      mute.className = "cr-mute" + (ch.muted ? " muted" : "");
      mute.title = "Mute / Unmute";
      mute.onclick = async () => {
        ch.muted = !ch.muted;
        await syncChannelToEngine(idx);
        renderChannelRack();
      };

      const vol = document.createElement("input");
      vol.type = "range"; vol.min = "0"; vol.max = "125"; vol.value = String(Math.round(ch.volume * 100));
      vol.className = "cr-vol"; vol.title = "Channel Volume";
      vol.oninput = () => { ch.volume = Number(vol.value) / 100; syncChannelToEngine(idx); };

      const pan = document.createElement("input");
      pan.type = "range"; pan.min = "-100"; pan.max = "100"; pan.value = String(Math.round(ch.pan * 100));
      pan.className = "cr-pan"; pan.title = "Channel Pan";
      pan.oninput = () => { ch.pan = Number(pan.value) / 100; syncChannelToEngine(idx); };

      const mx = document.createElement("input");
      mx.type = "number"; mx.min = "0"; mx.max = "125"; mx.value = String(ch.mixerTrack);
      mx.className = "cr-mx"; mx.title = "Mixer Insert Track (0=Master, 1..125)";
      mx.onchange = () => { ch.mixerTrack = Math.max(0, Math.min(125, Number(mx.value) || 0)); syncChannelToEngine(idx); };

      const nameBtn = document.createElement("button");
      nameBtn.className = "cr-name";
      nameBtn.style.borderLeftColor = ch.color;
      nameBtn.textContent = ch.name;
      nameBtn.title = `${CHANNEL_TYPES[ch.type]} — Click to select, Double-click to edit`;
      nameBtn.onclick = () => {
        state.selectedChannelIdx = idx;
        renderChannelRack();
        drawPianoRoll();
        drawGraphEditor();
        api("/api/channel/note-on", { channel: idx, note: 60, velocity: 0.85 });
        setTimeout(() => api("/api/channel/note-off", { channel: idx, note: 60 }), 220);
      };
      nameBtn.ondblclick = () => openInstrumentModal(idx);

      const stepsWrap = document.createElement("div");
      stepsWrap.className = "cr-steps";
      const steps = ch.stepsByPattern[state.selectedPatternId] || makeSteps();
      ch.stepsByPattern[state.selectedPatternId] = steps;

      for (let s = 0; s < state.visibleSteps; s++) {
        const sb = document.createElement("div");
        const grp = Math.floor(s / 4) % 2 === 0 ? "grp-a" : "grp-b";
        sb.className = `step-btn ${grp}` + (steps[s].active ? " on" : "") + (s === activeStep ? " playhead" : "");
        sb.dataset.ch = String(idx);
        sb.dataset.step = String(s);
        sb.onmousedown = (e) => {
          e.preventDefault();
          state.selectedChannelIdx = idx;
          steps[s].active = e.button === 2 ? false : !steps[s].active;
          api("/api/channel/step", { channel: idx, step: s, ...steps[s] });
          renderChannelRack();
          drawGraphEditor();
        };
        sb.oncontextmenu = (e) => e.preventDefault();
        stepsWrap.appendChild(sb);
      }

      row.append(mute, vol, pan, mx, nameBtn, stepsWrap);
      container.appendChild(row);
    });

    const selCh = state.channels[state.selectedChannelIdx];
    $("pr-sub").textContent = selCh ? `${selCh.name} • ${(selCh.notesByPattern[state.selectedPatternId] || []).length} notes` : "";
  }

  function drawGraphEditor() {
    const drawer = $("graph-editor");
    if (drawer.classList.contains("hidden")) return;
    const cv = $("cv-graph");
    const rect = cv.getBoundingClientRect();
    cv.width = Math.max(200, Math.floor(rect.width));
    const ctx = cv.getContext("2d");
    const ch = state.channels[state.selectedChannelIdx];
    if (!ch) return;
    const steps = ch.stepsByPattern[state.selectedPatternId] || makeSteps();
    const mode = $("sel-graph-mode").value;

    ctx.fillStyle = "#23303A";
    ctx.fillRect(0, 0, cv.width, cv.height);
    const barW = cv.width / state.visibleSteps;

    for (let s = 0; s < state.visibleSteps; s++) {
      let norm = 0.5;
      if (mode === "velocity") norm = steps[s].velocity;
      else if (mode === "note") norm = (steps[s].note - 36) / 48;
      else if (mode === "pan") norm = (steps[s].pan + 1) * 0.5;
      else if (mode === "modX") norm = steps[s].modX;
      else if (mode === "finePitch") norm = (steps[s].finePitch + 100) / 200;
      else if (mode === "shift") norm = steps[s].shift;
      norm = Math.max(0.05, Math.min(1, norm));
      const h = norm * (cv.height - 6);
      ctx.fillStyle = steps[s].active ? "#E5953A" : "#4A5660";
      ctx.fillRect(s * barW + 2, cv.height - h - 2, Math.max(4, barW - 4), h);
    }
  }

  // ---------- Piano Roll Canvas ----------
  const PR_MIN_NOTE = 36;
  const PR_MAX_NOTE = 84;
  const PR_BEATS = 8;
  const PR_KEY_W = 40;

  function drawPianoRoll() {
    const cv = $("cv-pianoroll");
    const wrap = cv.parentElement;
    if (!wrap || wrap.clientWidth < 10) return;
    cv.width = wrap.clientWidth;
    cv.height = wrap.clientHeight;
    const ctx = cv.getContext("2d");
    const rows = PR_MAX_NOTE - PR_MIN_NOTE + 1;
    const rowH = cv.height / rows;
    const gridW = cv.width - PR_KEY_W;
    const pxPerBeat = gridW / PR_BEATS;

    ctx.fillStyle = "#283742";
    ctx.fillRect(0, 0, cv.width, cv.height);

    const blackKeys = new Set([1, 3, 6, 8, 10]);
    for (let i = 0; i < rows; i++) {
      const midi = PR_MAX_NOTE - i;
      const y = i * rowH;
      const isBlack = blackKeys.has(midi % 12);
      ctx.fillStyle = isBlack ? "#23303A" : "#283742";
      ctx.fillRect(PR_KEY_W, y, gridW, rowH);
      ctx.fillStyle = isBlack ? "#1C2227" : "#D3DBE2";
      ctx.fillRect(0, y, PR_KEY_W - 1, Math.max(1, rowH - 1));
      if (midi % 12 === 0) {
        ctx.fillStyle = "#19232B";
        ctx.font = "9px monospace";
        ctx.fillText(`C${Math.floor(midi / 12) - 1}`, 4, y + rowH - 2);
      }
      ctx.fillStyle = "#19232B";
      ctx.fillRect(PR_KEY_W, y, gridW, 1);
    }

    for (let s = 0; s <= PR_BEATS * 4; s++) {
      const x = PR_KEY_W + (s * 0.25) * pxPerBeat;
      ctx.fillStyle = (s % 4 === 0) ? "#10171C" : "rgba(25,35,43,0.55)";
      ctx.fillRect(x, 0, 1, cv.height);
    }

    const ch = state.channels[state.selectedChannelIdx];
    if (ch) {
      const notes = ch.notesByPattern[state.selectedPatternId] || [];
      for (const n of notes) {
        const y = (PR_MAX_NOTE - n.midiNote) * rowH;
        const x = PR_KEY_W + n.startBeat * pxPerBeat;
        const w = Math.max(6, n.durationBeats * pxPerBeat);
        ctx.fillStyle = n.isSlide ? "#E5953A" : (n.isPorta ? "#6FA3C7" : "#89D343");
        ctx.fillRect(x + 1, y + 1, w - 2, Math.max(3, rowH - 2));
        ctx.strokeStyle = "#1E2429";
        ctx.strokeRect(x + 1, y + 1, w - 2, Math.max(3, rowH - 2));
      }
    }

    if (state.isPlaying) {
      const beatInPat = state.telemetry.ppq % PR_BEATS;
      const px = PR_KEY_W + beatInPat * pxPerBeat;
      ctx.fillStyle = "#E5953A";
      ctx.fillRect(px, 0, 2, cv.height);
    }
  }

  // ---------- Playlist Canvas ----------
  const PL_TRACKS = 8;
  const PL_BEATS = 16;
  const PL_HDR_W = 68;
  const PL_RULER_H = 18;

  function drawPlaylist() {
    const cv = $("cv-playlist");
    const wrap = cv.parentElement;
    if (!wrap || wrap.clientWidth < 10) return;
    cv.width = wrap.clientWidth;
    cv.height = wrap.clientHeight;
    const ctx = cv.getContext("2d");
    const trackH = (cv.height - PL_RULER_H) / PL_TRACKS;
    const gridW = cv.width - PL_HDR_W;
    const pxPerBeat = gridW / PL_BEATS;

    ctx.fillStyle = "#232A30";
    ctx.fillRect(0, 0, cv.width, PL_RULER_H);
    ctx.fillStyle = "#283742";
    ctx.fillRect(0, PL_RULER_H, cv.width, cv.height - PL_RULER_H);

    for (let t = 0; t < PL_TRACKS; t++) {
      const y = PL_RULER_H + t * trackH;
      ctx.fillStyle = t % 2 === 0 ? "#283742" : "#23303A";
      ctx.fillRect(PL_HDR_W, y, gridW, trackH);
      ctx.fillStyle = "#3A4249";
      ctx.fillRect(0, y, PL_HDR_W - 1, trackH - 1);
      ctx.fillStyle = "#AAB4BC";
      ctx.font = "10px sans-serif";
      ctx.fillText(`Track ${t + 1}`, 6, y + Math.min(14, trackH - 4));
      ctx.fillStyle = "#19232B";
      ctx.fillRect(0, y, cv.width, 1);
    }

    for (let b = 0; b <= PL_BEATS; b++) {
      const x = PL_HDR_W + b * pxPerBeat;
      ctx.fillStyle = (b % 4 === 0) ? "#10171C" : "rgba(25,35,43,0.6)";
      ctx.fillRect(x, 0, 1, cv.height);
      if (b % 4 === 0 && b < PL_BEATS) {
        ctx.fillStyle = "#E2E7EB";
        ctx.font = "9px monospace";
        ctx.fillText(`Bar ${b / 4 + 1}`, x + 3, 12);
      }
    }

    for (const clip of state.playlistClips) {
      const x = PL_HDR_W + clip.startBeat * pxPerBeat;
      const y = PL_RULER_H + clip.track * trackH + 2;
      const w = Math.max(10, clip.durationBeats * pxPerBeat - 2);
      const h = Math.max(10, trackH - 4);
      ctx.fillStyle = clip.kind === "pat" ? "#4F6B7A" : (clip.kind === "auto" ? "#7C6A99" : "#A85A62");
      ctx.fillRect(x + 1, y, w, h);
      ctx.fillStyle = clip.kind === "pat" ? "#E5953A" : (clip.kind === "auto" ? "#89D343" : "#6FA3C7");
      ctx.fillRect(x + 1, y, w, 4);
      ctx.fillStyle = "#E2E7EB";
      ctx.font = "9.5px sans-serif";
      ctx.fillText(clip.title || "Clip", x + 5, y + 15);
    }

    if (state.isPlaying && state.mode === 1) {
      const px = PL_HDR_W + (state.telemetry.ppq % PL_BEATS) * pxPerBeat;
      ctx.fillStyle = "#E5953A";
      ctx.fillRect(px, 0, 2, cv.height);
    }
  }

  // ---------- Mixer ----------
  function renderMixer() {
    const wrap = $("mixer-strips");
    wrap.innerHTML = "";
    const maxTracks = Math.min(125, state.visibleMixerCount);

    for (let i = 0; i <= maxTracks; i++) {
      const tr = state.mixerTracks[i];
      const strip = document.createElement("div");
      strip.className = "mx-strip" + (i === state.selectedMixerTrack ? " selected" : "");
      strip.onclick = () => {
        state.selectedMixerTrack = i;
        renderMixer();
      };

      const lbl = document.createElement("div");
      lbl.className = "mx-strip-lbl";
      lbl.textContent = i === 0 ? "MSTR" : `Ins ${i}`;

      const meterWrap = document.createElement("div");
      meterWrap.className = "mx-meter-wrap";
      const mL = document.createElement("div");
      mL.className = "mx-meter-bar"; mL.id = `mx-ml-${i}`;
      const mR = document.createElement("div");
      mR.className = "mx-meter-bar"; mR.id = `mx-mr-${i}`;
      meterWrap.append(mL, mR);

      const fader = document.createElement("input");
      fader.type = "range"; fader.min = "0"; fader.max = "125";
      fader.value = String(Math.round(tr.volume * 100));
      fader.className = "mx-fader";
      fader.onclick = (e) => e.stopPropagation();
      fader.oninput = () => {
        tr.volume = Number(fader.value) / 100;
        syncMixerTrack(i);
      };

      const pan = document.createElement("input");
      pan.type = "range"; pan.min = "-100"; pan.max = "100";
      pan.value = String(Math.round(tr.pan * 100));
      pan.className = "mx-pan";
      pan.onclick = (e) => e.stopPropagation();
      pan.oninput = () => {
        tr.pan = Number(pan.value) / 100;
        syncMixerTrack(i);
      };

      const btns = document.createElement("div");
      btns.className = "mx-btns";
      const mb = document.createElement("button");
      mb.className = "btn-xs" + (tr.muted ? " active" : "");
      mb.textContent = "M";
      mb.onclick = (e) => { e.stopPropagation(); tr.muted = !tr.muted; syncMixerTrack(i); renderMixer(); };
      const sb = document.createElement("button");
      sb.className = "btn-xs" + (tr.soloed ? " active" : "");
      sb.textContent = "S";
      sb.onclick = (e) => { e.stopPropagation(); tr.soloed = !tr.soloed; syncMixerTrack(i); renderMixer(); };
      btns.append(mb, sb);

      strip.append(lbl, meterWrap, fader, pan, btns);
      wrap.appendChild(strip);
    }
    renderMixerInspector();
  }

  function renderMixerInspector() {
    const tr = state.mixerTracks[state.selectedMixerTrack];
    if (!tr) return;
    $("mx-insp-title").textContent = `${tr.name} — 3-Band EQ & 10 FX Slots`;
    $("mx-eq-low").value = String(tr.eqLowDb);
    $("mx-eq-mid").value = String(tr.eqMidDb);
    $("mx-eq-high").value = String(tr.eqHighDb);

    const list = $("mx-fx-slots");
    list.innerHTML = "";
    tr.fxSlots.forEach((slot, sIdx) => {
      const row = document.createElement("div");
      row.className = "fx-slot-row";
      const sel = document.createElement("select");
      sel.className = "sel-xs";
      FX_NAMES.forEach((name, fType) => {
        const opt = document.createElement("option");
        opt.value = String(fType);
        opt.textContent = `${sIdx + 1}: ${name}`;
        if (slot.type === fType) opt.selected = true;
        sel.appendChild(opt);
      });
      sel.onchange = () => {
        slot.type = Number(sel.value);
        api("/api/mixer/fx", { track: tr.index, slot: sIdx, ...slot });
      };
      const editBtn = document.createElement("button");
      editBtn.className = "btn-xs";
      editBtn.textContent = "Edit";
      editBtn.onclick = () => openFXModal(tr.index, sIdx);
      row.append(sel, editBtn);
      list.appendChild(row);
    });
  }

  function syncMixerTrack(i) {
    const tr = state.mixerTracks[i];
    api("/api/mixer/track", {
      track: i, volume: tr.volume, pan: tr.pan, stereoSep: tr.stereoSep,
      polarityInvert: tr.polarityInvert, swapLR: tr.swapLR,
      muted: tr.muted, soloed: tr.soloed, routeToMaster: tr.routeToMaster,
      eqLowDb: tr.eqLowDb, eqMidDb: tr.eqMidDb, eqHighDb: tr.eqHighDb, pdcSamples: tr.pdcSamples
    });
  }

  // ---------- Browser ----------
  async function scanBrowser(dir = "") {
    const res = await api("/api/browser/scan", dir ? { dir } : {});
    if (res.ok) {
      state.browserFiles = res.files || [];
      renderBrowser();
    }
  }

  function renderBrowser() {
    const q = ($("inp-browser-search").value || "").toLowerCase();
    const list = $("browser-list");
    list.innerHTML = "";
    const grouped = new Map();
    for (const f of state.browserFiles) {
      if (q && !f.name.toLowerCase().includes(q) && !f.folder.toLowerCase().includes(q)) continue;
      if (!grouped.has(f.folder)) grouped.set(f.folder, []);
      grouped.get(f.folder).push(f);
    }
    for (const [folder, files] of grouped) {
      const fh = document.createElement("div");
      fh.className = "browser-folder";
      fh.textContent = folder;
      list.appendChild(fh);
      for (const f of files) {
        const item = document.createElement("div");
        item.className = "browser-file";
        item.textContent = f.name;
        item.title = f.path;
        item.onclick = async () => {
          state.auditionPath = f.path;
          const res = await api("/api/audition/start", { path: f.path });
          if (res.ok) {
            state.auditionPeaks = res.peaks || [];
            $("aud-name").textContent = f.name;
            $("browser-audition").classList.remove("hidden");
            drawAuditionWave();
          }
        };
        list.appendChild(item);
      }
    }
  }

  function drawAuditionWave() {
    const cv = $("cv-audition");
    const ctx = cv.getContext("2d");
    ctx.fillStyle = "#1B2228";
    ctx.fillRect(0, 0, cv.width, cv.height);
    const p = state.auditionPeaks;
    if (!p.length) return;
    const w = cv.width / p.length;
    ctx.fillStyle = "#6FA3C7";
    p.forEach((v, i) => {
      const h = Math.max(2, v * (cv.height - 4));
      ctx.fillRect(i * w, (cv.height - h) * 0.5, Math.max(1, w - 1), h);
    });
  }

  // ---------- Modals ----------
  function showModal(title, renderFn) {
    $("modal-title").textContent = title;
    const body = $("modal-body");
    body.innerHTML = "";
    renderFn(body);
    $("modal-backdrop").classList.remove("hidden");
  }

  function closeModal() {
    $("modal-backdrop").classList.add("hidden");
    state.activeModal = null;
  }

  function openInstrumentModal(chIdx) {
    const ch = state.channels[chIdx];
    if (!ch) return;
    showModal(`${ch.name} (${CHANNEL_TYPES[ch.type]})`, (body) => {
      const info = document.createElement("div");
      info.className = "info-box";
      info.textContent = ch.samplePath ? `Sample: ${ch.samplePath}` : `Generator: ${CHANNEL_TYPES[ch.type]} | Mixer Track: ${ch.mixerTrack}`;
      body.appendChild(info);

      if (ch.type === 0) {
        const grid = document.createElement("div");
        grid.className = "form-grid";
        const addSlider = (label, key, min, max, step) => {
          const d = document.createElement("div"); d.className = "field";
          d.innerHTML = `<label>${label}: <span>${ch.sampler[key]}</span></label><input type="range" min="${min}" max="${max}" step="${step}" value="${ch.sampler[key]}">`;
          const inp = d.querySelector("input");
          inp.oninput = () => {
            ch.sampler[key] = Number(inp.value);
            d.querySelector("span").textContent = inp.value;
            api("/api/channel/sampler", { channel: chIdx, ...ch.sampler });
          };
          grid.appendChild(d);
        };
        addSlider("Filter Cutoff", "filterCutoff", 0.05, 1, 0.01);
        addSlider("Filter Res", "filterRes", 0, 0.9, 0.01);
        addSlider("Trim Start", "trimStart", 0, 0.95, 0.01);
        addSlider("Trim End", "trimEnd", 0.05, 1, 0.01);
        addSlider("Env Attack", "envAttack", 0.001, 1, 0.005);
        addSlider("Env Release", "envRelease", 0.01, 2, 0.01);
        body.appendChild(grid);
        const revBtn = document.createElement("button");
        revBtn.className = "btn-sm" + (ch.sampler.reverse ? " active" : "");
        revBtn.textContent = "Reverse Sample";
        revBtn.onclick = () => {
          ch.sampler.reverse = !ch.sampler.reverse;
          revBtn.classList.toggle("active", ch.sampler.reverse);
          api("/api/channel/sampler", { channel: chIdx, ...ch.sampler });
        };
        body.appendChild(revBtn);
      } else if (ch.type === 1) {
        const grid = document.createElement("div");
        grid.className = "form-grid";
        const addS = (label, val, min, max, step, onCh) => {
          const d = document.createElement("div"); d.className = "field";
          d.innerHTML = `<label>${label}</label><input type="range" min="${min}" max="${max}" step="${step}" value="${val}">`;
          d.querySelector("input").oninput = (e) => { onCh(Number(e.target.value)); api("/api/channel/three-osc", { channel: chIdx, ...ch.threeOsc }); };
          grid.appendChild(d);
        };
        addS("Osc1 Mix", ch.threeOsc.osc1.mix, 0, 1, 0.02, (v) => ch.threeOsc.osc1.mix = v);
        addS("Osc2 Mix", ch.threeOsc.osc2.mix, 0, 1, 0.02, (v) => ch.threeOsc.osc2.mix = v);
        addS("Osc3 Mix", ch.threeOsc.osc3.mix, 0, 1, 0.02, (v) => ch.threeOsc.osc3.mix = v);
        addS("Filter Cutoff", ch.threeOsc.filterCutoff, 0.05, 1, 0.01, (v) => ch.threeOsc.filterCutoff = v);
        addS("Filter Res", ch.threeOsc.filterRes, 0, 0.9, 0.01, (v) => ch.threeOsc.filterRes = v);
        addS("Release (s)", ch.threeOsc.envRelease, 0.02, 1.5, 0.01, (v) => ch.threeOsc.envRelease = v);
        body.appendChild(grid);
      } else if (ch.type === 2) {
        const grid = document.createElement("div");
        grid.className = "form-grid";
        const addO = (label, key, min, max, step) => {
          const d = document.createElement("div"); d.className = "field";
          d.innerHTML = `<label>${label}</label><input type="range" min="${min}" max="${max}" step="${step}" value="${ch.openSynth[key]}">`;
          d.querySelector("input").oninput = (e) => { ch.openSynth[key] = Number(e.target.value); api("/api/channel/open-synth", { channel: chIdx, ...ch.openSynth }); };
          grid.appendChild(d);
        };
        addO("WT Pos 1", "wtPos1", 0, 1, 0.01);
        addO("FM Amount", "fmAmount", 0, 1, 0.01);
        addO("Unison Voices", "unisonVoices", 1, 5, 1);
        addO("Unison Detune", "unisonDetune", 0, 1, 0.01);
        addO("Filter Cutoff", "filterCutoff", 0.05, 1, 0.01);
        addO("Drive", "drive", 0, 1, 0.01);
        body.appendChild(grid);
      } else if (ch.type === 3) {
        const pads = document.createElement("div");
        pads.className = "pad-grid";
        const starterPads = [state.factory.kick, state.factory.clap, state.factory.snare, state.factory.closedHat,
                             state.factory.openHat, state.factory.sub808, state.factory.rimPerc, state.factory.deepKick];
        for (let p = 0; p < 16; p++) {
          const b = document.createElement("button");
          b.className = "drum-pad";
          b.textContent = `Pad ${p + 1}`;
          b.onmousedown = async () => {
            if (starterPads[p]) await api("/api/channel/drum-pad", { channel: chIdx, pad: p, path: starterPads[p], volume: 0.9, pan: 0, pitchSt: 0, cutGroup: 0 });
            api("/api/channel/note-on", { channel: chIdx, note: 36 + p, velocity: 0.9 });
          };
          pads.appendChild(b);
        }
        body.appendChild(pads);
      }
    });
  }

  function openFXModal(trackIdx, slotIdx) {
    const tr = state.mixerTracks[trackIdx];
    const fx = tr.fxSlots[slotIdx];
    showModal(`${tr.name} Slot ${slotIdx + 1}: ${FX_NAMES[fx.type]}`, (body) => {
      const grid = document.createElement("div");
      grid.className = "form-grid";
      const addF = (label, key, min, max, step) => {
        const d = document.createElement("div"); d.className = "field";
        d.innerHTML = `<label>${label}: <span>${fx[key]}</span></label><input type="range" min="${min}" max="${max}" step="${step}" value="${fx[key]}">`;
        d.querySelector("input").oninput = (e) => {
          fx[key] = Number(e.target.value);
          d.querySelector("span").textContent = e.target.value;
          api("/api/mixer/fx", { track: trackIdx, slot: slotIdx, ...fx });
        };
        grid.appendChild(d);
      };
      addF("Wet / Dry", "wetDry", 0, 1, 0.01);
      if (fx.type === 2) {
        addF("Threshold (dB)", "compThresholdDb", -48, 0, 0.5);
        addF("Ratio", "compRatio", 1, 20, 0.5);
        addF("Attack (ms)", "compAttackMs", 0.5, 100, 0.5);
        addF("Release (ms)", "compReleaseMs", 10, 500, 5);
      } else if (fx.type === 3) {
        addF("Room Size", "revRoomSize", 0.1, 0.98, 0.01);
        addF("Dampening", "revDampening", 0, 1, 0.01);
        addF("Width", "revWidth", 0, 1, 0.01);
      } else if (fx.type === 4) {
        addF("Time (beats)", "dlyBeats", 0.125, 2.0, 0.125);
        addF("Feedback", "dlyFeedback", 0, 0.9, 0.01);
        addF("Filter Cutoff", "dlyFilterCutoff", 0.1, 1, 0.01);
      } else if (fx.type === 5) {
        addF("Drive", "wsDrive", 0, 1, 0.01);
        addF("Crush Bits", "wsCrushBits", 2, 16, 1);
      } else if (fx.type === 6) {
        addF("Rate (Hz)", "modRateHz", 0.1, 8, 0.1);
        addF("Depth", "modDepth", 0, 1, 0.01);
        addF("Feedback", "modFeedback", 0, 0.85, 0.01);
      } else if (fx.type === 7) {
        addF("Time Preset (0-5)", "gbTimePreset", 0, 5, 1);
        addF("Vol Preset (0-4)", "gbVolumePreset", 0, 4, 1);
        addF("Time Mix", "gbTimeMix", 0, 1, 0.02);
        addF("Vol Mix", "gbVolMix", 0, 1, 0.02);
      }
      body.appendChild(grid);
    });
  }

  function openExportModal() {
    showModal("Offline Audio Export (C++20 Deterministic Render)", (body) => {
      const defPath = `${state.dataDir}/Exports/OpenRoom_Mix.wav`;
      body.innerHTML = `
        <div class="field"><label>Output File Path</label><input id="exp-path" value="${defPath}"></div>
        <div class="form-grid">
          <div class="field"><label>Format</label>
            <select id="exp-fmt">
              <option value="wav24" selected>WAV 24-bit PCM</option>
              <option value="wav16">WAV 16-bit PCM</option>
              <option value="wav32f">WAV 32-bit Float</option>
            </select>
          </div>
          <div class="field"><label>Duration (beats)</label><input id="exp-beats" type="number" value="16" min="4" max="512"></div>
          <div class="field"><label>Tail (seconds)</label><input id="exp-tail" type="number" value="1.5" step="0.5" min="0" max="10"></div>
          <div class="field"><label>Normalize (-0.1 dB)</label><select id="exp-norm"><option value="0">Off</option><option value="1">On</option></select></div>
        </div>
        <button id="exp-run" class="btn-sm accent">Render Offline WAV</button>
        <div id="exp-msg" class="info-box">Ready to render via or_engine_render_offline.</div>
      `;
      $("exp-run").onclick = async () => {
        $("exp-msg").textContent = "Rendering offline...";
        const res = await api("/api/export", {
          path: $("exp-path").value,
          format: $("exp-fmt").value,
          bpm: state.bpm,
          durationBeats: Number($("exp-beats").value) || 16,
          tailSeconds: Number($("exp-tail").value) || 1.5,
          normalize: $("exp-norm").value === "1"
        });
        $("exp-msg").textContent = res.ok
          ? `Exported ${res.bytes} bytes -> ${res.path}`
          : `Export failed: ${res.error || "unknown error"}`;
      };
    });
  }

  function openProjectModal() {
    showModal("Project Save / Load (.orp)", (body) => {
      const defPath = `${state.dataDir}/Projects/MyProject.orp`;
      body.innerHTML = `
        <div class="field"><label>Project Path (.orp)</label><input id="proj-path" value="${defPath}"></div>
        <div style="display:flex;gap:6px">
          <button id="proj-save" class="btn-sm accent">Save .orp</button>
          <button id="proj-load" class="btn-sm">Load .orp</button>
        </div>
        <div id="proj-msg" class="info-box">Compatible with Open Room schemaVersion 1 JSON format.</div>
      `;
      $("proj-save").onclick = async () => {
        const doc = {
          schemaVersion: 1,
          savedAtISO: new Date().toISOString(),
          bpm: state.bpm,
          timeSignatureRaw: `${state.timeSigNum}/${state.timeSigDen}`,
          globalSwing: state.swing,
          masterVolume: state.masterVol,
          masterPitch: state.masterPitch,
          transportModeRaw: state.mode,
          selectedPatternID: state.selectedPatternId,
          rackVisibleSteps: state.visibleSteps,
          patterns: state.patterns,
          channels: state.channels.map((c) => ({
            name: c.name, typeRaw: c.type, muted: c.muted, soloed: c.soloed,
            volume: c.volume, pan: c.pan, mixerTrack: c.mixerTrack, stepLength: c.stepLength,
            cutGroup: c.cutGroup, cutByGroup: c.cutByGroup, swingMix: c.swingMix,
            samplePath: c.samplePath || null,
            stepsByPattern: c.stepsByPattern,
            pianoNotesByPattern: c.notesByPattern
          })),
          playlistClips: state.playlistClips,
          playlistMarkers: [],
          mixerTracks: state.mixerTracks.slice(0, 20),
          midiMappings: []
        };
        const res = await api("/api/project/save", { path: $("proj-path").value, document: doc });
        $("proj-msg").textContent = res.ok ? `Saved -> ${res.path}` : `Error: ${res.error}`;
      };
      $("proj-load").onclick = async () => {
        const res = await api("/api/project/load", { path: $("proj-path").value });
        if (!res.ok) { $("proj-msg").textContent = `Error: ${res.error}`; return; }
        const doc = res.document;
        state.bpm = doc.bpm || 130;
        $("inp-bpm").value = String(state.bpm);
        api("/api/transport", { bpm: state.bpm });
        if (Array.isArray(doc.channels) && doc.channels.length) {
          state.channels = doc.channels.map((sc, idx) => {
            const c = makeChannel({
              name: sc.name, type: sc.typeRaw || 0, volume: sc.volume ?? 0.85,
              pan: sc.pan ?? 0, mixerTrack: sc.mixerTrack ?? 1,
              cutGroup: sc.cutGroup ?? 0, cutByGroup: sc.cutByGroup ?? 0,
              samplePath: sc.samplePath || "", color: CHANNEL_COLORS[idx % CHANNEL_COLORS.length]
            });
            if (sc.stepsByPattern) c.stepsByPattern = sc.stepsByPattern;
            if (sc.pianoNotesByPattern) c.notesByPattern = sc.pianoNotesByPattern;
            return c;
          });
          await syncAllChannelsToEngine();
          renderChannelRack();
          drawPianoRoll();
        }
        $("proj-msg").textContent = `Loaded ${res.path}`;
      };
    });
  }

  function openEdisonModal() {
    state.activeModal = "edison";
    showModal("Edison — Master Audio Recorder", (body) => {
      body.innerHTML = `
        <div style="display:flex;gap:6px;align-items:center">
          <button id="ed-rec" class="btn-sm ${state.edisonRecording ? "active" : ""}">${state.edisonRecording ? "Stop Rec" : "Record Master"}</button>
          <button id="ed-save" class="btn-sm accent">Save 24-bit WAV</button>
          <span id="ed-frames" class="micro-lbl">0 frames</span>
        </div>
        <canvas id="cv-edison" width="520" height="120" style="background:#1B2228;border:1px solid #1E2429"></canvas>
        <div id="ed-msg" class="info-box">Records directly from C++20 Master output bus via lock-free SPSC ring buffer.</div>
      `;
      $("ed-rec").onclick = async () => {
        state.edisonRecording = !state.edisonRecording;
        await api("/api/edison/record", { recording: state.edisonRecording });
        $("ed-rec").textContent = state.edisonRecording ? "Stop Rec" : "Record Master";
        $("ed-rec").classList.toggle("active", state.edisonRecording);
      };
      $("ed-save").onclick = async () => {
        const res = await api("/api/edison/save", {});
        $("ed-msg").textContent = res.ok ? `Saved recording -> ${res.path}` : "No audio recorded yet.";
      };
    });
  }

  function openAnalyzersModal() {
    state.activeModal = "analyzers";
    showModal("Studio Analyzers — Vectorscope & 16-Band Spectrometer", (body) => {
      body.innerHTML = `
        <div style="display:flex;gap:8px">
          <canvas id="cv-vec" width="200" height="170" style="background:#1B2228;border:1px solid #1E2429"></canvas>
          <canvas id="cv-spec" width="320" height="170" style="background:#1B2228;border:1px solid #1E2429"></canvas>
        </div>
      `;
    });
  }

  function openMidiPluginsModal() {
    showModal("MIDI Inputs & External Plugins (VST3 / LV2)", (body) => {
      const render = () => {
        body.innerHTML = `
          <div style="display:flex;gap:6px">
            <button id="mp-midi" class="btn-sm">Refresh MIDI</button>
            <button id="mp-vst" class="btn-sm">Rescan VST3 / LV2</button>
          </div>
          <div class="info-box"><strong>OS / Audio:</strong> ${state.os} • ${state.backend}<br><strong>MIDI Devices (${state.midiDevices.length}):</strong> ${state.midiDevices.join(", ") || "None detected"}</div>
          <div class="info-box"><strong>Discovered External Plugins (${state.plugins.length}):</strong><br>${state.plugins.map((p) => `[${p.format}] ${p.name}`).join("<br>") || "None found in standard VST3/LV2 folders"}</div>
        `;
        $("mp-midi").onclick = async () => {
          const r = await api("/api/midi/refresh", {});
          state.midiDevices = r.devices || [];
          render();
        };
        $("mp-vst").onclick = async () => {
          const r = await api("/api/plugins/scan", {});
          state.plugins = r.plugins || [];
          render();
        };
      };
      render();
    });
  }

  // ---------- Telemetry Loop (30Hz) ----------
  function drawTopScope() {
    const cv = $("cv-scope");
    const ctx = cv.getContext("2d");
    ctx.fillStyle = "#232A30";
    ctx.fillRect(0, 0, cv.width, cv.height);
    ctx.strokeStyle = "#36444F";
    ctx.beginPath(); ctx.moveTo(0, cv.height / 2); ctx.lineTo(cv.width, cv.height / 2); ctx.stroke();

    const s = state.telemetry.scope || [];
    if (s.length < 2) return;
    ctx.strokeStyle = "#89D343";
    ctx.lineWidth = 1.25;
    ctx.beginPath();
    for (let i = 0; i < s.length; i++) {
      const x = (i / (s.length - 1)) * cv.width;
      const y = (0.5 - Math.max(-1, Math.min(1, s[i])) * 0.45) * cv.height;
      if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
    }
    ctx.stroke();
  }

  function drawAnalyzersIfOpen() {
    if (state.activeModal !== "analyzers") return;
    const cvV = $("cv-vec");
    const cvS = $("cv-spec");
    if (cvV) {
      const ctx = cvV.getContext("2d");
      ctx.fillStyle = "#1B2228"; ctx.fillRect(0, 0, cvV.width, cvV.height);
      const l = state.telemetry.stereoL || [];
      const r = state.telemetry.stereoR || [];
      ctx.fillStyle = "#89D343";
      for (let i = 0; i < Math.min(l.length, r.length); i++) {
        const x = cvV.width * 0.5 + (r[i] - l[i]) * 0.45 * cvV.width;
        const y = cvV.height * 0.5 - (l[i] + r[i]) * 0.45 * cvV.height;
        ctx.fillRect(x, y, 2, 2);
      }
    }
    if (cvS) {
      const ctx = cvS.getContext("2d");
      ctx.fillStyle = "#1B2228"; ctx.fillRect(0, 0, cvS.width, cvS.height);
      const sp = state.telemetry.spectrum16 || [];
      const bw = cvS.width / Math.max(1, sp.length);
      sp.forEach((v, i) => {
        const h = Math.min(1, v * 3) * (cvS.height - 10);
        ctx.fillStyle = "#E5953A";
        ctx.fillRect(i * bw + 2, cvS.height - h - 4, bw - 4, h);
      });
    }
  }

  let lastRenderedStep = -1;
  async function pollTelemetry() {
    try {
      const t = await api("/api/telemetry");
      if (!t.ok) return;
      state.telemetry = t;
      state.isPlaying = t.isPlaying;

      const pad = (n, d) => String(n).padStart(d, "0");
      $("lcd-clock").textContent = `${pad(t.bar, 3)}:${pad(t.beat, 2)}:${pad(t.step, 2)}`;
      $("btn-play").classList.toggle("playing", t.isPlaying);
      $("peak-l").style.width = `${Math.min(100, Math.round(t.peakL * 100))}%`;
      $("peak-r").style.width = `${Math.min(100, Math.round(t.peakR * 100))}%`;
      $("cpu-readout").innerHTML = `CPU ${t.cpu.toFixed(1)}%<br>${t.activeVoices} voices`;
      $("sb-led").classList.toggle("on", t.isRunning);
      $("sb-backend").textContent = `${state.os} • ${t.backend}`;
      $("sb-audio-spec").textContent = `${(t.sampleRate / 1000).toFixed(1)} kHz | ${t.bufferFrames} frames (${t.latencyMs.toFixed(2)} ms)`;

      if (t.mixerPeaksL) {
        for (let i = 0; i < Math.min(32, t.mixerPeaksL.length); i++) {
          const elL = $(`mx-ml-${i}`); const elR = $(`mx-mr-${i}`);
          if (elL) elL.style.height = `${Math.min(100, Math.round(t.mixerPeaksL[i] * 100))}%`;
          if (elR) elR.style.height = `${Math.min(100, Math.round(t.mixerPeaksR[i] * 100))}%`;
        }
      }

      drawTopScope();
      if (t.isPlaying) {
        drawPianoRoll();
        drawPlaylist();
        if (t.step !== lastRenderedStep) {
          lastRenderedStep = t.step;
          renderChannelRack();
        }
      }
      drawAnalyzersIfOpen();

      if (state.activeModal === "edison" && state.edisonRecording) {
        const ed = await api("/api/edison/drain", {});
        if (ed.ok && $("ed-frames")) {
          $("ed-frames").textContent = `${ed.frames} frames`;
          const cv = $("cv-edison");
          if (cv) {
            const ctx = cv.getContext("2d");
            ctx.fillStyle = "#1B2228"; ctx.fillRect(0, 0, cv.width, cv.height);
            const p = ed.peaks || [];
            const bw = cv.width / Math.max(1, p.length);
            ctx.fillStyle = "#E5953A";
            p.forEach((v, i) => {
              const h = Math.max(2, v * (cv.height - 8));
              ctx.fillRect(i * bw, (cv.height - h) * 0.5, Math.max(1, bw - 1), h);
            });
          }
        }
      }
    } catch (_) {
      // Ignore transient poll error during shutdown
    }
  }

  // ---------- Event Wiring ----------
  function wireUI() {
    $("btn-play").onclick = () => api("/api/transport", { playing: !state.isPlaying });
    $("btn-stop").onclick = () => api("/api/transport", { stopRewind: true });
    $("btn-mode-pat").onclick = () => {
      state.mode = 0;
      $("btn-mode-pat").classList.add("active"); $("btn-mode-song").classList.remove("active");
      api("/api/transport", { mode: 0 });
    };
    $("btn-mode-song").onclick = () => {
      state.mode = 1;
      $("btn-mode-song").classList.add("active"); $("btn-mode-pat").classList.remove("active");
      syncPlaylistToEngine();
      api("/api/transport", { mode: 1 });
    };
    $("inp-bpm").onchange = () => {
      state.bpm = Math.max(20, Math.min(522, Number($("inp-bpm").value) || 130));
      api("/api/transport", { bpm: state.bpm });
    };
    $("btn-tap").onclick = () => {
      const now = performance.now();
      state.tapTimes = state.tapTimes.filter((t) => now - t < 2500);
      state.tapTimes.push(now);
      if (state.tapTimes.length >= 2) {
        const diffs = [];
        for (let i = 1; i < state.tapTimes.length; i++) diffs.push(state.tapTimes[i] - state.tapTimes[i - 1]);
        const avgMs = diffs.reduce((a, b) => a + b, 0) / diffs.length;
        state.bpm = Math.round(Math.max(40, Math.min(260, 60000 / avgMs)) * 10) / 10;
        $("inp-bpm").value = String(state.bpm);
        api("/api/transport", { bpm: state.bpm });
      }
    };
    $("sel-timesig").onchange = () => {
      const [n, d] = $("sel-timesig").value.split("/").map(Number);
      state.timeSigNum = n; state.timeSigDen = d;
      api("/api/transport", { timeSigNum: n, timeSigDen: d });
    };
    $("btn-metro").onclick = () => {
      state.metronomeEnabled = !state.metronomeEnabled;
      $("btn-metro").classList.toggle("active", state.metronomeEnabled);
      api("/api/transport", { metronomeEnabled: state.metronomeEnabled });
    };
    $("sel-metro-sound").onchange = () => api("/api/transport", { metronomeSound: Number($("sel-metro-sound").value) });
    $("btn-count").onclick = () => {
      state.countdown = !state.countdown;
      $("btn-count").classList.toggle("active", state.countdown);
      api("/api/transport", { countdown: state.countdown });
    };
    $("rng-swing").oninput = () => { state.swing = Number($("rng-swing").value) / 100; api("/api/transport", { swing: state.swing }); };
    $("rng-master-vol").oninput = () => { state.masterVol = Number($("rng-master-vol").value) / 100; api("/api/transport", { masterVolume: state.masterVol }); };
    $("rng-master-pitch").oninput = () => { state.masterPitch = Number($("rng-master-pitch").value); api("/api/transport", { masterPitch: state.masterPitch }); };

    // Window toggles
    const toggleWin = (btnId, winId) => {
      $(btnId).onclick = () => {
        const hidden = $(winId).classList.toggle("hidden");
        $(btnId).classList.toggle("active", !hidden);
        $("row-top").classList.toggle("hidden", $("win-playlist").classList.contains("hidden") && $("win-rack").classList.contains("hidden"));
        $("row-bottom").classList.toggle("hidden", $("win-piano").classList.contains("hidden") && $("win-mixer").classList.contains("hidden"));
        setTimeout(() => { drawPianoRoll(); drawPlaylist(); }, 20);
      };
    };
    toggleWin("tog-browser", "browser-pane");
    toggleWin("tog-playlist", "win-playlist");
    toggleWin("tog-rack", "win-rack");
    toggleWin("tog-piano", "win-piano");
    toggleWin("tog-mixer", "win-mixer");

    $("btn-edison").onclick = openEdisonModal;
    $("btn-analyzers").onclick = openAnalyzersModal;
    $("btn-project").onclick = openProjectModal;
    $("btn-export").onclick = openExportModal;
    $("btn-midi").onclick = openMidiPluginsModal;
    $("modal-close").onclick = closeModal;
    $("modal-backdrop").onclick = (e) => { if (e.target === $("modal-backdrop")) closeModal(); };

    // Browser
    $("inp-browser-search").oninput = renderBrowser;
    $("btn-browser-rescan").onclick = () => scanBrowser($("inp-browser-dir").value.trim());
    $("btn-browser-go").onclick = () => scanBrowser($("inp-browser-dir").value.trim());
    $("btn-aud-stop").onclick = () => api("/api/audition/stop", {});
    $("btn-aud-load-ch").onclick = async () => {
      const ch = state.channels[state.selectedChannelIdx];
      if (!ch || !state.auditionPath) return;
      ch.type = 0; ch.samplePath = state.auditionPath;
      ch.name = state.auditionPath.split(/[\\/]/).pop().replace(/\.[^.]+$/, "");
      await syncChannelToEngine(state.selectedChannelIdx);
      renderChannelRack();
      setStatus(`Loaded ${ch.name} into Channel ${state.selectedChannelIdx + 1}`);
    };
    $("btn-aud-add-pl").onclick = async () => {
      if (!state.auditionPath) return;
      state.playlistClips.push({
        kind: "audio", audioPath: state.auditionPath, track: 3, startBeat: 0, durationBeats: 4,
        title: state.auditionPath.split(/[\\/]/).pop()
      });
      await syncPlaylistToEngine();
      drawPlaylist();
    };

    // Channel Rack tools
    $("sel-pattern").onchange = async () => {
      state.selectedPatternId = Number($("sel-pattern").value);
      await syncAllChannelsToEngine();
      renderPatternSelector(); renderChannelRack(); drawPianoRoll(); drawGraphEditor();
    };
    $("btn-add-pattern").onclick = async () => {
      const nextId = state.patterns.reduce((m, p) => Math.max(m, p.id), 0) + 1;
      state.patterns.push({ id: nextId, name: `Pattern ${nextId}` });
      state.selectedPatternId = nextId;
      for (const ch of state.channels) { ch.stepsByPattern[nextId] = makeSteps(); ch.notesByPattern[nextId] = []; }
      await syncAllChannelsToEngine();
      renderPatternSelector(); renderChannelRack(); drawPianoRoll();
    };
    $("sel-steps").onchange = async () => {
      state.visibleSteps = Number($("sel-steps").value);
      api("/api/transport", { loopBars: Math.max(1, Math.floor(state.visibleSteps / 16)) });
      await syncAllChannelsToEngine();
      renderChannelRack(); drawGraphEditor();
    };
    const fillSteps = async (every) => {
      const ch = state.channels[state.selectedChannelIdx];
      if (!ch) return;
      const st = ch.stepsByPattern[state.selectedPatternId];
      for (let i = 0; i < state.visibleSteps; i++) st[i].active = (i % every === 0);
      await syncChannelToEngine(state.selectedChannelIdx);
      renderChannelRack();
    };
    $("btn-fill-2").onclick = () => fillSteps(2);
    $("btn-fill-4").onclick = () => fillSteps(4);
    $("btn-euclid").onclick = async () => {
      const ch = state.channels[state.selectedChannelIdx];
      if (!ch) return;
      const st = ch.stepsByPattern[state.selectedPatternId];
      const pulses = 5, steps = state.visibleSteps;
      for (let i = 0; i < steps; i++) st[i].active = ((i * pulses) % steps) < pulses;
      await syncChannelToEngine(state.selectedChannelIdx);
      renderChannelRack();
    };
    $("btn-graph-ed").onclick = () => {
      const hidden = $("graph-editor").classList.toggle("hidden");
      $("btn-graph-ed").classList.toggle("active", !hidden);
      drawGraphEditor();
    };
    $("sel-graph-mode").onchange = drawGraphEditor;
    $("cv-graph").onmousedown = (e) => {
      const ch = state.channels[state.selectedChannelIdx];
      if (!ch) return;
      const rect = e.target.getBoundingClientRect();
      const s = Math.min(state.visibleSteps - 1, Math.max(0, Math.floor(((e.clientX - rect.left) / rect.width) * state.visibleSteps)));
      const norm = 1 - Math.max(0, Math.min(1, (e.clientY - rect.top) / rect.height));
      const mode = $("sel-graph-mode").value;
      const cell = ch.stepsByPattern[state.selectedPatternId][s];
      if (mode === "velocity") cell.velocity = norm;
      else if (mode === "note") cell.note = Math.round(36 + norm * 48);
      else if (mode === "pan") cell.pan = norm * 2 - 1;
      else if (mode === "modX") cell.modX = norm;
      else if (mode === "finePitch") cell.finePitch = (norm * 2 - 1) * 100;
      else if (mode === "shift") cell.shift = norm * 0.9;
      api("/api/channel/step", { channel: state.selectedChannelIdx, step: s, ...cell });
      drawGraphEditor();
    };
    $("sel-add-ch").onchange = async () => {
      const val = $("sel-add-ch").value;
      if (val === "") return;
      const type = Number(val);
      $("sel-add-ch").value = "";
      state.channels.push(makeChannel({
        name: `${CHANNEL_TYPES[type]} ${state.channels.length + 1}`,
        type, mixerTrack: Math.min(125, state.channels.length + 1),
        samplePath: type === 0 ? (state.factory.kick || "") : ""
      }));
      state.selectedChannelIdx = state.channels.length - 1;
      await syncAllChannelsToEngine();
      renderChannelRack(); drawPianoRoll();
    };

    // Piano Roll interactions
    document.querySelectorAll(".pr-tool").forEach((b) => {
      b.onclick = () => {
        document.querySelectorAll(".pr-tool").forEach((x) => x.classList.remove("active"));
        b.classList.add("active"); state.prTool = b.dataset.tool;
      };
    });
    $("btn-pr-slide").onclick = () => { state.prSlide = !state.prSlide; $("btn-pr-slide").classList.toggle("active", state.prSlide); };
    $("btn-pr-porta").onclick = () => { state.prPorta = !state.prPorta; $("btn-pr-porta").classList.toggle("active", state.prPorta); };
    $("btn-pr-quant").onclick = async () => {
      const ch = state.channels[state.selectedChannelIdx]; if (!ch) return;
      const notes = ch.notesByPattern[state.selectedPatternId] || [];
      notes.forEach((n) => { n.startBeat = Math.round(n.startBeat * 4) / 4; });
      await api("/api/pianoroll/sync", { channel: state.selectedChannelIdx, notes });
      drawPianoRoll();
    };
    $("btn-pr-legato").onclick = async () => {
      const ch = state.channels[state.selectedChannelIdx]; if (!ch) return;
      const notes = (ch.notesByPattern[state.selectedPatternId] || []).sort((a, b) => a.startBeat - b.startBeat);
      for (let i = 0; i < notes.length - 1; i++) {
        notes[i].durationBeats = Math.max(0.25, notes[i + 1].startBeat - notes[i].startBeat);
      }
      await api("/api/pianoroll/sync", { channel: state.selectedChannelIdx, notes });
      drawPianoRoll();
    };
    $("btn-pr-arp").onclick = async () => {
      const ch = state.channels[state.selectedChannelIdx]; if (!ch) return;
      const root = 60;
      const arp = [0, 3, 7, 10, 12, 10, 7, 3].map((st, idx) => ({
        id: idx + 1, startBeat: idx * 0.5, durationBeats: 0.4, midiNote: root + st,
        velocity: 0.85, pan: 0, isSlide: false, isPorta: false
      }));
      ch.notesByPattern[state.selectedPatternId] = arp;
      await api("/api/pianoroll/sync", { channel: state.selectedChannelIdx, notes: arp });
      renderChannelRack(); drawPianoRoll();
    };
    $("btn-pr-clear").onclick = async () => {
      const ch = state.channels[state.selectedChannelIdx]; if (!ch) return;
      ch.notesByPattern[state.selectedPatternId] = [];
      await api("/api/pianoroll/sync", { channel: state.selectedChannelIdx, notes: [] });
      renderChannelRack(); drawPianoRoll();
    };
    $("cv-pianoroll").onmousedown = async (e) => {
      const ch = state.channels[state.selectedChannelIdx]; if (!ch) return;
      const rect = e.target.getBoundingClientRect();
      const x = e.clientX - rect.left;
      const y = e.clientY - rect.top;
      const rows = PR_MAX_NOTE - PR_MIN_NOTE + 1;
      const midiNote = Math.max(PR_MIN_NOTE, Math.min(PR_MAX_NOTE, PR_MAX_NOTE - Math.floor((y / rect.height) * rows)));
      if (x < PR_KEY_W) {
        api("/api/channel/note-on", { channel: state.selectedChannelIdx, note: midiNote, velocity: 0.85 });
        setTimeout(() => api("/api/channel/note-off", { channel: state.selectedChannelIdx, note: midiNote }), 250);
        return;
      }
      const beatRaw = ((x - PR_KEY_W) / (rect.width - PR_KEY_W)) * PR_BEATS;
      const beat = Math.floor(beatRaw * 4) / 4;
      const notes = ch.notesByPattern[state.selectedPatternId] || [];
      ch.notesByPattern[state.selectedPatternId] = notes;
      const hitIdx = notes.findIndex((n) => n.midiNote === midiNote && beatRaw >= n.startBeat && beatRaw <= n.startBeat + n.durationBeats);
      if (state.prTool === "delete" || e.button === 2 || hitIdx >= 0) {
        if (hitIdx >= 0) notes.splice(hitIdx, 1);
      } else {
        notes.push({
          id: Date.now() & 0xFFFF, startBeat: beat, durationBeats: 0.5, midiNote,
          velocity: 0.88, pan: 0, isSlide: state.prSlide, isPorta: state.prPorta
        });
        api("/api/channel/note-on", { channel: state.selectedChannelIdx, note: midiNote, velocity: 0.85 });
        setTimeout(() => api("/api/channel/note-off", { channel: state.selectedChannelIdx, note: midiNote }), 180);
      }
      await api("/api/pianoroll/sync", { channel: state.selectedChannelIdx, notes });
      renderChannelRack(); drawPianoRoll();
    };
    $("cv-pianoroll").oncontextmenu = (e) => e.preventDefault();

    // Playlist interactions
    document.querySelectorAll(".pl-tool").forEach((b) => {
      b.onclick = () => {
        document.querySelectorAll(".pl-tool").forEach((x) => x.classList.remove("active"));
        b.classList.add("active"); state.plTool = b.dataset.tool;
      };
    });
    $("btn-pl-clear").onclick = async () => { state.playlistClips = []; await syncPlaylistToEngine(); drawPlaylist(); };
    $("cv-playlist").onmousedown = async (e) => {
      const rect = e.target.getBoundingClientRect();
      const x = e.clientX - rect.left;
      const y = e.clientY - rect.top;
      if (x < PL_HDR_W) return;
      const beat = Math.max(0, ((x - PL_HDR_W) / (rect.width - PL_HDR_W)) * PL_BEATS);
      if (y < PL_RULER_H) {
        api("/api/transport", { seekBeat: Math.floor(beat) });
        return;
      }
      const track = Math.min(PL_TRACKS - 1, Math.floor(((y - PL_RULER_H) / (rect.height - PL_RULER_H)) * PL_TRACKS));
      const snapBeat = Math.floor(beat);
      const hitIdx = state.playlistClips.findIndex((c) => c.track === track && beat >= c.startBeat && beat < c.startBeat + c.durationBeats);
      if (state.plTool === "delete" || e.button === 2) {
        if (hitIdx >= 0) state.playlistClips.splice(hitIdx, 1);
      } else if (hitIdx < 0) {
        const [kind, arg] = $("sel-pl-brush").value.split(":");
        if (kind === "pat") {
          state.playlistClips.push({ kind: "pat", patternId: Number(arg), track, startBeat: snapBeat, durationBeats: 4, title: `Pattern ${arg}` });
        } else {
          state.playlistClips.push({ kind: "auto", autoTarget: Number(arg), track, startBeat: snapBeat, durationBeats: 4, title: Number(arg) === 2 ? "Auto BPM" : "Auto Master Vol" });
        }
      }
      await syncPlaylistToEngine();
      drawPlaylist();
    };
    $("cv-playlist").oncontextmenu = (e) => e.preventDefault();

    // Mixer Inspector EQ & count
    $("sel-mixer-count").onchange = () => { state.visibleMixerCount = Number($("sel-mixer-count").value); renderMixer(); };
    ["low", "mid", "high"].forEach((band) => {
      $(`mx-eq-${band}`).oninput = () => {
        const tr = state.mixerTracks[state.selectedMixerTrack];
        tr.eqLowDb = Number($("mx-eq-low").value);
        tr.eqMidDb = Number($("mx-eq-mid").value);
        tr.eqHighDb = Number($("mx-eq-high").value);
        syncMixerTrack(state.selectedMixerTrack);
      };
    });

    // Global Keyboard Shortcuts + FL Typing Keyboard to Piano
    const KEY_TO_MIDI = {
      z: 48, s: 49, x: 50, d: 51, c: 52, v: 53, g: 54, b: 55, h: 56, n: 57, j: 58, m: 59,
      q: 60, "2": 61, w: 62, "3": 63, e: 64, r: 65, "5": 66, t: 67, "6": 68, y: 69, "7": 70, u: 71, i: 72, "9": 73, o: 74, "0": 75, p: 76
    };
    const held = new Set();
    window.addEventListener("keydown", (e) => {
      if (e.target && (e.target.tagName === "INPUT" || e.target.tagName === "SELECT")) return;
      if (e.code === "Space") { e.preventDefault(); if (!e.repeat) api("/api/transport", { playing: !state.isPlaying }); return; }
      if (e.key === "Escape") { if (!$("modal-backdrop").classList.contains("hidden")) closeModal(); else api("/api/transport", { allNotesOff: true }); return; }
      if (e.key === "F5") { e.preventDefault(); $("tog-playlist").click(); return; }
      if (e.key === "F6") { e.preventDefault(); $("tog-rack").click(); return; }
      if (e.key === "F7") { e.preventDefault(); $("tog-piano").click(); return; }
      if (e.key === "F9") { e.preventDefault(); $("tog-mixer").click(); return; }

      const k = e.key.toLowerCase();
      if (!e.ctrlKey && !e.metaKey && !e.altKey && KEY_TO_MIDI[k] !== undefined && !held.has(k)) {
        held.add(k);
        api("/api/channel/note-on", { channel: state.selectedChannelIdx, note: KEY_TO_MIDI[k], velocity: 0.85 });
      }
    });
    window.addEventListener("keyup", (e) => {
      const k = e.key.toLowerCase();
      if (held.has(k)) {
        held.delete(k);
        api("/api/channel/note-off", { channel: state.selectedChannelIdx, note: KEY_TO_MIDI[k] });
      }
    });
    window.addEventListener("resize", () => { drawPianoRoll(); drawPlaylist(); drawGraphEditor(); });
  }

  async function boot() {
    wireUI();
    const st = await api("/api/state");
    if (!st.ok) { setStatus("Failed to connect to OpenRoomDSP engine"); return; }

    state.os = st.os;
    state.backend = st.backend;
    state.dataDir = st.dataDir || "";
    state.factory = st.factory || {};
    state.midiDevices = st.midiDevices || [];
    state.plugins = st.plugins || [];

    // Build exact same 6 starter channels as macOS Open Room
    const kick = makeChannel({ name: "OR Punch Kick", type: 0, color: "#E5953A", volume: 0.92, mixerTrack: 1, samplePath: state.factory.kick });
    setPresetSteps(kick, 1, [0, 4, 8, 12], 0.95);
    setPresetSteps(kick, 2, [0, 3, 8, 10], 0.92);

    const clap = makeChannel({ name: "Glass Clap", type: 0, color: "#A85A62", volume: 0.80, mixerTrack: 2, samplePath: state.factory.clap });
    setPresetSteps(clap, 1, [4, 12], 0.88);
    setPresetSteps(clap, 2, [4, 12], 0.85);

    const closedHat = makeChannel({ name: "Closed Hat", type: 0, color: "#6FA3C7", volume: 0.68, pan: -0.14, mixerTrack: 3, cutGroup: 2, cutByGroup: 2, samplePath: state.factory.closedHat });
    setPresetSteps(closedHat, 1, [0, 2, 4, 6, 8, 10, 12, 14, 15], 0.72);
    setPresetSteps(closedHat, 3, Array.from({ length: 16 }, (_, i) => i), 0.68);

    const openHat = makeChannel({ name: "Open Hat", type: 0, color: "#6FA3C7", volume: 0.62, pan: 0.16, mixerTrack: 3, cutGroup: 2, cutByGroup: 2, samplePath: state.factory.openHat });
    setPresetSteps(openHat, 1, [6, 14], 0.64);

    const sub808 = makeChannel({ name: "808 Sub Bass", type: 0, color: "#7C6A99", volume: 0.86, mixerTrack: 4, cutGroup: 1, cutByGroup: 1, samplePath: state.factory.sub808 });
    sub808.notesByPattern[1] = [
      { id: 1, startBeat: 0, durationBeats: 1.5, midiNote: 48, velocity: 0.9, pan: 0, isSlide: false, isPorta: false },
      { id: 2, startBeat: 2, durationBeats: 1.0, midiNote: 51, velocity: 0.88, pan: 0, isSlide: false, isPorta: false },
      { id: 3, startBeat: 3, durationBeats: 0.75, midiNote: 55, velocity: 0.92, pan: 0, isSlide: true, isPorta: false }
    ];

    const lead = makeChannel({ name: "Open Synth Lead", type: 2, color: "#89D343", volume: 0.65, mixerTrack: 5 });
    lead.notesByPattern[2] = [
      { id: 10, startBeat: 0, durationBeats: 0.5, midiNote: 60, velocity: 0.85, pan: 0, isSlide: false, isPorta: false },
      { id: 11, startBeat: 0.5, durationBeats: 0.5, midiNote: 63, velocity: 0.85, pan: 0, isSlide: false, isPorta: false },
      { id: 12, startBeat: 1.0, durationBeats: 1.0, midiNote: 67, velocity: 0.9, pan: 0, isSlide: false, isPorta: false },
      { id: 13, startBeat: 2.0, durationBeats: 1.5, midiNote: 70, velocity: 0.88, pan: 0, isSlide: false, isPorta: false }
    ];

    state.channels = [kick, clap, closedHat, openHat, sub808, lead];

    await api("/api/transport", { bpm: state.bpm, swing: state.swing, masterVolume: state.masterVol, mode: 0, loopBars: 1 });
    await syncAllChannelsToEngine();
    await scanBrowser();
    renderPatternSelector();
    renderChannelRack();
    renderMixer();
    drawPianoRoll();
    drawPlaylist();

    $("sb-meta").textContent = `MIDI: ${state.midiDevices.length} | Plugins: ${state.plugins.length} | Open Room v1.0.0 (MIT)`;
    setStatus(`Ready on ${state.os} (${state.backend}) — Press Space to play`);

    setInterval(pollTelemetry, 33);
  }

  boot();
})();
