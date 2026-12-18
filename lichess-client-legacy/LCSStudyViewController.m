//
//  LCSStudyViewController.m
//  lichess-client-legacy
//

#import "LCSStudyViewController.h"
#import "LCSChessBoardView.h"
#import "LCSMoveChecker.h"
#import "LCSEngine.h"

// Evaluation of one position, from White's point of view.
@interface LCSEvalEntry : NSObject
@property (nonatomic, assign) NSInteger cp;          // centipawns (mate scores mapped to +-10000)
@property (nonatomic, assign) NSInteger mate;        // 0 = none, else moves to mate (sign = side)
@property (nonatomic, assign) NSInteger depth;
@property (nonatomic, copy) NSString *bestSAN;
@property (nonatomic, copy) NSString *lineSAN;       // first moves of the best line
@end
@implementation LCSEvalEntry
@synthesize cp, mate, depth, bestSAN, lineSAN;
@end

@interface LCSStudyViewController () {
    LCSPGN *_game;
    NSInteger _ply;                          // 0 = start, n = after n moves
    NSMutableDictionary *_evals;             // @(ply) -> LCSEvalEntry, or [NSNull null] if unavailable
    NSMutableArray *_fens;                   // position FEN before ply i (index i), plus final
    BOOL _analyzing;
    NSInteger _analysisGeneration;

    UILabel *_titleLabel;
    LCSChessBoardView *_boardView;
    UILabel *_evalLabel;
    UIScrollView *_movesScroll;
    UILabel *_movesLabel;
    UIToolbar *_toolbar;
    UIBarButtonItem *_analyzeItem;
}
@end

@implementation LCSStudyViewController

- (id)initWithGame:(LCSPGN *)game {
    self = [super init];
    if (self) {
        _game = game;
        _evals = [NSMutableDictionary dictionary];
        // FEN of every position, used for engine requests.
        _fens = [NSMutableArray array];
        LCSMoveChecker *c = [[LCSMoveChecker alloc] init];
        [_fens addObject:[c fen]];
        for (NSString *uci in game.ucis) {
            [c applyUCI:uci];
            [_fens addObject:[c fen]];
        }
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.95f alpha:1.0f];
    self.title = @"Study";

    NSDictionary *h = _game.headers;
    NSString *white = [h objectForKey:@"White"] ? [h objectForKey:@"White"] : @"White";
    NSString *black = [h objectForKey:@"Black"] ? [h objectForKey:@"Black"] : @"Black";
    NSString *result = [h objectForKey:@"Result"] ? [h objectForKey:@"Result"] : @"";

    _titleLabel = [[UILabel alloc] init];
    _titleLabel.backgroundColor = [UIColor clearColor];
    _titleLabel.font = [UIFont boldSystemFontOfSize:14];
    _titleLabel.textAlignment = NSTextAlignmentCenter;
    _titleLabel.adjustsFontSizeToFitWidth = YES;
    _titleLabel.text = [NSString stringWithFormat:@"%@ vs %@  %@", white, black, result];

    _boardView = [[LCSChessBoardView alloc] initWithFrame:CGRectMake(0, 0, 320, 320)];
    _boardView.interactive = NO;

    _evalLabel = [[UILabel alloc] init];
    _evalLabel.backgroundColor = [UIColor clearColor];
    _evalLabel.font = [UIFont systemFontOfSize:14];
    _evalLabel.textAlignment = NSTextAlignmentCenter;
    _evalLabel.numberOfLines = 2;
    _evalLabel.font = [UIFont systemFontOfSize:12];

    _movesScroll = [[UIScrollView alloc] init];
    _movesScroll.backgroundColor = [UIColor whiteColor];
    _movesLabel = [[UILabel alloc] init];
    _movesLabel.backgroundColor = [UIColor clearColor];
    _movesLabel.font = [UIFont systemFontOfSize:13];
    _movesLabel.numberOfLines = 0;
    [_movesScroll addSubview:_movesLabel];

    _toolbar = [[UIToolbar alloc] init];
    UIBarButtonItem *flex = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
    _analyzeItem = [[UIBarButtonItem alloc] initWithTitle:@"Analyze" style:UIBarButtonItemStyleBordered target:self action:@selector(toggleAnalysis)];
    _toolbar.items = [NSArray arrayWithObjects:
        [[UIBarButtonItem alloc] initWithTitle:@"|<" style:UIBarButtonItemStyleBordered target:self action:@selector(goStart)], flex,
        [[UIBarButtonItem alloc] initWithTitle:@"<" style:UIBarButtonItemStyleBordered target:self action:@selector(goBack)], flex,
        [[UIBarButtonItem alloc] initWithTitle:@">" style:UIBarButtonItemStyleBordered target:self action:@selector(goForward)], flex,
        [[UIBarButtonItem alloc] initWithTitle:@">|" style:UIBarButtonItemStyleBordered target:self action:@selector(goEnd)], flex,
        [[UIBarButtonItem alloc] initWithTitle:@"Flip" style:UIBarButtonItemStyleBordered target:self action:@selector(flip)], flex,
        _analyzeItem, nil];

    [self.view addSubview:_titleLabel];
    [self.view addSubview:_boardView];
    [self.view addSubview:_evalLabel];
    [self.view addSubview:_movesScroll];
    [self.view addSubview:_toolbar];

    [self layoutStudy];
    [self showPly:0];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutStudy];
}

- (void)layoutStudy {
    CGFloat w = self.view.bounds.size.width, h = self.view.bounds.size.height;
    CGFloat labelH = 22, evalH = 34, tb = 44, minList = 56;
    CGFloat board = MIN(w, h - labelH - evalH - tb - minList);
    CGFloat x = (w - board) / 2.0f;
    _titleLabel.frame = CGRectMake(6, 0, w - 12, labelH);
    _boardView.frame = CGRectMake(x, labelH, board, board);
    _evalLabel.frame = CGRectMake(6, labelH + board, w - 12, evalH);
    CGFloat listTop = labelH + board + evalH;
    _movesScroll.frame = CGRectMake(0, listTop, w, MAX(0, h - tb - listTop));
    _toolbar.frame = CGRectMake(0, h - tb, w, tb);
    [self refreshMoveList];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if ([self isMovingFromParentViewController]) {
        _analysisGeneration++;
        _analyzing = NO;
        [[LCSEngine shared] cancelAll];
    }
}

#pragma mark - Navigation

- (void)showPly:(NSInteger)ply {
    NSInteger count = (NSInteger)_game.ucis.count;
    _ply = MAX(0, MIN(count, ply));
    NSArray *slice = [_game.ucis subarrayWithRange:NSMakeRange(0, (NSUInteger)_ply)];
    [_boardView setMoves:[slice componentsJoinedByString:@" "]];
    [self refreshMoveList];
    [self refreshEvalLabel];
    if (![_evals objectForKey:@(_ply)]) [self fetchEvalForPly:_ply thenContinue:nil];
}

- (void)goStart   { [self showPly:0]; }
- (void)goBack    { [self showPly:_ply - 1]; }
- (void)goForward { [self showPly:_ply + 1]; }
- (void)goEnd     { [self showPly:(NSInteger)_game.ucis.count]; }
- (void)flip      { _boardView.flipped = !_boardView.flipped; [_boardView setNeedsDisplay]; }

#pragma mark - Move list

- (NSString *)markForMovePly:(NSInteger)ply {    // ply is 1-based: the move that led to position `ply`
    LCSEvalEntry *before = [self entryAtPly:ply - 1];
    LCSEvalEntry *after = [self entryAtPly:ply];
    if (!before || !after) return @"";
    BOOL whiteMoved = (ply % 2 == 1);
    NSInteger loss = (before.cp - after.cp) * (whiteMoved ? 1 : -1);
    if (loss >= 300) return @"??";
    if (loss >= 150) return @"?";
    if (loss >= 70) return @"?!";
    return @"";
}

- (void)refreshMoveList {
    NSMutableString *s = [NSMutableString string];
    NSArray *sans = _game.sans;
    for (NSUInteger i = 0; i < sans.count; i++) {
        if (i % 2 == 0) [s appendFormat:@"%lu. ", (unsigned long)(i / 2 + 1)];
        NSString *mv = [NSString stringWithFormat:@"%@%@", [sans objectAtIndex:i], [self markForMovePly:(NSInteger)i + 1]];
        if ((NSInteger)i + 1 == _ply) [s appendFormat:@"[%@] ", mv];
        else [s appendFormat:@"%@ ", mv];
    }
    _movesLabel.text = s;
    CGFloat w = _movesScroll.bounds.size.width - 12;
    CGSize size = [s sizeWithFont:_movesLabel.font constrainedToSize:CGSizeMake(MAX(w, 10), 10000) lineBreakMode:NSLineBreakByWordWrapping];
    _movesLabel.frame = CGRectMake(6, 4, MAX(w, 10), size.height);
    _movesScroll.contentSize = CGSizeMake(_movesScroll.bounds.size.width, size.height + 8);
}

#pragma mark - Evaluation (local Stockfish)

- (LCSEvalEntry *)entryAtPly:(NSInteger)ply {
    id e = [_evals objectForKey:@(ply)];
    return [e isKindOfClass:[LCSEvalEntry class]] ? e : nil;
}

- (NSString *)formatEval:(LCSEvalEntry *)e {
    if (e.mate != 0) return [NSString stringWithFormat:@"%@M%ld", e.mate > 0 ? @"+" : @"-", (long)labs(e.mate)];
    return [NSString stringWithFormat:@"%+.2f", e.cp / 100.0];
}

- (void)refreshEvalLabel {
    id e = [_evals objectForKey:@(_ply)];
    if (!e) { _evalLabel.text = @"Evaluating..."; return; }
    if (![e isKindOfClass:[LCSEvalEntry class]]) { _evalLabel.text = @"No evaluation available"; return; }
    LCSEvalEntry *entry = e;
    NSString *line = entry.lineSAN.length ? [NSString stringWithFormat:@"\n%@", entry.lineSAN] : @"";
    _evalLabel.text = [NSString stringWithFormat:@"Stockfish %@  (depth %ld)%@", [self formatEval:entry], (long)entry.depth, line];
}

- (void)fetchEvalForPly:(NSInteger)ply thenContinue:(void (^)(void))next {
    if (ply < 0 || ply >= (NSInteger)_fens.count) { if (next) next(); return; }
    if ([_evals objectForKey:@(ply)]) { if (next) next(); return; }
    NSString *fen = [_fens objectAtIndex:ply];

    // Finished games: no need to ask the engine.
    LCSMoveChecker *c = [[LCSMoveChecker alloc] init];
    if ([c loadFEN:fen] && ([c isCheckmate] || [c isStalemate])) {
        LCSEvalEntry *e = [[LCSEvalEntry alloc] init];
        e.cp = [c isStalemate] ? 0 : ([c isWhiteToMove] ? -10000 : 10000);
        [_evals setObject:e forKey:@(ply)];
        if (ply == _ply) [self refreshEvalLabel];
        [self refreshMoveList];
        if (next) next();
        return;
    }

    NSInteger gen = _analysisGeneration;
    [[LCSEngine shared] analyzeFEN:fen moveTimeMS:(_analyzing ? 400 : 700) completion:^(NSDictionary *info) {
        if (gen != _analysisGeneration && next) return;      // analysis was stopped
        if (!info) {
            [_evals setObject:[NSNull null] forKey:@(ply)];
        } else {
            LCSEvalEntry *e = [[LCSEvalEntry alloc] init];
            e.cp = [info[@"cp"] integerValue];
            e.mate = [info[@"mate"] integerValue];
            e.depth = [info[@"depth"] integerValue];
            LCSMoveChecker *chk = [[LCSMoveChecker alloc] init];
            NSMutableArray *sans = [NSMutableArray array];
            if ([chk loadFEN:fen]) {
                NSArray *pv = info[@"pv"];
                for (NSUInteger i = 0; i < pv.count && i < 6; i++) {
                    NSString *uci = [pv objectAtIndex:i];
                    NSString *san = [chk sanForUCI:uci];
                    if (!san) break;
                    [sans addObject:san];
                    [chk applyUCI:uci];
                }
            }
            NSLog(@"[SF-DEBUG] study ply %ld pv=%lu sans=%@ loaded=%d", (long)ply, (unsigned long)[info[@"pv"] count], sans, [chk loadFEN:fen]);
            e.bestSAN = sans.count ? [sans objectAtIndex:0] : nil;
            e.lineSAN = [sans componentsJoinedByString:@" "];
            [_evals setObject:e forKey:@(ply)];
        }
        if (ply == _ply) [self refreshEvalLabel];
        [self refreshMoveList];
        if (next) next();
    }];
}

#pragma mark - Whole-game analysis

- (void)toggleAnalysis {
    if (_analyzing) {
        _analyzing = NO;
        _analysisGeneration++;
        _analyzeItem.title = @"Analyze";
        [[LCSEngine shared] cancelAll];
        return;
    }
    _analyzing = YES;
    _analysisGeneration++;
    _analyzeItem.title = @"Stop";
    [self analyzeFromPly:0 generation:_analysisGeneration];
}

- (void)analyzeFromPly:(NSInteger)ply generation:(NSInteger)gen {
    if (gen != _analysisGeneration || !_analyzing) return;
    if (ply >= (NSInteger)_fens.count) {
        _analyzing = NO;
        _analyzeItem.title = @"Analyze";
        [self summarize];
        return;
    }
    [self fetchEvalForPly:ply thenContinue:^{
        [self analyzeFromPly:ply + 1 generation:gen];
    }];
}

- (void)summarize {
    NSInteger missing = 0, white[3] = {0, 0, 0}, black[3] = {0, 0, 0};
    for (NSInteger p = 0; p < (NSInteger)_fens.count; p++) if (![self entryAtPly:p]) missing++;
    for (NSInteger ply = 1; ply <= (NSInteger)_game.ucis.count; ply++) {
        NSString *m = [self markForMovePly:ply];
        NSInteger k = [m isEqualToString:@"??"] ? 2 : [m isEqualToString:@"?"] ? 1 : [m isEqualToString:@"?!"] ? 0 : -1;
        if (k < 0) continue;
        if (ply % 2 == 1) white[k]++; else black[k]++;
    }
    NSString *msg = [NSString stringWithFormat:
        @"White: %ld inaccuracies, %ld mistakes, %ld blunders\nBlack: %ld inaccuracies, %ld mistakes, %ld blunders%@",
        (long)white[0], (long)white[1], (long)white[2], (long)black[0], (long)black[1], (long)black[2],
        missing ? [NSString stringWithFormat:@"\n\n%ld positions could not be evaluated, so moves around them are not rated.", (long)missing] : @""];
    [[[UIAlertView alloc] initWithTitle:@"Analysis" message:msg delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil] show];
}

@end
