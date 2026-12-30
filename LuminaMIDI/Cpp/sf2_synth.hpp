#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

namespace lumina {

struct PresetInfo {
    int bank = 0;
    int program = 0;
    std::string name;
};

class Sf2Synth {
public:
    static constexpr int MAX_VOICES = 192;
    static constexpr int NUM_CHANNELS = 32;
    static constexpr float PI = 3.14159265358979323846f;

    explicit Sf2Synth(float sampleRate = 44100.0f) : sampleRate_(sampleRate) {
        initReverb();
        resetAllChannels();
    }

    ~Sf2Synth() {
        std::lock_guard<std::mutex> lock(mutex_);
        allNotesOffLocked(true);
        banks_.clear();
    }

    void setSampleRate(float sr) {
        std::lock_guard<std::mutex> lock(mutex_);
        sampleRate_ = std::max(8000.0f, sr);
        initReverb();
    }

    std::string getLastError() const {
        std::lock_guard<std::mutex> lock(mutex_);
        return lastError_;
    }

    int loadFromFd(int fd) {
        if (fd < 0) {
            std::lock_guard<std::mutex> lock(mutex_);
            lastError_ = "Invalid file descriptor";
            return -1;
        }

        struct stat st{};
        bool canStat = (fstat(fd, &st) == 0 && st.st_size > 12);
        uint64_t fileSize = canStat ? static_cast<uint64_t>(st.st_size) : 0ULL;

        auto bank = std::make_unique<SoundFontBank>();
        std::string err;

        if (canStat) {
            void* mapped = mmap(nullptr, static_cast<size_t>(fileSize), PROT_READ, MAP_PRIVATE, fd, 0);
            if (mapped != MAP_FAILED) {
                madvise(mapped, static_cast<size_t>(fileSize), MADV_RANDOM);
                close(fd);
                if (parseSf2FromMemory(static_cast<const uint8_t*>(mapped), fileSize, *bank, err)) {
                    bank->mappedBase = mapped;
                    bank->mappedSize = static_cast<size_t>(fileSize);
                } else {
                    munmap(mapped, static_cast<size_t>(fileSize));
                    bank.reset();
                }
            } else {
                FILE* fp = fdopen(fd, "rb");
                if (!fp) {
                    close(fd);
                    err = "mmap & fdopen both failed";
                    bank.reset();
                } else {
                    bool ok = parseSf2FromStream(fp, fileSize, *bank, err);
                    fclose(fp);
                    if (!ok) bank.reset();
                }
            }
        } else {
            FILE* fp = fdopen(fd, "rb");
            if (!fp) {
                close(fd);
                err = "fdopen failed";
                bank.reset();
            } else {
                bool ok = parseSf2FromStream(fp, 0ULL, *bank, err);
                fclose(fp);
                if (!ok) bank.reset();
            }
        }

        std::lock_guard<std::mutex> lock(mutex_);
        if (!bank) {
            lastError_ = err.empty() ? "Unknown SF2 parse error" : err;
            return -1;
        }

        int newId = nextSfId_++;
        banks_[newId] = std::move(bank);
        if (defaultSfId_ <= 0) {
            defaultSfId_ = newId;
        }
        lastError_.clear();
        reResolveAllChannelsLocked();
        return newId;
    }

    void unloadSoundFont(int sfId) {
        std::lock_guard<std::mutex> lock(mutex_);
        if (sfId <= 0) {
            allNotesOffLocked(true);
            banks_.clear();
            defaultSfId_ = -1;
            for (auto& c : channels_) {
                c.sfId = -1;
                c.resolvedSfId = -1;
                c.presetIdx = -1;
            }
            return;
        }

        for (auto& v : voices_) {
            if (v.active && v.sfId == sfId) {
                v.active = false;
            }
        }
        banks_.erase(sfId);
        if (defaultSfId_ == sfId) {
            defaultSfId_ = banks_.empty() ? -1 : banks_.begin()->first;
        }
        for (auto& c : channels_) {
            if (c.sfId == sfId) c.sfId = -1;
        }
        reResolveAllChannelsLocked();
    }

    void setDefaultSoundFont(int sfId) {
        std::lock_guard<std::mutex> lock(mutex_);
        if (sfId <= 0) {
            defaultSfId_ = -1;
        } else if (banks_.count(sfId) > 0) {
            defaultSfId_ = sfId;
        }
        reResolveAllChannelsLocked();
    }

    std::string getSoundFontName(int sfId) const {
        std::lock_guard<std::mutex> lock(mutex_);
        int target = (sfId > 0) ? sfId : defaultSfId_;
        auto it = banks_.find(target);
        if (it == banks_.end()) return "Built-in Synth";
        return it->second->bankName;
    }

    std::vector<PresetInfo> getPresets(int sfId) const {
        std::lock_guard<std::mutex> lock(mutex_);
        int target = (sfId > 0) ? sfId : defaultSfId_;
        auto it = banks_.find(target);
        if (it == banks_.end()) return {};
        std::vector<PresetInfo> out;
        out.reserve(it->second->presets.size());
        for (const auto& p : it->second->presets) {
            out.push_back({p.bank, p.program, p.name});
        }
        return out;
    }

    void resetAllChannels() {
        std::lock_guard<std::mutex> lock(mutex_);
        allNotesOffLocked(true);
        for (int c = 0; c < NUM_CHANNELS; ++c) {
            auto& ch = channels_[c];
            ch = ChannelState{};
            ch.isPercussion = (c == 9);
            ch.bank = ch.isPercussion ? 128 : 0;
            ch.program = 0;
            ch.sfId = -1;
        }
        reResolveAllChannelsLocked();
        clearReverbBuffers();
    }

    void configureChannel(int ch, bool isPercussion, int bank, int program, int sfId = -1) {
        if (ch < 0 || ch >= NUM_CHANNELS) return;
        std::lock_guard<std::mutex> lock(mutex_);
        auto& c = channels_[ch];
        c.isPercussion = isPercussion;
        c.bank = isPercussion ? 128 : std::clamp(bank, 0, 128);
        c.program = std::clamp(program, 0, 127);
        c.sfId = (sfId > 0 && banks_.count(sfId) > 0) ? sfId : -1;
        resolveChannelLocked(c);
    }

    void setChannelSoundFont(int ch, int sfId, int bank, int program) {
        if (ch < 0 || ch >= NUM_CHANNELS) return;
        std::lock_guard<std::mutex> lock(mutex_);
        auto& c = channels_[ch];
        c.sfId = (sfId > 0 && banks_.count(sfId) > 0) ? sfId : -1;
        c.bank = (c.isPercussion && bank == 0) ? 128 : std::clamp(bank, 0, 128);
        c.program = std::clamp(program, 0, 127);
        resolveChannelLocked(c);
    }

    void setProgram(int ch, int bank, int program) {
        if (ch < 0 || ch >= NUM_CHANNELS) return;
        std::lock_guard<std::mutex> lock(mutex_);
        auto& c = channels_[ch];
        c.bank = (c.isPercussion && bank == 0) ? 128 : std::clamp(bank, 0, 128);
        c.program = std::clamp(program, 0, 127);
        resolveChannelLocked(c);
    }

    void allNotesOff(bool immediate = false) {
        std::lock_guard<std::mutex> lock(mutex_);
        allNotesOffLocked(immediate);
    }

    void setMasterGain(float gain) {
        std::lock_guard<std::mutex> lock(mutex_);
        masterGain_ = std::clamp(gain, 0.0f, 3.0f);
    }

    void setReverbWet(float wet) {
        std::lock_guard<std::mutex> lock(mutex_);
        reverbWet_ = std::clamp(wet, 0.0f, 0.85f);
    }

    void setChannelMixerGain(int ch, float gain) {
        if (ch < 0 || ch >= NUM_CHANNELS) return;
        std::lock_guard<std::mutex> lock(mutex_);
        channels_[ch].mixerGain = std::clamp(gain, 0.0f, 3.0f);
    }

    void setChannelMuted(int ch, bool muted) {
        if (ch < 0 || ch >= NUM_CHANNELS) return;
        std::lock_guard<std::mutex> lock(mutex_);
        channels_[ch].muted = muted;
        if (muted) {
            for (auto& v : voices_) {
                if (v.active && v.channel == ch) {
                    v.sustained = false;
                    v.envStage = EnvStage::Release;
                }
            }
        }
    }

    void controlChange(int ch, int cc, int val) {
        if (ch < 0 || ch >= NUM_CHANNELS) return;
        val = std::clamp(val, 0, 127);
        std::lock_guard<std::mutex> lock(mutex_);
        auto& c = channels_[ch];
        switch (cc) {
            case 0: c.bank = c.isPercussion ? 128 : val; break;
            case 1: c.modWheel = val / 127.0f; break;
            case 6:
                if (c.rpnMsb == 0 && c.rpnLsb == 0) {
                    c.pitchBendRange = std::max(1.0f, static_cast<float>(val));
                }
                break;
            case 7: c.volume = val / 127.0f; break;
            case 10: c.pan = (val - 64.0f) / 64.0f; break;
            case 11: c.expression = val / 127.0f; break;
            case 64: {
                bool wasDown = c.sustain;
                c.sustain = (val >= 64);
                if (wasDown && !c.sustain) {
                    for (auto& v : voices_) {
                        if (v.active && v.channel == ch && v.sustained) {
                            v.sustained = false;
                            v.envStage = EnvStage::Release;
                        }
                    }
                }
                break;
            }
            case 100: c.rpnLsb = val; break;
            case 101: c.rpnMsb = val; break;
            case 120:
                for (auto& v : voices_) {
                    if (v.active && v.channel == ch) v.active = false;
                }
                break;
            case 123:
                for (auto& v : voices_) {
                    if (v.active && v.channel == ch) {
                        v.sustained = false;
                        v.envStage = EnvStage::Release;
                    }
                }
                break;
            default: break;
        }
    }

    void pitchBend(int ch, int value14bit) {
        if (ch < 0 || ch >= NUM_CHANNELS) return;
        std::lock_guard<std::mutex> lock(mutex_);
        float norm = (std::clamp(value14bit, 0, 16383) - 8192.0f) / 8192.0f;
        channels_[ch].pitchBendSemis = norm * channels_[ch].pitchBendRange;
    }

    void noteOn(int ch, int key, int vel) {
        if (ch < 0 || ch >= NUM_CHANNELS) return;
        key = std::clamp(key, 0, 127);
        vel = std::clamp(vel, 0, 127);
        if (vel == 0) { noteOff(ch, key); return; }

        std::lock_guard<std::mutex> lock(mutex_);
        auto& c = channels_[ch];
        if (c.muted) return;

        c.peakMeter = std::max(c.peakMeter, (vel / 127.0f) * c.mixerGain);

        auto it = banks_.find(c.resolvedSfId);
        if (it == banks_.end() || c.presetIdx < 0 || c.presetIdx >= static_cast<int>(it->second->presets.size())) {
            triggerFallbackVoiceLocked(ch, key, vel);
            return;
        }

        const SoundFontBank& bank = *it->second;
        const int16_t* smpData = bank.sampleData();
        if (!smpData || bank.sampleCount() < 2) {
            triggerFallbackVoiceLocked(ch, key, vel);
            return;
        }

        // Gently damp any already-sounding voice on the exact same (ch, key) to prevent sustain pile-up
        float dampFactor = std::exp(-6.907755f / std::max(1.0f, 0.035f * sampleRate_));
        for (auto& v : voices_) {
            if (v.active && v.channel == ch && v.key == key) {
                v.sustained = false;
                v.envStage = EnvStage::Release;
                v.releaseFactor = std::min(v.releaseFactor, dampFactor);
            }
        }

        const auto& preset = bank.presets[c.presetIdx];
        bool triggered = false;

        for (const auto& region : preset.regions) {
            if (key < region.loKey || key > region.hiKey) continue;
            if (vel < region.loVel || vel > region.hiVel) continue;
            if (region.sampleIdx < 0 || region.sampleIdx >= static_cast<int>(bank.sampleHeaders.size())) continue;

            if (region.exclusiveClass > 0) {
                for (auto& v : voices_) {
                    if (v.active && v.channel == ch && v.exclusiveClass == region.exclusiveClass) {
                        v.envStage = EnvStage::Release;
                        v.releaseFactor = std::exp(-6.907755f / std::max(1.0f, 0.015f * sampleRate_));
                    }
                }
            }

            Voice& v = allocateVoiceLocked();
            setupSf2Voice(v, ch, key, vel, c.resolvedSfId, bank, region);
            triggered = true;
        }

        if (!triggered) {
            for (const auto& region : preset.regions) {
                if (key >= region.loKey && key <= region.hiKey &&
                    region.sampleIdx >= 0 && region.sampleIdx < static_cast<int>(bank.sampleHeaders.size())) {
                    Voice& v = allocateVoiceLocked();
                    setupSf2Voice(v, ch, key, vel, c.resolvedSfId, bank, region);
                    triggered = true;
                    break;
                }
            }
        }
        if (!triggered) {
            triggerFallbackVoiceLocked(ch, key, vel);
        }
    }

    void noteOff(int ch, int key) {
        if (ch < 0 || ch >= NUM_CHANNELS) return;
        std::lock_guard<std::mutex> lock(mutex_);
        bool sustain = channels_[ch].sustain;
        for (auto& v : voices_) {
            if (!v.active || v.channel != ch || v.key != key) continue;
            if (v.envStage == EnvStage::Release) continue;
            if (sustain) v.sustained = true;
            else v.envStage = EnvStage::Release;
        }
    }

    void render(float* outBuffer, int numFrames) {
        std::memset(outBuffer, 0, sizeof(float) * static_cast<size_t>(numFrames) * 2);
        std::lock_guard<std::mutex> lock(mutex_);

        constexpr int BLOCK = 64;
        int offset = 0;
        while (offset < numFrames) {
            int n = std::min(BLOCK, numFrames - offset);
            renderBlockLocked(outBuffer + offset * 2, n);
            offset += n;
        }

        applyReverbAndLimiterLocked(outBuffer, numFrames);

        float decay = std::exp(-static_cast<float>(numFrames) / (0.14f * sampleRate_));
        for (auto& c : channels_) {
            c.peakMeter *= decay;
            if (c.peakMeter < 0.005f) c.peakMeter = 0.0f;
        }
    }

    void getChannelMeters(float* out32) const {
        std::lock_guard<std::mutex> lock(mutex_);
        for (int i = 0; i < NUM_CHANNELS; ++i) {
            out32[i] = std::clamp(channels_[i].peakMeter, 0.0f, 1.0f);
        }
    }

    int getActiveVoiceCount() const {
        std::lock_guard<std::mutex> lock(mutex_);
        int cnt = 0;
        for (const auto& v : voices_) if (v.active) ++cnt;
        return cnt;
    }

    // Copy recent mono PCM waveform samples into outSamples (normalized -1..1)
    void getWaveform(float* outSamples, int count) const {
        if (!outSamples || count <= 0) return;
        std::lock_guard<std::mutex> lock(mutex_);
        const int total = WAVE_RING_SIZE;
        int startIdx = (waveWriteIdx_ - total + total) % total;
        float step = static_cast<float>(total) / static_cast<float>(count);
        for (int i = 0; i < count; ++i) {
            int offset = static_cast<int>(i * step) % total;
            outSamples[i] = waveRing_[(startIdx + offset) % total];
        }
    }

    // Compute real-time logarithmic FFT spectrum (outBands in 0..1) using 512-pt Radix-2 FFT
    void getSpectrum(float* outBands, int numBands) {
        if (!outBands || numBands <= 0) return;
        std::array<float, FFT_SIZE> real{};
        std::array<float, FFT_SIZE> imag{};
        float sr = 44100.0f;

        {
            std::lock_guard<std::mutex> lock(mutex_);
            sr = sampleRate_;
            int startIdx = (waveWriteIdx_ - FFT_SIZE + WAVE_RING_SIZE) % WAVE_RING_SIZE;
            for (int i = 0; i < FFT_SIZE; ++i) {
                float w = 0.5f * (1.0f - std::cos(2.0f * PI * static_cast<float>(i) / static_cast<float>(FFT_SIZE - 1)));
                real[i] = waveRing_[(startIdx + i) % WAVE_RING_SIZE] * w;
                imag[i] = 0.0f;
            }
        }

        // In-place bit-reversal permutation
        int j = 0;
        for (int i = 1; i < FFT_SIZE; ++i) {
            int bit = FFT_SIZE >> 1;
            for (; j & bit; bit >>= 1) j ^= bit;
            j ^= bit;
            if (i < j) {
                std::swap(real[i], real[j]);
                std::swap(imag[i], imag[j]);
            }
        }

        // Iterative Cooley-Tukey Radix-2 FFT
        for (int len = 2; len <= FFT_SIZE; len <<= 1) {
            float ang = -2.0f * PI / static_cast<float>(len);
            float wlenR = std::cos(ang);
            float wlenI = std::sin(ang);
            int half = len >> 1;
            for (int i = 0; i < FFT_SIZE; i += len) {
                float wR = 1.0f, wI = 0.0f;
                for (int k = 0; k < half; ++k) {
                    int uIdx = i + k;
                    int vIdx = i + k + half;
                    float uR = real[uIdx], uI = imag[uIdx];
                    float vR = real[vIdx] * wR - imag[vIdx] * wI;
                    float vI = real[vIdx] * wI + imag[vIdx] * wR;
                    real[uIdx] = uR + vR;
                    imag[uIdx] = uI + vI;
                    real[vIdx] = uR - vR;
                    imag[vIdx] = uI - vI;
                    float nextWR = wR * wlenR - wI * wlenI;
                    wI = wR * wlenI + wI * wlenR;
                    wR = nextWR;
                }
            }
        }

        // Magnitude spectrum (0..FFT_SIZE/2)
        constexpr int HALF = FFT_SIZE / 2;
        std::array<float, HALF> mags{};
        const float norm = 2.0f / static_cast<float>(FFT_SIZE);
        for (int i = 0; i < HALF; ++i) {
            mags[i] = std::sqrt(real[i] * real[i] + imag[i] * imag[i]) * norm;
        }

        // Map bins to logarithmically-spaced perceptual bands (45 Hz -> 15 kHz)
        const float minFreq = 45.0f;
        const float maxFreq = std::min(15000.0f, sr * 0.45f);
        const float binHz = sr / static_cast<float>(FFT_SIZE);

        for (int b = 0; b < numBands; ++b) {
            float f0 = minFreq * std::pow(maxFreq / minFreq, static_cast<float>(b) / static_cast<float>(numBands));
            float f1 = minFreq * std::pow(maxFreq / minFreq, static_cast<float>(b + 1) / static_cast<float>(numBands));
            int bin0 = std::clamp(static_cast<int>(std::floor(f0 / binHz)), 1, HALF - 1);
            int bin1 = std::clamp(static_cast<int>(std::ceil(f1 / binHz)), bin0, HALF - 1);

            float peak = 0.0f;
            float sum = 0.0f;
            int cnt = 0;
            for (int k = bin0; k <= bin1; ++k) {
                peak = std::max(peak, mags[k]);
                sum += mags[k];
                ++cnt;
            }
            float val = (cnt > 0) ? (peak * 0.65f + (sum / cnt) * 0.35f) : 0.0f;
            // Subtle high-frequency tilt so treble harmonics sparkle cleanly
            float tilt = 1.0f + 0.85f * (static_cast<float>(b) / static_cast<float>(numBands));
            val *= tilt;

            // Perceptual dB compression (-54 dB .. 0 dB -> 0.0 .. 1.0)
            float db = 20.0f * std::log10(val + 1e-6f);
            float level = std::clamp((db + 54.0f) / 48.0f, 0.0f, 1.0f);
            // Smooth musical power curve
            outBands[b] = std::pow(level, 1.15f);
        }
    }

private:
    enum class EnvStage { Delay, Attack, Hold, Decay, Sustain, Release };

    struct SampleHeader {
        std::string name;
        uint32_t start = 0;
        uint32_t end = 0;
        uint32_t startLoop = 0;
        uint32_t endLoop = 0;
        uint32_t sampleRate = 44100;
        uint8_t originalPitch = 60;
        int8_t pitchCorrection = 0;
        uint16_t sampleLink = 0;
        uint16_t sampleType = 1;
    };

    struct Region {
        int sampleIdx = -1;
        int loKey = 0, hiKey = 127;
        int loVel = 0, hiVel = 127;
        int startOffset = 0;
        int endOffset = 0;
        int startLoopOffset = 0;
        int endLoopOffset = 0;
        int overridingRootKey = -1;
        int coarseTune = 0;
        int fineTune = 0;
        int scaleTuning = 100;
        int sampleMode = 0;
        int exclusiveClass = 0;
        float pan = 0.0f;
        float attenuationDb = 0.0f;
        float filterFcHz = 18000.0f;
        float filterQDb = 0.0f;
        float delaySec = 0.001f;
        float attackSec = 0.004f;
        float holdSec = 0.001f;
        float decaySec = 0.001f;
        float sustainLevel = 1.0f;
        float releaseSec = 0.25f;
    };

    struct Preset {
        std::string name;
        int bank = 0;
        int program = 0;
        std::vector<Region> regions;
    };

    struct SoundFontBank {
        std::string bankName = "SoundFont 2";
        void* mappedBase = nullptr;
        size_t mappedSize = 0;
        const int16_t* mappedSamples = nullptr;
        size_t mappedSampleCount = 0;
        std::vector<int16_t> ownedSamples;
        std::vector<SampleHeader> sampleHeaders;
        std::vector<Preset> presets;

        ~SoundFontBank() {
            if (mappedBase != nullptr && mappedSize > 0) {
                munmap(mappedBase, mappedSize);
            }
        }

        const int16_t* sampleData() const {
            return mappedSamples ? mappedSamples : (ownedSamples.empty() ? nullptr : ownedSamples.data());
        }

        size_t sampleCount() const {
            return mappedSamples ? mappedSampleCount : ownedSamples.size();
        }
    };

    struct ChannelState {
        bool isPercussion = false;
        int sfId = -1;
        int resolvedSfId = -1;
        int bank = 0;
        int program = 0;
        int presetIdx = -1;
        float volume = 100.0f / 127.0f;
        float expression = 1.0f;
        float mixerGain = 1.0f;
        float pan = 0.0f;
        float modWheel = 0.0f;
        float pitchBendRange = 2.0f;
        float pitchBendSemis = 0.0f;
        int rpnMsb = 127;
        int rpnLsb = 127;
        bool sustain = false;
        bool muted = false;
        float peakMeter = 0.0f;
    };

    struct Voice {
        bool active = false;
        bool fallback = false;
        bool sustained = false;
        int channel = 0;
        int sfId = -1;
        const int16_t* sampleData = nullptr;
        int key = 60;
        int velocity = 100;
        int exclusiveClass = 0;
        uint64_t age = 0;

        uint32_t start = 0;
        uint32_t end = 0;
        uint32_t startLoop = 0;
        uint32_t endLoop = 0;
        int sampleMode = 0;
        double pos = 0.0;
        double baseRate = 1.0;

        double phase = 0.0;
        double baseFreq = 440.0;
        uint32_t noiseState = 123456789u;
        bool isDrumFallback = false;

        float baseGain = 1.0f;
        float pan = 0.0f;

        float filterFc = 18000.0f;
        float filterQ = 0.707f;
        float svfLow = 0.0f;
        float svfBand = 0.0f;

        EnvStage envStage = EnvStage::Attack;
        float envLevel = 0.0f;
        int delaySamples = 0;
        int holdSamples = 0;
        float attackRate = 0.01f;
        float decayFactor = 0.999f;
        float sustainLevel = 1.0f;
        float releaseFactor = 0.999f;
    };

    struct RawPhdr { char name[20]; uint16_t preset, bank, bagNdx; uint32_t lib, genre, morph; };
    struct RawBag  { uint16_t genNdx, modNdx; };
    struct RawGen  { uint16_t oper; int16_t amount; };
    struct RawInst { char name[20]; uint16_t bagNdx; };

    void resolveChannelLocked(ChannelState& c) {
        int targetSf = (c.sfId > 0 && banks_.count(c.sfId) > 0) ? c.sfId : defaultSfId_;
        auto it = banks_.find(targetSf);
        if (it == banks_.end()) {
            c.resolvedSfId = -1;
            c.presetIdx = -1;
            return;
        }
        c.resolvedSfId = targetSf;
        int effBank = c.isPercussion ? 128 : c.bank;
        c.presetIdx = findPresetIndexInBank(*it->second, effBank, c.program);
    }

    void reResolveAllChannelsLocked() {
        for (auto& c : channels_) resolveChannelLocked(c);
    }

    static int findPresetIndexInBank(const SoundFontBank& bank, int bankNum, int program) {
        const auto& presets = bank.presets;
        if (presets.empty()) return -1;
        for (size_t i = 0; i < presets.size(); ++i) {
            if (presets[i].bank == bankNum && presets[i].program == program) return static_cast<int>(i);
        }
        for (size_t i = 0; i < presets.size(); ++i) {
            if (presets[i].bank == bankNum && presets[i].program == 0) return static_cast<int>(i);
        }
        if (bankNum != 0 && bankNum != 128) {
            for (size_t i = 0; i < presets.size(); ++i) {
                if (presets[i].bank == 0 && presets[i].program == program) return static_cast<int>(i);
            }
        }
        if (bankNum == 128) {
            for (size_t i = 0; i < presets.size(); ++i) {
                if (presets[i].bank == 128) return static_cast<int>(i);
            }
        }
        return 0;
    }

    static float timecentsToSec(int16_t tc) {
        if (tc <= -12000) return 0.001f;
        return std::clamp(std::pow(2.0f, tc / 1200.0f), 0.001f, 30.0f);
    }

    static float centsToHz(int16_t cents) {
        return std::clamp(8.176f * std::pow(2.0f, cents / 1200.0f), 20.0f, 20000.0f);
    }

    struct GenSet {
        std::array<int32_t, 60> val{};
        std::array<bool, 60> has{};

        void apply(uint16_t oper, int16_t amount, bool additive) {
            if (oper >= 60) return;
            if (oper == 43 || oper == 44) {
                uint8_t lo = static_cast<uint8_t>(amount & 0xFF);
                uint8_t hi = static_cast<uint8_t>((amount >> 8) & 0xFF);
                if (additive && has[oper]) {
                    uint8_t curLo = static_cast<uint8_t>(val[oper] & 0xFF);
                    uint8_t curHi = static_cast<uint8_t>((val[oper] >> 8) & 0xFF);
                    lo = std::max(lo, curLo);
                    hi = std::min(hi, curHi);
                }
                val[oper] = static_cast<int32_t>(lo) | (static_cast<int32_t>(hi) << 8);
                has[oper] = true;
            } else if (additive) {
                val[oper] = (has[oper] ? val[oper] : 0) + amount;
                has[oper] = true;
            } else {
                val[oper] = amount;
                has[oper] = true;
            }
        }
    };

    static Region buildRegion(const GenSet& ig, const GenSet& pg, int sampleIdx) {
        GenSet g = ig;
        for (int op = 0; op < 60; ++op) {
            if (!pg.has[op]) continue;
            if (op == 41 || op == 53 || op == 54 || op == 57 || op == 58) continue;
            if (op == 43 || op == 44) {
                g.apply(static_cast<uint16_t>(op), static_cast<int16_t>(pg.val[op]), true);
            } else {
                if (!g.has[op]) {
                    if (op == 8) g.val[op] = 13500;
                    else if (op == 33 || op == 34 || op == 35 || op == 36 || op == 38) g.val[op] = -12000;
                    else if (op == 56) g.val[op] = 100;
                    else g.val[op] = 0;
                    g.has[op] = true;
                }
                g.val[op] += pg.val[op];
            }
        }

        Region r;
        r.sampleIdx = sampleIdx;
        if (g.has[43]) { r.loKey = g.val[43] & 0xFF; r.hiKey = (g.val[43] >> 8) & 0xFF; }
        if (g.has[44]) { r.loVel = g.val[44] & 0xFF; r.hiVel = (g.val[44] >> 8) & 0xFF; }
        r.startOffset     = (g.has[0] ? g.val[0] : 0) + (g.has[4]  ? g.val[4]  * 32768 : 0);
        r.endOffset       = (g.has[1] ? g.val[1] : 0) + (g.has[12] ? g.val[12] * 32768 : 0);
        r.startLoopOffset = (g.has[2] ? g.val[2] : 0) + (g.has[45] ? g.val[45] * 32768 : 0);
        r.endLoopOffset   = (g.has[3] ? g.val[3] : 0) + (g.has[50] ? g.val[50] * 32768 : 0);
        if (g.has[8])  r.filterFcHz = centsToHz(static_cast<int16_t>(std::clamp(g.val[8], 1500, 13500)));
        if (g.has[9])  r.filterQDb = std::clamp(g.val[9] * 0.1f, 0.0f, 24.0f);
        if (g.has[17]) r.pan = std::clamp(g.val[17] / 500.0f, -1.0f, 1.0f);
        if (g.has[33]) r.delaySec   = timecentsToSec(static_cast<int16_t>(g.val[33]));
        if (g.has[34]) r.attackSec  = timecentsToSec(static_cast<int16_t>(g.val[34]));
        if (g.has[35]) r.holdSec    = timecentsToSec(static_cast<int16_t>(g.val[35]));
        if (g.has[36]) r.decaySec   = timecentsToSec(static_cast<int16_t>(g.val[36]));
        if (g.has[37]) {
            float susCb = std::clamp(static_cast<float>(g.val[37]), 0.0f, 1440.0f);
            r.sustainLevel = std::pow(10.0f, -susCb / 200.0f);
        }
        if (g.has[38]) r.releaseSec = std::clamp(timecentsToSec(static_cast<int16_t>(g.val[38])), 0.015f, 4.5f);
        if (g.has[48]) r.attenuationDb = std::clamp(g.val[48] * 0.04f, 0.0f, 96.0f);
        if (g.has[51]) r.coarseTune = g.val[51];
        if (g.has[52]) r.fineTune = g.val[52];
        if (g.has[54]) r.sampleMode = g.val[54] & 3;
        if (g.has[56]) r.scaleTuning = g.val[56];
        if (g.has[57]) r.exclusiveClass = g.val[57];
        if (g.has[58] && g.val[58] >= 0 && g.val[58] <= 127) r.overridingRootKey = g.val[58];
        return r;
    }

    static uint16_t readU16(const uint8_t* p) { return uint16_t(p[0]) | (uint16_t(p[1]) << 8); }
    static int16_t  readI16(const uint8_t* p) { return static_cast<int16_t>(readU16(p)); }
    static uint32_t readU32(const uint8_t* p) {
        return uint32_t(p[0]) | (uint32_t(p[1]) << 8) | (uint32_t(p[2]) << 16) | (uint32_t(p[3]) << 24);
    }

    static void parsePdtaSubchunk(
        const char subId[4],
        const uint8_t* data,
        size_t subSize,
        std::vector<RawPhdr>& phdrs,
        std::vector<RawBag>& pbags,
        std::vector<RawGen>& pgens,
        std::vector<RawInst>& insts,
        std::vector<RawBag>& ibags,
        std::vector<RawGen>& igens,
        std::vector<SampleHeader>& sampleHeaders
    ) {
        if (std::memcmp(subId, "phdr", 4) == 0) {
            phdrs.reserve(subSize / 38);
            for (size_t i = 0; i + 38 <= subSize; i += 38) {
                RawPhdr p{};
                std::memcpy(p.name, data + i, 20);
                p.preset = readU16(data + i + 20);
                p.bank   = readU16(data + i + 22);
                p.bagNdx = readU16(data + i + 24);
                phdrs.push_back(p);
            }
        } else if (std::memcmp(subId, "pbag", 4) == 0) {
            pbags.reserve(subSize / 4);
            for (size_t i = 0; i + 4 <= subSize; i += 4)
                pbags.push_back({readU16(data + i), readU16(data + i + 2)});
        } else if (std::memcmp(subId, "pgen", 4) == 0) {
            pgens.reserve(subSize / 4);
            for (size_t i = 0; i + 4 <= subSize; i += 4)
                pgens.push_back({readU16(data + i), readI16(data + i + 2)});
        } else if (std::memcmp(subId, "inst", 4) == 0) {
            insts.reserve(subSize / 22);
            for (size_t i = 0; i + 22 <= subSize; i += 22) {
                RawInst ins{};
                std::memcpy(ins.name, data + i, 20);
                ins.bagNdx = readU16(data + i + 20);
                insts.push_back(ins);
            }
        } else if (std::memcmp(subId, "ibag", 4) == 0) {
            ibags.reserve(subSize / 4);
            for (size_t i = 0; i + 4 <= subSize; i += 4)
                ibags.push_back({readU16(data + i), readU16(data + i + 2)});
        } else if (std::memcmp(subId, "igen", 4) == 0) {
            igens.reserve(subSize / 4);
            for (size_t i = 0; i + 4 <= subSize; i += 4)
                igens.push_back({readU16(data + i), readI16(data + i + 2)});
        } else if (std::memcmp(subId, "shdr", 4) == 0) {
            sampleHeaders.reserve(subSize / 46);
            for (size_t i = 0; i + 46 <= subSize; i += 46) {
                SampleHeader sh{};
                char nm[21] = {0};
                std::memcpy(nm, data + i, 20);
                sh.name = nm;
                sh.start           = readU32(data + i + 20);
                sh.end             = readU32(data + i + 24);
                sh.startLoop       = readU32(data + i + 28);
                sh.endLoop         = readU32(data + i + 32);
                sh.sampleRate      = readU32(data + i + 36);
                sh.originalPitch   = data[i + 40];
                sh.pitchCorrection = static_cast<int8_t>(data[i + 41]);
                sh.sampleLink      = readU16(data + i + 42);
                sh.sampleType      = readU16(data + i + 44);
                sampleHeaders.push_back(std::move(sh));
            }
        }
    }

    template <typename T, typename Getter>
    static std::vector<size_t> unwrapIndices16(const std::vector<T>& items, Getter getter, size_t maxLimit) {
        std::vector<size_t> out(items.size());
        size_t wrap = 0;
        uint16_t prev = 0;
        for (size_t i = 0; i < items.size(); ++i) {
            uint16_t cur = getter(items[i]);
            if (i > 0 && cur < prev) wrap += 65536;
            out[i] = std::min(wrap + static_cast<size_t>(cur), maxLimit);
            prev = cur;
        }
        return out;
    }

    static bool finalizeBankPresets(
        SoundFontBank& bank,
        std::string& err,
        const std::vector<RawPhdr>& phdrs,
        const std::vector<RawBag>& pbags,
        const std::vector<RawGen>& pgens,
        const std::vector<RawInst>& insts,
        const std::vector<RawBag>& ibags,
        const std::vector<RawGen>& igens
    ) {
        if (bank.sampleCount() == 0) {
            err = "缺少 smpl 波形数据（不支持 SF3/Ogg 压缩音色库）";
            return false;
        }
        if (phdrs.size() < 2 || insts.size() < 2 || bank.sampleHeaders.size() < 2) {
            err = "SF2 预设表不完整 (phdr/inst/shdr)";
            return false;
        }

        size_t oggCount = 0;
        for (size_t i = 0; i + 1 < bank.sampleHeaders.size(); ++i) {
            if (bank.sampleHeaders[i].sampleType & 0x8000) ++oggCount;
        }
        if (oggCount > 0 && oggCount * 2 >= bank.sampleHeaders.size()) {
            err = "检测到 SF3 (Ogg压缩) 格式，请使用标准未压缩 SF2";
            return false;
        }

        auto instBagIdx = unwrapIndices16(insts, [](const RawInst& x) { return x.bagNdx; }, ibags.size());
        auto ibagGenIdx = unwrapIndices16(ibags, [](const RawBag& x)  { return x.genNdx; }, igens.size());
        auto phdrBagIdx = unwrapIndices16(phdrs, [](const RawPhdr& x) { return x.bagNdx; }, pbags.size());
        auto pbagGenIdx = unwrapIndices16(pbags, [](const RawBag& x)  { return x.genNdx; }, pgens.size());

        struct InstZone { GenSet gens; int sampleIdx; };
        std::vector<std::vector<InstZone>> instZones(insts.size() - 1);
        for (size_t ii = 0; ii + 1 < insts.size(); ++ii) {
            size_t b0 = instBagIdx[ii];
            size_t b1 = std::max(b0, instBagIdx[ii + 1]);
            GenSet globalI{};
            bool hasGlobalI = false;

            for (size_t bi = b0; bi < b1 && bi + 1 < ibagGenIdx.size(); ++bi) {
                size_t g0 = ibagGenIdx[bi];
                size_t g1 = std::max(g0, ibagGenIdx[bi + 1]);
                GenSet localI = hasGlobalI ? globalI : GenSet{};
                int sampleIdx = -1;
                for (size_t gi = g0; gi < g1 && gi < igens.size(); ++gi) {
                    if (igens[gi].oper == 53) {
                        sampleIdx = static_cast<uint16_t>(igens[gi].amount);
                    } else {
                        localI.apply(igens[gi].oper, igens[gi].amount, false);
                    }
                }
                if (sampleIdx < 0 && bi == b0) {
                    globalI = localI;
                    hasGlobalI = true;
                } else if (sampleIdx >= 0 && sampleIdx < static_cast<int>(bank.sampleHeaders.size()) - 1) {
                    instZones[ii].push_back({localI, sampleIdx});
                }
            }
        }

        for (size_t pi = 0; pi + 1 < phdrs.size(); ++pi) {
            Preset preset;
            char nm[21] = {0};
            std::memcpy(nm, phdrs[pi].name, 20);
            preset.name = nm;
            preset.bank = phdrs[pi].bank;
            preset.program = phdrs[pi].preset;

            size_t b0 = phdrBagIdx[pi];
            size_t b1 = std::max(b0, phdrBagIdx[pi + 1]);
            GenSet globalP{};
            bool hasGlobalP = false;

            for (size_t bi = b0; bi < b1 && bi + 1 < pbagGenIdx.size(); ++bi) {
                size_t g0 = pbagGenIdx[bi];
                size_t g1 = std::max(g0, pbagGenIdx[bi + 1]);
                GenSet localP = hasGlobalP ? globalP : GenSet{};
                int instIdx = -1;
                for (size_t gi = g0; gi < g1 && gi < pgens.size(); ++gi) {
                    if (pgens[gi].oper == 41) {
                        instIdx = static_cast<uint16_t>(pgens[gi].amount);
                    } else {
                        localP.apply(pgens[gi].oper, pgens[gi].amount, false);
                    }
                }
                if (instIdx < 0 && bi == b0) {
                    globalP = localP;
                    hasGlobalP = true;
                } else if (instIdx >= 0 && instIdx < static_cast<int>(instZones.size())) {
                    for (const auto& iz : instZones[instIdx]) {
                        Region r = buildRegion(iz.gens, localP, iz.sampleIdx);
                        if (r.loKey <= r.hiKey && r.loVel <= r.hiVel) {
                            preset.regions.push_back(r);
                        }
                    }
                }
            }
            if (!preset.regions.empty()) {
                bank.presets.push_back(std::move(preset));
            }
        }

        std::sort(bank.presets.begin(), bank.presets.end(), [](const Preset& a, const Preset& b) {
            return (a.bank != b.bank) ? (a.bank < b.bank) : (a.program < b.program);
        });

        if (bank.presets.empty()) {
            err = "未解析到有效乐器预设";
            return false;
        }
        return true;
    }

    static bool parseSf2FromMemory(const uint8_t* base, uint64_t fileSize, SoundFontBank& bank, std::string& err) {
        if (!base || fileSize < 12) { err = "文件过小"; return false; }
        if (std::memcmp(base, "RIFF", 4) != 0 || std::memcmp(base + 8, "sfbk", 4) != 0) {
            err = "不是有效的 RIFF/sfbk SoundFont 2 文件";
            return false;
        }

        uint64_t riffEnd = uint64_t(readU32(base + 4)) + 8ULL;
        uint64_t parseEnd = (riffEnd > 12ULL && riffEnd <= fileSize) ? riffEnd : fileSize;

        std::vector<RawPhdr> phdrs;
        std::vector<RawBag> pbags, ibags;
        std::vector<RawGen> pgens, igens;
        std::vector<RawInst> insts;

        uint64_t pos = 12ULL;
        while (pos + 8ULL <= parseEnd) {
            const uint8_t* hdr = base + pos;
            uint32_t ckSize = readU32(hdr + 4);
            uint64_t ckStart = pos + 8ULL;
            uint64_t ckEnd = std::min(parseEnd, ckStart + uint64_t(ckSize));
            uint64_t ckNext = ckStart + uint64_t(ckSize) + uint64_t(ckSize & 1U);

            if (std::memcmp(hdr, "LIST", 4) == 0 && ckEnd >= ckStart + 4ULL) {
                const char* listType = reinterpret_cast<const char*>(base + ckStart);
                uint64_t subPos = ckStart + 4ULL;
                while (subPos + 8ULL <= ckEnd) {
                    const uint8_t* sub = base + subPos;
                    uint32_t subSize = readU32(sub + 4);
                    uint64_t subStart = subPos + 8ULL;
                    uint64_t subEnd = std::min(ckEnd, subStart + uint64_t(subSize));
                    uint64_t actualSubSize = subEnd - subStart;
                    uint64_t subNext = subStart + uint64_t(subSize) + uint64_t(subSize & 1U);

                    if (std::memcmp(listType, "INFO", 4) == 0 && std::memcmp(sub, "INAM", 4) == 0) {
                        std::string s(reinterpret_cast<const char*>(base + subStart), static_cast<size_t>(actualSubSize));
                        while (!s.empty() && s.back() == '\0') s.pop_back();
                        if (!s.empty()) bank.bankName = s;
                    } else if (std::memcmp(listType, "sdta", 4) == 0 && std::memcmp(sub, "smpl", 4) == 0) {
                        size_t smpCount = static_cast<size_t>(actualSubSize / 2ULL);
                        if ((subStart & 1ULL) == 0ULL) {
                            bank.mappedSamples = reinterpret_cast<const int16_t*>(base + subStart);
                            bank.mappedSampleCount = smpCount;
                        } else {
                            bank.ownedSamples.resize(smpCount);
                            std::memcpy(bank.ownedSamples.data(), base + subStart, smpCount * 2);
                        }
                    } else if (std::memcmp(listType, "pdta", 4) == 0) {
                        parsePdtaSubchunk(
                            reinterpret_cast<const char*>(sub),
                            base + subStart,
                            static_cast<size_t>(actualSubSize),
                            phdrs, pbags, pgens, insts, ibags, igens, bank.sampleHeaders
                        );
                    }

                    if (subNext <= subPos) break;
                    subPos = subNext;
                }
            }
            if (ckNext <= pos) break;
            pos = ckNext;
        }

        return finalizeBankPresets(bank, err, phdrs, pbags, pgens, insts, ibags, igens);
    }

    static bool parseSf2FromStream(FILE* fp, uint64_t knownFileSize, SoundFontBank& bank, std::string& err) {
        uint8_t riff[12];
        if (fread(riff, 1, 12, fp) != 12) { err = "无法读取 RIFF 文件头"; return false; }
        if (std::memcmp(riff, "RIFF", 4) != 0 || std::memcmp(riff + 8, "sfbk", 4) != 0) {
            err = "不是有效的 RIFF/sfbk SoundFont 2 文件";
            return false;
        }
        uint64_t totalSize = uint64_t(readU32(riff + 4)) + 8ULL;
        if (knownFileSize > 12ULL && (totalSize <= 12ULL || totalSize > knownFileSize)) {
            totalSize = knownFileSize;
        }

        std::vector<RawPhdr> phdrs;
        std::vector<RawBag> pbags, ibags;
        std::vector<RawGen> pgens, igens;
        std::vector<RawInst> insts;

        while (true) {
            int64_t cur = ftello(fp);
            if (cur < 0 || static_cast<uint64_t>(cur) + 8ULL > totalSize) break;
            uint8_t hdr[8];
            if (fread(hdr, 1, 8, fp) != 8) break;
            uint32_t ckSize = readU32(hdr + 4);
            int64_t ckStart = ftello(fp);
            int64_t ckNext = ckStart + static_cast<int64_t>(ckSize) + static_cast<int64_t>(ckSize & 1U);

            if (std::memcmp(hdr, "LIST", 4) == 0 && ckSize >= 4) {
                char listType[4];
                if (fread(listType, 1, 4, fp) != 4) break;
                int64_t listEnd = ckStart + static_cast<int64_t>(ckSize);
                while (ftello(fp) + 8 <= listEnd) {
                    uint8_t sub[8];
                    if (fread(sub, 1, 8, fp) != 8) break;
                    uint32_t subSize = readU32(sub + 4);
                    int64_t subStart = ftello(fp);
                    int64_t subNext = subStart + static_cast<int64_t>(subSize) + static_cast<int64_t>(subSize & 1U);

                    if (std::memcmp(listType, "INFO", 4) == 0 && std::memcmp(sub, "INAM", 4) == 0) {
                        std::string s(subSize, '\0');
                        if (subSize > 0 && fread(&s[0], 1, subSize, fp) == subSize) {
                            while (!s.empty() && s.back() == '\0') s.pop_back();
                            if (!s.empty()) bank.bankName = s;
                        }
                    } else if (std::memcmp(listType, "sdta", 4) == 0 && std::memcmp(sub, "smpl", 4) == 0) {
                        try {
                            bank.ownedSamples.resize(subSize / 2);
                        } catch (...) {
                            err = "内存不足，请将 SF2 存放在本机存储后重试";
                            return false;
                        }
                        if (subSize > 0) {
                            size_t got = fread(bank.ownedSamples.data(), 2, bank.ownedSamples.size(), fp);
                            bank.ownedSamples.resize(got);
                        }
                    } else if (std::memcmp(listType, "pdta", 4) == 0) {
                        std::vector<uint8_t> buf(subSize);
                        if (subSize > 0 && fread(buf.data(), 1, subSize, fp) == subSize) {
                            parsePdtaSubchunk(
                                reinterpret_cast<const char*>(sub),
                                buf.data(), subSize,
                                phdrs, pbags, pgens, insts, ibags, igens, bank.sampleHeaders
                            );
                        }
                    }
                    if (fseeko(fp, subNext, SEEK_SET) != 0) break;
                }
            }
            if (fseeko(fp, ckNext, SEEK_SET) != 0) break;
        }

        return finalizeBankPresets(bank, err, phdrs, pbags, pgens, insts, ibags, igens);
    }

    Voice& allocateVoiceLocked() {
        for (auto& v : voices_) {
            if (!v.active) return v;
        }
        Voice* best = &voices_[0];
        for (auto& v : voices_) {
            bool vRel = (v.envStage == EnvStage::Release);
            bool bRel = (best->envStage == EnvStage::Release);
            if (vRel && !bRel) best = &v;
            else if (vRel == bRel && v.age < best->age) best = &v;
        }
        return *best;
    }

    void setupSf2Voice(Voice& v, int ch, int key, int vel, int sfId, const SoundFontBank& bank, const Region& r) {
        const auto& sh = bank.sampleHeaders[r.sampleIdx];
        v = Voice{};
        v.active = true;
        v.fallback = false;
        v.channel = ch;
        v.sfId = sfId;
        v.sampleData = bank.sampleData();
        v.key = key;
        v.velocity = vel;
        v.exclusiveClass = r.exclusiveClass;
        v.age = ++voiceCounter_;

        int64_t totalSmp = static_cast<int64_t>(bank.sampleCount());
        if (totalSmp < 2 || !v.sampleData) {
            v.active = false;
            return;
        }
        int64_t sStart = std::clamp<int64_t>(int64_t(sh.start) + r.startOffset, 0, totalSmp - 1);
        int64_t sEnd   = std::clamp<int64_t>(int64_t(sh.end)   + r.endOffset,   sStart + 1, totalSmp);
        int64_t lStart = std::clamp<int64_t>(int64_t(sh.startLoop) + r.startLoopOffset, sStart, sEnd - 1);
        int64_t lEnd   = std::clamp<int64_t>(int64_t(sh.endLoop)   + r.endLoopOffset,   lStart, sEnd);

        v.start = static_cast<uint32_t>(sStart);
        v.end = static_cast<uint32_t>(sEnd);
        v.startLoop = static_cast<uint32_t>(lStart);
        v.endLoop = static_cast<uint32_t>(lEnd);
        v.sampleMode = (v.endLoop > v.startLoop + 4) ? r.sampleMode : 0;
        v.pos = static_cast<double>(v.start);

        int rootKey = (r.overridingRootKey >= 0) ? r.overridingRootKey : (sh.originalPitch <= 127 ? sh.originalPitch : 60);
        double semis = (key - rootKey) * (r.scaleTuning / 100.0) + r.coarseTune + (r.fineTune + sh.pitchCorrection) / 100.0;
        double smpRate = (sh.sampleRate > 0) ? static_cast<double>(sh.sampleRate) : 44100.0;
        v.baseRate = (smpRate / sampleRate_) * std::pow(2.0, semis / 12.0);

        float velGain = std::pow(vel / 127.0f, 1.65f);
        float attGain = std::pow(10.0f, -r.attenuationDb / 20.0f);
        v.baseGain = velGain * attGain * 0.42f;
        v.pan = r.pan;

        v.filterFc = std::clamp(r.filterFcHz, 60.0f, sampleRate_ * 0.44f);
        v.filterQ = std::clamp(0.707f * std::pow(10.0f, r.filterQDb / 20.0f), 0.707f, 6.0f);

        v.delaySamples = static_cast<int>(r.delaySec * sampleRate_);
        v.holdSamples  = static_cast<int>(r.holdSec * sampleRate_);
        v.attackRate   = 1.0f / std::max(1.0f, r.attackSec * sampleRate_);
        v.sustainLevel = std::clamp(r.sustainLevel, 0.0f, 1.0f);
        float decaySamples = std::max(1.0f, r.decaySec * sampleRate_);
        v.decayFactor  = std::exp(-6.9f / decaySamples);
        v.releaseFactor = std::exp(-6.907755f / std::max(1.0f, r.releaseSec * sampleRate_));
        v.envStage = (v.delaySamples > 4) ? EnvStage::Delay : EnvStage::Attack;
        v.envLevel = 0.0f;
    }

    void triggerFallbackVoiceLocked(int ch, int key, int vel) {
        Voice& v = allocateVoiceLocked();
        v = Voice{};
        v.active = true;
        v.fallback = true;
        v.isDrumFallback = channels_[ch].isPercussion;
        v.channel = ch;
        v.sfId = -1;
        v.key = key;
        v.velocity = vel;
        v.age = ++voiceCounter_;
        v.baseFreq = 440.0 * std::pow(2.0, (key - 69) / 12.0);
        v.baseGain = std::pow(vel / 127.0f, 1.5f) * (v.isDrumFallback ? 0.34f : 0.22f);
        v.attackRate = 1.0f / std::max(1.0f, 0.008f * sampleRate_);
        v.sustainLevel = v.isDrumFallback ? 0.0f : 0.42f;
        float decSec = v.isDrumFallback ? 0.14f : 1.15f;
        v.decayFactor = std::exp(-5.0f / (decSec * sampleRate_));
        v.releaseFactor = std::exp(-6.907755f / std::max(1.0f, 0.28f * sampleRate_));
        v.envStage = EnvStage::Attack;
        v.envLevel = 0.0f;
    }

    void allNotesOffLocked(bool immediate) {
        for (auto& v : voices_) {
            if (!v.active) continue;
            if (immediate) v.active = false;
            else {
                v.sustained = false;
                v.envStage = EnvStage::Release;
            }
        }
    }

    void renderBlockLocked(float* out, int n) {
        lfoPhase_ += (5.2f * n) / sampleRate_;
        if (lfoPhase_ > 1000.0f) lfoPhase_ -= 1000.0f;
        float vibSin = std::sin(2.0f * PI * lfoPhase_);

        for (auto& v : voices_) {
            if (!v.active) continue;
            const auto& c = channels_[v.channel];
            if (c.muted) { v.active = false; continue; }

            float chGain = c.volume * c.expression * c.mixerGain * v.baseGain * masterGain_;
            float totalPan = std::clamp(c.pan + v.pan, -1.0f, 1.0f);
            float panAngle = (totalPan + 1.0f) * 0.25f * PI;
            float gainL = chGain * std::cos(panAngle);
            float gainR = chGain * std::sin(panAngle);

            float modSemis = c.pitchBendSemis + c.modWheel * 0.35f * vibSin;
            double pitchMult = (modSemis == 0.0f) ? 1.0 : std::pow(2.0, modSemis / 12.0);

            bool useFilter = (!v.fallback && v.filterFc < sampleRate_ * 0.41f);
            float fCoeff = useFilter ? std::min(0.85f, 2.0f * std::sin(PI * v.filterFc / sampleRate_)) : 1.0f;
            float qInv = 1.0f / v.filterQ;

            if (!v.fallback && v.sampleData != nullptr) {
                const int16_t* smp = v.sampleData;
                double step = v.baseRate * pitchMult;

                for (int i = 0; i < n; ++i) {
                    if (!advanceEnvelope(v)) { v.active = false; break; }

                    uint32_t idx = static_cast<uint32_t>(v.pos);
                    if (idx + 1 >= v.end) {
                        if (v.sampleMode == 1 || (v.sampleMode == 3 && v.envStage != EnvStage::Release)) {
                            uint32_t loopLen = v.endLoop - v.startLoop;
                            if (loopLen > 0) { v.pos -= loopLen; idx = static_cast<uint32_t>(v.pos); }
                            else { v.active = false; break; }
                        } else { v.active = false; break; }
                    }

                    float frac = static_cast<float>(v.pos - idx);
                    float s0 = smp[idx] * (1.0f / 32768.0f);
                    float s1 = smp[idx + 1] * (1.0f / 32768.0f);
                    float sample = s0 + (s1 - s0) * frac;

                    v.pos += step;
                    if ((v.sampleMode == 1 || (v.sampleMode == 3 && v.envStage != EnvStage::Release)) &&
                        v.pos >= static_cast<double>(v.endLoop)) {
                        double loopLen = static_cast<double>(v.endLoop - v.startLoop);
                        if (loopLen > 1.0) v.pos -= loopLen;
                    }

                    if (useFilter) {
                        v.svfLow += fCoeff * v.svfBand;
                        float high = sample - v.svfLow - qInv * v.svfBand;
                        v.svfBand += fCoeff * high;
                        sample = v.svfLow;
                    }

                    float outS = sample * v.envLevel;
                    out[i * 2]     += outS * gainL;
                    out[i * 2 + 1] += outS * gainR;
                }
            } else {
                double freq = v.baseFreq * pitchMult;
                double dPhase = (2.0 * PI * freq) / sampleRate_;
                for (int i = 0; i < n; ++i) {
                    if (!advanceEnvelope(v)) { v.active = false; break; }
                    float sample = 0.0f;
                    if (v.isDrumFallback) {
                        v.noiseState = v.noiseState * 1664525u + 1013904223u;
                        float noise = ((v.noiseState >> 8) * (1.0f / 8388608.0f)) - 1.0f;
                        if (v.key == 35 || v.key == 36) {
                            double kickF = 48.0 + 95.0 * v.envLevel;
                            v.phase += (2.0 * PI * kickF) / sampleRate_;
                            sample = std::sin(static_cast<float>(v.phase));
                        } else if (v.key == 38 || v.key == 40) {
                            v.phase += (2.0 * PI * 185.0) / sampleRate_;
                            sample = 0.45f * std::sin(static_cast<float>(v.phase)) + 0.55f * noise;
                        } else {
                            sample = 0.65f * noise;
                        }
                    } else {
                        float p = static_cast<float>(v.phase);
                        sample = 0.62f * std::sin(p) + 0.25f * std::sin(2.0f * p) + 0.10f * std::sin(3.0f * p);
                        v.phase += dPhase;
                    }
                    float outS = sample * v.envLevel;
                    out[i * 2]     += outS * gainL;
                    out[i * 2 + 1] += outS * gainR;
                }
            }
        }
    }

    static bool advanceEnvelope(Voice& v) {
        switch (v.envStage) {
            case EnvStage::Delay:
                if (--v.delaySamples <= 0) v.envStage = EnvStage::Attack;
                return true;
            case EnvStage::Attack:
                v.envLevel += v.attackRate;
                if (v.envLevel >= 1.0f) {
                    v.envLevel = 1.0f;
                    v.envStage = (v.holdSamples > 0) ? EnvStage::Hold : EnvStage::Decay;
                }
                return true;
            case EnvStage::Hold:
                if (--v.holdSamples <= 0) v.envStage = EnvStage::Decay;
                return true;
            case EnvStage::Decay:
                v.envLevel = v.sustainLevel + (v.envLevel - v.sustainLevel) * v.decayFactor;
                if (v.envLevel <= v.sustainLevel + 0.0005f) {
                    v.envLevel = v.sustainLevel;
                    if (v.sustainLevel <= 0.0005f) return false;
                    v.envStage = EnvStage::Sustain;
                }
                return true;
            case EnvStage::Sustain:
                return true;
            case EnvStage::Release:
                v.envLevel *= v.releaseFactor;
                if (v.envLevel <= 0.001f) {
                    v.envLevel = 0.0f;
                    return false;
                }
                return true;
        }
        return false;
    }

    struct Comb {
        std::vector<float> buf;
        size_t idx = 0;
        float fb = 0.78f;
        float damp = 0.28f;
        float lp = 0.0f;
        void init(size_t len, float feedback) {
            buf.assign(std::max<size_t>(16, len), 0.0f);
            idx = 0; fb = feedback; lp = 0.0f;
        }
        float process(float in) {
            float out = buf[idx];
            lp = out * (1.0f - damp) + lp * damp;
            buf[idx] = in + lp * fb;
            if (++idx >= buf.size()) idx = 0;
            return out;
        }
    };

    struct Allpass {
        std::vector<float> buf;
        size_t idx = 0;
        void init(size_t len) { buf.assign(std::max<size_t>(8, len), 0.0f); idx = 0; }
        float process(float in) {
            float b = buf[idx];
            float out = -in + b;
            buf[idx] = in + b * 0.5f;
            if (++idx >= buf.size()) idx = 0;
            return out;
        }
    };

    void initReverb() {
        float scale = sampleRate_ / 44100.0f;
        const int cLenL[4] = {1116, 1188, 1277, 1356};
        const int cLenR[4] = {1139, 1211, 1300, 1379};
        const int aLenL[2] = {556, 441};
        const int aLenR[2] = {579, 464};
        for (int i = 0; i < 4; ++i) {
            combL_[i].init(static_cast<size_t>(cLenL[i] * scale), 0.78f);
            combR_[i].init(static_cast<size_t>(cLenR[i] * scale), 0.78f);
        }
        for (int i = 0; i < 2; ++i) {
            apL_[i].init(static_cast<size_t>(aLenL[i] * scale));
            apR_[i].init(static_cast<size_t>(aLenR[i] * scale));
        }
    }

    void clearReverbBuffers() {
        for (int i = 0; i < 4; ++i) {
            std::fill(combL_[i].buf.begin(), combL_[i].buf.end(), 0.0f);
            std::fill(combR_[i].buf.begin(), combR_[i].buf.end(), 0.0f);
            combL_[i].lp = combR_[i].lp = 0.0f;
        }
        for (int i = 0; i < 2; ++i) {
            std::fill(apL_[i].buf.begin(), apL_[i].buf.end(), 0.0f);
            std::fill(apR_[i].buf.begin(), apR_[i].buf.end(), 0.0f);
        }
    }

    void applyReverbAndLimiterLocked(float* buf, int numFrames) {
        const float wet = reverbWet_;
        const float dry = 1.0f - wet * 0.25f;
        for (int i = 0; i < numFrames; ++i) {
            float inL = buf[i * 2];
            float inR = buf[i * 2 + 1];
            float outL = inL;
            float outR = inR;

            if (wet > 0.001f) {
                float mono = (inL + inR) * 0.22f;
                float rL = combL_[0].process(mono) + combL_[1].process(mono) + combL_[2].process(mono) + combL_[3].process(mono);
                float rR = combR_[0].process(mono) + combR_[1].process(mono) + combR_[2].process(mono) + combR_[3].process(mono);
                rL = apL_[1].process(apL_[0].process(rL));
                rR = apR_[1].process(apR_[0].process(rR));
                outL = inL * dry + rL * wet;
                outR = inR * dry + rR * wet;
            }

            float finalL = std::tanh(outL);
            float finalR = std::tanh(outR);
            buf[i * 2]     = finalL;
            buf[i * 2 + 1] = finalR;
            waveRing_[waveWriteIdx_] = (finalL + finalR) * 0.5f;
            waveWriteIdx_ = (waveWriteIdx_ + 1) & (WAVE_RING_SIZE - 1);
        }
    }

    mutable std::mutex mutex_;
    float sampleRate_ = 44100.0f;
    float masterGain_ = 1.0f;
    float reverbWet_ = 0.22f;
    float lfoPhase_ = 0.0f;
    std::string lastError_;
    uint64_t voiceCounter_ = 0;

    int nextSfId_ = 1;
    int defaultSfId_ = -1;
    std::map<int, std::unique_ptr<SoundFontBank>> banks_;

    std::array<ChannelState, NUM_CHANNELS> channels_{};
    std::array<Voice, MAX_VOICES> voices_{};
    static constexpr int FFT_SIZE = 512;
    static constexpr int WAVE_RING_SIZE = 1024;
    std::array<float, WAVE_RING_SIZE> waveRing_{};
    int waveWriteIdx_ = 0;

    Comb combL_[4], combR_[4];
    Allpass apL_[2], apR_[2];
};

} // namespace lumina
