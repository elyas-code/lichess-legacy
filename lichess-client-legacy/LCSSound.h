//
//  LCSSound.h
//  lichess-client-legacy
//
//  Game sound effects (bundled mp3 files):
//    move.mp3     a move without a capture
//    capture.mp3  a capture (en passant included)
//    dong.mp3     game start / game end / puzzle solved
//    lowTime.mp3  the player's clock is running low
//    clock.mp3    one tick per second in the last seconds of the player's clock
//    error.mp3    a move or action was rejected, wrong puzzle move
//  Uses the Ambient audio session category: muted by the ring/silent switch,
//  mixes with other audio. Can be turned off in Settings.
//

#import <Foundation/Foundation.h>

extern NSString * const LCSSoundEnabledDefaultsKey;   // BOOL, default YES

@interface LCSSound : NSObject

+ (BOOL)isEnabled;
+ (void)setEnabled:(BOOL)enabled;

+ (void)playMove;
+ (void)playCapture;
+ (void)playDong;
+ (void)playLowTime;
+ (void)playClockTick;
+ (void)playError;

// Plays the move or capture sound for the change between two FEN positions:
// capture if pieces disappeared, move if the placement changed, nothing if it
// is the same position (for example the server confirming a move already shown).
// Either FEN may be nil, in which case nothing is played.
+ (void)playForChangeFromFEN:(NSString *)before toFEN:(NSString *)after;

@end
