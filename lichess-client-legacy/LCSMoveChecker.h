//
//  LCSMoveChecker.h
//  lichess-client-legacy
//
//  Objective-C wrapper around LCSChessCore.h (verified by tests/run.sh).
//  Rows/cols: row 0 = rank 8, col 0 = file a (white's point of view).
//  This is only a rules/legality helper for the UI; it never picks moves.
//

#import <Foundation/Foundation.h>

@interface LCSMoveChecker : NSObject

- (void)resetBoard;
- (BOOL)loadFEN:(NSString *)fen;

// Resets to the start position and plays a space separated UCI list
// ("e2e4 e7e5 ..."), as sent by the lichess game stream.
// Returns NO (board left at the last good position) if a move is illegal.
- (BOOL)loadMovesFromStart:(NSString *)uciMoves;

- (char)pieceAtRow:(NSInteger)row col:(NSInteger)col;   // 'P'..'K' white, 'p'..'k' black, '.' empty
- (BOOL)isWhiteToMove;

// Legal destinations as NSNumber square indexes (row * 8 + col).
- (NSArray *)legalDestinationsFromRow:(NSInteger)row col:(NSInteger)col;
- (BOOL)isLegalMoveFromRow:(NSInteger)fromRow col:(NSInteger)fromCol
                     toRow:(NSInteger)toRow col:(NSInteger)toCol;
- (BOOL)isPromotionFromRow:(NSInteger)fromRow col:(NSInteger)fromCol
                     toRow:(NSInteger)toRow col:(NSInteger)toCol;

// Plays the move if legal. promotion: 'q','r','b','n' or 0. Returns the UCI string
// (e.g. "e7e8q") or nil if the move is illegal.
- (NSString *)moveFromRow:(NSInteger)fromRow col:(NSInteger)fromCol
                    toRow:(NSInteger)toRow col:(NSInteger)toCol
                promotion:(char)promotion;
- (BOOL)applyUCI:(NSString *)uci;

// Last move played (-1 if none).
- (NSInteger)lastMoveFromSquare;
- (NSInteger)lastMoveToSquare;

- (BOOL)isKingInCheck:(BOOL)white;
- (NSInteger)kingSquareForWhite:(BOOL)white;   // -1 if none
- (BOOL)isCheckmate;    // side to move is mated
- (BOOL)isStalemate;    // side to move is stalemated

// SAN helpers (current position). sanForUCI returns nil if the move is illegal;
// uciForSAN returns nil if the text does not name exactly one legal move.
- (NSString *)sanForUCI:(NSString *)uci;
- (NSString *)uciForSAN:(NSString *)san;
- (NSString *)fen;

@end
