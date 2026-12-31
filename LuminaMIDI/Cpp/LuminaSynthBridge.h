#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LuminaSynthBridge : NSObject

+ (instancetype)shared;

- (void)configureSampleRate:(float)sampleRate;
- (int)loadSoundFontPath:(NSString *)filePath;
- (NSString *)lastError;
- (void)unloadSoundFont:(int)sfId;
- (void)setDefaultSoundFont:(int)sfId;
- (NSString *)soundFontName:(int)sfId;
- (NSArray<NSString *> *)soundFontPresets:(int)sfId;
- (void)resetChannels;
- (void)configureChannel:(int)ch isPercussion:(BOOL)isPercussion bank:(int)bank program:(int)program sfId:(int)sfId;
- (void)assignChannel:(int)ch sfId:(int)sfId bank:(int)bank program:(int)program;
- (void)allNotesOffImmediate:(BOOL)immediate;
- (void)noteStartCh:(int)ch key:(int)key velocity:(int)vel;
- (void)noteStopCh:(int)ch key:(int)key;
- (void)sendControlChangeCh:(int)ch cc:(int)cc value:(int)value;
- (void)sendProgramChangeCh:(int)ch bank:(int)bank program:(int)program;
- (void)sendPitchBendCh:(int)ch value14:(int)value14;
- (void)setChannelGain:(int)ch gain:(float)gain;
- (void)setChannelMuted:(int)ch muted:(BOOL)muted;
- (void)setMasterGain:(float)gain;
- (void)setReverbWet:(float)wet;
- (void)renderInterleavedStereo:(float *)outBuffer numFrames:(int)numFrames;
- (void)getMeters:(float *)out32;
- (void)getSpectrum:(float *)outBands count:(int)count;
- (void)getWaveform:(float *)outSamples count:(int)count;
- (int)activeVoiceCount;

@end

NS_ASSUME_NONNULL_END
