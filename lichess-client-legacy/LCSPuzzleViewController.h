//
//  LCSPuzzleViewController.h
//  lichess-client-legacy
//
//  Lichess puzzles: GET /api/puzzle/daily and GET /api/puzzle/next.
//  The solution is checked against the move list the server sends (no engine).
//

#import <UIKit/UIKit.h>

@interface LCSPuzzleViewController : UIViewController

// daily = YES loads the daily puzzle first, otherwise a random trainer puzzle.
- (id)initWithDaily:(BOOL)daily;

@end
