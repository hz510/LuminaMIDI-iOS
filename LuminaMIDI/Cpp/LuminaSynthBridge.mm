#import "LuminaSynthBridge.h"
#import "sf2_synth.hpp"
#include <fcntl.h>
#include <unistd.h>
#include <memory>

@implementation LuminaSynthBridge {
    std::unique_ptr<lumina::Sf2Synth> _synth;
}

+ (instancetype)shared {
    static LuminaSynthBridge *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[LuminaSynthBridge alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _synth = std::make_unique<lumina::Sf2Synth>(44100.0f);
    }
    return self;
}

- (void)configureSampleRate:(float)sampleRate {
    _synth->setSampleRate(sampleRate);
}

- (int)loadSoundFontPath:(NSString *)filePath {
    int fd = open([filePath fileSystemRepresentation], O_RDONLY);
    if (fd < 0) return -1;
    return _synth->loadFromFd(fd);
}

- (NSString *)lastError {
    return [NSString stringWithUTF8String:_synth->getLastError().c_str()] ?: @"";
}

- (void)unloadSoundFont:(int)sfId {
    _synth->unloadSoundFont(sfId);
}

- (void)setDefaultSoundFont:(int)sfId {
    _synth->setDefaultSoundFont(sfId);
}

- (NSString *)soundFontName:(int)sfId {
    return [NSString stringWithUTF8String:_synth->getSoundFontName(sfId).c_str()] ?: @"SoundFont";
}

- (NSArray<NSString *> *)soundFontPresets:(int)sfId {
    auto presets = _synth->getPresets(sfId);
    NSMutableArray<NSString *> *arr = [NSMutableArray arrayWithCapacity:presets.size()];
    for (const auto &p : presets) {
        NSString *nm = [NSString stringWithUTF8String:p.name.c_str()] ?: @"Preset";
        [arr addObject:[NSString stringWithFormat:@"%d|%d|%@", p.bank, p.program, nm]];
    }
    return arr;
}

- (void)resetChannels {
    _synth->resetAllChannels();
}

- (void)configureChannel:(int)ch isPercussion:(BOOL)isPercussion bank:(int)bank program:(int)program sfId:(int)sfId {
    _synth->configureChannel(ch, isPercussion, bank, program, sfId);
}

- (void)assignChannel:(int)ch sfId:(int)sfId bank:(int)bank program:(int)program {
    _synth->setChannelSoundFont(ch, sfId, bank, program);
}

- (void)allNotesOffImmediate:(BOOL)immediate {
    _synth->allNotesOff(immediate);
}

- (void)noteStartCh:(int)ch key:(int)key velocity:(int)vel {
    _synth->noteOn(ch, key, vel);
}

- (void)noteStopCh:(int)ch key:(int)key {
    _synth->noteOff(ch, key);
}

- (void)sendControlChangeCh:(int)ch cc:(int)cc value:(int)value {
    _synth->controlChange(ch, cc, value);
}

- (void)sendProgramChangeCh:(int)ch bank:(int)bank program:(int)program {
    _synth->setProgram(ch, bank, program);
}

- (void)sendPitchBendCh:(int)ch value14:(int)value14 {
    _synth->pitchBend(ch, value14);
}

- (void)setChannelGain:(int)ch gain:(float)gain {
    _synth->setChannelMixerGain(ch, gain);
}

- (void)setChannelMuted:(int)ch muted:(BOOL)muted {
    _synth->setChannelMuted(ch, muted);
}

- (void)setMasterGain:(float)gain {
    _synth->setMasterGain(gain);
}

- (void)setReverbWet:(float)wet {
    _synth->setReverbWet(wet);
}

- (void)renderInterleavedStereo:(float *)outBuffer numFrames:(int)numFrames {
    _synth->render(outBuffer, numFrames);
}

- (void)getMeters:(float *)out32 {
    _synth->getChannelMeters(out32);
}

- (void)getSpectrum:(float *)outBands count:(int)count {
    _synth->getSpectrum(outBands, count);
}

- (void)getWaveform:(float *)outSamples count:(int)count {
    _synth->getWaveform(outSamples, count);
}

- (int)activeVoiceCount {
    return _synth->getActiveVoiceCount();
}

@end
