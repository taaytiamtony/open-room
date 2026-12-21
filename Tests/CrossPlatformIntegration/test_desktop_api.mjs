#!/usr/bin/env node
import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

const binPath = process.argv[2];
const uiDir = process.argv[3];
if (!binPath || !uiDir) {
  console.error("Usage: node test_desktop_api.mjs <OpenRoomDesktop-binary> <CrossPlatform/ui-dir>");
  process.exit(1);
}

let passed = 0;
let failed = 0;
const expect = (cond, msg) => {
  if (cond) passed++;
  else {
    failed++;
    console.error("FAIL:", msg);
  }
};

const proc = spawn(binPath, ["--headless", "--no-audio", "--port", "0", "--ui-dir", uiDir], {
  stdio: ["ignore", "pipe", "pipe"]
});

const ready = await new Promise((resolve, reject) => {
  let buf = "";
  const timer = setTimeout(() => reject(new Error("Timed out waiting for OPENROOM_READY")), 10000);
  proc.stdout.on("data", (chunk) => {
    buf += chunk.toString();
    const m = buf.match(/OPENROOM_READY url=(\S+) token=(\S+) backend=(.+)/);
    if (m) {
      clearTimeout(timer);
      resolve({ url: m[1], token: m[2], backend: m[3].trim() });
    }
  });
  proc.on("exit", (code) => {
    clearTimeout(timer);
    reject(new Error(`Server exited early with code ${code}`));
  });
});

const req = async (p, body = null, useToken = true) => {
  const headers = {};
  if (useToken) headers["X-OpenRoom-Token"] = ready.token;
  if (body !== null) headers["Content-Type"] = "application/json";
  const res = await fetch(`${ready.url}${p}`, {
    method: body !== null ? "POST" : "GET",
    headers,
    body: body !== null ? JSON.stringify(body) : undefined
  });
  return { status: res.status, text: await res.text() };
};

try {
  console.log(`=== Open Room Desktop Bridge Integration Test (${ready.url}) ===`);

  // 1. Static UI assets
  const html = await req("/", null, false);
  expect(html.status === 200 && html.text.includes(ready.token) && html.text.includes("OPEN ROOM"), "GET / serves index.html with injected session token");
  const css = await req("/styles.css", null, false);
  expect(css.status === 200 && css.text.includes("#252D34"), "GET /styles.css serves matte FL Studio stylesheet");
  const js = await req("/app.js", null, false);
  expect(js.status === 200 && js.text.includes("/api/telemetry"), "GET /app.js serves client app");

  // 2. Security: unauthenticated API must be rejected with 401
  const unauth = await req("/api/state", null, false);
  expect(unauth.status === 401, "API rejects missing X-OpenRoom-Token with 401");

  // 3. State & Factory Pack
  const st = JSON.parse((await req("/api/state")).text);
  expect(st.ok === true && st.factory && fs.existsSync(st.factory.kick), "GET /api/state returns valid factory pack WAV on disk");

  // 4. Browser scan
  const brw = JSON.parse((await req("/api/browser/scan", {})).text);
  expect(brw.ok === true && brw.files.length >= 8, `Browser scan discovers >= 8 factory WAVs (got ${brw.files.length})`);

  // 5. Channel setup, sample load, piano roll, playlist, mixer FX
  expect(JSON.parse((await req("/api/channel/count", { count: 2 })).text).ok, "Set channel count");
  expect(JSON.parse((await req("/api/channel/config", { channel: 0, type: 0, volume: 0.9, mixerTrack: 1, stepLength: 16 })).text).ok, "Config sampler channel");
  const loadRes = JSON.parse((await req("/api/channel/load-sample", { channel: 0, path: st.factory.kick })).text);
  expect(loadRes.ok && loadRes.peaks.length === 64, "Load factory kick sample & return 64 waveform peaks");
  expect(JSON.parse((await req("/api/channel/step", { channel: 0, step: 0, active: true, velocity: 0.95 })).text).ok, "Enable step 0");
  expect(JSON.parse((await req("/api/channel/config", { channel: 1, type: 2, volume: 0.8, mixerTrack: 2, stepLength: 16 })).text).ok, "Config Open Synth channel");
  expect(JSON.parse((await req("/api/pianoroll/sync", {
    channel: 1,
    notes: [{ id: 1, startBeat: 0, durationBeats: 1, midiNote: 60, velocity: 0.9, isSlide: false }]
  })).text).ok, "Sync Piano Roll notes");
  expect(JSON.parse((await req("/api/mixer/fx", { track: 2, slot: 0, type: 3, wetDry: 0.5, revRoomSize: 0.8 })).text).ok, "Assign Reverb 2 FX slot");

  // 6. Telemetry snapshot
  const telem = JSON.parse((await req("/api/telemetry")).text);
  expect(telem.ok && telem.spectrum16.length === 16 && telem.mixerPeaksL.length === 32, "GET /api/telemetry returns full studio telemetry");

  // 7. Project .orp Save & Load round-trip
  const tmpOrp = path.join(os.tmpdir(), `or_api_test_${Date.now()}.orp`);
  const saveRes = JSON.parse((await req("/api/project/save", {
    path: tmpOrp,
    document: { schemaVersion: 1, bpm: 128, channels: [{ name: "Kick", typeRaw: 0 }] }
  })).text);
  expect(saveRes.ok && fs.existsSync(tmpOrp), "Save .orp project file");
  const loadProj = JSON.parse((await req("/api/project/load", { path: tmpOrp })).text);
  expect(loadProj.ok && loadProj.document.bpm === 128, "Load .orp project round-trip matches");
  fs.rmSync(tmpOrp, { force: true });

  // 8. Offline WAV export through bridge
  const tmpWav = path.join(os.tmpdir(), `or_api_export_${Date.now()}.wav`);
  const expRes = JSON.parse((await req("/api/export", {
    path: tmpWav, format: "wav24", bpm: 130, durationBeats: 4, tailSeconds: 0.25, normalize: true
  })).text);
  expect(expRes.ok && expRes.bytes > 100000, `Offline WAV export wrote ${expRes.bytes} bytes`);
  const hdr = fs.readFileSync(tmpWav).subarray(0, 12).toString("ascii");
  expect(hdr.startsWith("RIFF") && hdr.endsWith("WAVE"), "Exported file has valid RIFF/WAVE header");
  fs.rmSync(tmpWav, { force: true });

  console.log(`Result: ${passed} assertions passed, ${failed} failed.`);
} finally {
  proc.kill("SIGTERM");
  await new Promise((r) => setTimeout(r, 150));
}

process.exit(failed === 0 ? 0 : 1);
