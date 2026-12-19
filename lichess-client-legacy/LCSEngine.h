//
//  LCSEngine.h
//  lichess-client-legacy
//
//  Local Stockfish 8 (GPLv3, bundled in stockfish/) running on a background
//  thread, driven through its UCI interface in memory (no pipes, no processes).
//  Only for analysis screens (Study); never use it in a live game.
//

#import <Foundation/Foundation.h>

@interface LCSEngine : NSObject

+ (LCSEngine *)shared;

// Analyses `fen` for about `ms` milliseconds. Requests are queued and run one at a time.
// The completion runs on the main queue with:
//   @"cp"    NSNumber, centipawns from White's point of view (mate scores mapped to +-10000)
//   @"mate"  NSNumber, 0 or moves to mate (positive = White mates)
//   @"depth" NSNumber
//   @"pv"    NSArray of UCI move strings
// or nil if the position has no legal moves or the request was cancelled.
- (void)analyzeFEN:(NSString *)fen
        moveTimeMS:(NSInteger)ms
        completion:(void (^)(NSDictionary *info))completion;

// Asks the engine for a move to play in an offline game against the user.
// skill is Stockfish's "Skill Level" (0 = weakest, 20 = full strength).
// The completion runs on the main queue with the move in UCI notation
// (e.g. "e2e4", "e7e8q"), or nil if there is no legal move or it was cancelled.
// Only for games against the computer on this device, never in a live game.
- (void)bestMoveForFEN:(NSString *)fen
            moveTimeMS:(NSInteger)ms
            skillLevel:(NSInteger)skill
            completion:(void (^)(NSString *uci))completion;

// Drops queued requests and stops the running one (its completion is not called).
- (void)cancelAll;

@end
