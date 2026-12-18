//
//  LCSMoveChecker.m
//  lichess-client-legacy
//

#import "LCSMoveChecker.h"
#import "LCSChessCore.h"

@interface LCSMoveChecker () {
    LCSPos _pos;
    NSInteger _lastFrom;
    NSInteger _lastTo;
}
@end

@implementation LCSMoveChecker

- (id)init {
    self = [super init];
    if (self) {
        [self resetBoard];
    }
    return self;
}

- (void)resetBoard {
    lcs_set_start(&_pos);
    _lastFrom = -1;
    _lastTo = -1;
}

- (BOOL)loadFEN:(NSString *)fen {
    LCSPos p;
    if (!fen || !lcs_set_fen(&p, [fen UTF8String])) {
        return NO;
    }
    _pos = p;
    _lastFrom = -1;
    _lastTo = -1;
    return YES;
}

- (BOOL)loadMovesFromStart:(NSString *)uciMoves {
    [self resetBoard];
    if (uciMoves.length == 0) {
        return YES;
    }
    NSArray *moves = [uciMoves componentsSeparatedByString:@" "];
    for (NSString *m in moves) {
        if (m.length == 0) continue;
        if (![self applyUCI:m]) {
            NSLog(@"[Board] illegal move in game state: %@", m);
            return NO;
        }
    }
    return YES;
}

- (char)pieceAtRow:(NSInteger)row col:(NSInteger)col {
    if (row < 0 || row > 7 || col < 0 || col > 7) return '.';
    return _pos.b[row * 8 + col];
}

- (BOOL)isWhiteToMove {
    return _pos.white ? YES : NO;
}

- (NSArray *)legalDestinationsFromRow:(NSInteger)row col:(NSInteger)col {
    NSMutableArray *result = [NSMutableArray array];
    if (row < 0 || row > 7 || col < 0 || col > 7) return result;
    int from = (int)(row * 8 + col);
    LCSMove moves[256];
    int n = lcs_legal_moves(&_pos, moves);
    for (int i = 0; i < n; i++) {
        if (moves[i].from == from) {
            NSNumber *to = [NSNumber numberWithInt:moves[i].to];
            if (![result containsObject:to]) [result addObject:to];   // promotions repeat the square
        }
    }
    return result;
}

- (BOOL)isLegalMoveFromRow:(NSInteger)fromRow col:(NSInteger)fromCol
                     toRow:(NSInteger)toRow col:(NSInteger)toCol {
    if (fromRow < 0 || fromRow > 7 || fromCol < 0 || fromCol > 7 ||
        toRow < 0 || toRow > 7 || toCol < 0 || toCol > 7) return NO;
    LCSMove m;
    return lcs_find_move(&_pos, (int)(fromRow * 8 + fromCol), (int)(toRow * 8 + toCol), 'q', &m) ? YES : NO;
}

- (BOOL)isPromotionFromRow:(NSInteger)fromRow col:(NSInteger)fromCol
                     toRow:(NSInteger)toRow col:(NSInteger)toCol {
    if (![self isLegalMoveFromRow:fromRow col:fromCol toRow:toRow col:toCol]) return NO;
    char pc = [self pieceAtRow:fromRow col:fromCol];
    return ((pc == 'P' && toRow == 0) || (pc == 'p' && toRow == 7));
}

- (NSString *)moveFromRow:(NSInteger)fromRow col:(NSInteger)fromCol
                    toRow:(NSInteger)toRow col:(NSInteger)toCol
                promotion:(char)promotion {
    if (fromRow < 0 || fromRow > 7 || fromCol < 0 || fromCol > 7 ||
        toRow < 0 || toRow > 7 || toCol < 0 || toCol > 7) return nil;
    LCSMove m;
    if (!lcs_find_move(&_pos, (int)(fromRow * 8 + fromCol), (int)(toRow * 8 + toCol), promotion, &m)) {
        return nil;
    }
    char buf[8];
    lcs_move_to_uci(m, buf);
    lcs_make(&_pos, m);
    _lastFrom = m.from;
    _lastTo = m.to;
    return [NSString stringWithUTF8String:buf];
}

- (BOOL)applyUCI:(NSString *)uci {
    LCSMove m;
    if (!lcs_parse_uci(&_pos, [uci UTF8String], &m)) return NO;
    lcs_make(&_pos, m);
    _lastFrom = m.from;
    _lastTo = m.to;
    return YES;
}

- (NSInteger)lastMoveFromSquare { return _lastFrom; }
- (NSInteger)lastMoveToSquare { return _lastTo; }

- (BOOL)isKingInCheck:(BOOL)white {
    return lcs_in_check(&_pos, white ? 1 : 0) ? YES : NO;
}

- (NSInteger)kingSquareForWhite:(BOOL)white {
    return lcs_find_king(&_pos, white ? 1 : 0);
}

- (BOOL)isCheckmate {
    return lcs_in_check(&_pos, _pos.white) && !lcs_has_legal_move(&_pos);
}

- (BOOL)isStalemate {
    return !lcs_in_check(&_pos, _pos.white) && !lcs_has_legal_move(&_pos);
}

- (NSString *)sanForUCI:(NSString *)uci {
    LCSMove m;
    if (!lcs_parse_uci(&_pos, [uci UTF8String], &m)) return nil;
    char buf[16];
    lcs_san(&_pos, m, buf);
    return [NSString stringWithUTF8String:buf];
}

- (NSString *)uciForSAN:(NSString *)san {
    LCSMove m;
    if (!lcs_parse_san(&_pos, [san UTF8String], &m)) return nil;
    char buf[8];
    lcs_move_to_uci(m, buf);
    return [NSString stringWithUTF8String:buf];
}

- (NSString *)fen {
    char buf[100];
    lcs_fen(&_pos, buf);
    return [NSString stringWithUTF8String:buf];
}

@end
