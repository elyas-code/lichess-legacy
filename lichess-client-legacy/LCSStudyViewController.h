//
//  LCSStudyViewController.h
//  lichess-client-legacy
//
//  Review screen for a finished game (pasted PGN, imported by id, or recent games):
//  step through the moves and see evaluations from the bundled local Stockfish.
//  Only for finished/custom games - never opened from a live game.
//

#import <UIKit/UIKit.h>
#import "LCSPGN.h"

@interface LCSStudyViewController : UIViewController

- (id)initWithGame:(LCSPGN *)game;

@end
