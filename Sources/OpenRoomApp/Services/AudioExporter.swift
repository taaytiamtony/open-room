import Foundation
import AudioToolbox
import OpenRoomDSP

enum ExportAudioFormat: String, CaseIterable, Identifiable {
    case wav16 = "WAV 16-bit PCM"
    case wav24 = "WAV 24-bit PCM"
    case wav32Float = "WAV 32-bit Float"
    case flac = "FLAC Lossless"
    case m4a = "M4A (AAC 320 kbps)"

    var id: String { rawValue }
    var fileExtension: String {
        switch self {
        case .wav16, .wav24, .wav32Float: return "wav"
        case .flac: return "flac"
        case .m4a: return "m4a"
        }
    }
}

struct AudioExportOptions {
    var format: ExportAudioFormat = .wav24
    var sampleRate: Double = 48000.0
    var durationBeats: Double = 16.0
    var tailSeconds: Double = 2.0
    var normalize: Bool = false
    var splitMixerTracks: Bool = false
}

enum AudioExporter {
    /// Renders stereo float buffers offline from the C++20 engine via `or_engine_render_offline`.
    static func renderOfflineStereo(
        enginePtr: OpaquePointer,
        sampleRate: Double,
        bpm: Double,
        durationBeats: Double,
        tailSeconds: Double,
        normalize: Bool
    ) -> (left: [Float], right: [Float]) {
        let beatsPerSec = max(20.0, bpm) / 60.0
        let contentFrames = Int((durationBeats / beatsPerSec) * sampleRate)
        let tailFrames = Int(max(0.0, tailSeconds) * sampleRate)
        let totalFrames = max(256, contentFrames + tailFrames)

        var left = [Float](repeating: 0, count: totalFrames)
        var right = [Float](repeating: 0, count: totalFrames)

        or_engine_stop_and_rewind(enginePtr)
        or_engine_set_playing(enginePtr, true)

        let block = 1024
        var offset = 0
        var stoppedForTail = false

        while offset < totalFrames {
            if !stoppedForTail && offset >= contentFrames {
                or_engine_set_playing(enginePtr, false)
                or_engine_all_notes_off(enginePtr)
                stoppedForTail = true
            }
            let count = min(block, totalFrames - offset)
            left.withUnsafeMutableBufferPointer { lBuf in
                right.withUnsafeMutableBufferPointer { rBuf in
                    or_engine_render_offline(
                        enginePtr,
                        lBuf.baseAddress!.advanced(by: offset),
                        rBuf.baseAddress!.advanced(by: offset),
                        UInt32(count)
                    )
                }
            }
            offset += count
        }

        or_engine_stop_and_rewind(enginePtr)

        if normalize {
            let maxL = left.map(abs).max() ?? 0
            let maxR = right.map(abs).max() ?? 0
            let peak = max(maxL, maxR)
            if peak > 0.0001 {
                let gain = 0.985 / peak
                for i in 0..<totalFrames {
                    left[i] *= gain
                    right[i] *= gain
                }
            }
        }
        return (left, right)
    }

    /// Writes stereo float PCM to WAV (16/24/32-bit), FLAC, or M4A (AAC) via CoreAudio ExtAudioFile.
    static func writeAudioFile(
        url: URL,
        left: [Float],
        right: [Float],
        sampleRate: Double,
        format: ExportAudioFormat
    ) throws {
        try? FileManager.default.removeItem(at: url)
        let frameCount = min(left.count, right.count)

        var fileType: AudioFileTypeID
        var outDesc = AudioStreamBasicDescription()
        outDesc.mSampleRate = sampleRate
        outDesc.mChannelsPerFrame = 2

        switch format {
        case .wav16:
            fileType = kAudioFileWAVEType
            outDesc.mFormatID = kAudioFormatLinearPCM
            outDesc.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked
            outDesc.mBitsPerChannel = 16
            outDesc.mFramesPerPacket = 1
            outDesc.mBytesPerFrame = 4
            outDesc.mBytesPerPacket = 4
        case .wav24:
            fileType = kAudioFileWAVEType
            outDesc.mFormatID = kAudioFormatLinearPCM
            outDesc.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked
            outDesc.mBitsPerChannel = 24
            outDesc.mFramesPerPacket = 1
            outDesc.mBytesPerFrame = 6
            outDesc.mBytesPerPacket = 6
        case .wav32Float:
            fileType = kAudioFileWAVEType
            outDesc.mFormatID = kAudioFormatLinearPCM
            outDesc.mFormatFlags = kLinearPCMFormatFlagIsFloat | kLinearPCMFormatFlagIsPacked
            outDesc.mBitsPerChannel = 32
            outDesc.mFramesPerPacket = 1
            outDesc.mBytesPerFrame = 8
            outDesc.mBytesPerPacket = 8
        case .flac:
            fileType = kAudioFileFLACType
            outDesc.mFormatID = kAudioFormatFLAC
            outDesc.mFormatFlags = 0
            outDesc.mBitsPerChannel = 0
            outDesc.mFramesPerPacket = 0
            outDesc.mBytesPerFrame = 0
            outDesc.mBytesPerPacket = 0
        case .m4a:
            fileType = kAudioFileM4AType
            outDesc.mFormatID = kAudioFormatMPEG4AAC
            outDesc.mFormatFlags = 0
            outDesc.mBitsPerChannel = 0
            outDesc.mFramesPerPacket = 1024
            outDesc.mBytesPerFrame = 0
            outDesc.mBytesPerPacket = 0
        }

        var extFile: ExtAudioFileRef?
        let createStatus = ExtAudioFileCreateWithURL(
            url as CFURL,
            fileType,
            &outDesc,
            nil,
            AudioFileFlags.eraseFile.rawValue,
            &extFile
        )
        guard createStatus == noErr, let file = extFile else {
            throw NSError(domain: "OpenRoomExport", code: Int(createStatus), userInfo: [NSLocalizedDescriptionKey: "ExtAudioFileCreateWithURL failed (\(createStatus))"])
        }
        defer { ExtAudioFileDispose(file) }

        // Client input format: Interleaved 32-bit float stereo
        var clientDesc = AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsFloat | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 8,
            mFramesPerPacket: 1,
            mBytesPerFrame: 8,
            mChannelsPerFrame: 2,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        let propStatus = ExtAudioFileSetProperty(
            file,
            kExtAudioFileProperty_ClientDataFormat,
            UInt32(MemoryLayout<AudioStreamBasicDescription>.size),
            &clientDesc
        )
        guard propStatus == noErr else {
            throw NSError(domain: "OpenRoomExport", code: Int(propStatus), userInfo: [NSLocalizedDescriptionKey: "ClientDataFormat failed (\(propStatus))"])
        }

        // Write in 4096-frame interleaved chunks
        let chunkFrames = 4096
        var interleaved = [Float](repeating: 0, count: chunkFrames * 2)
        var offset = 0

        while offset < frameCount {
            let count = min(chunkFrames, frameCount - offset)
            for i in 0..<count {
                interleaved[i * 2] = left[offset + i]
                interleaved[i * 2 + 1] = right[offset + i]
            }
            let writeStatus: OSStatus = interleaved.withUnsafeMutableBytes { raw in
                var abl = AudioBufferList(
                    mNumberBuffers: 1,
                    mBuffers: AudioBuffer(
                        mNumberChannels: 2,
                        mDataByteSize: UInt32(count * 8),
                        mData: raw.baseAddress
                    )
                )
                return ExtAudioFileWrite(file, UInt32(count), &abl)
            }
            guard writeStatus == noErr else {
                throw NSError(domain: "OpenRoomExport", code: Int(writeStatus), userInfo: [NSLocalizedDescriptionKey: "ExtAudioFileWrite failed (\(writeStatus))"])
            }
            offset += count
        }
    }
}
