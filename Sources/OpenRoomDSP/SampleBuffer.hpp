#pragma once

#if defined(__APPLE__)
#include <AudioToolbox/AudioToolbox.h>
#include <CoreFoundation/CoreFoundation.h>
#endif

#if defined(_WIN32)
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#elif !defined(__APPLE__)
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>
#endif

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <fstream>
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

namespace detail {

inline uint16_t readLE16(const uint8_t* p) noexcept {
    return static_cast<uint16_t>(p[0]) | (static_cast<uint16_t>(p[1]) << 8);
}

inline uint32_t readLE32(const uint8_t* p) noexcept {
    return static_cast<uint32_t>(p[0])
        | (static_cast<uint32_t>(p[1]) << 8)
        | (static_cast<uint32_t>(p[2]) << 16)
        | (static_cast<uint32_t>(p[3]) << 24);
}

inline uint16_t readBE16(const uint8_t* p) noexcept {
    return (static_cast<uint16_t>(p[0]) << 8) | static_cast<uint16_t>(p[1]);
}

inline uint32_t readBE32(const uint8_t* p) noexcept {
    return (static_cast<uint32_t>(p[0]) << 24)
        | (static_cast<uint32_t>(p[1]) << 16)
        | (static_cast<uint32_t>(p[2]) << 8)
        | static_cast<uint32_t>(p[3]);
}

// Parse 80-bit IEEE 754 extended float (used in AIFF COMM sampleRate field)
inline double readIEEE80Extended(const uint8_t* b) noexcept {
    const int sign = (b[0] & 0x80) ? -1 : 1;
    const int exponent = ((static_cast<int>(b[0] & 0x7F) << 8) | static_cast<int>(b[1])) - 16383;
    uint64_t mantissa = 0;
    for (int i = 2; i < 10; ++i) {
        mantissa = (mantissa << 8) | b[i];
    }
    if (exponent == -16383 && mantissa == 0) return 0.0;
    if (exponent == 16384) return 0.0;
    return sign * std::ldexp(static_cast<double>(mantissa), exponent - 63);
}

inline void resampleStereoLinear(
    const std::vector<float>& srcL,
    const std::vector<float>& srcR,
    double srcRate,
    double dstRate,
    uint32_t maxFrames,
    std::vector<float>& outL,
    std::vector<float>& outR
) {
    if (srcL.empty() || srcRate <= 0.0 || dstRate <= 0.0) return;

    if (std::fabs(srcRate - dstRate) < 1.0) {
        const size_t count = std::min<size_t>(srcL.size(), maxFrames);
        outL.assign(srcL.begin(), srcL.begin() + static_cast<std::ptrdiff_t>(count));
        outR.assign(srcR.begin(), srcR.begin() + static_cast<std::ptrdiff_t>(count));
        return;
    }

    const double ratio = srcRate / dstRate;
    const size_t dstCount = std::min<size_t>(
        maxFrames,
        static_cast<size_t>(std::max(1.0, std::floor(static_cast<double>(srcL.size()) / ratio)))
    );
    outL.resize(dstCount);
    outR.resize(dstCount);

    const size_t lastIdx = srcL.size() - 1;
    for (size_t i = 0; i < dstCount; ++i) {
        const double srcPos = static_cast<double>(i) * ratio;
        const size_t idx0 = std::min(lastIdx, static_cast<size_t>(srcPos));
        const size_t idx1 = std::min(lastIdx, idx0 + 1);
        const float frac = static_cast<float>(srcPos - static_cast<double>(idx0));
        outL[i] = srcL[idx0] + (srcL[idx1] - srcL[idx0]) * frac;
        outR[i] = srcR[idx0] + (srcR[idx1] - srcR[idx0]) * frac;
    }
}

inline std::shared_ptr<SampleBuffer> decodeWavBytes(
    const std::vector<uint8_t>& bytes,
    const char* path,
    double targetSampleRate
) {
    if (bytes.size() < 44) return nullptr;
    if (std::memcmp(bytes.data(), "RIFF", 4) != 0 || std::memcmp(bytes.data() + 8, "WAVE", 4) != 0) {
        return nullptr;
    }

    uint16_t audioFormat = 0;
    uint16_t numChannels = 0;
    uint32_t sampleRate = 0;
    uint16_t bitsPerSample = 0;
    bool hasFmt = false;

    const uint8_t* dataPtr = nullptr;
    uint32_t dataSize = 0;

    size_t pos = 12;
    while (pos + 8 <= bytes.size()) {
        const uint8_t* hdr = bytes.data() + pos;
        const uint32_t chunkSize = readLE32(hdr + 4);
        pos += 8;
        if (pos > bytes.size()) break;
        const size_t avail = std::min<size_t>(chunkSize, bytes.size() - pos);

        if (std::memcmp(hdr, "fmt ", 4) == 0 && avail >= 16) {
            audioFormat = readLE16(bytes.data() + pos);
            numChannels = readLE16(bytes.data() + pos + 2);
            sampleRate = readLE32(bytes.data() + pos + 4);
            bitsPerSample = readLE16(bytes.data() + pos + 14);
            if (audioFormat == 0xFFFE && avail >= 40) {
                // WAVE_FORMAT_EXTENSIBLE: SubFormat GUID starts at offset 24
                audioFormat = readLE16(bytes.data() + pos + 24);
            }
            hasFmt = true;
        } else if (std::memcmp(hdr, "data", 4) == 0) {
            dataPtr = bytes.data() + pos;
            dataSize = static_cast<uint32_t>(avail);
            if (hasFmt) break;
        }

        pos += chunkSize;
        if (chunkSize & 1u) ++pos; // RIFF chunks are word-aligned
    }

    if (!hasFmt || !dataPtr || dataSize == 0 || numChannels == 0 || sampleRate == 0) {
        return nullptr;
    }

    const uint32_t bytesPerSample = bitsPerSample / 8;
    if (bytesPerSample == 0) return nullptr;
    const uint32_t frameStride = bytesPerSample * numChannels;
    if (frameStride == 0) return nullptr;

    const double sr = targetSampleRate > 0.0 ? targetSampleRate : 48000.0;
    const uint32_t maxTargetFrames = static_cast<uint32_t>(sr * 60.0);
    const uint32_t totalSrcFrames = dataSize / frameStride;
    const uint32_t maxSrcFrames = static_cast<uint32_t>(
        std::min<double>(totalSrcFrames, static_cast<double>(sampleRate) * 60.5)
    );
    if (maxSrcFrames == 0) return nullptr;

    auto readSampleFloat = [&](const uint8_t* p) noexcept -> float {
        if (audioFormat == 1) { // PCM integer
            switch (bitsPerSample) {
                case 8:
                    return (static_cast<float>(p[0]) - 128.0f) / 128.0f;
                case 16: {
                    const int16_t v = static_cast<int16_t>(readLE16(p));
                    return static_cast<float>(v) / 32768.0f;
                }
                case 24: {
                    int32_t v = static_cast<int32_t>(p[0])
                        | (static_cast<int32_t>(p[1]) << 8)
                        | (static_cast<int32_t>(p[2]) << 16);
                    if (v & 0x800000) v |= ~0xFFFFFF;
                    return static_cast<float>(v) / 8388608.0f;
                }
                case 32: {
                    const int32_t v = static_cast<int32_t>(readLE32(p));
                    return static_cast<float>(static_cast<double>(v) / 2147483648.0);
                }
                default:
                    return 0.0f;
            }
        } else if (audioFormat == 3) { // IEEE float
            if (bitsPerSample == 32) {
                float f = 0.0f;
                std::memcpy(&f, p, sizeof(float));
                return std::isfinite(f) ? f : 0.0f;
            } else if (bitsPerSample == 64) {
                double d = 0.0;
                std::memcpy(&d, p, sizeof(double));
                return std::isfinite(d) ? static_cast<float>(d) : 0.0f;
            }
        }
        return 0.0f;
    };

    if (audioFormat != 1 && audioFormat != 3) return nullptr;

    std::vector<float> srcL(maxSrcFrames);
    std::vector<float> srcR(maxSrcFrames);
    for (uint32_t i = 0; i < maxSrcFrames; ++i) {
        const uint8_t* frame = dataPtr + static_cast<size_t>(i) * frameStride;
        const float l = readSampleFloat(frame);
        const float r = (numChannels >= 2) ? readSampleFloat(frame + bytesPerSample) : l;
        srcL[i] = l;
        srcR[i] = r;
    }

    auto buf = std::make_shared<SampleBuffer>();
    buf->sampleRate = sr;
    buf->filePath = path;
    resampleStereoLinear(srcL, srcR, static_cast<double>(sampleRate), sr, maxTargetFrames, buf->left, buf->right);
    buf->frameCount = static_cast<uint32_t>(buf->left.size());
    return buf->frameCount > 0 ? buf : nullptr;
}

inline std::shared_ptr<SampleBuffer> decodeAiffBytes(
    const std::vector<uint8_t>& bytes,
    const char* path,
    double targetSampleRate
) {
    if (bytes.size() < 46) return nullptr;
    if (std::memcmp(bytes.data(), "FORM", 4) != 0) return nullptr;
    if (std::memcmp(bytes.data() + 8, "AIFF", 4) != 0 && std::memcmp(bytes.data() + 8, "AIFC", 4) != 0) {
        return nullptr;
    }

    uint16_t numChannels = 0;
    uint32_t numSampleFrames = 0;
    uint16_t sampleSize = 0;
    double sampleRate = 0.0;
    bool hasComm = false;
    bool compressed = false;

    const uint8_t* ssndData = nullptr;
    size_t ssndBytes = 0;

    size_t pos = 12;
    while (pos + 8 <= bytes.size()) {
        const uint8_t* hdr = bytes.data() + pos;
        const uint32_t chunkSize = readBE32(hdr + 4);
        pos += 8;
        if (pos > bytes.size()) break;
        const size_t avail = std::min<size_t>(chunkSize, bytes.size() - pos);

        if (std::memcmp(hdr, "COMM", 4) == 0 && avail >= 18) {
            numChannels = readBE16(bytes.data() + pos);
            numSampleFrames = readBE32(bytes.data() + pos + 2);
            sampleSize = readBE16(bytes.data() + pos + 6);
            sampleRate = readIEEE80Extended(bytes.data() + pos + 8);
            if (avail >= 22 && std::memcmp(bytes.data() + pos + 18, "NONE", 4) != 0) {
                compressed = true;
            }
            hasComm = true;
        } else if (std::memcmp(hdr, "SSND", 4) == 0 && avail >= 8) {
            const uint32_t offset = readBE32(bytes.data() + pos);
            if (8 + offset < avail) {
                ssndData = bytes.data() + pos + 8 + offset;
                ssndBytes = avail - 8 - offset;
            }
        }

        pos += chunkSize;
        if (chunkSize & 1u) ++pos;
    }

    if (!hasComm || compressed || !ssndData || numChannels == 0 || sampleRate <= 0.0 || sampleSize == 0) {
        return nullptr;
    }

    const uint32_t bytesPerSample = (sampleSize + 7) / 8;
    const uint32_t frameStride = bytesPerSample * numChannels;
    if (frameStride == 0) return nullptr;

    const uint32_t availFrames = static_cast<uint32_t>(ssndBytes / frameStride);
    const uint32_t totalSrcFrames = std::min(numSampleFrames, availFrames);
    const uint32_t maxSrcFrames = static_cast<uint32_t>(
        std::min<double>(totalSrcFrames, sampleRate * 60.5)
    );
    if (maxSrcFrames == 0) return nullptr;

    auto readBEPCM = [&](const uint8_t* p) noexcept -> float {
        switch (bytesPerSample) {
            case 1:
                return static_cast<float>(static_cast<int8_t>(p[0])) / 128.0f;
            case 2: {
                const int16_t v = static_cast<int16_t>(readBE16(p));
                return static_cast<float>(v) / 32768.0f;
            }
            case 3: {
                int32_t v = (static_cast<int32_t>(p[0]) << 16)
                    | (static_cast<int32_t>(p[1]) << 8)
                    | static_cast<int32_t>(p[2]);
                if (v & 0x800000) v |= ~0xFFFFFF;
                return static_cast<float>(v) / 8388608.0f;
            }
            case 4: {
                const int32_t v = static_cast<int32_t>(readBE32(p));
                return static_cast<float>(static_cast<double>(v) / 2147483648.0);
            }
            default:
                return 0.0f;
        }
    };

    std::vector<float> srcL(maxSrcFrames);
    std::vector<float> srcR(maxSrcFrames);
    for (uint32_t i = 0; i < maxSrcFrames; ++i) {
        const uint8_t* frame = ssndData + static_cast<size_t>(i) * frameStride;
        const float l = readBEPCM(frame);
        const float r = (numChannels >= 2) ? readBEPCM(frame + bytesPerSample) : l;
        srcL[i] = l;
        srcR[i] = r;
    }

    const double sr = targetSampleRate > 0.0 ? targetSampleRate : 48000.0;
    const uint32_t maxTargetFrames = static_cast<uint32_t>(sr * 60.0);
    auto buf = std::make_shared<SampleBuffer>();
    buf->sampleRate = sr;
    buf->filePath = path;
    resampleStereoLinear(srcL, srcR, sampleRate, sr, maxTargetFrames, buf->left, buf->right);
    buf->frameCount = static_cast<uint32_t>(buf->left.size());
    return buf->frameCount > 0 ? buf : nullptr;
}

// Optional ffmpeg CLI pipe fallback for MP3/FLAC/M4A/OGG on Windows & Linux.
// Never uses a shell (no command injection risk) and runs strictly on UI/background threads.
inline std::shared_ptr<SampleBuffer> decodeWithFfmpegPipe(const char* path, double targetSampleRate) {
#if defined(__APPLE__)
    (void)path;
    (void)targetSampleRate;
    return nullptr;
#else
    if (!path || path[0] == '\0') return nullptr;
    const double sr = targetSampleRate > 0.0 ? targetSampleRate : 48000.0;
    const uint32_t srInt = static_cast<uint32_t>(std::round(sr));
    const uint32_t maxFrames = static_cast<uint32_t>(sr * 60.0);
    const size_t maxBytes = static_cast<size_t>(maxFrames) * 2 * sizeof(float);

    std::vector<uint8_t> pcmBytes;

#if defined(_WIN32)
    auto utf8ToWide = [](const std::string& s) -> std::wstring {
        if (s.empty()) return {};
        const int len = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, nullptr, 0);
        if (len <= 0) return {};
        std::wstring ws(static_cast<size_t>(len - 1), L'\0');
        MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, ws.data(), len);
        return ws;
    };

    SECURITY_ATTRIBUTES sa{};
    sa.nLength = sizeof(sa);
    sa.bInheritHandle = TRUE;

    HANDLE readPipe = nullptr;
    HANDLE writePipe = nullptr;
    if (!CreatePipe(&readPipe, &writePipe, &sa, 0)) return nullptr;
    SetHandleInformation(readPipe, HANDLE_FLAG_INHERIT, 0);

    STARTUPINFOW si{};
    si.cb = sizeof(si);
    si.dwFlags = STARTF_USESTDHANDLES;
    si.hStdOutput = writePipe;
    si.hStdError = GetStdHandle(STD_ERROR_HANDLE);
    si.hStdInput = nullptr;

    PROCESS_INFORMATION pi{};
    std::wstring cmd = L"ffmpeg.exe -v error -nostdin -i \"";
    const std::wstring wpath = utf8ToWide(path);
    for (wchar_t ch : wpath) {
        if (ch == L'"') cmd += L"\\\"";
        else cmd += ch;
    }
    cmd += L"\" -f f32le -ac 2 -ar " + std::to_wstring(srInt) + L" pipe:1";

    std::vector<wchar_t> cmdBuf(cmd.begin(), cmd.end());
    cmdBuf.push_back(L'\0');

    const BOOL ok = CreateProcessW(
        nullptr, cmdBuf.data(), nullptr, nullptr, TRUE, CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi
    );
    CloseHandle(writePipe);
    if (!ok) {
        CloseHandle(readPipe);
        return nullptr;
    }

    uint8_t chunk[16384];
    DWORD bytesRead = 0;
    while (pcmBytes.size() < maxBytes && ReadFile(readPipe, chunk, sizeof(chunk), &bytesRead, nullptr) && bytesRead > 0) {
        const size_t take = std::min<size_t>(bytesRead, maxBytes - pcmBytes.size());
        pcmBytes.insert(pcmBytes.end(), chunk, chunk + take);
    }
    CloseHandle(readPipe);
    WaitForSingleObject(pi.hProcess, 5000);
    CloseHandle(pi.hProcess);
    CloseHandle(pi.hThread);
#else
    int pipefd[2];
    if (pipe(pipefd) != 0) return nullptr;

    const pid_t pid = fork();
    if (pid < 0) {
        close(pipefd[0]);
        close(pipefd[1]);
        return nullptr;
    }
    if (pid == 0) {
        close(pipefd[0]);
        dup2(pipefd[1], STDOUT_FILENO);
        close(pipefd[1]);
        const std::string srStr = std::to_string(srInt);
        const char* argv[] = {
            "ffmpeg", "-v", "error", "-nostdin", "-i", path,
            "-f", "f32le", "-ac", "2", "-ar", srStr.c_str(), "pipe:1", nullptr
        };
        execvp("ffmpeg", const_cast<char* const*>(argv));
        _exit(127);
    }

    close(pipefd[1]);
    uint8_t chunk[16384];
    ssize_t n = 0;
    while (pcmBytes.size() < maxBytes && (n = read(pipefd[0], chunk, sizeof(chunk))) > 0) {
        const size_t take = std::min<size_t>(static_cast<size_t>(n), maxBytes - pcmBytes.size());
        pcmBytes.insert(pcmBytes.end(), chunk, chunk + take);
    }
    close(pipefd[0]);
    int status = 0;
    waitpid(pid, &status, 0);
#endif

    const size_t frameCount = pcmBytes.size() / (2 * sizeof(float));
    if (frameCount == 0) return nullptr;

    auto buf = std::make_shared<SampleBuffer>();
    buf->sampleRate = sr;
    buf->filePath = path;
    buf->left.resize(frameCount);
    buf->right.resize(frameCount);
    const float* interleaved = reinterpret_cast<const float*>(pcmBytes.data());
    for (size_t i = 0; i < frameCount; ++i) {
        const float l = interleaved[i * 2];
        const float r = interleaved[i * 2 + 1];
        buf->left[i] = std::isfinite(l) ? l : 0.0f;
        buf->right[i] = std::isfinite(r) ? r : 0.0f;
    }
    buf->frameCount = static_cast<uint32_t>(frameCount);
    return buf;
#endif
}

} // namespace detail

// Portable zero-dependency C++20 decoder (WAV 8/16/24/32 PCM + 32/64 Float + AIFF + ffmpeg fallback).
// Always compiled so unit tests can verify it on every OS including macOS.
inline std::shared_ptr<SampleBuffer> decodeAudioFilePortable(const char* path, double targetSampleRate = 48000.0) {
    if (!path || path[0] == '\0') return nullptr;

    const std::filesystem::path fsPath(
        std::u8string(reinterpret_cast<const char8_t*>(path))
    );
    std::ifstream file(fsPath, std::ios::binary | std::ios::ate);
    if (!file.is_open()) return nullptr;

    const std::streamoff size = file.tellg();
    if (size <= 0 || size > 256LL * 1024LL * 1024LL) return nullptr;

    file.seekg(0, std::ios::beg);
    std::vector<uint8_t> bytes(static_cast<size_t>(size));
    if (!file.read(reinterpret_cast<char*>(bytes.data()), size)) return nullptr;

    if (auto wav = detail::decodeWavBytes(bytes, path, targetSampleRate)) {
        return wav;
    }
    if (auto aiff = detail::decodeAiffBytes(bytes, path, targetSampleRate)) {
        return aiff;
    }
    return detail::decodeWithFfmpegPipe(path, targetSampleRate);
}

// Platform-dispatched audio file decoder.
// macOS uses native AudioToolbox ExtAudioFile (WAV/AIFF/FLAC/MP3/M4A/CAF);
// Windows & Linux use decodeAudioFilePortable (zero-dependency WAV/AIFF + optional ffmpeg).
inline std::shared_ptr<SampleBuffer> decodeAudioFile(const char* path, double targetSampleRate = 48000.0) {
#if defined(__APPLE__) && !defined(OPENROOM_FORCE_PORTABLE_DECODER)
    if (!path || path[0] == '\0') return nullptr;

    CFStringRef cfPath = CFStringCreateWithCString(kCFAllocatorDefault, path, kCFStringEncodingUTF8);
    if (!cfPath) return nullptr;
    CFURLRef url = CFURLCreateWithFileSystemPath(kCFAllocatorDefault, cfPath, kCFURLPOSIXPathStyle, false);
    CFRelease(cfPath);
    if (!url) return nullptr;

    ExtAudioFileRef extFile = nullptr;
    OSStatus status = ExtAudioFileOpenURL(url, &extFile);
    CFRelease(url);
    if (status != noErr || !extFile) {
        return decodeAudioFilePortable(path, targetSampleRate);
    }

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
        return decodeAudioFilePortable(path, targetSampleRate);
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
#else
    return decodeAudioFilePortable(path, targetSampleRate);
#endif
}

} // namespace openroom
