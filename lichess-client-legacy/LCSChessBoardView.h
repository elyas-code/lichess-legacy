//
//  LCSChessBoardView.h
//  lichess-client-legacy
//
//  Created by Elyas Rahimi on 7/5/26.
//  Copyright (c) 2026 Elyas Rahimi. All rights reserved.
//

#import <UIKit/UIKit.h>

@class LCSChessBoardView;

@protocol LCSChessBoardViewDelegate <NSObject>
// The user played a legal move on the board (already applied locally).
// uci is e.g. "e2e4" or "e7e8q". Send it to the server.
- (void)boardView:(LCSChessBoardView *)boardView didMakeMove:(NSString *)uci;
@end

@interface LCSChessBoardView : UIView

@property (nonatomic, assign) id<LCSChessBoardViewDelegate> delegate;

// Draw from black's side (black at the bottom).
@property (nonatomic, assign) BOOL flipped;

// Which side the user controls. Taps only move pieces of this color,
// and only on their turn. Set `interactive` to NO to make the board read-only.
@property (nonatomic, assign) BOOL playerIsWhite;
@property (nonatomic, assign) BOOL interactive;

// Replace the position with start + the given space separated UCI moves
// (the "moves" field of the lichess game stream). Returns NO if a move was illegal.
- (BOOL)setMoves:(NSString *)uciMoves;
- (void)setFEN:(NSString *)fen;
- (void)resetBoard;

// Premoves: while it is the opponent's turn the user may pick one of their own
// pieces and a destination; the move is stored (shown in blue) and the owner calls
// -playPremove once it is the user's turn. Off by default.
@property (nonatomic, assign) BOOL premovesEnabled;
- (void)clearPremove;
// Plays the stored premove if it is the user's turn and the move is legal now
// (promotions become queens). Always clears the premove. Returns YES if a move was
// made; the delegate is told as for a normal move.
- (BOOL)playPremove;
- (BOOL)hasPremove;

- (NSString *)fen;
- (BOOL)isWhiteToMove;
- (BOOL)isCheckmate;
- (BOOL)isStalemate;

@end
