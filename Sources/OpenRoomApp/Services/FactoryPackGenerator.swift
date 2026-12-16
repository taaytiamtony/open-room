import Foundation

/// Procedurally generates a crisp, studio-grade starter WAV sample pack (48 kHz 16-bit Stereo PCM)
/// into Application Support so Open Room has real playable drums & 808s immediately on first launch.
enum FactoryPackGenerator {
    static let sampleRate: Double = 48000.0

    static var factoryRootURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return appSupport
            .appendingPathComponent("Open Room", isDirectory: true)
            .appendingPathComponent("FactoryPacks", isDirectory: true)
    }

    struct StarterPaths {
        let kick: URL
        let clap: URL
        let snare: URL
        let closedHat: URL
        let openHat: URL
        let sub808: URL
        let rimPerc: URL
    }

    @discardableResult
    static func ensureFactoryPacks() -> StarterPaths {
        let root = factoryRootURL
        let kicksDir = root.appendingPathComponent("Drums/Kicks", isDirectory: true)
        let clapsDir = root.appendingPathComponent("Drums/Claps & Snares", isDirectory: true)
        let hatsDir = root.appendingPathComponent("Drums/Hi-Hats", isDirectory: true)
        let bassDir = root.appendingPathComponent("808 & Sub Bass", isDirectory: true)
        let percDir = root.appendingPathComponent("Percussion", isDirectory: true)

        for dir in [kicksDir, clapsDir, hatsDir, bassDir, percDir] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        let kickURL = kicksDir.appendingPathComponent("OR_Punch_Kick.wav")
        let deepKickURL = kicksDir.appendingPathComponent("OR_Deep_Kick.wav")
        let clapURL = clapsDir.appendingPathComponent("OR_Glass_Clap.wav")
        let snareURL = clapsDir.appendingPathComponent("OR_Crisp_Snare.wav")
        let closedHatURL = hatsDir.appendingPathComponent("OR_Closed_Hat.wav")
        let openHatURL = hatsDir.appendingPathComponent("OR_Open_Hat.wav")
        let sub808URL = bassDir.appendingPathComponent("OR_Sub_808_C.wav")
        let rimURL = percDir.appendingPathComponent("OR_Rim_Perc.wav")

        if !FileManager.default.fileExists(atPath: kickURL.path) {
            writeStereoWav(url: kickURL, frames: synthKick(duration: 0.38, startFreq: 175, endFreq: 46, punch: 0.85))
        }
        if !FileManager.default.fileExists(atPath: deepKickURL.path) {
            writeStereoWav(url: deepKickURL, frames: synthKick(duration: 0.46, startFreq: 135, endFreq: 38, punch: 0.55))
        }
        if !FileManager.default.fileExists(atPath: clapURL.path) {
            writeStereoWav(url: clapURL, frames: synthClap(duration: 0.30))
        }
        if !FileManager.default.fileExists(atPath: snareURL.path) {
            writeStereoWav(url: snareURL, frames: synthSnare(duration: 0.26))
        }
        if !FileManager.default.fileExists(atPath: closedHatURL.path) {
            writeStereoWav(url: closedHatURL, frames: synthHiHat(duration: 0.085, decay: 44.0))
        }
        if !FileManager.default.fileExists(atPath: openHatURL.path) {
            writeStereoWav(url: openHatURL, frames: synthHiHat(duration: 0.48, decay: 7.5))
        }
        if !FileManager.default.fileExists(atPath: sub808URL.path) {
            writeStereoWav(url: sub808URL, frames: synth808(duration: 1.15, rootHz: 65.4064)) // C2 sub tuned cleanly
        }
        if !FileManager.default.fileExists(atPath: rimURL.path) {
            writeStereoWav(url: rimURL, frames: synthRim(duration: 0.14))
        }

        return StarterPaths(
            kick: kickURL,
            clap: clapURL,
            snare: snareURL,
            closedHat: closedHatURL,
            openHat: openHatURL,
            sub808: sub808URL,
            rimPerc: rimURL
        )
    }

    // MARK: - Procedural Studio Drum & 808 Synthesis

    private static func synthKick(duration: Double, startFreq: Double, endFreq: Double, punch: Double) -> ([Float], [Float]) {
        let count = Int(duration * sampleRate)
        var l = [Float](repeating: 0, count: count)
        var r = [Float](repeating: 0, count: count)
        var phase = 0.0
        var noiseSeed: UInt32 = 0x1948A3F1

        for i in 0..<count {
            let t = Double(i) / sampleRate
            let freq = endFreq + (startFreq - endFreq) * exp(-t * 34.0)
            phase += 2.0 * Double.pi * freq / sampleRate
            let body = sin(phase)
            let ampEnv = min(1.0, t / 0.0015) * exp(-t * 8.2)
            noiseSeed = noiseSeed &* 1664525 &+ 1013904223
            let n = Double(Int32(bitPattern: noiseSeed)) / 2147483648.0
            let click = (sin(2.0 * Double.pi * 2400.0 * t) * 0.4 + n * 0.35) * exp(-t * 140.0) * punch
            let raw = tanh((body * ampEnv * 1.45 + click) * 1.25) * 0.92
            l[i] = Float(raw)
            r[i] = Float(raw)
        }
        return (l, r)
    }

    private static func synthClap(duration: Double) -> ([Float], [Float]) {
        let count = Int(duration * sampleRate)
        var l = [Float](repeating: 0, count: count)
        var r = [Float](repeating: 0, count: count)
        var seedL: UInt32 = 0x71A29311
        var seedR: UInt32 = 0x391F02C7
        var hpL = 0.0, lpL = 0.0, hpR = 0.0, lpR = 0.0

        let tapTimes = [0.0, 0.011, 0.022, 0.034]
        for i in 0..<count {
            let t = Double(i) / sampleRate
            var env = 0.0
            for (idx, tap) in tapTimes.enumerated() where t >= tap {
                let dt = t - tap
                let decay = idx == tapTimes.count - 1 ? 14.5 : 85.0
                let weight = idx == tapTimes.count - 1 ? 1.0 : 0.72
                env += weight * exp(-dt * decay)
            }
            seedL = seedL &* 1664525 &+ 1013904223
            seedR = seedR &* 1664525 &+ 1013904223
            let nL = Double(Int32(bitPattern: seedL)) / 2147483648.0
            let nR = Double(Int32(bitPattern: seedR)) / 2147483648.0

            // Band-pass around 1.1–3.2 kHz
            lpL += 0.28 * (nL - lpL)
            hpL += 0.06 * (lpL - hpL)
            let bpL = (lpL - hpL) * 2.2

            lpR += 0.28 * (nR - lpR)
            hpR += 0.06 * (lpR - hpR)
            let bpR = (lpR - hpR) * 2.2

            l[i] = Float(tanh(bpL * env * 1.6) * 0.85)
            r[i] = Float(tanh(bpR * env * 1.6) * 0.85)
        }
        return (l, r)
    }

    private static func synthSnare(duration: Double) -> ([Float], [Float]) {
        let count = Int(duration * sampleRate)
        var l = [Float](repeating: 0, count: count)
        var r = [Float](repeating: 0, count: count)
        var phase = 0.0
        var seed: UInt32 = 0x55A19F03
        var prevN = 0.0

        for i in 0..<count {
            let t = Double(i) / sampleRate
            let freq = 185.0 + 115.0 * exp(-t * 45.0)
            phase += 2.0 * Double.pi * freq / sampleRate
            let body = sin(phase) * exp(-t * 18.0) * 0.65

            seed = seed &* 1664525 &+ 1013904223
            let n = Double(Int32(bitPattern: seed)) / 2147483648.0
            let hp = n - prevN * 0.72
            prevN = n
            let wires = hp * exp(-t * 16.0) * 0.85

            let out = tanh((body + wires) * 1.35) * 0.88
            l[i] = Float(out)
            r[i] = Float(out)
        }
        return (l, r)
    }

    private static func synthHiHat(duration: Double, decay: Double) -> ([Float], [Float]) {
        let count = Int(duration * sampleRate)
        var l = [Float](repeating: 0, count: count)
        var r = [Float](repeating: 0, count: count)
        var seedL: UInt32 = 0xA419B2C3
        var seedR: UInt32 = 0xF109C7D1
        var prevL = 0.0, prevR = 0.0

        // Classic 808 metallic square harmonic bank
        let ratios = [1.0, 1.342, 1.617, 1.926, 2.502, 2.663]
        let baseFreq = 3100.0

        for i in 0..<count {
            let t = Double(i) / sampleRate
            var metal = 0.0
            for ratio in ratios {
                metal += sin(2.0 * Double.pi * baseFreq * ratio * t) > 0 ? 1.0 : -1.0
            }
            metal /= Double(ratios.count)

            seedL = seedL &* 1664525 &+ 1013904223
            seedR = seedR &* 1664525 &+ 1013904223
            let nL = Double(Int32(bitPattern: seedL)) / 2147483648.0
            let nR = Double(Int32(bitPattern: seedR)) / 2147483648.0

            let rawL = 0.45 * metal + 0.55 * nL
            let rawR = 0.45 * metal + 0.55 * nR
            let hpL = rawL - prevL * 0.86
            let hpR = rawR - prevR * 0.86
            prevL = rawL
            prevR = rawR

            let env = min(1.0, t / 0.0008) * exp(-t * decay)
            l[i] = Float(tanh(hpL * env * 1.4) * 0.72)
            r[i] = Float(tanh(hpR * env * 1.4) * 0.72)
        }
        return (l, r)
    }

    private static func synth808(duration: Double, rootHz: Double) -> ([Float], [Float]) {
        let count = Int(duration * sampleRate)
        var l = [Float](repeating: 0, count: count)
        var r = [Float](repeating: 0, count: count)
        var phase = 0.0

        for i in 0..<count {
            let t = Double(i) / sampleRate
            let pitchEnv = rootHz * (1.0 + 1.8 * exp(-t * 42.0))
            phase += 2.0 * Double.pi * pitchEnv / sampleRate
            let fundamental = sin(phase)
            let harmonic2 = sin(phase * 2.0) * 0.20
            let ampEnv = min(1.0, t / 0.004) * exp(-t * 2.4)
            let saturated = tanh((fundamental + harmonic2) * 1.55) * ampEnv * 0.90
            l[i] = Float(saturated)
            r[i] = Float(saturated)
        }
        return (l, r)
    }

    private static func synthRim(duration: Double) -> ([Float], [Float]) {
        let count = Int(duration * sampleRate)
        var l = [Float](repeating: 0, count: count)
        var r = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let t = Double(i) / sampleRate
            let f1 = 1520.0 * (1.0 + 0.25 * exp(-t * 50.0))
            let f2 = 460.0
            let s = (0.65 * sin(2.0 * Double.pi * f1 * t) + 0.35 * sin(2.0 * Double.pi * f2 * t)) * exp(-t * 36.0)
            let out = Float(tanh(s * 1.5) * 0.80)
            l[i] = out
            r[i] = out
        }
        return (l, r)
    }

    private static func writeStereoWav(url: URL, frames: ([Float], [Float])) {
        let (left, right) = frames
        let numFrames = min(left.count, right.count)
        let numChannels: UInt16 = 2
        let bitsPerSample: UInt16 = 16
        let sr = UInt32(sampleRate)
        let byteRate = sr * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let blockAlign = numChannels * (bitsPerSample / 8)
        let dataSize = UInt32(numFrames) * UInt32(blockAlign)
        let riffSize = 36 + dataSize

        var data = Data(capacity: Int(44 + dataSize))
        data.append(contentsOf: "RIFF".utf8)
        data.append(littleEndian: riffSize)
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        data.append(littleEndian: UInt32(16))
        data.append(littleEndian: UInt16(1)) // PCM
        data.append(littleEndian: numChannels)
        data.append(littleEndian: sr)
        data.append(littleEndian: byteRate)
        data.append(littleEndian: blockAlign)
        data.append(littleEndian: bitsPerSample)
        data.append(contentsOf: "data".utf8)
        data.append(littleEndian: dataSize)

        for i in 0..<numFrames {
            let sL = Int16(max(-1.0, min(1.0, left[i])) * 32767.0)
            let sR = Int16(max(-1.0, min(1.0, right[i])) * 32767.0)
            data.append(littleEndian: sL)
            data.append(littleEndian: sR)
        }
        try? data.write(to: url, options: .atomic)
    }
}

private extension Data {
    mutating func append<T: FixedWidthInteger>(littleEndian value: T) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }
}
