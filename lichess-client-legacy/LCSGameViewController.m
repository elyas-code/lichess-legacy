//
//  LCSGameViewController.m
//  lichess-client-legacy
//
//  Created by Elyas Rahimi on 7/5/26.
//  Copyright (c) 2026 Elyas Rahimi. All rights reserved.
//
//  Plays a live game through the lichess Board API:
//    GET  /api/board/game/stream/{id}     NDJSON: gameFull, gameState, ...
//    POST /api/board/game/{id}/move/{uci}
//    POST /api/board/game/{id}/resign | abort | draw/yes | draw/no
//  The server is authoritative: the board is rebuilt from the "moves" string
//  of every state the server sends. Moves made locally are only applied
//  optimistically after the local rules check passes.
//

#import "LCSGameViewController.h"
#import "LCSChessBoardView.h"
#import "LCSAPIClient.h"
#import "LCSEngine.h"
#import "LCSSound.h"

static NSString * const LCSLocalTestGameId = @"test-game";

#pragma mark - NDJSON stream helper

// Minimal newline-delimited JSON stream over NSURLConnection.
@interface LCSNDJSONStream : NSObject <NSURLConnectionDataDelegate> {
    NSURLConnection *_connection;
    NSMutableData *_buffer;
    void (^_onObject)(NSDictionary *);
    void (^_onEnd)(NSError *);
}
- (id)initWithURL:(NSURL *)url
            token:(NSString *)token
         onObject:(void (^)(NSDictionary *))onObject
            onEnd:(void (^)(NSError *))onEnd;
- (void)cancel;
@end

@implementation LCSNDJSONStream

- (id)initWithURL:(NSURL *)url
            token:(NSString *)token
         onObject:(void (^)(NSDictionary *))onObject
            onEnd:(void (^)(NSError *))onEnd {
    self = [super init];
    if (self) {
        _onObject = [onObject copy];
        _onEnd = [onEnd copy];
        _buffer = [NSMutableData data];

        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
        request.HTTPMethod = @"GET";
        request.timeoutInterval = 3600;
        [request setValue:@"application/x-ndjson" forHTTPHeaderField:@"Accept"];
        if (token.length) {
            [request setValue:[NSString stringWithFormat:@"Bearer %@", token]
           forHTTPHeaderField:@"Authorization"];
        }
        _connection = [[NSURLConnection alloc] initWithRequest:request delegate:self startImmediately:YES];
    }
    return self;
}

- (void)cancel {
    [_connection cancel];
    _connection = nil;
    _onObject = nil;
    _onEnd = nil;
}

- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response {
    if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
        NSInteger code = [(NSHTTPURLResponse *)response statusCode];
        if (code != 200) {
            NSError *err = [NSError errorWithDomain:@"LCSGameStream" code:code
                                           userInfo:@{NSLocalizedDescriptionKey:
                                                          [NSString stringWithFormat:@"HTTP %ld", (long)code]}];
            void (^end)(NSError *) = _onEnd;
            [self cancel];
            if (end) end(err);
        }
    }
}

- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)data {
    [_buffer appendData:data];
    const unsigned char *bytes = [_buffer bytes];
    NSUInteger len = [_buffer length], start = 0;
    for (NSUInteger i = 0; i < len; i++) {
        if (bytes[i] != '\n') continue;
        if (i > start) {
            NSData *line = [NSData dataWithBytes:bytes + start length:i - start];
            id obj = [NSJSONSerialization JSONObjectWithData:line options:0 error:nil];
            if ([obj isKindOfClass:[NSDictionary class]] && _onObject) {
                _onObject(obj);
            }
        }
        start = i + 1;
        if (!_connection) return;      // cancelled from inside the callback
    }
    if (start > 0) {
        [_buffer replaceBytesInRange:NSMakeRange(0, start) withBytes:NULL length:0];
    }
}

- (void)connectionDidFinishLoading:(NSURLConnection *)connection {
    void (^end)(NSError *) = _onEnd;
    [self cancel];
    if (end) end(nil);
}

- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error {
    void (^end)(NSError *) = _onEnd;
    [self cancel];
    if (end) end(error);
}

@end

#pragma mark - Game view controller

@interface LCSGameViewController () <LCSChessBoardViewDelegate, UIAlertViewDelegate, UIActionSheetDelegate> {
    NSString *_gameId;
    BOOL _localTestMode;

    BOOL _engineMode;         // offline game against the bundled Stockfish
    NSInteger _engineLevel;   // 1...8
    NSMutableString *_localMoves;
    BOOL _engineThinking;

    UILabel *_topLabel;       // opponent
    UILabel *_bottomLabel;    // me
    UILabel *_statusLabel;
    LCSChessBoardView *_boardView;

    LCSNDJSONStream *_stream;
    NSTimer *_clockTimer;

    NSString *_myId;          // lower-case lichess user id
    NSString *_whiteName, *_blackName;
    NSString *_whiteId, *_blackId;
    BOOL _iAmWhite;
    BOOL _knowsColor;

    NSString *_serverMoves;
    NSString *_status;        // created, started, mate, resign, ...
    NSString *_winner;        // white / black / nil
    BOOL _whiteOffersDraw, _blackOffersDraw;
    BOOL _gameOverShown;

    NSInteger _wtime, _btime; // ms at _clockStamp
    NSTimeInterval _clockStamp;
    NSInteger _moveCount;
    NSArray *_menuActions;    // action for each button of the open game menu

    // Sounds
    NSString *_soundFen;      // position the last move/capture sound was played for
    BOOL _sawRunning;         // the game was in progress while this screen was open
    NSInteger _initialMs;     // clock.initial from gameFull (0 = unknown)
    BOOL _lowTimePlayed;      // low-time warning already given for the current low phase
    NSInteger _lastTickSecond;// last whole second a clock tick was played for
}
@end

@implementation LCSGameViewController

- (id)initWithGameId:(NSString *)gameId {
    self = [super init];
    if (self) {
        _gameId = [gameId copy];
        _localTestMode = [gameId isEqualToString:LCSLocalTestGameId];
        _status = @"created";
    }
    return self;
}

- (id)initWithEngineLevel:(NSInteger)level {
    self = [self initWithGameId:@"engine-game"];
    if (self) {
        _engineMode = YES;
        _engineLevel = MAX(1, MIN(8, level));
        _localMoves = [NSMutableString string];
        _status = @"started";
    }
    return self;
}

- (void)dealloc {
    [_clockTimer invalidate];
    [_stream cancel];
}

#pragma mark - View lifecycle

- (UILabel *)makeLabelWithSize:(CGFloat)size bold:(BOOL)bold {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
    l.backgroundColor = [UIColor clearColor];
    l.font = bold ? [UIFont boldSystemFontOfSize:size] : [UIFont systemFontOfSize:size];
    l.textColor = [UIColor blackColor];
    l.adjustsFontSizeToFitWidth = YES;
    l.minimumFontSize = 10.0f;
    return l;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.view.backgroundColor = [UIColor colorWithWhite:0.95f alpha:1.0f];
    self.title = _localTestMode ? @"Offline Board" : (_engineMode ? @"Stockfish" : @"Game");

    _topLabel = [self makeLabelWithSize:15 bold:YES];
    _bottomLabel = [self makeLabelWithSize:15 bold:YES];
    _statusLabel = [self makeLabelWithSize:14 bold:NO];
    _statusLabel.textAlignment = NSTextAlignmentCenter;
    _statusLabel.text = _localTestMode ? @"Offline Board" : @"Connecting...";

    _boardView = [[LCSChessBoardView alloc] initWithFrame:CGRectMake(0, 0, 320, 320)];
    _boardView.delegate = self;
    _boardView.interactive = NO;

    [self.view addSubview:_topLabel];
    [self.view addSubview:_boardView];
    [self.view addSubview:_bottomLabel];
    [self.view addSubview:_statusLabel];

    if (!_localTestMode) {
        _boardView.premovesEnabled = YES;
        self.navigationItem.rightBarButtonItem =
            [[UIBarButtonItem alloc] initWithTitle:@"Menu"
                                             style:UIBarButtonItemStyleBordered
                                            target:self
                                            action:@selector(showGameMenu)];
    }

    [self layoutGame];

    if (_localTestMode) {
        _boardView.interactive = YES;
        _boardView.playerIsWhite = YES;
        _topLabel.text = @"Black";
        _bottomLabel.text = @"White";
        [self syncSoundPosition];
    } else if (_engineMode) {
        [self startEngineGame];
    } else {
        [self loadAccountThenStream];
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutGame];
}

- (void)layoutGame {
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    CGFloat labelH = 26.0f, statusH = 24.0f;
    CGFloat board = MIN(w, h - 2 * labelH - statusH);
    CGFloat total = board + 2 * labelH + statusH;
    CGFloat y = MAX(0, (h - total) / 2.0f);
    CGFloat x = (w - board) / 2.0f;

    _topLabel.frame = CGRectMake(x + 6, y, board - 12, labelH);
    _boardView.frame = CGRectMake(x, y + labelH, board, board);
    _bottomLabel.frame = CGRectMake(x + 6, y + labelH + board, board - 12, labelH);
    _statusLabel.frame = CGRectMake(x, y + 2 * labelH + board, board, statusH);
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if ([self isMovingFromParentViewController]) {
        [self stopEverything];
    }
}

- (void)stopEverything {
    [_clockTimer invalidate];
    _clockTimer = nil;
    [_stream cancel];
    _stream = nil;
    if (_engineMode) {
        [[LCSEngine shared] cancelAll];
        _engineThinking = NO;
    }
}

#pragma mark - Sounds

// Plays the move/capture sound if the board shows a new position, then remembers it.
// The server confirming a move that is already on the board plays nothing.
- (void)soundForBoardChange {
    NSString *fen = [_boardView fen];
    [LCSSound playForChangeFromFEN:_soundFen toFEN:fen];
    _soundFen = fen;
}

// Remembers the current position without playing a sound (first load, rollback).
- (void)syncSoundPosition {
    _soundFen = [_boardView fen];
}

// The low-time warning threshold, as on lichess: 1/8 of the initial time,
// at least 10 and at most 60 seconds; 20 seconds if the time control is unknown.
- (NSInteger)lowTimeThresholdMs {
    if (_initialMs <= 0) return 20000;
    return MAX(10000, MIN(60000, _initialMs / 8));
}

// Called on every clock refresh with the user's remaining time while their clock runs.
- (void)soundForMyClock:(NSInteger)ms running:(BOOL)running {
    if (ms > [self lowTimeThresholdMs]) {
        _lowTimePlayed = NO;          // increment brought the clock back up
    } else if (running && !_lowTimePlayed && ms > 0) {
        _lowTimePlayed = YES;
        [LCSSound playLowTime];
    }
    // Ticks for the last 10 seconds, once per whole second, only while it runs.
    if (running && ms > 0 && ms <= 10000) {
        NSInteger second = (ms + 999) / 1000;
        if (second != _lastTickSecond) {
            _lastTickSecond = second;
            if (second < 10) [LCSSound playClockTick];
        }
    } else {
        _lastTickSecond = 0;
    }
}

#pragma mark - Loading

- (void)loadAccountThenStream {
    [[LCSAPIClient shared] GET:@"/api/account"
                    parameters:nil
                    completion:^(NSDictionary *json, NSError *error) {
        NSString *ident = [json isKindOfClass:[NSDictionary class]] ? json[@"id"] : nil;
        if (ident.length) {
            _myId = [ident lowercaseString];
        }
        [self openStream];
    }];
}

- (void)openStream {
    LCSAPIClient *api = [LCSAPIClient shared];
    [api refreshBaseURLFromProxySettings];

    NSString *base = [api.baseURL absoluteString];
    if ([base hasSuffix:@"/"]) base = [base substringToIndex:base.length - 1];
    NSURL *url = [NSURL URLWithString:
                  [NSString stringWithFormat:@"%@/api/board/game/stream/%@", base, _gameId]];

    _statusLabel.text = @"Loading game...";

    _stream = [[LCSNDJSONStream alloc] initWithURL:url
                                             token:api.authToken
                                          onObject:^(NSDictionary *obj) {
        [self handleStreamObject:obj];
    } onEnd:^(NSError *error) {
        _stream = nil;
        if (!_gameOverShown && ![self isFinishedStatus:_status]) {
            _statusLabel.text = error ? @"Connection lost" : @"Stream closed";
            _boardView.interactive = NO;
        }
    }];
}

#pragma mark - Stream events

- (void)handleStreamObject:(NSDictionary *)obj {
    NSString *type = obj[@"type"];

    if ([type isEqualToString:@"gameFull"]) {
        NSDictionary *white = [obj[@"white"] isKindOfClass:[NSDictionary class]] ? obj[@"white"] : nil;
        NSDictionary *black = [obj[@"black"] isKindOfClass:[NSDictionary class]] ? obj[@"black"] : nil;
        _whiteId = [white[@"id"] lowercaseString];
        _blackId = [black[@"id"] lowercaseString];
        _whiteName = [self displayNameForPlayer:white fallback:@"White"];
        _blackName = [self displayNameForPlayer:black fallback:@"Black"];

        if (_myId.length && [_myId isEqualToString:_whiteId]) {
            _iAmWhite = YES; _knowsColor = YES;
        } else if (_myId.length && [_myId isEqualToString:_blackId]) {
            _iAmWhite = NO; _knowsColor = YES;
        } else {
            _iAmWhite = YES; _knowsColor = NO;     // spectating / unknown
        }

        _boardView.playerIsWhite = _iAmWhite;
        _boardView.flipped = _knowsColor && !_iAmWhite;
        [self updateNameLabels];

        NSDictionary *clock = [obj[@"clock"] isKindOfClass:[NSDictionary class]] ? obj[@"clock"] : nil;
        if ([clock[@"initial"] respondsToSelector:@selector(longLongValue)]) {
            _initialMs = (NSInteger)[clock[@"initial"] longLongValue];
        }

        // Casual-only safety net: this client only ever starts casual games.
        if ([obj[@"rated"] boolValue]) {
            NSLog(@"[Game] WARNING: game %@ is rated", _gameId);
        }

        NSDictionary *state = [obj[@"state"] isKindOfClass:[NSDictionary class]] ? obj[@"state"] : nil;
        if (state) [self applyState:state];

    } else if ([type isEqualToString:@"gameState"]) {
        [self applyState:obj];
    }
    // chatLine / opponentGone are ignored.
}

- (NSString *)displayNameForPlayer:(NSDictionary *)player fallback:(NSString *)fallback {
    if (!player) return fallback;
    NSString *name = player[@"name"] ? player[@"name"] : player[@"id"];
    if (!name) {
        id level = player[@"aiLevel"];
        return level ? [NSString stringWithFormat:@"Stockfish level %@", level] : fallback;
    }
    id rating = player[@"rating"];
    return rating ? [NSString stringWithFormat:@"%@ (%@)", name, rating] : name;
}

- (void)updateNameLabels {
    BOOL bottomWhite = _boardView.flipped ? NO : YES;
    NSString *wn = _whiteName ? _whiteName : @"White";
    NSString *bn = _blackName ? _blackName : @"Black";
    _bottomLabel.text = bottomWhite ? wn : bn;
    _topLabel.text = bottomWhite ? bn : wn;
}

- (void)applyState:(NSDictionary *)state {
    NSString *moves = [state[@"moves"] isKindOfClass:[NSString class]] ? state[@"moves"] : @"";
    _serverMoves = [moves copy];
    _status = [state[@"status"] isKindOfClass:[NSString class]] ? state[@"status"] : @"started";
    _winner = [state[@"winner"] isKindOfClass:[NSString class]] ? state[@"winner"] : nil;
    _whiteOffersDraw = [state[@"wdraw"] boolValue];
    _blackOffersDraw = [state[@"bdraw"] boolValue];

    if (state[@"wtime"]) _wtime = [self millisFromValue:state[@"wtime"]];
    if (state[@"btime"]) _btime = [self millisFromValue:state[@"btime"]];
    _clockStamp = [NSDate timeIntervalSinceReferenceDate];

    NSArray *parts = moves.length ? [moves componentsSeparatedByString:@" "] : @[];
    _moveCount = parts.count;

    if (![_boardView setMoves:moves]) {
        _statusLabel.text = @"Could not read game position";
    }

    BOOL finished = [self isFinishedStatus:_status];
    // The first state only sets up the board; later ones sound the new move.
    if (_soundFen) [self soundForBoardChange];
    else [self syncSoundPosition];
    if (!finished) _sawRunning = YES;
    BOOL myTurn = ([_boardView isWhiteToMove] == _iAmWhite);
    _boardView.interactive = (_knowsColor && !finished);
    _boardView.playerIsWhite = _iAmWhite;

    [self refreshClocks];
    [self startClockTimerIfNeeded:!finished];

    if (finished) {
        [self gameEnded];
    } else {
        [self updateStatusMyTurn:myTurn];
        // If the user queued a premove it is sent as soon as the opponent has moved.
        if (myTurn) [_boardView playPremove];
    }
}

- (NSInteger)millisFromValue:(id)value {
    // wtime/btime are milliseconds (integers); older payloads used date strings.
    if ([value respondsToSelector:@selector(longLongValue)] && ![value isKindOfClass:[NSString class]]) {
        return (NSInteger)[value longLongValue];
    }
    return 0;
}

- (BOOL)isFinishedStatus:(NSString *)status {
    return status.length && ![status isEqualToString:@"started"] && ![status isEqualToString:@"created"];
}

- (void)updateStatusMyTurn:(BOOL)myTurn {
    if (!_knowsColor) {
        _statusLabel.text = [_boardView isWhiteToMove] ? @"White to move" : @"Black to move";
        return;
    }
    NSString *text = myTurn ? @"Your move" : @"Opponent's move";
    BOOL oppOffer = _iAmWhite ? _blackOffersDraw : _whiteOffersDraw;
    if (oppOffer) text = @"Opponent offers a draw (see Menu)";
    _statusLabel.text = text;
}

#pragma mark - Clocks

- (NSString *)formatMillis:(NSInteger)ms {
    if (ms < 0) ms = 0;
    NSInteger total = ms / 1000;
    if (total < 10) {
        return [NSString stringWithFormat:@"0:%02ld.%ld", (long)total, (long)((ms % 1000) / 100)];
    }
    NSInteger h = total / 3600, m = (total % 3600) / 60, s = total % 60;
    if (h > 0) return [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)h, (long)m, (long)s];
    return [NSString stringWithFormat:@"%ld:%02ld", (long)m, (long)s];
}

- (void)refreshClocks {
    if (_localTestMode || (_wtime == 0 && _btime == 0)) {
        return;
    }
    NSInteger w = _wtime, b = _btime;
    BOOL running = (_moveCount >= 2) && ![self isFinishedStatus:_status];   // clocks start after both moved
    if (running) {
        NSInteger elapsed = (NSInteger)(([NSDate timeIntervalSinceReferenceDate] - _clockStamp) * 1000.0);
        if ([_boardView isWhiteToMove]) w -= elapsed; else b -= elapsed;
    }
    if (_knowsColor) {
        BOOL myClockRunning = running && ([_boardView isWhiteToMove] == _iAmWhite);
        [self soundForMyClock:(_iAmWhite ? w : b) running:myClockRunning];
    }
    BOOL bottomWhite = !_boardView.flipped;
    NSString *wn = _whiteName ? _whiteName : @"White";
    NSString *bn = _blackName ? _blackName : @"Black";
    NSString *wText = [NSString stringWithFormat:@"%@   %@", wn, [self formatMillis:w]];
    NSString *bText = [NSString stringWithFormat:@"%@   %@", bn, [self formatMillis:b]];
    _bottomLabel.text = bottomWhite ? wText : bText;
    _topLabel.text = bottomWhite ? bText : wText;
}

- (void)startClockTimerIfNeeded:(BOOL)needed {
    if (needed && !_clockTimer && !_localTestMode) {
        _clockTimer = [NSTimer scheduledTimerWithTimeInterval:0.5
                                                       target:self
                                                     selector:@selector(clockTick)
                                                     userInfo:nil
                                                      repeats:YES];
    } else if (!needed && _clockTimer) {
        [_clockTimer invalidate];
        _clockTimer = nil;
    }
}

- (void)clockTick {
    [self refreshClocks];
}

#pragma mark - Board delegate (user moves)

- (void)boardView:(LCSChessBoardView *)boardView didMakeMove:(NSString *)uci {
    // The board has already applied the move.
    [self soundForBoardChange];
    if (_engineMode) {
        [self engineGameUserMoved:uci];
        return;
    }
    if (_localTestMode) {
        // Hot-seat testing: the side that just moved hands over to the other.
        boardView.playerIsWhite = [boardView isWhiteToMove];
        if ([boardView isCheckmate]) {
            _statusLabel.text = [boardView isWhiteToMove] ? @"Checkmate - black wins" : @"Checkmate - white wins";
            [LCSSound playDong];
        } else if ([boardView isStalemate]) {
            _statusLabel.text = @"Stalemate";
            [LCSSound playDong];
        } else {
            _statusLabel.text = [boardView isWhiteToMove] ? @"White to move" : @"Black to move";
        }
        return;
    }

    _statusLabel.text = @"Sending move...";
    NSString *endpoint = [NSString stringWithFormat:@"/api/board/game/%@/move/%@", _gameId, uci];
    [[LCSAPIClient shared] POST:endpoint
                     parameters:nil
                     completion:^(NSDictionary *json, NSError *error) {
        NSString *serverError = [json isKindOfClass:[NSDictionary class]] ? json[@"error"] : nil;
        if (error || serverError) {
            NSLog(@"[Game] move %@ rejected: %@ %@", uci, error, serverError);
            // Roll the board back to the last position the server confirmed.
            [_boardView clearPremove];
            [_boardView setMoves:_serverMoves ? _serverMoves : @""];
            [self syncSoundPosition];
            [LCSSound playError];
            _statusLabel.text = serverError ? [NSString stringWithFormat:@"Move rejected: %@", serverError]
                                            : @"Move failed - check connection";
        }
        // On success the confirming gameState arrives on the stream.
    }];
}

#pragma mark - Offline game against Stockfish

- (void)startEngineGame {
    _iAmWhite = (arc4random() % 2) == 0;
    _knowsColor = YES;
    NSString *me = @"You";
    NSString *sf = [NSString stringWithFormat:@"Stockfish (level %ld)", (long)_engineLevel];
    _whiteName = _iAmWhite ? me : sf;
    _blackName = _iAmWhite ? sf : me;
    _boardView.playerIsWhite = _iAmWhite;
    _boardView.flipped = !_iAmWhite;
    [_boardView resetBoard];
    _boardView.interactive = YES;
    [self updateNameLabels];
    _moveCount = 0;
    [self syncSoundPosition];
    _sawRunning = YES;
    [LCSSound playDong];
    if (_iAmWhite) {
        _statusLabel.text = @"Your move";
    } else {
        [self requestEngineMove];
    }
}

- (void)finishEngineGameWithStatus:(NSString *)status winner:(NSString *)winner {
    if ([self isFinishedStatus:_status]) return;
    _status = status;
    _winner = winner;
    [[LCSEngine shared] cancelAll];
    _engineThinking = NO;
    [self gameEnded];
}

// Checks for mate/stalemate after any move. Returns YES if the game is over.
- (BOOL)checkEngineGameOver {
    if ([_boardView isCheckmate]) {
        // The side to move is mated.
        [self finishEngineGameWithStatus:@"mate" winner:[_boardView isWhiteToMove] ? @"black" : @"white"];
        return YES;
    }
    if ([_boardView isStalemate]) {
        [self finishEngineGameWithStatus:@"stalemate" winner:nil];
        return YES;
    }
    return NO;
}

- (void)engineGameUserMoved:(NSString *)uci {
    if (_localMoves.length) [_localMoves appendString:@" "];
    [_localMoves appendString:uci];
    _moveCount = [_localMoves componentsSeparatedByString:@" "].count;
    if ([self checkEngineGameOver]) return;
    [self requestEngineMove];
}

- (void)requestEngineMove {
    if (_engineThinking) return;
    _engineThinking = YES;
    _statusLabel.text = @"Stockfish is thinking...";
    // Level 1...8 -> Skill Level and thinking time.
    static const int skill[8] = { 0, 3, 5, 8, 11, 14, 17, 20 };
    static const int millis[8] = { 150, 200, 300, 400, 600, 800, 1000, 1500 };
    NSInteger i = _engineLevel - 1;
    [[LCSEngine shared] bestMoveForFEN:[_boardView fen]
                            moveTimeMS:millis[i]
                            skillLevel:skill[i]
                            completion:^(NSString *uci) {
        _engineThinking = NO;
        if ([self isFinishedStatus:_status]) return;
        if (!uci) {
            _statusLabel.text = @"Stockfish found no move";
            return;
        }
        NSMutableString *next = [_localMoves mutableCopy];
        if (next.length) [next appendString:@" "];
        [next appendString:uci];
        if (![_boardView setMoves:next]) {
            _statusLabel.text = @"Stockfish played an illegal move";
            [_boardView setMoves:_localMoves];
            [self syncSoundPosition];
            return;
        }
        _localMoves = next;
        [self soundForBoardChange];
        _moveCount = [_localMoves componentsSeparatedByString:@" "].count;
        if ([self checkEngineGameOver]) return;
        _statusLabel.text = @"Your move";
        [_boardView playPremove];
    }];
}

#pragma mark - Game menu (resign / draw / abort)

- (void)showGameMenu {
    if ([self isFinishedStatus:_status] || !_knowsColor) return;

    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:nil
                                                       delegate:self
                                              cancelButtonTitle:nil
                                         destructiveButtonTitle:nil
                                              otherButtonTitles:nil];
    // Remember what each index means.
    NSMutableArray *actions = [NSMutableArray array];

    if (_moveCount < 2) {
        [sheet addButtonWithTitle:@"Abort game"];
        [actions addObject:@"abort"];
    } else {
        [sheet addButtonWithTitle:@"Resign"];
        [actions addObject:@"resign"];
        BOOL oppOffer = _iAmWhite ? _blackOffersDraw : _whiteOffersDraw;
        if (_engineMode) {
            // Stockfish does not take part in draw offers.
        } else if (oppOffer) {
            [sheet addButtonWithTitle:@"Accept draw"];
            [actions addObject:@"draw/yes"];
            [sheet addButtonWithTitle:@"Decline draw"];
            [actions addObject:@"draw/no"];
        } else {
            [sheet addButtonWithTitle:@"Offer draw"];
            [actions addObject:@"draw/yes"];
        }
    }
    sheet.cancelButtonIndex = [sheet addButtonWithTitle:@"Cancel"];
    _menuActions = actions;
    [sheet showInView:self.view];
}

- (void)actionSheet:(UIActionSheet *)sheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    NSArray *actions = _menuActions;
    _menuActions = nil;
    if (!actions || buttonIndex < 0 || buttonIndex >= (NSInteger)actions.count) return;   // cancel
    [self sendGameAction:actions[buttonIndex]];
}

- (void)sendGameAction:(NSString *)action {
    if (_engineMode) {
        BOOL abort = [action isEqualToString:@"abort"];
        [self finishEngineGameWithStatus:abort ? @"aborted" : @"resign"
                                  winner:abort ? nil : (_iAmWhite ? @"black" : @"white")];
        return;
    }
    NSString *endpoint = [NSString stringWithFormat:@"/api/board/game/%@/%@", _gameId, action];
    [[LCSAPIClient shared] POST:endpoint
                     parameters:nil
                     completion:^(NSDictionary *json, NSError *error) {
        NSString *serverError = [json isKindOfClass:[NSDictionary class]] ? json[@"error"] : nil;
        if (error || serverError) {
            _statusLabel.text = serverError ? serverError : @"Action failed";
            [LCSSound playError];
        }
    }];
}

#pragma mark - Game over

- (NSString *)resultText {
    NSString *s = _status;
    NSString *who = [_winner isEqualToString:@"white"] ? @"White wins"
                  : [_winner isEqualToString:@"black"] ? @"Black wins" : nil;
    NSString *how;
    if ([s isEqualToString:@"mate"]) how = @"Checkmate";
    else if ([s isEqualToString:@"resign"]) how = @"Resignation";
    else if ([s isEqualToString:@"stalemate"]) how = @"Stalemate";
    else if ([s isEqualToString:@"timeout"] || [s isEqualToString:@"outoftime"]) how = @"Time out";
    else if ([s isEqualToString:@"draw"]) how = @"Draw";
    else if ([s isEqualToString:@"aborted"] || [s isEqualToString:@"noStart"]) how = @"Game aborted";
    else how = @"Game over";
    return who ? [NSString stringWithFormat:@"%@\n%@", how, who] : how;
}

- (void)gameEnded {
    _boardView.interactive = NO;
    [_boardView clearPremove];
    _statusLabel.text = [[self resultText] stringByReplacingOccurrencesOfString:@"\n" withString:@" - "];
    if (_gameOverShown) return;
    _gameOverShown = YES;
    // Only for games that ended while watching, not when opening a finished one.
    if (_sawRunning) [LCSSound playDong];
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"Game Over"
                                                    message:[self resultText]
                                                   delegate:self
                                          cancelButtonTitle:@"Back to lobby"
                                          otherButtonTitles:@"Stay", nil];
    [alert show];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == alertView.cancelButtonIndex) {
        [self.navigationController popViewControllerAnimated:YES];
    }
}

@end
