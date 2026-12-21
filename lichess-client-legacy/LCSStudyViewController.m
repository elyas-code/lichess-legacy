//
//  LCSStudyViewController.m
//  lichess-client-legacy
//
//  Evaluation strategy (per position, keyed by FEN):
//    1. The bundled Stockfish 8 answers right away (works offline).
//    2. In parallel the Lichess cloud eval is asked (much deeper, but only for cached positions).
//       If it answers with at least the local depth it replaces the local result.
//    After a network failure the cloud is skipped for 30 s, so offline use stays fast.
//

#import "LCSStudyViewController.h"
#import "LCSChessBoardView.h"
#import "LCSMoveChecker.h"
#import "LCSAPIClient.h"
#import "LCSEngine.h"
#import "LCSSound.h"

// Evaluation of one position, from White's point of view.
@interface LCSEvalEntry : NSObject
@property (nonatomic, assign) NSInteger cp;          // centipawns (mate scores mapped to +-10000)
@property (nonatomic, assign) NSInteger mate;        // 0 = none, else moves to mate (sign = side)
@property (nonatomic, assign) NSInteger depth;
@property (nonatomic, assign) BOOL fromCloud;
@property (nonatomic, copy) NSString *lineSAN;       // first moves of the best line
@end
@implementation LCSEvalEntry
@synthesize cp, mate, depth, fromCloud, lineSAN;
@end

@interface LCSStudyViewController () <LCSChessBoardViewDelegate> {
    LCSPGN *_game;
    NSMutableArray *_line;                   // UCI moves currently shown (main line or a variation)
    NSMutableArray *_sans;                   // SAN of _line
    NSMutableArray *_fens;                   // FEN of every position of _line (count = _line.count + 1)
    NSInteger _ply;                          // 0 = start, n = after n moves of _line
    NSInteger _divergePly;                   // first ply where _line differs from the game
    NSMutableDictionary *_evals;             // FEN -> LCSEvalEntry, or NSNull when nothing is available
    NSMutableSet *_cloudRequested;           // FENs already sent to the cloud
    NSTimeInterval _cloudBackoffUntil;
    BOOL _analyzing;
    NSInteger _analysisGeneration;

    UILabel *_titleLabel;
    LCSChessBoardView *_boardView;
    UILabel *_evalLabel;
    UIScrollView *_movesScroll;
    UILabel *_movesLabel;
    UIToolbar *_toolbar;
    UIBarButtonItem *_analyzeItem;
    UIBarButtonItem *_mainLineItem;
}
@end

@implementation LCSStudyViewController

- (id)initWithGame:(LCSPGN *)game {
    self = [super init];
    if (self) {
        _game = game;
        _evals = [NSMutableDictionary dictionary];
        _cloudRequested = [NSMutableSet set];
        _line = [NSMutableArray arrayWithArray:game.ucis];
        _sans = [NSMutableArray arrayWithArray:game.sans];
        _divergePly = (NSInteger)game.ucis.count;
        [self rebuildFENs];
    }
    return self;
}

- (void)rebuildFENs {
    _fens = [NSMutableArray array];
    LCSMoveChecker *c = [[LCSMoveChecker alloc] init];
    [_fens addObject:[c fen]];
    for (NSString *uci in _line) {
        [c applyUCI:uci];
        [_fens addObject:[c fen]];
    }
}

- (BOOL)isVariation {
    if (_line.count > _game.ucis.count) return YES;
    for (NSUInteger i = 0; i < _line.count; i++) {
        if (![[_line objectAtIndex:i] isEqualToString:[_game.ucis objectAtIndex:i]]) return YES;
    }
    return NO;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.95f alpha:1.0f];
    self.title = @"Study";

    _mainLineItem = [[UIBarButtonItem alloc] initWithTitle:@"Main line" style:UIBarButtonItemStyleBordered
                                                    target:self action:@selector(backToMainLine)];

    _titleLabel = [[UILabel alloc] init];
    _titleLabel.backgroundColor = [UIColor clearColor];
    _titleLabel.font = [UIFont boldSystemFontOfSize:14];
    _titleLabel.textAlignment = NSTextAlignmentCenter;
    _titleLabel.adjustsFontSizeToFitWidth = YES;
    [self updateTitle];

    _boardView = [[LCSChessBoardView alloc] initWithFrame:CGRectMake(0, 0, 320, 320)];
    _boardView.delegate = self;

    _evalLabel = [[UILabel alloc] init];
    _evalLabel.backgroundColor = [UIColor clearColor];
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

- (void)updateTitle {
    NSDictionary *h = _game.headers;
    NSString *white = [h objectForKey:@"White"] ? [h objectForKey:@"White"] : @"White";
    NSString *black = [h objectForKey:@"Black"] ? [h objectForKey:@"Black"] : @"Black";
    NSString *result = [h objectForKey:@"Result"] ? [h objectForKey:@"Result"] : @"";
    if ([self isVariation]) {
        _titleLabel.text = [NSString stringWithFormat:@"Variation from move %ld  (tap Main line to return)", (long)(_divergePly / 2 + 1)];
    } else {
        _titleLabel.text = [NSString stringWithFormat:@"%@ vs %@  %@", white, black, result];
    }
    self.navigationItem.rightBarButtonItem = [self isVariation] ? _mainLineItem : nil;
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
    NSInteger count = (NSInteger)_line.count;
    NSInteger previous = _ply;
    _ply = MAX(0, MIN(count, ply));
    // Stepping one move forward (or playing a move) sounds that move.
    if (_ply == previous + 1) {
        [LCSSound playForChangeFromFEN:[_fens objectAtIndex:previous] toFEN:[_fens objectAtIndex:_ply]];
    }
    NSArray *slice = [_line subarrayWithRange:NSMakeRange(0, (NSUInteger)_ply)];
    [_boardView setMoves:[slice componentsJoinedByString:@" "]];
    // The board is playable: whoever is to move may move, which starts or continues a variation.
    _boardView.playerIsWhite = [_boardView isWhiteToMove];
    _boardView.interactive = YES;
    [self refreshMoveList];
    [self refreshEvalLabel];
    if (![self entryForPly:_ply] && ![_evals objectForKey:[_fens objectAtIndex:_ply]]) {
        [self fetchEvalForPly:_ply thenContinue:nil];
    }
}

- (void)goStart   { [self showPly:0]; }
- (void)goBack    { [self showPly:_ply - 1]; }
- (void)goForward { [self showPly:_ply + 1]; }
- (void)goEnd     { [self showPly:(NSInteger)_line.count]; }
- (void)flip      { _boardView.flipped = !_boardView.flipped; [_boardView setNeedsDisplay]; }

- (void)stopAnalysis {
    _analysisGeneration++;
    if (_analyzing) {
        _analyzing = NO;
        _analyzeItem.title = @"Analyze";
    }
    [[LCSEngine shared] cancelAll];
}

- (void)backToMainLine {
    [self stopAnalysis];
    _line = [NSMutableArray arrayWithArray:_game.ucis];
    _sans = [NSMutableArray arrayWithArray:_game.sans];
    [self rebuildFENs];
    NSInteger target = MIN(_divergePly, (NSInteger)_line.count);
    [self updateTitle];
    [self showPly:target];
}

#pragma mark - Playing on the board

- (void)boardView:(LCSChessBoardView *)boardView didMakeMove:(NSString *)uci {
    // Following the existing line just steps forward.
    if (_ply < (NSInteger)_line.count && [[_line objectAtIndex:_ply] isEqualToString:uci]) {
        [self showPly:_ply + 1];
        return;
    }
    LCSMoveChecker *c = [[LCSMoveChecker alloc] init];
    [c loadFEN:[_fens objectAtIndex:_ply]];
    NSString *san = [c sanForUCI:uci];
    if (!san) { [self showPly:_ply]; return; }

    [self stopAnalysis];
    BOOL wasVariation = [self isVariation];
    while ((NSInteger)_line.count > _ply) {
        [_line removeLastObject];
        [_sans removeLastObject];
    }
    [_line addObject:uci];
    [_sans addObject:san];
    if (!wasVariation || _ply < _divergePly) _divergePly = _ply;
    [self rebuildFENs];
    [self updateTitle];
    [self showPly:_ply + 1];
}

#pragma mark - Move list

- (LCSEvalEntry *)entryForPly:(NSInteger)ply {
    if (ply < 0 || ply >= (NSInteger)_fens.count) return nil;
    id e = [_evals objectForKey:[_fens objectAtIndex:ply]];
    return [e isKindOfClass:[LCSEvalEntry class]] ? e : nil;
}

- (NSString *)markForMovePly:(NSInteger)ply {    // ply is 1-based: the move that led to position `ply`
    LCSEvalEntry *before = [self entryForPly:ply - 1];
    LCSEvalEntry *after = [self entryForPly:ply];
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
    for (NSUInteger i = 0; i < _sans.count; i++) {
        if (i % 2 == 0) [s appendFormat:@"%lu. ", (unsigned long)(i / 2 + 1)];
        NSString *mv = [NSString stringWithFormat:@"%@%@", [_sans objectAtIndex:i], [self markForMovePly:(NSInteger)i + 1]];
        if ((NSInteger)i + 1 == _ply) [s appendFormat:@"[%@] ", mv];
        else [s appendFormat:@"%@ ", mv];
    }
    _movesLabel.text = s;
    CGFloat w = _movesScroll.bounds.size.width - 12;
    CGSize size = [s sizeWithFont:_movesLabel.font constrainedToSize:CGSizeMake(MAX(w, 10), 10000) lineBreakMode:NSLineBreakByWordWrapping];
    _movesLabel.frame = CGRectMake(6, 4, MAX(w, 10), size.height);
    _movesScroll.contentSize = CGSizeMake(_movesScroll.bounds.size.width, size.height + 8);
}

#pragma mark - Evaluation

- (NSString *)formatEval:(LCSEvalEntry *)e {
    if (e.mate != 0) return [NSString stringWithFormat:@"%@M%ld", e.mate > 0 ? @"+" : @"-", (long)labs(e.mate)];
    return [NSString stringWithFormat:@"%+.2f", e.cp / 100.0];
}

- (void)refreshEvalLabel {
    id e = [_evals objectForKey:[_fens objectAtIndex:_ply]];
    if (!e) { _evalLabel.text = @"Evaluating..."; return; }
    if (![e isKindOfClass:[LCSEvalEntry class]]) { _evalLabel.text = @"No evaluation available"; return; }
    LCSEvalEntry *entry = e;
    NSString *line = entry.lineSAN.length ? [NSString stringWithFormat:@"\n%@", entry.lineSAN] : @"";
    _evalLabel.text = [NSString stringWithFormat:@"%@ %@  (depth %ld)%@",
                       entry.fromCloud ? @"Lichess cloud" : @"Stockfish (local)",
                       [self formatEval:entry], (long)entry.depth, line];
}

- (NSString *)sanLineFromFEN:(NSString *)fen uciMoves:(NSArray *)pv {
    LCSMoveChecker *chk = [[LCSMoveChecker alloc] init];
    NSMutableArray *sans = [NSMutableArray array];
    if ([chk loadFEN:fen]) {
        for (NSUInteger i = 0; i < pv.count && i < 6; i++) {
            NSString *uci = [pv objectAtIndex:i];
            NSString *san = [chk sanForUCI:uci];
            if (!san) break;
            [sans addObject:san];
            [chk applyUCI:uci];
        }
    }
    return [sans componentsJoinedByString:@" "];
}

- (void)evalChangedForFEN:(NSString *)fen {
    if ([[_fens objectAtIndex:_ply] isEqualToString:fen]) [self refreshEvalLabel];
    [self refreshMoveList];
}

// Online engine: used when reachable; the local engine answers first either way.
- (void)requestCloudForFEN:(NSString *)fen {
    if ([_cloudRequested containsObject:fen]) return;
    if ([NSDate timeIntervalSinceReferenceDate] < _cloudBackoffUntil) return;
    [_cloudRequested addObject:fen];
    NSDictionary *params = [NSDictionary dictionaryWithObjectsAndKeys:fen, @"fen", @"1", @"multiPv", nil];
    [[LCSAPIClient shared] GET:@"/api/cloud-eval" parameters:params completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            // Offline / server unreachable: rely on the local engine and retry in a while.
            _cloudBackoffUntil = [NSDate timeIntervalSinceReferenceDate] + 30;
            [_cloudRequested removeObject:fen];
            return;
        }
        NSArray *pvs = [json isKindOfClass:[NSDictionary class]] ? json[@"pvs"] : nil;
        if (![pvs isKindOfClass:[NSArray class]] || pvs.count == 0) return;   // not cached (404)
        NSDictionary *pv = [pvs objectAtIndex:0];
        LCSEvalEntry *e = [[LCSEvalEntry alloc] init];
        if (pv[@"mate"]) {
            e.mate = [pv[@"mate"] integerValue];
            e.cp = e.mate > 0 ? 10000 - e.mate : -10000 - e.mate;
        } else {
            e.cp = [pv[@"cp"] integerValue];
        }
        e.depth = [json[@"depth"] integerValue];
        e.fromCloud = YES;
        NSString *moves = [pv[@"moves"] isKindOfClass:[NSString class]] ? pv[@"moves"] : @"";
        e.lineSAN = [self sanLineFromFEN:fen uciMoves:[moves componentsSeparatedByString:@" "]];
        id existing = [_evals objectForKey:fen];
        if ([existing isKindOfClass:[LCSEvalEntry class]] && ((LCSEvalEntry *)existing).depth > e.depth) return;
        [_evals setObject:e forKey:fen];
        [self evalChangedForFEN:fen];
    }];
}

- (void)fetchEvalForPly:(NSInteger)ply thenContinue:(void (^)(void))next {
    if (ply < 0 || ply >= (NSInteger)_fens.count) { if (next) next(); return; }
    NSString *fen = [_fens objectAtIndex:ply];
    if ([_evals objectForKey:fen]) { if (next) next(); return; }

    // Finished games: no need to ask any engine.
    LCSMoveChecker *c = [[LCSMoveChecker alloc] init];
    if ([c loadFEN:fen] && ([c isCheckmate] || [c isStalemate])) {
        LCSEvalEntry *e = [[LCSEvalEntry alloc] init];
        e.cp = [c isStalemate] ? 0 : ([c isWhiteToMove] ? -10000 : 10000);
        [_evals setObject:e forKey:fen];
        [self evalChangedForFEN:fen];
        if (next) next();
        return;
    }

    [self requestCloudForFEN:fen];

    NSInteger gen = _analysisGeneration;
    [[LCSEngine shared] analyzeFEN:fen moveTimeMS:(_analyzing ? 400 : 700) completion:^(NSDictionary *info) {
        if (gen != _analysisGeneration && next) return;      // analysis was stopped
        if (![_evals objectForKey:fen]) {                    // the cloud may have answered already
            if (!info) {
                [_evals setObject:[NSNull null] forKey:fen];
            } else {
                LCSEvalEntry *e = [[LCSEvalEntry alloc] init];
                e.cp = [info[@"cp"] integerValue];
                e.mate = [info[@"mate"] integerValue];
                e.depth = [info[@"depth"] integerValue];
                e.lineSAN = [self sanLineFromFEN:fen uciMoves:info[@"pv"]];
                [_evals setObject:e forKey:fen];
            }
            [self evalChangedForFEN:fen];
        }
        if (next) next();
    }];
}

#pragma mark - Whole-line analysis

- (void)toggleAnalysis {
    if (_analyzing) {
        [self stopAnalysis];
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
    for (NSInteger p = 0; p < (NSInteger)_fens.count; p++) if (![self entryForPly:p]) missing++;
    for (NSInteger ply = 1; ply <= (NSInteger)_line.count; ply++) {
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
