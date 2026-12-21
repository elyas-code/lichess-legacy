//
//  LCSSound.m
//  lichess-client-legacy
//

#import "LCSSound.h"
#import <AVFoundation/AVFoundation.h>

NSString * const LCSSoundEnabledDefaultsKey = @"lcs_sound_enabled";

static NSMutableDictionary *LCSSoundPlayers;   // file name -> AVAudioPlayer

@implementation LCSSound

+ (void)initialize {
    if (self != [LCSSound class]) return;
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{LCSSoundEnabledDefaultsKey: @YES}];
    // Respect the silent switch and don't interrupt the user's music.
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryAmbient error:nil];
    LCSSoundPlayers = [NSMutableDictionary dictionary];
    // Load the sounds up front so the first move doesn't lag.
    for (NSString *name in @[@"move", @"capture", @"dong", @"lowTime", @"clock", @"error"]) {
        [self playerNamed:name];
    }
}

+ (BOOL)isEnabled {
    return [[NSUserDefaults standardUserDefaults] boolForKey:LCSSoundEnabledDefaultsKey];
}

+ (void)setEnabled:(BOOL)enabled {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:LCSSoundEnabledDefaultsKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

+ (AVAudioPlayer *)playerNamed:(NSString *)name {
    AVAudioPlayer *player = [LCSSoundPlayers objectForKey:name];
    if (player) return player;
    NSString *path = [[NSBundle mainBundle] pathForResource:name ofType:@"mp3"];
    if (!path) {
        NSLog(@"[Sound] missing %@.mp3", name);
        return nil;
    }
    NSError *error = nil;
    player = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path] error:&error];
    if (!player) {
        NSLog(@"[Sound] could not load %@.mp3: %@", name, error);
        return nil;
    }
    [player prepareToPlay];
    [LCSSoundPlayers setObject:player forKey:name];
    return player;
}

+ (void)play:(NSString *)name {
    if (![self isEnabled]) return;
    AVAudioPlayer *player = [self playerNamed:name];
    if (!player) return;
    // Restart from the beginning if the same sound is still playing.
    [player stop];
    player.currentTime = 0;
    [player play];
}

+ (void)playMove      { [self play:@"move"]; }
+ (void)playCapture   { [self play:@"capture"]; }
+ (void)playDong      { [self play:@"dong"]; }
+ (void)playLowTime   { [self play:@"lowTime"]; }
+ (void)playClockTick { [self play:@"clock"]; }
+ (void)playError     { [self play:@"error"]; }

// The piece placement field of a FEN (everything before the first space).
+ (NSString *)placementOfFEN:(NSString *)fen {
    NSRange space = [fen rangeOfString:@" "];
    return space.location == NSNotFound ? fen : [fen substringToIndex:space.location];
}

+ (NSUInteger)pieceCountInPlacement:(NSString *)placement {
    NSUInteger count = 0;
    for (NSUInteger i = 0; i < placement.length; i++) {
        unichar c = [placement characterAtIndex:i];
        if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')) count++;
    }
    return count;
}

+ (void)playForChangeFromFEN:(NSString *)before toFEN:(NSString *)after {
    if (!before.length || !after.length) return;
    NSString *a = [self placementOfFEN:before];
    NSString *b = [self placementOfFEN:after];
    if ([a isEqualToString:b]) return;
    if ([self pieceCountInPlacement:b] < [self pieceCountInPlacement:a]) {
        [self playCapture];
    } else {
        [self playMove];
    }
}

@end
