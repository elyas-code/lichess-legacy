//
//  LCSPuzzleViewController.m
//  lichess-client-legacy
//

#import "LCSPuzzleViewController.h"
#import "LCSChessBoardView.h"
#import "LCSMoveChecker.h"
#import "LCSPGN.h"
#import "LCSAPIClient.h"
#import "LCSSound.h"

@interface LCSPuzzleViewController () <LCSChessBoardViewDelegate> {
    BOOL _daily;
    BOOL _loading;

    UILabel *_infoLabel;
    UILabel *_statusLabel;
    LCSChessBoardView *_boardView;
    UIToolbar *_toolbar;

    NSMutableArray *_played;    // every UCI move on the board, from the standard start
    NSArray *_solution;
    NSUInteger _next;           // index of the next solution move the solver must find
    BOOL _solverIsWhite;
    BOOL _solved;
    BOOL _failed;
    BOOL _showedSolution;
    NSInteger _generation;      // invalidates delayed callbacks after a new puzzle loads
    NSString *_soundFen;        // position the last move sound was played for
}
@end

@implementation LCSPuzzleViewController

- (id)initWithDaily:(BOOL)daily {
    self = [super init];
    if (self) _daily = daily;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.95f alpha:1.0f];
    self.title = _daily ? @"Daily Puzzle" : @"Puzzle";

    _infoLabel = [[UILabel alloc] init];
    _infoLabel.backgroundColor = [UIColor clearColor];
    _infoLabel.font = [UIFont boldSystemFontOfSize:14];
    _infoLabel.textAlignment = NSTextAlignmentCenter;
    _infoLabel.adjustsFontSizeToFitWidth = YES;

    _statusLabel = [[UILabel alloc] init];
    _statusLabel.backgroundColor = [UIColor clearColor];
    _statusLabel.font = [UIFont systemFontOfSize:16];
    _statusLabel.textAlignment = NSTextAlignmentCenter;
    _statusLabel.adjustsFontSizeToFitWidth = YES;

    _boardView = [[LCSChessBoardView alloc] initWithFrame:CGRectMake(0, 0, 320, 320)];
    _boardView.delegate = self;
    _boardView.interactive = NO;

    _toolbar = [[UIToolbar alloc] init];
    UIBarButtonItem *flex = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
    _toolbar.items = [NSArray arrayWithObjects:
        [[UIBarButtonItem alloc] initWithTitle:@"Hint" style:UIBarButtonItemStyleBordered target:self action:@selector(hint)],
        flex,
        [[UIBarButtonItem alloc] initWithTitle:@"Solution" style:UIBarButtonItemStyleBordered target:self action:@selector(showSolution)],
        flex,
        [[UIBarButtonItem alloc] initWithTitle:@"Next Puzzle" style:UIBarButtonItemStyleBordered target:self action:@selector(loadNextTrainerPuzzle)],
        nil];

    [self.view addSubview:_infoLabel];
    [self.view addSubview:_boardView];
    [self.view addSubview:_statusLabel];
    [self.view addSubview:_toolbar];
    [self layoutPuzzle];

    _statusLabel.text = @"Loading puzzle...";
    [self loadPuzzleDaily:_daily];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutPuzzle];
}

- (void)layoutPuzzle {
    CGFloat w = self.view.bounds.size.width, h = self.view.bounds.size.height;
    CGFloat labelH = 26, tb = 44;
    CGFloat board = MIN(w, h - 2 * labelH - tb);
    CGFloat x = (w - board) / 2.0f;
    CGFloat total = board + 2 * labelH + tb;
    CGFloat y = MAX(0, (h - total) / 2.0f);
    _infoLabel.frame = CGRectMake(x + 6, y, board - 12, labelH);
    _boardView.frame = CGRectMake(x, y + labelH, board, board);
    _statusLabel.frame = CGRectMake(x + 6, y + labelH + board, board - 12, labelH);
    _toolbar.frame = CGRectMake(0, h - tb, w, tb);
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _generation++;
}

#pragma mark - Sounds

// Move/capture sound for whatever changed on the board since the last call.
- (void)soundForBoardChange {
    NSString *fen = [_boardView fen];
    [LCSSound playForChangeFromFEN:_soundFen toFEN:fen];
    _soundFen = fen;
}

#pragma mark - Loading

- (void)loadNextTrainerPuzzle {
    _daily = NO;
    self.title = @"Puzzle";
    [self loadPuzzleDaily:NO];
}

- (void)loadPuzzleDaily:(BOOL)daily {
    if (_loading) return;
    _loading = YES;
    _generation++;
    _boardView.interactive = NO;
    _statusLabel.text = @"Loading puzzle...";
    NSString *endpoint = daily ? @"/api/puzzle/daily" : @"/api/puzzle/next";
    [[LCSAPIClient shared] GET:endpoint parameters:nil completion:^(NSDictionary *json, NSError *error) {
        _loading = NO;
        if (error || ![json isKindOfClass:[NSDictionary class]] || ![json[@"puzzle"] isKindOfClass:[NSDictionary class]]) {
            NSString *msg = [json isKindOfClass:[NSDictionary class]] ? json[@"error"] : nil;
            _statusLabel.text = msg ? msg : @"Could not load puzzle - check connection";
            return;
        }
        [self startPuzzle:json];
    }];
}

- (void)startPuzzle:(NSDictionary *)json {
    NSDictionary *puzzle = json[@"puzzle"];
    NSDictionary *game = json[@"game"];
    NSArray *solution = puzzle[@"solution"];
    NSString *pgnText = [game[@"pgn"] isKindOfClass:[NSString class]] ? game[@"pgn"] : @"";

    NSString *parseError = nil;
    LCSPGN *pgn = [LCSPGN parse:pgnText error:&parseError];
    if (!pgn || ![solution isKindOfClass:[NSArray class]] || solution.count == 0) {
        _statusLabel.text = parseError ? parseError : @"Puzzle data was incomplete";
        return;
    }

    NSMutableArray *played = [NSMutableArray arrayWithArray:pgn.ucis];
    LCSMoveChecker *check = [[LCSMoveChecker alloc] init];
    [check loadMovesFromStart:[played componentsJoinedByString:@" "]];
    // The first solution move must be legal for the side to move. If not, the PGN
    // already contains one move too many, so step back one ply.
    if (![check sanForUCI:solution[0]] && played.count > 0) {
        [played removeLastObject];
        [check loadMovesFromStart:[played componentsJoinedByString:@" "]];
    }

    _played = played;
    _solution = solution;
    _next = 0;
    _solved = _failed = _showedSolution = NO;
    _solverIsWhite = [check isWhiteToMove];

    _boardView.flipped = !_solverIsWhite;
    _boardView.playerIsWhite = _solverIsWhite;
    [_boardView setMoves:[_played componentsJoinedByString:@" "]];
    _soundFen = [_boardView fen];
    _boardView.interactive = YES;

    NSArray *themes = puzzle[@"themes"];
    _infoLabel.text = [NSString stringWithFormat:@"#%@  rating %@%@",
                       puzzle[@"id"] ? puzzle[@"id"] : @"?",
                       puzzle[@"rating"] ? puzzle[@"rating"] : @"?",
                       [themes isKindOfClass:[NSArray class]] && themes.count ? [NSString stringWithFormat:@"  -  %@", [themes componentsJoinedByString:@", "]] : @""];
    _statusLabel.text = _solverIsWhite ? @"Your move - find the best move for White" : @"Your move - find the best move for Black";
}

#pragma mark - Solving

- (void)boardView:(LCSChessBoardView *)boardView didMakeMove:(NSString *)uci {
    if (_solved || _next >= _solution.count) return;

    NSString *expected = [_solution objectAtIndex:_next];
    BOOL correct = [uci isEqualToString:expected];

    if (!correct) {
        // Any mating move also solves the puzzle, as on the website.
        LCSMoveChecker *check = [[LCSMoveChecker alloc] init];
        [check loadMovesFromStart:[_played componentsJoinedByString:@" "]];
        if ([check applyUCI:uci] && [check isCheckmate]) correct = YES;
    }

    if (!correct) {
        _failed = YES;
        _statusLabel.text = @"That's not it. Try again.";
        [LCSSound playError];
        _boardView.interactive = NO;
        NSInteger gen = _generation;
        double delay = 0.8;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (gen != _generation) return;
            [_boardView setMoves:[_played componentsJoinedByString:@" "]];
            _soundFen = [_boardView fen];    // taking the wrong move back is silent
            _boardView.interactive = YES;
            _statusLabel.text = @"Your move";
        });
        return;
    }

    [self soundForBoardChange];      // only correct moves get the move sound
    [_played addObject:uci];
    _next++;
    if (_next >= _solution.count || [self positionIsMate]) {
        [self puzzleSolved];
        return;
    }

    _statusLabel.text = @"Good move!";
    _boardView.interactive = NO;
    [self playOpponentReply];
}

- (BOOL)positionIsMate {
    LCSMoveChecker *check = [[LCSMoveChecker alloc] init];
    [check loadMovesFromStart:[_played componentsJoinedByString:@" "]];
    return [check isCheckmate];
}

- (void)playOpponentReply {
    NSInteger gen = _generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (gen != _generation || _next >= _solution.count) return;
        [_played addObject:[_solution objectAtIndex:_next]];
        _next++;
        [_boardView setMoves:[_played componentsJoinedByString:@" "]];
        [self soundForBoardChange];
        if (_next >= _solution.count) {
            [self puzzleSolved];
        } else {
            _boardView.interactive = YES;
            _statusLabel.text = @"Your move";
        }
    });
}

- (void)puzzleSolved {
    _solved = YES;
    _boardView.interactive = NO;
    [_boardView setMoves:[_played componentsJoinedByString:@" "]];
    _soundFen = [_boardView fen];
    if (_showedSolution) _statusLabel.text = @"Solution shown";
    else _statusLabel.text = _failed ? @"Solved (with mistakes)" : @"Puzzle solved!";
    if (!_showedSolution) [LCSSound playDong];
}

#pragma mark - Hint / solution

- (void)hint {
    if (_solved || _next >= _solution.count) return;
    NSString *uci = [_solution objectAtIndex:_next];
    LCSMoveChecker *check = [[LCSMoveChecker alloc] init];
    [check loadMovesFromStart:[_played componentsJoinedByString:@" "]];
    NSInteger col = [uci characterAtIndex:0] - 'a';
    NSInteger row = 8 - ([uci characterAtIndex:1] - '0');
    char piece = [check pieceAtRow:row col:col];
    NSString *name = @"piece";
    switch (piece >= 'a' ? piece - 32 : piece) {
        case 'P': name = @"pawn"; break;
        case 'N': name = @"knight"; break;
        case 'B': name = @"bishop"; break;
        case 'R': name = @"rook"; break;
        case 'Q': name = @"queen"; break;
        case 'K': name = @"king"; break;
    }
    _failed = YES;
    _statusLabel.text = [NSString stringWithFormat:@"Hint: move the %@", name];
}

- (void)showSolution {
    if (_solved || _next >= _solution.count || !_boardView.interactive) return;
    _showedSolution = YES;
    _failed = YES;
    _boardView.interactive = NO;
    [self playSolutionStep];
}

- (void)playSolutionStep {
    NSInteger gen = _generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.7 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (gen != _generation || _next >= _solution.count) return;
        [_played addObject:[_solution objectAtIndex:_next]];
        _next++;
        [_boardView setMoves:[_played componentsJoinedByString:@" "]];
        [self soundForBoardChange];
        if (_next >= _solution.count) [self puzzleSolved];
        else [self playSolutionStep];
    });
}

@end
