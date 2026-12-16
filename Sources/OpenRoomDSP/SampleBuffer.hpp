#pragma once

#include <AudioToolbox/AudioToolbox.h>
#include <CoreFoundation/CoreFoundation.h>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <memory>
#include <string>
#include <vector>

namespace openroom {

struct SampleBuffer {
    std::vector<float> left;
    std::vector<float> right;
    double sampleRate = 48000.0;
    uint32_t frameCount = 0;
    std::string filePath;
    bool normalized = false;

    float maxAbsPeak() const noexcept {
        float p = 0.0f;
        for (float v : left) p = std::max(p, std::fabs(v));
        for (float v : right) p = std::max(p, std::fabs(v));
        return p;
    }

    // Build downsampled waveform peaks for UI visualization (runs on UI thread)
    void computePeaks(float* outPeaks, uint32_t numBins) const noexcept {
        if (!outPeaks || numBins == 0) return;
        if (frameCount == 0) {
            std::fill(outPeaks, outPeaks + numBins, 0.0f);
            return;
        }
        const double framesPerBin = static_cast<double>(frameCount) / static_cast<double>(numBins);
        for (uint32_t b = 0; b < numBins; ++b) {
            const uint32_t start = static_cast<uint32_t>(b * framesPerBin);
            const uint32_t end = std::min(frameCount, std::max(start + 1, static_cast<uint32_t>((b + 1) * framesPerBin)));
            float peak = 0.0f;
            for (uint32_t i = start; i < end; ++i) {
                const float mono = 0.5f * (std::fabs(left[i]) + std::fabs(right[i]));
                if (mono > peak) peak = mono;
            }
            outPeaks[b] = peak;
        }
    }
};

// Decodes WAV, AIFF, FLAC, MP3, M4A, CAF using macOS AudioToolbox ExtAudioFile
// into stereo 32-bit float PCM at targetSampleRate. Called ONLY on UI/background thread.
inline std::shared_ptr<SampleBuffer> decodeAudioFile(const char* path, double targetSampleRate = 48000.0) {
    if (!path || path[0] == '\0') return nullptr;

    CFStringRef cfPath = CFStringCreateWithCString(kCFAllocatorDefault, path, kCFStringEncodingUTF8);
    if (!cfPath) return nullptr;
    CFURLRef url = CFURLCreateWithFileSystemPath(kCFAllocatorDefault, cfPath, kCFURLPOSIXPathStyle, false);
    CFRelease(cfPath);
    if (!url) return nullptr;

    ExtAudioFileRef extFile = nullptr;
    OSStatus status = ExtAudioFileOpenURL(url, &extFile);
    CFRelease(url);
    if (status != noErr || !extFile) return nullptr;

    // Request non-interleaved stereo 32-bit float at targetSampleRate
    AudioStreamBasicDescription clientFormat{};
    clientFormat.mSampleRate = targetSampleRate > 0.0 ? targetSampleRate : 48000.0;
    clientFormat.mFormatID = kAudioFormatLinearPCM;
    clientFormat.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved;
    clientFormat.mBitsPerChannel = 32;
    clientFormat.mChannelsPerFrame = 2;
    clientFormat.mFramesPerPacket = 1;
    clientFormat.mBytesPerFrame = sizeof(float);
    clientFormat.mBytesPerPacket = sizeof(float);

    status = ExtAudioFileSetProperty(
        extFile,
        kExtAudioFileProperty_ClientDataFormat,
        sizeof(clientFormat),
        &clientFormat
    );
    if (status != noErr) {
        ExtAudioFileDispose(extFile);
        return nullptr;
    }

    auto buf = std::make_shared<SampleBuffer>();
    buf->sampleRate = clientFormat.mSampleRate;
    buf->filePath = path;

    constexpr UInt32 kChunkFrames = 4096;
    std::vector<float> chunkL(kChunkFrames);
    std::vector<float> chunkR(kChunkFrames);

    // Cap single sample decode at 60 seconds (~11 MB stereo float) for safety
    constexpr uint32_t kMaxFrames = 48000 * 60;

    while (buf->left.size() < kMaxFrames) {
        struct {
            UInt32 mNumberBuffers;
            AudioBuffer mBuffers[2];
        } abl{};
        abl.mNumberBuffers = 2;
        abl.mBuffers[0].mNumberChannels = 1;
        abl.mBuffers[0].mDataByteSize = kChunkFrames * sizeof(float);
        abl.mBuffers[0].mData = chunkL.data();
        abl.mBuffers[1].mNumberChannels = 1;
        abl.mBuffers[1].mDataByteSize = kChunkFrames * sizeof(float);
        abl.mBuffers[1].mData = chunkR.data();

        UInt32 framesRead = kChunkFrames;
        status = ExtAudioFileRead(extFile, &framesRead, reinterpret_cast<AudioBufferList*>(&abl));
        if (status != noErr || framesRead == 0) {
            break;
        }
        buf->left.insert(buf->left.end(), chunkL.begin(), chunkL.begin() + framesRead);
        buf->right.insert(buf->right.end(), chunkR.begin(), chunkR.begin() + framesRead);
    }

    ExtAudioFileDispose(extFile);
    buf->frameCount = static_cast<uint32_t>(buf->left.size());
    if (buf->frameCount == 0) return nullptr;
    return buf;
}

} // namespace openroom
