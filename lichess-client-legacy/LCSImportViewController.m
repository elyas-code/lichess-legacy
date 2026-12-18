//
//  LCSImportViewController.m
//  lichess-client-legacy
//

#import "LCSImportViewController.h"
#import "LCSStudyViewController.h"
#import "LCSAPIClient.h"
#import "LCSPGN.h"

#pragma mark - Recent games list

@interface LCSRecentGamesViewController : UITableViewController {
    NSArray *_games;       // dictionaries: label, pgn
    NSString *_message;
}
@end

@implementation LCSRecentGamesViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Recent Games";
    _message = @"Loading...";
    [[LCSAPIClient shared] GET:@"/api/account" parameters:nil completion:^(NSDictionary *json, NSError *error) {
        NSString *ident = [json isKindOfClass:[NSDictionary class]] ? json[@"id"] : nil;
        if (!ident.length) {
            _message = @"Sign in to see your games";
            [self.tableView reloadData];
            return;
        }
        NSDictionary *p = [NSDictionary dictionaryWithObjectsAndKeys:
                           @"20", @"max", @"true", @"pgnInJson", @"false", @"clocks", @"false", @"evals", nil];
        [[LCSAPIClient shared] GETText:[NSString stringWithFormat:@"/api/games/user/%@", ident]
                            parameters:p
                                accept:@"application/x-ndjson"
                            completion:^(NSString *text, NSString *err) {
            if (!text) { _message = err; [self.tableView reloadData]; return; }
            NSMutableArray *games = [NSMutableArray array];
            for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
                if (line.length < 2) continue;
                NSDictionary *g = [NSJSONSerialization JSONObjectWithData:[line dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
                if (![g isKindOfClass:[NSDictionary class]] || ![g[@"pgn"] isKindOfClass:[NSString class]]) continue;
                NSString *w = g[@"players"][@"white"][@"user"][@"name"] ? g[@"players"][@"white"][@"user"][@"name"] : @"Anonymous";
                NSString *b = g[@"players"][@"black"][@"user"][@"name"] ? g[@"players"][@"black"][@"user"][@"name"] : @"Stockfish / anon";
                NSString *res = g[@"winner"] ? ([g[@"winner"] isEqualToString:@"white"] ? @"1-0" : @"0-1") : @"1/2-1/2";
                if ([g[@"status"] isEqualToString:@"started"]) res = @"*";
                [games addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                                  [NSString stringWithFormat:@"%@ vs %@", w, b], @"label",
                                  [NSString stringWithFormat:@"%@  %@", res, g[@"speed"] ? g[@"speed"] : @""], @"detail",
                                  g[@"pgn"], @"pgn", nil]];
            }
            _games = games;
            _message = games.count ? nil : @"No games found";
            [self.tableView reloadData];
        }];
    }];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    return _games.count ? (NSInteger)_games.count : 1;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"g"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"g"];
    if (_games.count) {
        NSDictionary *g = [_games objectAtIndex:ip.row];
        cell.textLabel.text = g[@"label"];
        cell.detailTextLabel.text = g[@"detail"];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        cell.textLabel.text = _message;
        cell.detailTextLabel.text = nil;
        cell.accessoryType = UITableViewCellAccessoryNone;
    }
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (!_games.count) return;
    NSString *err = nil;
    LCSPGN *pgn = [LCSPGN parse:[[_games objectAtIndex:ip.row] objectForKey:@"pgn"] error:&err];
    if (!pgn) {
        [[[UIAlertView alloc] initWithTitle:@"Can't open game" message:err delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil] show];
        return;
    }
    [self.navigationController pushViewController:[[LCSStudyViewController alloc] initWithGame:pgn] animated:YES];
}

@end

#pragma mark - Import screen

@interface LCSImportViewController () <UITextFieldDelegate> {
    UITextView *_pgnView;
    UITextField *_idField;
    UILabel *_status;
}
@end

@implementation LCSImportViewController

- (UIButton *)buttonWithTitle:(NSString *)title action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeRoundedRect];
    [b setTitle:title forState:UIControlStateNormal];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Study a Game";
    self.view.backgroundColor = [UIColor colorWithWhite:0.93f alpha:1.0f];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissKeyboard)];
    tap.cancelsTouchesInView = NO;
    [self.view addGestureRecognizer:tap];
    self.view.autoresizesSubviews = NO;

    UILabel *l1 = [[UILabel alloc] initWithFrame:CGRectMake(10, 6, 300, 20)];
    l1.backgroundColor = [UIColor clearColor];
    l1.font = [UIFont boldSystemFontOfSize:13];
    l1.text = @"Paste a PGN or move list";
    [self.view addSubview:l1];

    _pgnView = [[UITextView alloc] initWithFrame:CGRectMake(10, 28, 300, 120)];
    _pgnView.font = [UIFont fontWithName:@"Courier" size:12];
    _pgnView.autocorrectionType = UITextAutocorrectionTypeNo;
    _pgnView.autocapitalizationType = UITextAutocapitalizationTypeNone;
    [self.view addSubview:_pgnView];

    UIButton *open = [self buttonWithTitle:@"Open PGN" action:@selector(openPGN)];
    open.frame = CGRectMake(10, 152, 145, 36);
    [self.view addSubview:open];
    UIButton *clear = [self buttonWithTitle:@"Clear" action:@selector(clearPGN)];
    clear.frame = CGRectMake(165, 152, 145, 36);
    [self.view addSubview:clear];

    UILabel *l2 = [[UILabel alloc] initWithFrame:CGRectMake(10, 196, 300, 20)];
    l2.backgroundColor = [UIColor clearColor];
    l2.font = [UIFont boldSystemFontOfSize:13];
    l2.text = @"Or import from Lichess (game id or link)";
    [self.view addSubview:l2];

    _idField = [[UITextField alloc] initWithFrame:CGRectMake(10, 218, 300, 31)];
    _idField.borderStyle = UITextBorderStyleRoundedRect;
    _idField.placeholder = @"lichess.org/abcd1234";
    _idField.autocorrectionType = UITextAutocorrectionTypeNo;
    _idField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _idField.returnKeyType = UIReturnKeyGo;
    _idField.delegate = self;
    [self.view addSubview:_idField];

    UIButton *imp = [self buttonWithTitle:@"Import Game" action:@selector(importFromLichess)];
    imp.frame = CGRectMake(10, 254, 145, 36);
    [self.view addSubview:imp];
    UIButton *recent = [self buttonWithTitle:@"My Recent Games" action:@selector(showRecent)];
    recent.frame = CGRectMake(165, 254, 145, 36);
    [self.view addSubview:recent];

    _status = [[UILabel alloc] initWithFrame:CGRectMake(10, 298, 300, 40)];
    _status.backgroundColor = [UIColor clearColor];
    _status.font = [UIFont systemFontOfSize:13];
    _status.numberOfLines = 2;
    _status.textColor = [UIColor darkGrayColor];
    [self.view addSubview:_status];
}

- (BOOL)textFieldShouldReturn:(UITextField *)tf {
    [tf resignFirstResponder];
    [self importFromLichess];
    return YES;
}

- (void)dismissKeyboard { [self.view endEditing:YES]; }

- (void)clearPGN { _pgnView.text = @""; _status.text = nil; }

- (void)openGameFromText:(NSString *)text {
    NSString *err = nil;
    LCSPGN *pgn = [LCSPGN parse:text error:&err];
    if (!pgn) { _status.text = err; return; }
    _status.text = nil;
    [self.navigationController pushViewController:[[LCSStudyViewController alloc] initWithGame:pgn] animated:YES];
}

- (void)openPGN {
    [self.view endEditing:YES];
    [self openGameFromText:_pgnView.text];
}

- (void)importFromLichess {
    [self.view endEditing:YES];
    NSString *gid = [LCSPGN lichessGameIdFromString:_idField.text];
    if (!gid) { _status.text = @"That doesn't look like a Lichess game id or link."; return; }
    _status.text = @"Downloading...";
    NSDictionary *p = [NSDictionary dictionaryWithObjectsAndKeys:@"false", @"clocks", @"false", @"evals", @"false", @"literate", nil];
    [[LCSAPIClient shared] GETText:[NSString stringWithFormat:@"/game/export/%@", gid]
                        parameters:p accept:@"application/x-chess-pgn"
                        completion:^(NSString *text, NSString *err) {
        if (!text) { _status.text = err; return; }
        _pgnView.text = text;
        [self openGameFromText:text];
    }];
}

- (void)showRecent {
    [self.view endEditing:YES];
    [self.navigationController pushViewController:[[LCSRecentGamesViewController alloc] initWithStyle:UITableViewStylePlain] animated:YES];
}

@end
