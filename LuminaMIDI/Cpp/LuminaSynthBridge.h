#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LuminaSynthBridge : NSObject

+ (instancetype)shared;

- (void)configureSampleRate:(float)sampleRate;
- (int)loadSoundFontAtPath:(NSString *)filePath;
- (NSString *)lastError;
- (void)unloadSoundFont:(int)sfId;
- (void)setDefaultSoundFont:(int)sfId;
- (NSString *)soundFontNameForId:(int)sfId;
- (void)resetChannels;
- (void)configureChannel:(int)ch isPercussion:(BOOL)isPercussion bank:(int)bank program:(int)program sfId:(int)sfId;
- (void)allNotesOffImmediate:(BOOL)immediate;
- (void)triggerNoteOnCh:(int)ch key:(int)key velocity:(int)vel;
- (void)triggerNoteOffCh:(int)ch key:(int)key;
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
- (int)activeVoiceCount;

@end

NS_ASSUME_NONNULL_END
