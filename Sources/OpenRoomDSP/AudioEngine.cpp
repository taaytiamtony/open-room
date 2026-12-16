#include "AudioEngine.hpp"

#include <Accelerate/Accelerate.h>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstring>

namespace openroom {

namespace {
inline float softClip(float x) noexcept {
    if (x > 1.0f) return 1.0f - std::exp(-(x - 1.0f)) * 0.1f;
    if (x < -1.0f) return -1.0f + std::exp((x + 1.0f)) * 0.1f;
    return x;
}
} // namespace

AudioEngine::AudioEngine(double initialSampleRate, uint32_t preferredBufferFrames) noexcept
    : sampleRate_(initialSampleRate > 0.0 ? initialSampleRate : 48000.0),
      bufferFrames_(preferredBufferFrames > 0 ? preferredBufferFrames : 256) {
    previewSynth_.setSampleRate(sampleRate_);
    sequencer_.setSampleRate(sampleRate_);
    playlist_.setSampleRate(sampleRate_);
    mixer_.setSampleRate(sampleRate_);
    telemSampleRate_.store(sampleRate_, std::memory_order_relaxed);
    telemBufferFrames_.store(bufferFrames_, std::memory_order_relaxed);
}

AudioEngine::~AudioEngine() noexcept {
    stop();
}

void AudioEngine::configureLowLatencyDevice() noexcept {
    AudioDeviceID deviceID = kAudioObjectUnknown;
    UInt32 propSize = sizeof(deviceID);
    AudioObjectPropertyAddress addr = {
        kAudioHardwarePropertyDefaultOutputDevice,
        kAudioObjectPropertyScopeGlobal,
        kAudioObjectPropertyElementMain
    };

    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &addr, 0, nullptr, &propSize, &deviceID) != noErr ||
        deviceID == kAudioObjectUnknown) {
        return;
    }

    Float64 nominalSR = 0.0;
    propSize = sizeof(nominalSR);
    AudioObjectPropertyAddress srAddr = {
        kAudioDevicePropertyNominalSampleRate,
        kAudioObjectPropertyScopeOutput,
        kAudioObjectPropertyElementMain
    };
    if (AudioObjectGetPropertyData(deviceID, &srAddr, 0, nullptr, &propSize, &nominalSR) == noErr && nominalSR >= 22050.0) {
        sampleRate_ = nominalSR;
        previewSynth_.setSampleRate(sampleRate_);
        sequencer_.setSampleRate(sampleRate_);
        playlist_.setSampleRate(sampleRate_);
        mixer_.setSampleRate(sampleRate_);
        telemSampleRate_.store(sampleRate_, std::memory_order_relaxed);
    }

    UInt32 requestedFrames = bufferFrames_;
    propSize = sizeof(requestedFrames);
    AudioObjectPropertyAddress bufAddr = {
        kAudioDevicePropertyBufferFrameSize,
        kAudioObjectPropertyScopeOutput,
        kAudioObjectPropertyElementMain
    };
    AudioObjectSetPropertyData(deviceID, &bufAddr, 0, nullptr, propSize, &requestedFrames);

    UInt32 actualFrames = bufferFrames_;
    propSize = sizeof(actualFrames);
    if (AudioObjectGetPropertyData(deviceID, &bufAddr, 0, nullptr, &propSize, &actualFrames) == noErr && actualFrames > 0) {
        bufferFrames_ = actualFrames;
        telemBufferFrames_.store(bufferFrames_, std::memory_order_relaxed);
    }
}

bool AudioEngine::start() noexcept {
    if (isRunning_.load(std::memory_order_acquire)) {
        return true;
    }

    configureLowLatencyDevice();

    AudioComponentDescription desc{};
    desc.componentType = kAudioUnitType_Output;
    desc.componentSubType = kAudioUnitSubType_DefaultOutput;
    desc.componentManufacturer = kAudioUnitManufacturer_Apple;

    AudioComponent comp = AudioComponentFindNext(nullptr, &desc);
    if (!comp) return false;

    if (AudioComponentInstanceNew(comp, &outputUnit_) != noErr || !outputUnit_) {
        return false;
    }

    AudioStreamBasicDescription asbd{};
    asbd.mSampleRate = sampleRate_;
    asbd.mFormatID = kAudioFormatLinearPCM;
    asbd.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved;
    asbd.mBitsPerChannel = 32;
    asbd.mChannelsPerFrame = 2;
    asbd.mFramesPerPacket = 1;
    asbd.mBytesPerFrame = sizeof(float);
    asbd.mBytesPerPacket = sizeof(float);

    OSStatus status = AudioUnitSetProperty(
        outputUnit_,
        kAudioUnitProperty_StreamFormat,
        kAudioUnitScope_Input,
        0,
        &asbd,
        sizeof(asbd)
    );
    if (status != noErr) {
        AudioComponentInstanceDispose(outputUnit_);
        outputUnit_ = nullptr;
        return false;
    }

    AURenderCallbackStruct cb{};
    cb.inputProc = &AudioEngine::renderCallback;
    cb.inputProcRefCon = this;

    status = AudioUnitSetProperty(
        outputUnit_,
        kAudioUnitProperty_SetRenderCallback,
        kAudioUnitScope_Input,
        0,
        &cb,
        sizeof(cb)
    );
    if (status != noErr) {
        AudioComponentInstanceDispose(outputUnit_);
        outputUnit_ = nullptr;
        return false;
    }

    if (AudioUnitInitialize(outputUnit_) != noErr) {
        AudioComponentInstanceDispose(outputUnit_);
        outputUnit_ = nullptr;
        return false;
    }

    if (AudioOutputUnitStart(outputUnit_) != noErr) {
        AudioUnitUninitialize(outputUnit_);
        AudioComponentInstanceDispose(outputUnit_);
        outputUnit_ = nullptr;
        return false;
    }

    isRunning_.store(true, std::memory_order_release);
    return true;
}

void AudioEngine::stop() noexcept {
    if (outputUnit_) {
        AudioOutputUnitStop(outputUnit_);
        AudioUnitUninitialize(outputUnit_);
        AudioComponentInstanceDispose(outputUnit_);
        outputUnit_ = nullptr;
    }
    isRunning_.store(false, std::memory_order_release);
}

void AudioEngine::setPlaying(bool playing) noexcept {
    isPlaying_.store(playing, std::memory_order_release);
}

void AudioEngine::stopAndRewind() noexcept {
    isPlaying_.store(false, std::memory_order_release);
    EngineCommand cmd{};
    cmd.type = EngineCmdType::Rewind;
    commandQueue_.push(cmd);
}

void AudioEngine::seekBeat(double beat) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::SeekBeat;
    cmd.doublePayload = std::max(0.0, beat);
    commandQueue_.push(cmd);
}

void AudioEngine::setBpm(double bpm) noexcept {
    bpm_.store(std::clamp(bpm, 20.0, 522.0), std::memory_order_relaxed);
}

void AudioEngine::setTimeSignature(int32_t num, int32_t den) noexcept {
    const int32_t validNum = std::clamp(num, 1, 16);
    const int32_t validDen = (den == 2 || den == 4 || den == 8 || den == 16) ? den : 4;
    timeSigNum_.store(validNum, std::memory_order_relaxed);
    timeSigDen_.store(validDen, std::memory_order_relaxed);
}

void AudioEngine::setTransportMode(ORTransportMode mode) noexcept {
    transportMode_.store(static_cast<int32_t>(mode), std::memory_order_relaxed);
}

void AudioEngine::setLoopBars(int32_t bars) noexcept {
    loopBars_.store(std::clamp(bars, 1, 64), std::memory_order_relaxed);
}

void AudioEngine::setCountdownEnabled(bool enabled) noexcept {
    countdownEnabled_.store(enabled, std::memory_order_relaxed);
}

void AudioEngine::setSwing(float swingAmount) noexcept {
    swingAmount_.store(std::clamp(swingAmount, 0.0f, 1.0f), std::memory_order_relaxed);
}

void AudioEngine::setMetronomeEnabled(bool enabled) noexcept {
    metronomeEnabled_.store(enabled, std::memory_order_relaxed);
}

void AudioEngine::setMetronomeSound(ORMetronomeSound sound) noexcept {
    metronomeSound_.store(static_cast<int32_t>(sound), std::memory_order_relaxed);
}

void AudioEngine::setMetronomeVolume(float volume) noexcept {
    metronomeVolume_.store(std::clamp(volume, 0.0f, 1.5f), std::memory_order_relaxed);
}

void AudioEngine::setMasterVolume(float volume) noexcept {
    masterVolume_.store(std::clamp(volume, 0.0f, 1.5f), std::memory_order_relaxed);
}

void AudioEngine::setMasterPitch(float semitones) noexcept {
    masterPitch_.store(std::clamp(semitones, -12.0f, 12.0f), std::memory_order_relaxed);
}

void AudioEngine::setChannelCount(int32_t count) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::SetChannelCount;
    cmd.channelIndex = count;
    commandQueue_.push(cmd);
}

void AudioEngine::setChannelConfig(
    int32_t channelIndex,
    ORChannelType type,
    bool muted,
    bool soloed,
    float volume,
    float pan,
    int32_t mixerTrack,
    int32_t stepLength,
    int32_t cutGroup,
    int32_t cutByGroup,
    float swingMix
) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::SetChannelConfig;
    cmd.channelIndex = channelIndex;
    cmd.channelType = type;
    cmd.muted = muted;
    cmd.soloed = soloed;
    cmd.volume = std::clamp(volume, 0.0f, 1.5f);
    cmd.pan = std::clamp(pan, -1.0f, 1.0f);
    cmd.mixerTrack = std::clamp(mixerTrack, 0, 125);
    cmd.stepLength = std::clamp(stepLength, 1, kMaxSteps);
    cmd.cutGroup = std::clamp(cutGroup, 0, 16);
    cmd.cutByGroup = std::clamp(cutByGroup, 0, 16);
    cmd.swingMix = std::clamp(swingMix, 0.0f, 1.0f);
    commandQueue_.push(cmd);
}

void AudioEngine::setStep(int32_t channelIndex, int32_t stepIndex, ORStepParams params) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::SetStep;
    cmd.channelIndex = channelIndex;
    cmd.stepIndex = stepIndex;
    cmd.stepParams = params;
    commandQueue_.push(cmd);
}

bool AudioEngine::loadChannelSample(int32_t channelIndex, const char* filePath) {
    if (channelIndex < 0 || channelIndex >= kMaxChannels) return false;
    auto decoded = decodeAudioFile(filePath, sampleRate_);
    if (!decoded) return false;

    sampleRetainPool_.push_back(decoded);
    uiChannelSamples_[channelIndex] = decoded;

    EngineCommand cmd{};
    cmd.type = EngineCmdType::SetChannelSample;
    cmd.channelIndex = channelIndex;
    cmd.samplePtr = decoded.get();
    commandQueue_.push(cmd);
    return true;
}

uint32_t AudioEngine::getChannelWaveform(int32_t channelIndex, float* outPeaks, uint32_t numBins) const noexcept {
    if (channelIndex < 0 || channelIndex >= kMaxChannels || !outPeaks || numBins == 0) return 0;
    const auto& buf = uiChannelSamples_[channelIndex];
    if (!buf) return 0;
    buf->computePeaks(outPeaks, numBins);
    return numBins;
}

void AudioEngine::setSamplerParams(int32_t channelIndex, ORSamplerParams params) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::SetSamplerParams;
    cmd.channelIndex = channelIndex;
    cmd.samplerParams = params;
    commandQueue_.push(cmd);
}

void AudioEngine::setThreeOscParams(int32_t channelIndex, ORThreeOscParams params) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::SetThreeOscParams;
    cmd.channelIndex = channelIndex;
    cmd.threeOscParams = params;
    commandQueue_.push(cmd);
}

void AudioEngine::setOpenSynthParams(int32_t channelIndex, OROpenSynthParams params) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::SetOpenSynthParams;
    cmd.channelIndex = channelIndex;
    cmd.openSynthParams = params;
    commandQueue_.push(cmd);
}

bool AudioEngine::loadDrumPadSample(int32_t channelIndex, int32_t padIndex, const char* filePath, float vol, float pan, float pitchSt, int32_t cutGroup) {
    if (channelIndex < 0 || channelIndex >= kMaxChannels || padIndex < 0 || padIndex >= 16) return false;
    std::shared_ptr<SampleBuffer> buf = nullptr;
    if (filePath && filePath[0] != '\0') {
        for (const auto& ex : sampleRetainPool_) {
            if (ex && ex->filePath == filePath) { buf = ex; break; }
        }
        if (!buf) {
            buf = decodeAudioFile(filePath, sampleRate_);
            if (!buf) return false;
            sampleRetainPool_.push_back(buf);
        }
    }
    EngineCommand cmd{};
    cmd.type = EngineCmdType::SetDrumPad;
    cmd.channelIndex = channelIndex;
    cmd.stepIndex = padIndex;
    cmd.samplePtr = buf ? buf.get() : nullptr;
    cmd.auxFloat = vol;
    cmd.auxFloat2 = pan;
    cmd.auxFloat3 = pitchSt;
    cmd.auxIntA = cutGroup;
    commandQueue_.push(cmd);
    return true;
}

void AudioEngine::setSlicerRegions(int32_t channelIndex, int32_t sliceCount, const float* starts, const float* ends, const float* pitches) noexcept {
    if (channelIndex < 0 || channelIndex >= kMaxChannels || !starts || !ends) return;
    EngineCommand cmd{};
    cmd.type = EngineCmdType::SetSlicerRegions;
    cmd.channelIndex = channelIndex;
    cmd.auxIntA = std::clamp(sliceCount, 1, 16);
    for (int i = 0; i < cmd.auxIntA; ++i) {
        cmd.slicerRegions[i].startNorm = std::clamp(starts[i], 0.0f, 0.98f);
        cmd.slicerRegions[i].endNorm = std::clamp(ends[i], cmd.slicerRegions[i].startNorm + 0.01f, 1.0f);
        cmd.slicerRegions[i].pitchSemitones = pitches ? std::clamp(pitches[i], -24.0f, 24.0f) : 0.0f;
    }
    commandQueue_.push(cmd);
}

void AudioEngine::setLayerConfig(int32_t channelIndex, uint32_t childMask, bool splitZones) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::SetLayerConfig;
    cmd.channelIndex = channelIndex;
    cmd.auxMask = childMask;
    cmd.auxBool = splitZones;
    commandQueue_.push(cmd);
}

uint32_t AudioEngine::readStereoScope(float* outL, float* outR, uint32_t maxSamples) noexcept {
    if (!outL || !outR || maxSamples == 0) return 0;
    const uint32_t nL = static_cast<uint32_t>(stereoScopeL_.popBatch(outL, maxSamples));
    const uint32_t nR = static_cast<uint32_t>(stereoScopeR_.popBatch(outR, maxSamples));
    return std::min(nL, nR);
}

void AudioEngine::setEdisonRecording(bool recording) noexcept {
    if (recording) {
        edisonRingL_.reset();
        edisonRingR_.reset();
    }
    edisonRecording_.store(recording, std::memory_order_release);
}

uint32_t AudioEngine::drainEdison(float* outL, float* outR, uint32_t maxFrames) noexcept {
    if (!outL || !outR || maxFrames == 0) return 0;
    const uint32_t nL = static_cast<uint32_t>(edisonRingL_.popBatch(outL, maxFrames));
    const uint32_t nR = static_cast<uint32_t>(edisonRingR_.popBatch(outR, maxFrames));
    return std::min(nL, nR);
}

void AudioEngine::clearPianoNotes(int32_t channelIndex) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::ClearPianoNotes;
    cmd.channelIndex = channelIndex;
    commandQueue_.push(cmd);
}

void AudioEngine::addPianoNote(int32_t channelIndex, ORPianoNote note) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::AddPianoNote;
    cmd.channelIndex = channelIndex;
    cmd.pianoNote = note;
    commandQueue_.push(cmd);
}

double AudioEngine::getChannelActivePitch(int32_t channelIndex) const noexcept {
    return sequencer_.firstActiveVoicePitch(channelIndex);
}

void AudioEngine::setSongLengthBeats(double beats) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::SetSongLength;
    cmd.doublePayload = std::max(4.0, beats);
    commandQueue_.push(cmd);
}

void AudioEngine::clearSongEvents() noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::ClearSongEvents;
    commandQueue_.push(cmd);
}

void AudioEngine::addSongEvent(ORSongEvent ev) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::AddSongEvent;
    cmd.songEvent = ev;
    commandQueue_.push(cmd);
}

void AudioEngine::clearAudioClips() noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::ClearAudioClips;
    commandQueue_.push(cmd);
}

bool AudioEngine::addAudioClip(ORAudioClipDesc desc, float* outPeaks, uint32_t numBins) {
    if (!desc.file_path) return false;
    // Reuse already-decoded buffer if path matches pool (fast zero-disk re-sync!)
    std::shared_ptr<SampleBuffer> buf = nullptr;
    for (const auto& existing : sampleRetainPool_) {
        if (existing && existing->filePath == desc.file_path) {
            buf = existing;
            break;
        }
    }
    if (!buf) {
        buf = decodeAudioFile(desc.file_path, sampleRate_);
        if (!buf) return false;
        sampleRetainPool_.push_back(buf);
    }

    if (outPeaks && numBins > 0) {
        buf->computePeaks(outPeaks, numBins);
    }

    EngineCommand cmd{};
    cmd.type = EngineCmdType::AddAudioClip;
    cmd.audioClip.active = true;
    cmd.audioClip.muted = desc.muted;
    cmd.audioClip.sample = buf.get();
    cmd.audioClip.startBeat = std::max(0.0, desc.start_beat);
    cmd.audioClip.durationBeats = std::max(0.0625, desc.duration_beats);
    cmd.audioClip.offsetBeats = std::max(0.0, desc.offset_beats);
    cmd.audioClip.fadeInBeats = std::max(0.0, desc.fade_in_beats);
    cmd.audioClip.fadeOutBeats = std::max(0.0, desc.fade_out_beats);
    cmd.audioClip.gain = std::clamp(desc.gain, 0.0f, 2.0f);
    cmd.audioClip.playbackRate = std::clamp(desc.playback_rate, 0.25f, 4.0f);
    cmd.audioClip.reverse = desc.reverse;
    cmd.audioClip.normalize = desc.normalize;
    commandQueue_.push(cmd);
    return true;
}

void AudioEngine::clearAutoClips() noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::ClearAutoClips;
    commandQueue_.push(cmd);
}

void AudioEngine::addAutoClip(ORAutoClipDesc desc) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::AddAutoClip;
    cmd.autoClip.active = true;
    cmd.autoClip.muted = desc.muted;
    cmd.autoClip.target = static_cast<AutomationTarget>(std::clamp(desc.target, 0, 3));
    cmd.autoClip.targetChannel = desc.target_channel;
    cmd.autoClip.startBeat = std::max(0.0, desc.start_beat);
    cmd.autoClip.durationBeats = std::max(0.125, desc.duration_beats);
    cmd.autoClip.minRange = desc.min_range;
    cmd.autoClip.maxRange = desc.max_range;
    cmd.autoClip.pointCount = std::clamp(desc.point_count, 0, kMaxAutoPoints);
    for (int i = 0; i < cmd.autoClip.pointCount; ++i) {
        cmd.autoClip.points[i].beatOffset = desc.points[i].beat_offset;
        cmd.autoClip.points[i].value = std::clamp(desc.points[i].value, 0.0f, 1.0f);
        cmd.autoClip.points[i].tension = std::clamp(desc.points[i].tension, -1.0f, 1.0f);
        cmd.autoClip.points[i].mode = static_cast<AutomationCurveMode>(std::clamp(desc.points[i].curve_mode, 0, 7));
    }
    commandQueue_.push(cmd);
}

void AudioEngine::setMixerTrack(int32_t trackIndex, ORMixerTrackParams params) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::SetMixerTrack;
    cmd.channelIndex = trackIndex;
    cmd.mixerTrackParams = params;
    commandQueue_.push(cmd);
}

void AudioEngine::setMixerSend(int32_t srcTrack, int32_t sendSlot, int32_t destTrack, float amount, bool isSidechain) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::SetMixerSend;
    cmd.channelIndex = srcTrack;
    cmd.auxIntA = sendSlot;
    cmd.auxIntB = destTrack;
    cmd.auxFloat = amount;
    cmd.auxBool = isSidechain;
    commandQueue_.push(cmd);
}

void AudioEngine::setMixerFXSlot(int32_t trackIndex, int32_t fxSlot, ORFXParams params) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::SetMixerFXSlot;
    cmd.channelIndex = trackIndex;
    cmd.stepIndex = fxSlot;
    cmd.fxParams = params;
    commandQueue_.push(cmd);
}

void AudioEngine::swapMixerFXSlots(int32_t trackIndex, int32_t slotA, int32_t slotB) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::SwapMixerFXSlots;
    cmd.channelIndex = trackIndex;
    cmd.auxIntA = slotA;
    cmd.auxIntB = slotB;
    commandQueue_.push(cmd);
}

void AudioEngine::getMixerPeaks(float* outL, float* outR, uint32_t maxTracks) const noexcept {
    if (!outL || !outR) return;
    const uint32_t n = std::min<uint32_t>(maxTracks, static_cast<uint32_t>(kNumMixerTracks));
    for (uint32_t i = 0; i < n; ++i) {
        mixer_.getTrackPeaks(static_cast<int>(i), outL[i], outR[i]);
    }
}

void AudioEngine::getSpectrum16(float* out16) const noexcept {
    mixer_.getSpectrum16(out16);
}

float AudioEngine::getFXGainReductionDb(int32_t trackIndex, int32_t fxSlot) const noexcept {
    return mixer_.getSlotGainReductionDb(trackIndex, fxSlot);
}

void AudioEngine::channelNoteOn(int32_t channelIndex, uint8_t midiNote, float velocity) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::ChannelNoteOn;
    cmd.channelIndex = channelIndex;
    cmd.note = midiNote;
    cmd.velocity = velocity;
    commandQueue_.push(cmd);
}

void AudioEngine::channelNoteOff(int32_t channelIndex, uint8_t midiNote) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::ChannelNoteOff;
    cmd.channelIndex = channelIndex;
    cmd.note = midiNote;
    commandQueue_.push(cmd);
}

void AudioEngine::noteOn(uint8_t midiNote, float velocity) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::PreviewNoteOn;
    cmd.note = midiNote;
    cmd.velocity = velocity;
    commandQueue_.push(cmd);
}

void AudioEngine::noteOff(uint8_t midiNote) noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::PreviewNoteOff;
    cmd.note = midiNote;
    commandQueue_.push(cmd);
}

void AudioEngine::allNotesOff() noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::AllNotesOff;
    commandQueue_.push(cmd);
}

bool AudioEngine::auditionFile(const char* filePath, float* outPeaks, uint32_t numBins) {
    auto decoded = decodeAudioFile(filePath, sampleRate_);
    if (!decoded) return false;

    if (outPeaks && numBins > 0) {
        decoded->computePeaks(outPeaks, numBins);
    }

    sampleRetainPool_.push_back(decoded);
    EngineCommand cmd{};
    cmd.type = EngineCmdType::AuditionStart;
    cmd.samplePtr = decoded.get();
    commandQueue_.push(cmd);
    return true;
}

void AudioEngine::auditionStop() noexcept {
    EngineCommand cmd{};
    cmd.type = EngineCmdType::AuditionStop;
    commandQueue_.push(cmd);
}

ORTelemetry AudioEngine::getTelemetry() const noexcept {
    ORTelemetry t{};
    t.is_playing = isPlaying_.load(std::memory_order_acquire);
    t.is_running = isRunning_.load(std::memory_order_acquire);
    t.countdown_beats_left = telemCountdownLeft_.load(std::memory_order_relaxed);
    t.sample_position = telemSamplePos_.load(std::memory_order_relaxed);
    t.ppq_position = telemPpqPos_.load(std::memory_order_relaxed);
    t.bar = telemBar_.load(std::memory_order_relaxed);
    t.beat = telemBeat_.load(std::memory_order_relaxed);
    t.step = telemStep_.load(std::memory_order_relaxed);
    t.bpm = bpm_.load(std::memory_order_relaxed);
    t.time_sig_num = timeSigNum_.load(std::memory_order_relaxed);
    t.time_sig_den = timeSigDen_.load(std::memory_order_relaxed);
    t.peak_l = telemPeakL_.load(std::memory_order_relaxed);
    t.peak_r = telemPeakR_.load(std::memory_order_relaxed);
    t.cpu_load_percent = telemCpuPercent_.load(std::memory_order_relaxed);
    t.active_voices = telemActiveVoices_.load(std::memory_order_relaxed);
    t.sample_rate = telemSampleRate_.load(std::memory_order_relaxed);
    t.buffer_frames = telemBufferFrames_.load(std::memory_order_relaxed);
    t.latency_ms = t.sample_rate > 0.0
        ? static_cast<float>((static_cast<double>(t.buffer_frames) / t.sample_rate) * 1000.0)
        : 0.0f;
    t.audition_playing = telemAuditionPlaying_.load(std::memory_order_relaxed);
    t.audition_progress = telemAuditionProgress_.load(std::memory_order_relaxed);
    return t;
}

uint32_t AudioEngine::readScope(float* outSamples, uint32_t maxSamples) noexcept {
    if (!outSamples || maxSamples == 0) return 0;
    return static_cast<uint32_t>(scopeRing_.popBatch(outSamples, maxSamples));
}

OSStatus AudioEngine::renderCallback(
    void* inRefCon,
    AudioUnitRenderActionFlags* /*ioActionFlags*/,
    const AudioTimeStamp* /*inTimeStamp*/,
    UInt32 /*inBusNumber*/,
    UInt32 inNumberFrames,
    AudioBufferList* ioData
) noexcept {
    auto* engine = static_cast<AudioEngine*>(inRefCon);
    if (!engine || !ioData || ioData->mNumberBuffers < 1) {
        return noErr;
    }

    float* outL = static_cast<float*>(ioData->mBuffers[0].mData);
    float* outR = (ioData->mNumberBuffers >= 2)
        ? static_cast<float*>(ioData->mBuffers[1].mData)
        : outL;

    if (!outL) return noErr;
    engine->processBlock(outL, outR, inNumberFrames);
    return noErr;
}

void AudioEngine::applyCommand(const EngineCommand& cmd) noexcept {
    switch (cmd.type) {
        case EngineCmdType::PreviewNoteOn:
            previewSynth_.noteOn(cmd.note, cmd.velocity);
            break;
        case EngineCmdType::PreviewNoteOff:
            previewSynth_.noteOff(cmd.note);
            break;
        case EngineCmdType::AllNotesOff:
            previewSynth_.allNotesOff();
            sequencer_.allNotesOff();
            break;
        case EngineCmdType::Rewind:
            samplePosition_ = 0;
            beatPhase_ = 0.0;
            lastTriggeredBeatIndex_ = -1;
            countdownBeatsRemaining_ = 0;
            countdownPhase_ = 0.0;
            songPrevBeatPhase_ = -1.0;
            sequencer_.resetTiming();
            sequencer_.allNotesOff();
            break;
        case EngineCmdType::SeekBeat:
            beatPhase_ = std::max(0.0, cmd.doublePayload);
            lastTriggeredBeatIndex_ = -1;
            songPrevBeatPhase_ = -1.0;
            sequencer_.resetTiming();
            sequencer_.allNotesOff();
            break;
        case EngineCmdType::SetSongLength:
            playlist_.setSongLengthBeats(cmd.doublePayload);
            break;
        case EngineCmdType::ClearSongEvents:
            playlist_.clearSongEvents();
            break;
        case EngineCmdType::AddSongEvent: {
            SongScheduledEvent ev{};
            ev.id = cmd.songEvent.id;
            ev.channelIndex = cmd.songEvent.channel_index;
            ev.startBeat = cmd.songEvent.start_beat;
            ev.durationBeats = cmd.songEvent.duration_beats;
            ev.midiNote = cmd.songEvent.midi_note;
            ev.velocity = cmd.songEvent.velocity;
            ev.pan = cmd.songEvent.pan;
            ev.releaseScale = cmd.songEvent.release_scale;
            ev.modX = cmd.songEvent.mod_x;
            ev.finePitchCents = cmd.songEvent.fine_pitch_cents;
            ev.colorGroup = cmd.songEvent.color_group;
            ev.isSlide = cmd.songEvent.is_slide;
            ev.isPorta = cmd.songEvent.is_porta;
            playlist_.addSongEvent(ev);
            break;
        }
        case EngineCmdType::ClearAudioClips:
            playlist_.clearAudioClips();
            break;
        case EngineCmdType::AddAudioClip:
            playlist_.addAudioClip(cmd.audioClip);
            break;
        case EngineCmdType::ClearAutoClips:
            playlist_.clearAutoClips();
            break;
        case EngineCmdType::AddAutoClip:
            playlist_.addAutoClip(cmd.autoClip);
            break;
        case EngineCmdType::SetMixerTrack:
            if (cmd.channelIndex >= 0 && cmd.channelIndex < kNumMixerTracks) {
                auto& t = mixer_.track(cmd.channelIndex);
                t.volume = std::clamp(cmd.mixerTrackParams.volume, 0.0f, 1.5f);
                t.pan = std::clamp(cmd.mixerTrackParams.pan, -1.0f, 1.0f);
                t.stereoSep = std::clamp(cmd.mixerTrackParams.stereo_sep, -1.0f, 1.0f);
                t.polarityInvert = cmd.mixerTrackParams.polarity_invert;
                t.swapLR = cmd.mixerTrackParams.swap_lr;
                t.muted = cmd.mixerTrackParams.muted;
                t.soloed = cmd.mixerTrackParams.soloed;
                t.routeToMaster = (cmd.channelIndex == 0) ? false : cmd.mixerTrackParams.route_to_master;
                t.eqLowDb = std::clamp(cmd.mixerTrackParams.eq_low_db, -12.0f, 12.0f);
                t.eqMidDb = std::clamp(cmd.mixerTrackParams.eq_mid_db, -12.0f, 12.0f);
                t.eqHighDb = std::clamp(cmd.mixerTrackParams.eq_high_db, -12.0f, 12.0f);
                t.pdcDelaySamples = std::clamp(cmd.mixerTrackParams.pdc_delay_samples, 0, kMaxPdcSamples - 1);
                mixer_.updateTrackEQ(cmd.channelIndex, sampleRate_);
            }
            break;
        case EngineCmdType::SetMixerSend:
            if (cmd.channelIndex >= 0 && cmd.channelIndex < kNumMixerTracks &&
                cmd.auxIntA >= 0 && cmd.auxIntA < kMaxSendsPerTrack) {
                auto& s = mixer_.track(cmd.channelIndex).sends[cmd.auxIntA];
                s.destTrack = cmd.auxIntB;
                s.amount = std::clamp(cmd.auxFloat, 0.0f, 1.25f);
                s.isSidechain = cmd.auxBool;
            }
            break;
        case EngineCmdType::SetMixerFXSlot:
            if (cmd.channelIndex >= 0 && cmd.channelIndex < kNumMixerTracks &&
                cmd.stepIndex >= 0 && cmd.stepIndex < kFxSlotsPerTrack) {
                const auto fxType = static_cast<FXType>(cmd.fxParams.type);
                mixer_.setSlotFX(cmd.channelIndex, cmd.stepIndex, fxType);
                auto& slot = mixer_.track(cmd.channelIndex).fxSlots[cmd.stepIndex];
                slot.bypass = cmd.fxParams.bypass;
                slot.wetDry = std::clamp(cmd.fxParams.wet_dry, 0.0f, 1.0f);

                if (auto* unit = mixer_.getSlotUnit(cmd.channelIndex, cmd.stepIndex)) {
                    switch (fxType) {
                        case FXType::ParametricEQ: {
                            std::array<EQBandParams, 7> bands{};
                            for (int b = 0; b < 7; ++b) {
                                bands[b].type = static_cast<BiquadType>(std::clamp(cmd.fxParams.eq_bands[b].type, 0, 6));
                                bands[b].freqHz = cmd.fxParams.eq_bands[b].freq_hz;
                                bands[b].gainDb = cmd.fxParams.eq_bands[b].gain_db;
                                bands[b].q = cmd.fxParams.eq_bands[b].q;
                                bands[b].enabled = cmd.fxParams.eq_bands[b].enabled;
                            }
                            unit->eq.configure(bands, sampleRate_);
                            break;
                        }
                        case FXType::CompLimiter:
                            unit->comp.thresholdDb = cmd.fxParams.comp_threshold_db;
                            unit->comp.ratio = cmd.fxParams.comp_ratio;
                            unit->comp.attackMs = cmd.fxParams.comp_attack_ms;
                            unit->comp.releaseMs = cmd.fxParams.comp_release_ms;
                            unit->comp.makeupDb = cmd.fxParams.comp_makeup_db;
                            unit->comp.mode = cmd.fxParams.comp_mode;
                            unit->comp.useSidechain = cmd.fxParams.comp_use_sidechain;
                            break;
                        case FXType::Reverb:
                            unit->reverb.roomSize = cmd.fxParams.rev_room_size;
                            unit->reverb.dampening = cmd.fxParams.rev_dampening;
                            unit->reverb.preDelayMs = cmd.fxParams.rev_pre_delay_ms;
                            unit->reverb.width = cmd.fxParams.rev_width;
                            unit->reverb.highCut = cmd.fxParams.rev_high_cut;
                            break;
                        case FXType::Delay:
                            unit->delay.delayBeats = cmd.fxParams.dly_beats;
                            unit->delay.feedback = cmd.fxParams.dly_feedback;
                            unit->delay.filterCutoff = cmd.fxParams.dly_filter_cutoff;
                            unit->delay.drive = cmd.fxParams.dly_drive;
                            unit->delay.wowDepth = cmd.fxParams.dly_wow_depth;
                            unit->delay.pingPong = cmd.fxParams.dly_ping_pong;
                            break;
                        case FXType::WaveShaper:
                            unit->shaper.mode = cmd.fxParams.ws_mode;
                            unit->shaper.drive = cmd.fxParams.ws_drive;
                            unit->shaper.crushBits = cmd.fxParams.ws_crush_bits;
                            unit->shaper.outputGain = cmd.fxParams.ws_output_gain;
                            break;
                        case FXType::Modulation:
                            unit->mod.mode = cmd.fxParams.mod_mode;
                            unit->mod.rateHz = cmd.fxParams.mod_rate_hz;
                            unit->mod.depth = cmd.fxParams.mod_depth;
                            unit->mod.feedback = cmd.fxParams.mod_feedback;
                            unit->mod.stereoSpread = cmd.fxParams.mod_stereo_spread;
                            break;
                        case FXType::GrossBeat:
                            unit->grossBeat.timePreset = cmd.fxParams.gb_time_preset;
                            unit->grossBeat.volumePreset = cmd.fxParams.gb_volume_preset;
                            unit->grossBeat.timeMix = cmd.fxParams.gb_time_mix;
                            unit->grossBeat.volMix = cmd.fxParams.gb_vol_mix;
                            break;
                        case FXType::None:
                            break;
                    }
                }
            }
            break;
        case EngineCmdType::SwapMixerFXSlots:
            mixer_.swapSlots(cmd.channelIndex, cmd.auxIntA, cmd.auxIntB);
            break;
        case EngineCmdType::SetOpenSynthParams:
            if (cmd.channelIndex >= 0 && cmd.channelIndex < kMaxChannels) {
                auto& os = sequencer_.channel(cmd.channelIndex).openSynthCfg;
                const auto& p = cmd.openSynthParams;
                os.wavetable1 = std::clamp(p.wavetable1, 0, 3);
                os.wavetable2 = std::clamp(p.wavetable2, 0, 3);
                os.wtPos1 = std::clamp(p.wt_pos1, 0.0f, 1.0f);
                os.wtPos2 = std::clamp(p.wt_pos2, 0.0f, 1.0f);
                os.osc2Mix = std::clamp(p.osc2_mix, 0.0f, 1.0f);
                os.osc2Semitones = std::clamp(p.osc2_semitones, -24, 24);
                os.fmAmount = std::clamp(p.fm_amount, 0.0f, 1.0f);
                os.unisonVoices = std::clamp(p.unison_voices, 1, 5);
                os.unisonDetune = std::clamp(p.unison_detune, 0.0f, 1.0f);
                os.subLevel = std::clamp(p.sub_level, 0.0f, 1.0f);
                os.filterMode = std::clamp(p.filter_mode, 0, 3);
                os.filterCutoff = std::clamp(p.filter_cutoff, 0.0f, 1.0f);
                os.filterRes = std::clamp(p.filter_res, 0.0f, 0.92f);
                os.envToFilter = std::clamp(p.env_to_filter, -1.0f, 1.0f);
                os.lfoRateHz = std::clamp(p.lfo_rate_hz, 0.1f, 20.0f);
                os.lfoToCutoff = std::clamp(p.lfo_to_cutoff, 0.0f, 1.0f);
                os.lfoToWtPos = std::clamp(p.lfo_to_wt_pos, 0.0f, 1.0f);
                os.drive = std::clamp(p.drive, 0.0f, 1.0f);
                os.envelope.enabled = true;
                os.envelope.attackSec = p.env_attack;
                os.envelope.decaySec = p.env_decay;
                os.envelope.sustainLevel = p.env_sustain;
                os.envelope.releaseSec = p.env_release;
            }
            break;
        case EngineCmdType::SetDrumPad:
            if (cmd.channelIndex >= 0 && cmd.channelIndex < kMaxChannels &&
                cmd.stepIndex >= 0 && cmd.stepIndex < 16) {
                auto& pad = sequencer_.channel(cmd.channelIndex).drumPads[cmd.stepIndex];
                if (cmd.samplePtr) pad.sample = cmd.samplePtr;
                pad.volume = std::clamp(cmd.auxFloat, 0.0f, 1.5f);
                pad.pan = std::clamp(cmd.auxFloat2, -1.0f, 1.0f);
                pad.pitchSemitones = std::clamp(cmd.auxFloat3, -24.0f, 24.0f);
                pad.cutGroup = std::clamp(cmd.auxIntA, 0, 16);
            }
            break;
        case EngineCmdType::SetSlicerRegions:
            if (cmd.channelIndex >= 0 && cmd.channelIndex < kMaxChannels) {
                auto& ch = sequencer_.channel(cmd.channelIndex);
                ch.sliceCount = std::clamp(cmd.auxIntA, 1, 16);
                ch.sliceRegions = cmd.slicerRegions;
            }
            break;
        case EngineCmdType::SetLayerConfig:
            if (cmd.channelIndex >= 0 && cmd.channelIndex < kMaxChannels) {
                auto& ch = sequencer_.channel(cmd.channelIndex);
                ch.layerChildMask = cmd.auxMask;
                ch.layerSplitZones = cmd.auxBool;
            }
            break;
        case EngineCmdType::SetChannelCount:
            sequencer_.setChannelCount(cmd.channelIndex);
            break;
        case EngineCmdType::SetChannelConfig:
            if (cmd.channelIndex >= 0 && cmd.channelIndex < kMaxChannels) {
                auto& ch = sequencer_.channel(cmd.channelIndex);
                ch.type = static_cast<ChannelGeneratorType>(std::clamp(static_cast<int32_t>(cmd.channelType), 0, 5));
                ch.muted = cmd.muted;
                ch.soloed = cmd.soloed;
                ch.volume = cmd.volume;
                ch.pan = cmd.pan;
                ch.mixerTrack = cmd.mixerTrack;
                ch.stepLength = cmd.stepLength;
                ch.cutGroup = cmd.cutGroup;
                ch.cutByGroup = cmd.cutByGroup;
                ch.swingMix = cmd.swingMix;
            }
            break;
        case EngineCmdType::SetStep:
            if (cmd.channelIndex >= 0 && cmd.channelIndex < kMaxChannels &&
                cmd.stepIndex >= 0 && cmd.stepIndex < kMaxSteps) {
                auto& s = sequencer_.channel(cmd.channelIndex).steps[cmd.stepIndex];
                s.active = cmd.stepParams.active;
                s.note = cmd.stepParams.note;
                s.velocity = cmd.stepParams.velocity;
                s.pan = cmd.stepParams.pan;
                s.release = cmd.stepParams.release_scale;
                s.modX = cmd.stepParams.mod_x;
                s.finePitch = cmd.stepParams.fine_pitch;
                s.shift = cmd.stepParams.shift;
            }
            break;
        case EngineCmdType::SetChannelSample:
            if (cmd.channelIndex >= 0 && cmd.channelIndex < kMaxChannels) {
                sequencer_.channel(cmd.channelIndex).sample = cmd.samplePtr;
            }
            break;
        case EngineCmdType::SetSamplerParams:
            if (cmd.channelIndex >= 0 && cmd.channelIndex < kMaxChannels) {
                auto& sc = sequencer_.channel(cmd.channelIndex).samplerCfg;
                sc.trimStart = cmd.samplerParams.trim_start;
                sc.trimEnd = cmd.samplerParams.trim_end;
                sc.reverse = cmd.samplerParams.reverse;
                sc.normalize = cmd.samplerParams.normalize;
                sc.filterCutoff = cmd.samplerParams.filter_cutoff;
                sc.filterRes = cmd.samplerParams.filter_res;
                sc.envelope.enabled = cmd.samplerParams.env_enabled;
                sc.envelope.delaySec = cmd.samplerParams.env_delay;
                sc.envelope.attackSec = cmd.samplerParams.env_attack;
                sc.envelope.holdSec = cmd.samplerParams.env_hold;
                sc.envelope.decaySec = cmd.samplerParams.env_decay;
                sc.envelope.sustainLevel = cmd.samplerParams.env_sustain;
                sc.envelope.releaseSec = cmd.samplerParams.env_release;
            }
            break;
        case EngineCmdType::SetThreeOscParams:
            if (cmd.channelIndex >= 0 && cmd.channelIndex < kMaxChannels) {
                auto& tc = sequencer_.channel(cmd.channelIndex).threeOscCfg;
                const OROscUnitParams src[3] = {
                    cmd.threeOscParams.osc1,
                    cmd.threeOscParams.osc2,
                    cmd.threeOscParams.osc3
                };
                for (int i = 0; i < 3; ++i) {
                    tc.osc[i].waveform = static_cast<OscWaveform>(std::clamp(src[i].waveform, 0, 5));
                    tc.osc[i].coarseSemitones = std::clamp(src[i].coarse_semitones, -24, 24);
                    tc.osc[i].fineCents = std::clamp(src[i].fine_cents, -100.0f, 100.0f);
                    tc.osc[i].mixLevel = std::clamp(src[i].mix_level, 0.0f, 1.0f);
                    tc.osc[i].pan = std::clamp(src[i].pan, -1.0f, 1.0f);
                    tc.osc[i].phaseOffset = std::clamp(src[i].phase_offset, 0.0f, 1.0f);
                    tc.osc[i].stereoDetune = std::clamp(src[i].stereo_detune, -0.5f, 0.5f);
                    tc.osc[i].invertPhase = src[i].invert_phase;
                }
                tc.amOsc3 = cmd.threeOscParams.am_osc3;
                tc.filterCutoff = std::clamp(cmd.threeOscParams.filter_cutoff, 0.0f, 1.0f);
                tc.filterRes = std::clamp(cmd.threeOscParams.filter_res, 0.0f, 0.95f);
                tc.envelope.enabled = true;
                tc.envelope.delaySec = cmd.threeOscParams.env_delay;
                tc.envelope.attackSec = cmd.threeOscParams.env_attack;
                tc.envelope.holdSec = cmd.threeOscParams.env_hold;
                tc.envelope.decaySec = cmd.threeOscParams.env_decay;
                tc.envelope.sustainLevel = cmd.threeOscParams.env_sustain;
                tc.envelope.releaseSec = cmd.threeOscParams.env_release;
            }
            break;
        case EngineCmdType::ChannelNoteOn:
            if (cmd.channelIndex >= 0 && cmd.channelIndex < sequencer_.channelCount()) {
                sequencer_.triggerChannelVoice(cmd.channelIndex, cmd.note, cmd.velocity, 0.0f, 0.0f, 1.0f, 1.0f, 0u);
            } else {
                previewSynth_.noteOn(cmd.note, cmd.velocity);
            }
            break;
        case EngineCmdType::ChannelNoteOff:
            if (cmd.channelIndex >= 0 && cmd.channelIndex < sequencer_.channelCount()) {
                sequencer_.releaseChannelNote(cmd.channelIndex, cmd.note);
            } else {
                previewSynth_.noteOff(cmd.note);
            }
            break;
        case EngineCmdType::AuditionStart:
            sequencer_.audition().start(cmd.samplePtr, sampleRate_);
            break;
        case EngineCmdType::AuditionStop:
            sequencer_.audition().stop();
            break;
        case EngineCmdType::ClearPianoNotes:
            if (cmd.channelIndex >= 0 && cmd.channelIndex < kMaxChannels) {
                sequencer_.channel(cmd.channelIndex).pianoNoteCount = 0;
            }
            break;
        case EngineCmdType::AddPianoNote:
            if (cmd.channelIndex >= 0 && cmd.channelIndex < kMaxChannels) {
                auto& ch = sequencer_.channel(cmd.channelIndex);
                if (ch.pianoNoteCount < kMaxPianoNotesPerChannel) {
                    auto& dst = ch.pianoNotes[ch.pianoNoteCount++];
                    dst.id = cmd.pianoNote.id;
                    dst.startBeat = cmd.pianoNote.start_beat;
                    dst.durationBeats = cmd.pianoNote.duration_beats;
                    dst.midiNote = cmd.pianoNote.midi_note;
                    dst.velocity = cmd.pianoNote.velocity;
                    dst.pan = cmd.pianoNote.pan;
                    dst.releaseScale = cmd.pianoNote.release_scale;
                    dst.modX = cmd.pianoNote.mod_x;
                    dst.modY = cmd.pianoNote.mod_y;
                    dst.finePitchCents = cmd.pianoNote.fine_pitch_cents;
                    dst.colorGroup = cmd.pianoNote.color_group;
                    dst.isSlide = cmd.pianoNote.is_slide;
                    dst.isPorta = cmd.pianoNote.is_porta;
                    dst.muted = cmd.pianoNote.muted;
                }
            }
            break;
    }
}

void AudioEngine::processBlock(float* outL, float* outR, uint32_t numFrames) noexcept {
    const auto t0 = std::chrono::steady_clock::now();

    // 1. Drain wait-free command queue
    EngineCommand cmd{};
    while (commandQueue_.pop(cmd)) {
        applyCommand(cmd);
    }

    // 2. Snapshot atomic parameters
    const bool playing = isPlaying_.load(std::memory_order_acquire);
    const double bpm = bpm_.load(std::memory_order_relaxed);
    const int32_t sigNum = timeSigNum_.load(std::memory_order_relaxed);
    const int32_t sigDen = timeSigDen_.load(std::memory_order_relaxed);
    const ORTransportMode mode = static_cast<ORTransportMode>(transportMode_.load(std::memory_order_relaxed));
    const int32_t loopBars = loopBars_.load(std::memory_order_relaxed);
    const float globalSwing = swingAmount_.load(std::memory_order_relaxed);
    const bool metroEnabled = metronomeEnabled_.load(std::memory_order_relaxed);
    const ORMetronomeSound metroSound = static_cast<ORMetronomeSound>(metronomeSound_.load(std::memory_order_relaxed));
    const float metroVol = metronomeVolume_.load(std::memory_order_relaxed);
    const float targetMasterVol = masterVolume_.load(std::memory_order_relaxed);
    const float masterPitch = masterPitch_.load(std::memory_order_relaxed);

    if (playing && !wasPlayingLastBlock_) {
        lastTriggeredBeatIndex_ = -1;
        songPrevBeatPhase_ = -1.0;
        sequencer_.resetTiming();
        if (countdownEnabled_.load(std::memory_order_relaxed) && samplePosition_ == 0) {
            countdownBeatsRemaining_ = sigNum;
            countdownPhase_ = 0.0;
            metronomeVoice_.trigger(true, metroSound, sampleRate_);
        }
    } else if (!playing && wasPlayingLastBlock_) {
        sequencer_.allNotesOff();
    }
    wasPlayingLastBlock_ = playing;

    // Evaluate Playlist Automation Clips once per block when in SONG mode
    AutomationOutputs autoOut{};
    if (mode == OR_MODE_SONG && playing && countdownBeatsRemaining_ == 0) {
        autoOut = playlist_.evaluateAutomation(beatPhase_);
    }

    const double activeBpm = autoOut.hasBpm ? autoOut.bpm : bpm;
    const float activeMasterVol = autoOut.hasMasterVol ? autoOut.masterVol : targetMasterVol;
    const float activeMasterPitch = autoOut.hasMasterPitch ? autoOut.masterPitch : masterPitch;

    const double beatsPerSecond = (activeBpm / 60.0) * (static_cast<double>(sigDen) / 4.0);
    const double beatsPerSample = beatsPerSecond / sampleRate_;
    const double loopBeats = static_cast<double>(loopBars * sigNum);
    const double samplesPerBeat = (60.0 / std::max(20.0, activeBpm)) * sampleRate_;

    float blockPeakL = 0.0f;
    float blockPeakR = 0.0f;
    const uint32_t scopeStride = (numFrames >= 256) ? 2u : 1u;
    mixer_.beginBlock();

    for (uint32_t i = 0; i < numFrames; ++i) {
        mixer_.clearSampleBuses();
        float directL = 0.0f;
        float directR = 0.0f;
        float clipL = 0.0f;
        float clipR = 0.0f;

        if (playing) {
            if (countdownBeatsRemaining_ > 0) {
                countdownPhase_ += beatsPerSample;
                if (countdownPhase_ >= 1.0) {
                    countdownPhase_ -= 1.0;
                    --countdownBeatsRemaining_;
                    if (countdownBeatsRemaining_ > 0) {
                        metronomeVoice_.trigger(false, metroSound, sampleRate_);
                    } else {
                        lastTriggeredBeatIndex_ = 0;
                        if (metroEnabled) {
                            metronomeVoice_.trigger(true, metroSound, sampleRate_);
                        }
                    }
                }
            } else {
                const int64_t currentBeatIdx = static_cast<int64_t>(std::floor(beatPhase_));
                if (currentBeatIdx != lastTriggeredBeatIndex_) {
                    lastTriggeredBeatIndex_ = currentBeatIdx;
                    if (metroEnabled) {
                        const bool isDownbeat = (currentBeatIdx % sigNum) == 0;
                        metronomeVoice_.trigger(isDownbeat, metroSound, sampleRate_);
                    }
                }

                if (mode == OR_MODE_PATTERN) {
                    sequencer_.advanceTransport(beatPhase_, beatsPerSample, activeBpm, globalSwing);
                } else {
                    const double winStart = (songPrevBeatPhase_ < 0.0 || songPrevBeatPhase_ > beatPhase_ + beatsPerSample)
                        ? beatPhase_ : songPrevBeatPhase_;
                    const double winEnd = beatPhase_ + beatsPerSample;
                    songPrevBeatPhase_ = winEnd;

                    const int evCount = playlist_.songEventCount();
                    for (int e = 0; e < evCount; ++e) {
                        const auto& ev = playlist_.songEvent(e);
                        if (ev.startBeat >= winStart && ev.startBeat < winEnd) {
                            if (ev.isSlide) {
                                const double tp = static_cast<double>(ev.midiNote) + static_cast<double>(ev.finePitchCents) / 100.0;
                                const uint32_t dur = static_cast<uint32_t>(std::max(1.0, ev.durationBeats * samplesPerBeat));
                                sequencer_.triggerSlideNote(ev.channelIndex, ev.colorGroup, tp, ev.velocity, ev.pan, dur);
                            } else {
                                sequencer_.triggerChannelVoice(
                                    ev.channelIndex, ev.midiNote, ev.velocity, ev.pan,
                                    ev.finePitchCents, ev.modX * (autoOut.hasFilterMod ? autoOut.filterMod : 1.0f),
                                    ev.releaseScale, 0u, ev.colorGroup, ev.id, ev.isPorta
                                );
                            }
                        }
                        if (!ev.isSlide) {
                            const double endB = ev.startBeat + std::max(0.02, ev.durationBeats);
                            if (endB >= winStart && endB < winEnd) {
                                sequencer_.releaseNoteByInstance(ev.channelIndex, ev.id);
                            }
                        }
                    }

                    playlist_.renderAudioClips(beatPhase_, activeBpm, clipL, clipR);
                    mixer_.addInput(0, clipL, clipR);
                }

                beatPhase_ += beatsPerSample;
                ++samplePosition_;

                if (mode == OR_MODE_PATTERN && beatPhase_ >= loopBeats) {
                    beatPhase_ -= loopBeats;
                    lastTriggeredBeatIndex_ = -1;
                    sequencer_.resetTiming();
                } else if (mode == OR_MODE_SONG && beatPhase_ >= playlist_.songLengthBeats()) {
                    beatPhase_ -= playlist_.songLengthBeats();
                    lastTriggeredBeatIndex_ = -1;
                    songPrevBeatPhase_ = -1.0;
                    sequencer_.allNotesOff();
                }
            }
        }

        // Route all Channel Rack instruments into their respective Mixer Tracks (0..125)
        sequencer_.renderSampleToMixer(activeMasterPitch, mixer_, directL, directR);

        // Process full 126-Track Mixer (125 Inserts -> Sends/Sidechain -> 10 FX Slots -> 3-Band EQ -> Master)
        float l = 0.0f;
        float r = 0.0f;
        mixer_.processSample(activeBpm, beatPhase_, l, r);

        // Mix Metronome, Browser Audition, and Fallback Preview Synth directly into output monitoring
        const float metroSample = metronomeVoice_.nextSample() * metroVol;
        l += directL + metroSample;
        r += directR + metroSample;
        previewSynth_.processSample(activeMasterPitch, l, r);

        smoothedMasterVol_ += (activeMasterVol - smoothedMasterVol_) * 0.004f;
        l = softClip(l * smoothedMasterVol_);
        r = softClip(r * smoothedMasterVol_);

        outL[i] = l;
        if (outR != outL) outR[i] = r;

        const float absL = std::fabs(l);
        const float absR = std::fabs(r);
        if (absL > blockPeakL) blockPeakL = absL;
        if (absR > blockPeakR) blockPeakR = absR;

        if ((i % scopeStride) == 0) {
            scopeRing_.pushLossy(0.5f * (l + r));
            stereoScopeL_.pushLossy(l);
            stereoScopeR_.pushLossy(r);
        }
        if (edisonRecording_.load(std::memory_order_relaxed)) {
            edisonRingL_.pushLossy(l);
            edisonRingR_.pushLossy(r);
        }
    }
    mixer_.endBlock();

    const int64_t totalBeats = static_cast<int64_t>(std::floor(beatPhase_));
    const int32_t bar = static_cast<int32_t>(totalBeats / sigNum) + 1;
    const int32_t beat = static_cast<int32_t>(totalBeats % sigNum) + 1;
    const double beatsIntoBar = beatPhase_ - static_cast<double>((bar - 1) * sigNum);
    const int32_t step = std::clamp(
        static_cast<int32_t>(std::floor(beatsIntoBar * 4.0)) + 1,
        1,
        sigNum * 4
    );

    telemSamplePos_.store(samplePosition_, std::memory_order_relaxed);
    telemPpqPos_.store(beatPhase_ * (4.0 / static_cast<double>(sigDen)), std::memory_order_relaxed);
    telemBar_.store(bar, std::memory_order_relaxed);
    telemBeat_.store(beat, std::memory_order_relaxed);
    telemStep_.store(step, std::memory_order_relaxed);
    telemCountdownLeft_.store(countdownBeatsRemaining_, std::memory_order_relaxed);

    const float prevL = telemPeakL_.load(std::memory_order_relaxed) * 0.86f;
    const float prevR = telemPeakR_.load(std::memory_order_relaxed) * 0.86f;
    telemPeakL_.store(std::max(blockPeakL, prevL), std::memory_order_relaxed);
    telemPeakR_.store(std::max(blockPeakR, prevR), std::memory_order_relaxed);

    const int32_t voices = previewSynth_.activeVoiceCount()
        + sequencer_.activeVoiceCount()
        + (metronomeVoice_.isActive() ? 1 : 0);
    telemActiveVoices_.store(voices, std::memory_order_relaxed);
    telemAuditionPlaying_.store(sequencer_.audition().isPlaying(), std::memory_order_relaxed);
    telemAuditionProgress_.store(sequencer_.audition().progress(), std::memory_order_relaxed);

    const auto t1 = std::chrono::steady_clock::now();
    const double elapsedUs = std::chrono::duration<double, std::micro>(t1 - t0).count();
    const double budgetUs = (static_cast<double>(numFrames) / sampleRate_) * 1'000'000.0;
    const float instantCpu = budgetUs > 0.0 ? static_cast<float>((elapsedUs / budgetUs) * 100.0) : 0.0f;
    const float prevCpu = telemCpuPercent_.load(std::memory_order_relaxed);
    telemCpuPercent_.store(prevCpu * 0.85f + instantCpu * 0.15f, std::memory_order_relaxed);
}

} // namespace openroom
