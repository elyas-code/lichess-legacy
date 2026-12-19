//
//  LCSChessBoardView.m
//  lichess-client-legacy
//
//  Created by Elyas Rahimi on 7/5/26.
//  Copyright (c) 2026 Elyas Rahimi. All rights reserved.
//

#import "LCSChessBoardView.h"
#import "LCSMoveChecker.h"

@interface LCSChessBoardView () <UIActionSheetDelegate> {
    LCSMoveChecker *_moveChecker;

    // Selected square in board coordinates (row 0 = rank 8), -1 = none.
    NSInteger _selectedRow;
    NSInteger _selectedCol;
    NSArray *_legalTargets;      // NSNumbers, row * 8 + col

    // Move waiting for a promotion choice.
    NSInteger _pendingFromRow, _pendingFromCol, _pendingToRow, _pendingToCol;

    // Stored premove as square indexes (row * 8 + col), -1 = none.
    NSInteger _premoveFrom, _premoveTo;
}
@end

@implementation LCSChessBoardView

@synthesize delegate = _delegate;
@synthesize flipped = _flipped;
@synthesize playerIsWhite = _playerIsWhite;
@synthesize interactive = _interactive;
@synthesize premovesEnabled = _premovesEnabled;

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _moveChecker = [[LCSMoveChecker alloc] init];
        _playerIsWhite = YES;
        _interactive = YES;
        _premoveFrom = -1;
        _premoveTo = -1;
        self.backgroundColor = [UIColor clearColor];
        self.multipleTouchEnabled = NO;
        [self clearSelection];
    }
    return self;
}

#pragma mark - State

- (void)clearSelection {
    _selectedRow = -1;
    _selectedCol = -1;
    _legalTargets = nil;
}

- (BOOL)setMoves:(NSString *)uciMoves {
    BOOL ok = [_moveChecker loadMovesFromStart:uciMoves];
    [self clearSelection];
    [self setNeedsDisplay];
    return ok;
}

- (void)setFEN:(NSString *)fen {
    [_moveChecker loadFEN:fen];
    [self clearSelection];
    [self setNeedsDisplay];
}

- (void)resetBoard {
    [_moveChecker resetBoard];
    [self clearSelection];
    [self setNeedsDisplay];
}

#pragma mark - Premoves

- (BOOL)hasPremove { return _premoveFrom >= 0; }

- (void)clearPremove {
    if (_premoveFrom < 0) return;
    _premoveFrom = -1;
    _premoveTo = -1;
    [self setNeedsDisplay];
}

- (void)setPremovesEnabled:(BOOL)enabled {
    _premovesEnabled = enabled;
    if (!enabled) [self clearPremove];
}

// Squares a piece could reach if the position were different: blockers are ignored
// and only own pieces on the destination are excluded (same idea as lichess).
- (NSArray *)premoveTargetsFromRow:(NSInteger)row col:(NSInteger)col {
    char p = [_moveChecker pieceAtRow:row col:col];
    if (p == '.') return @[];
    BOOL white = (p >= 'A' && p <= 'Z');
    char t = white ? p : (char)(p - ('a' - 'A'));
    NSMutableArray *out = [NSMutableArray array];

    #define LCS_ADD(r, c) do { \
        NSInteger _r = (r), _c = (c); \
        if (_r >= 0 && _r < 8 && _c >= 0 && _c < 8) { \
            char _q = [_moveChecker pieceAtRow:_r col:_c]; \
            BOOL _own = (_q != '.') && ((_q >= 'A' && _q <= 'Z') == white); \
            if (!_own) [out addObject:[NSNumber numberWithInteger:_r * 8 + _c]]; \
        } } while (0)

    if (t == 'P') {
        NSInteger dir = white ? -1 : 1;
        NSInteger startRow = white ? 6 : 1;
        LCS_ADD(row + dir, col);
        if (row == startRow) LCS_ADD(row + 2 * dir, col);
        LCS_ADD(row + dir, col - 1);
        LCS_ADD(row + dir, col + 1);
    } else if (t == 'N') {
        static const int dr[8] = { -2, -2, -1, -1, 1, 1, 2, 2 };
        static const int dc[8] = { -1, 1, -2, 2, -2, 2, -1, 1 };
        for (int i = 0; i < 8; i++) LCS_ADD(row + dr[i], col + dc[i]);
    } else if (t == 'K') {
        for (int dr = -1; dr <= 1; dr++)
            for (int dc = -1; dc <= 1; dc++)
                if (dr || dc) LCS_ADD(row + dr, col + dc);
        if (col == 4 && row == (white ? 7 : 0)) {
            LCS_ADD(row, 2);
            LCS_ADD(row, 6);
        }
    } else {
        BOOL diag = (t == 'B' || t == 'Q'), straight = (t == 'R' || t == 'Q');
        for (int dr = -1; dr <= 1; dr++) {
            for (int dc = -1; dc <= 1; dc++) {
                if (!dr && !dc) continue;
                BOOL isDiag = (dr && dc);
                if ((isDiag && !diag) || (!isDiag && !straight)) continue;
                for (NSInteger r = row + dr, c = col + dc; r >= 0 && r < 8 && c >= 0 && c < 8; r += dr, c += dc) {
                    LCS_ADD(r, c);
                }
            }
        }
    }
    #undef LCS_ADD
    return out;
}

- (void)handlePremoveTapRow:(NSInteger)row col:(NSInteger)col {
    NSNumber *sq = [NSNumber numberWithInteger:row * 8 + col];
    if (_selectedRow >= 0 && [_legalTargets containsObject:sq]) {
        _premoveFrom = _selectedRow * 8 + _selectedCol;
        _premoveTo = row * 8 + col;
        [self clearSelection];
    } else if (row == _selectedRow && col == _selectedCol) {
        [self clearSelection];
    } else if ([self isMyPieceAtRow:row col:col]) {
        _selectedRow = row;
        _selectedCol = col;
        _legalTargets = [self premoveTargetsFromRow:row col:col];
    } else {
        [self clearSelection];
        _premoveFrom = -1;
        _premoveTo = -1;
    }
    [self setNeedsDisplay];
}

- (BOOL)playPremove {
    if (_premoveFrom < 0 || ![self isMyTurn]) return NO;
    NSInteger fr = _premoveFrom / 8, fc = _premoveFrom % 8;
    NSInteger tr = _premoveTo / 8, tc = _premoveTo % 8;
    _premoveFrom = -1;
    _premoveTo = -1;
    [self setNeedsDisplay];
    if (![_moveChecker isLegalMoveFromRow:fr col:fc toRow:tr col:tc]) return NO;
    char promo = [_moveChecker isPromotionFromRow:fr col:fc toRow:tr col:tc] ? 'q' : 0;
    [self commitMoveFromRow:fr col:fc toRow:tr col:tc promotion:promo];
    return YES;
}

- (void)setFlipped:(BOOL)flipped {
    _flipped = flipped;
    [self setNeedsDisplay];
}

- (NSString *)fen { return [_moveChecker fen]; }
- (BOOL)isWhiteToMove { return [_moveChecker isWhiteToMove]; }
- (BOOL)isCheckmate { return [_moveChecker isCheckmate]; }
- (BOOL)isStalemate { return [_moveChecker isStalemate]; }

- (BOOL)isMyTurn {
    return [_moveChecker isWhiteToMove] == _playerIsWhite;
}

- (BOOL)isMyPieceAtRow:(NSInteger)row col:(NSInteger)col {
    char p = [_moveChecker pieceAtRow:row col:col];
    if (p == '.') return NO;
    BOOL white = (p >= 'A' && p <= 'Z');
    return white == _playerIsWhite;
}

#pragma mark - Geometry

- (CGFloat)squareSize {
    return MIN(self.bounds.size.width, self.bounds.size.height) / 8.0f;
}

// View position (0,0 = top-left) <-> board square.
- (NSInteger)boardRowForViewRow:(NSInteger)r { return _flipped ? 7 - r : r; }
- (NSInteger)boardColForViewCol:(NSInteger)c { return _flipped ? 7 - c : c; }

#pragma mark - Drawing

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat size = [self squareSize];

    UIColor *light = [UIColor colorWithRed:0.94f green:0.85f blue:0.71f alpha:1.0f];
    UIColor *dark  = [UIColor colorWithRed:0.71f green:0.53f blue:0.39f alpha:1.0f];

    NSInteger lastFrom = [_moveChecker lastMoveFromSquare];
    NSInteger lastTo = [_moveChecker lastMoveToSquare];
    BOOL whiteToMove = [_moveChecker isWhiteToMove];
    NSInteger checkedKing = [_moveChecker isKingInCheck:whiteToMove]
        ? [_moveChecker kingSquareForWhite:whiteToMove] : -1;

    for (NSInteger vr = 0; vr < 8; vr++) {
        for (NSInteger vc = 0; vc < 8; vc++) {
            NSInteger row = [self boardRowForViewRow:vr];
            NSInteger col = [self boardColForViewCol:vc];
            NSInteger sq = row * 8 + col;
            CGRect square = CGRectMake(vc * size, vr * size, size, size);

            BOOL isDark = ((row + col) % 2) == 1;
            CGContextSetFillColorWithColor(ctx, (isDark ? dark : light).CGColor);
            CGContextFillRect(ctx, square);

            if (sq == lastFrom || sq == lastTo) {
                CGContextSetFillColorWithColor(ctx,
                    [UIColor colorWithRed:1.0f green:0.9f blue:0.2f alpha:0.45f].CGColor);
                CGContextFillRect(ctx, square);
            }
            if (_premoveFrom >= 0 && (sq == _premoveFrom || sq == _premoveTo)) {
                CGContextSetFillColorWithColor(ctx,
                    [UIColor colorWithRed:0.1f green:0.3f blue:0.9f alpha:0.5f].CGColor);
                CGContextFillRect(ctx, square);
            }
            if (sq == checkedKing) {
                CGContextSetFillColorWithColor(ctx,
                    [UIColor colorWithRed:0.9f green:0.1f blue:0.1f alpha:0.65f].CGColor);
                CGContextFillRect(ctx, square);
            }
            if (row == _selectedRow && col == _selectedCol) {
                CGContextSetFillColorWithColor(ctx,
                    [UIColor colorWithRed:0.2f green:0.8f blue:0.2f alpha:0.5f].CGColor);
                CGContextFillRect(ctx, square);
            }

            // Coordinates on the edge squares.
            UIColor *labelColor = isDark ? light : dark;
            [labelColor set];
            UIFont *small = [UIFont boldSystemFontOfSize:MAX(8.0f, size * 0.2f)];
            if (vc == 0) {
                NSString *rank = [NSString stringWithFormat:@"%d", (int)(8 - row)];
                [rank drawAtPoint:CGPointMake(square.origin.x + 2, square.origin.y + 1) withFont:small];
            }
            if (vr == 7) {
                NSString *file = [NSString stringWithFormat:@"%c", (char)('a' + col)];
                CGSize fs = [file sizeWithFont:small];
                [file drawAtPoint:CGPointMake(CGRectGetMaxX(square) - fs.width - 2,
                                              CGRectGetMaxY(square) - fs.height - 1) withFont:small];
            }

            char piece = [_moveChecker pieceAtRow:row col:col];
            if (piece != '.') {
                BOOL white = (piece >= 'A' && piece <= 'Z');
                char upper = white ? piece : (char)(piece - ('a' - 'A'));
                NSString *imageName = [NSString stringWithFormat:@"%@%c", white ? @"w" : @"b", upper];
                UIImage *image = [UIImage imageNamed:imageName];
                CGFloat padding = size * 0.06f;
                CGRect pieceRect = CGRectMake(square.origin.x + padding, square.origin.y + padding,
                                              size - padding * 2, size - padding * 2);
                if (image) {
                    [image drawInRect:pieceRect];
                }
            }

            // Legal move hints.
            if ([_legalTargets containsObject:[NSNumber numberWithInteger:sq]]) {
                CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:0.0f alpha:0.28f].CGColor);
                CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:0.0f alpha:0.28f].CGColor);
                if (piece == '.') {
                    CGFloat d = size * 0.3f;
                    CGContextFillEllipseInRect(ctx, CGRectMake(CGRectGetMidX(square) - d / 2,
                                                               CGRectGetMidY(square) - d / 2, d, d));
                } else {
                    CGContextSetLineWidth(ctx, size * 0.08f);
                    CGContextStrokeEllipseInRect(ctx, CGRectInset(square, size * 0.08f, size * 0.08f));
                }
            }
        }
    }
}

#pragma mark - Touch

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    if (!_interactive) return;

    UITouch *touch = [touches anyObject];
    CGPoint point = [touch locationInView:self];
    CGFloat size = [self squareSize];

    NSInteger vc = (NSInteger)floor(point.x / size);
    NSInteger vr = (NSInteger)floor(point.y / size);
    if (vr < 0 || vr > 7 || vc < 0 || vc > 7) return;

    NSInteger row = [self boardRowForViewRow:vr];
    NSInteger col = [self boardColForViewCol:vc];

    if (![self isMyTurn]) {
        if (_premovesEnabled) [self handlePremoveTapRow:row col:col];
        return;
    }
    [self clearPremove];

    // Second tap on a highlighted target: try to move.
    if (_selectedRow >= 0 &&
        [_legalTargets containsObject:[NSNumber numberWithInteger:row * 8 + col]]) {

        if ([_moveChecker isPromotionFromRow:_selectedRow col:_selectedCol toRow:row col:col]) {
            _pendingFromRow = _selectedRow; _pendingFromCol = _selectedCol;
            _pendingToRow = row;            _pendingToCol = col;
            [self askPromotion];
            return;
        }
        [self commitMoveFromRow:_selectedRow col:_selectedCol toRow:row col:col promotion:0];
        return;
    }

    // Tapping the selected piece again deselects it.
    if (row == _selectedRow && col == _selectedCol) {
        [self clearSelection];
        [self setNeedsDisplay];
        return;
    }

    // Select one of my pieces.
    if ([self isMyPieceAtRow:row col:col]) {
        _selectedRow = row;
        _selectedCol = col;
        _legalTargets = [_moveChecker legalDestinationsFromRow:row col:col];
    } else {
        [self clearSelection];
    }
    [self setNeedsDisplay];
}

- (void)commitMoveFromRow:(NSInteger)fr col:(NSInteger)fc
                    toRow:(NSInteger)tr col:(NSInteger)tc
                promotion:(char)promotion {
    NSString *uci = [_moveChecker moveFromRow:fr col:fc toRow:tr col:tc promotion:promotion];
    [self clearSelection];
    [self setNeedsDisplay];
    if (uci && [_delegate respondsToSelector:@selector(boardView:didMakeMove:)]) {
        [_delegate boardView:self didMakeMove:uci];
    }
}

#pragma mark - Promotion

- (void)askPromotion {
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"Promote to"
                                                       delegate:self
                                              cancelButtonTitle:@"Cancel"
                                         destructiveButtonTitle:nil
                                              otherButtonTitles:@"Queen", @"Rook", @"Bishop", @"Knight", nil];
    [sheet showInView:self.window ? self.window : self];
}

- (void)actionSheet:(UIActionSheet *)sheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    static const char choices[4] = { 'q', 'r', 'b', 'n' };
    if (buttonIndex < 0 || buttonIndex >= 4) {     // Cancel
        [self clearSelection];
        [self setNeedsDisplay];
        return;
    }
    [self commitMoveFromRow:_pendingFromRow col:_pendingFromCol
                      toRow:_pendingToRow col:_pendingToCol
                  promotion:choices[buttonIndex]];
}

@end
