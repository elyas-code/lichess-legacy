//
//  LCSHomeViewController.m
//  lichess-client-legacy
//
//  Created by Elyas Rahimi on 7/5/26.
//  Copyright (c) 2026 Elyas Rahimi. All rights reserved.
//

#import "LCSHomeViewController.h"
#import "LCSAPIClient.h"
#import "LCSGameViewController.h"
#import "LCSProfileViewController.h"
#import "LCSSettingsViewController.h"
#import "LCSLoginViewController.h"
#import "LCSPuzzleViewController.h"
#import "LCSImportViewController.h"
#import <AVFoundation/AVFoundation.h>

@interface LCSHomeViewController () {
    UITableView *_tableView;
    NSArray *_quickTimes;
    NSArray *_activeGames;

    BOOL _loggedIn;
    BOOL _isSeeking;
    NSIndexPath *_seekingIndexPath;
    NSIndexPath *_pendingRatedIndexPath;   // rated seek waiting for confirmation
    AVAudioPlayer *_gameFoundSound;
}
@end

@implementation LCSHomeViewController

- (void)actionSheet:(UIActionSheet *)actionSheet
clickedButtonAtIndex:(NSInteger)buttonIndex {

    if (actionSheet.tag == 77) {
        if (buttonIndex != actionSheet.cancelButtonIndex) [self startStockfishGameAtLevel:buttonIndex + 1];
        return;
    }
    if (actionSheet.tag == 78) {
        if (buttonIndex != actionSheet.cancelButtonIndex) {
            [self.navigationController pushViewController:
                [[LCSGameViewController alloc] initWithEngineLevel:buttonIndex + 1] animated:YES];
        }
        return;
    }

    if (_loggedIn) {
        
        if (buttonIndex == 0) {
            
            [self signOut];
            
        } else if (buttonIndex == 1) {
            
            LCSProfileViewController *vc = [LCSProfileViewController new];
            [self.navigationController pushViewController:vc animated:YES];
            
        } else if (buttonIndex == 2) {
            
            LCSSettingsViewController *vc = [LCSSettingsViewController new];
            [self.navigationController pushViewController:vc animated:YES];
            
        }
        
    } else {

        if (buttonIndex == 0) {
            LCSLoginViewController *vc = [LCSLoginViewController new];
            [self.navigationController pushViewController:vc animated:YES];
        } else if (buttonIndex == 1) {
            LCSSettingsViewController *vc = [LCSSettingsViewController new];
            [self.navigationController pushViewController:vc animated:YES];
        }

    }
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = @"Home";

    [[NSNotificationCenter defaultCenter]
     addObserver:self
     selector:@selector(loginChanged:)
     name:@"LCSLoginChanged"
     object:nil];
    
    [[NSNotificationCenter defaultCenter]
     addObserver:self
     selector:@selector(gameStarted:)
     name:LCSAPIClientGameStartNotification
     object:nil];
    
    // The Lichess Board API refuses bullet and blitz seeks ("Invalid time control"):
    // real-time games need an estimated duration of at least 8 minutes (rapid/classical).
    _quickTimes = @[@"10+0", @"10+5", @"15+10", @"30+0"];
    _activeGames = @[];
    
    NSString *soundPath = [[NSBundle mainBundle] pathForResource:@"bong"
                                                          ofType:@"mp3"];
    
    if (soundPath) {
        NSURL *soundURL = [NSURL fileURLWithPath:soundPath];
        
        _gameFoundSound = [[AVAudioPlayer alloc] initWithContentsOfURL:soundURL
                                                                 error:nil];
        [_gameFoundSound prepareToPlay];
    }

    [self setupTable];
    [self checkAuthentication];
    [self setupNavigationBarItems];
}

- (void)loginChanged:(NSNotification *)notification
{
    [self checkAuthentication];
}

- (void)checkAuthentication {

    NSString *token = [[NSUserDefaults standardUserDefaults]
                       stringForKey:@"lcs_access_token"];

    if (token.length == 0) {
        _loggedIn = NO;
        _activeGames = @[];

        [self setupNavigationBarItems];
        [_tableView reloadData];
        return;
    }

    [[LCSAPIClient shared] GET:@"api/account"
                    parameters:nil
                    completion:^(NSDictionary *json, NSError *error) {

        dispatch_async(dispatch_get_main_queue(), ^{

            if (!error && json[@"id"]) {

                _loggedIn = YES;
                [self loadActiveGames];

            } else {

                _loggedIn = NO;
                _activeGames = @[];

                // Token is no longer valid.
                [[NSUserDefaults standardUserDefaults]
                    removeObjectForKey:@"lcs_access_token"];
                [[NSUserDefaults standardUserDefaults] synchronize];
            }

            [self setupNavigationBarItems];
            [_tableView reloadData];
        });
    }];
}

- (void)setupNavigationBarItems {

    UIBarButtonItem *menuItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAction
                                                      target:self
                                                      action:@selector(didTapProfileButton)];

    self.navigationItem.rightBarButtonItem = menuItem;
}

- (void)didTapProfileButton {

    UIActionSheet *menu;

    if (_loggedIn) {

        menu = [[UIActionSheet alloc]
                initWithTitle:nil
                delegate:self
                cancelButtonTitle:@"Cancel"
                destructiveButtonTitle:@"Sign Out"
                otherButtonTitles:@"Profile",
                @"Settings",
                nil];
        
    } else {

        menu = [[UIActionSheet alloc]
                initWithTitle:nil
                delegate:self
                cancelButtonTitle:@"Cancel"
                destructiveButtonTitle:nil
                otherButtonTitles:@"Sign In",
                                  @"Settings",
                                  nil];
    }

    [menu showInView:self.view];
}

- (void)setupTable {
    _tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleGrouped];
    _tableView.delegate = (id<UITableViewDelegate>)self;
    _tableView.dataSource = (id<UITableViewDataSource>)self;
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    
    [self.view addSubview:_tableView];
}

- (void)loadActiveGames {
    [[LCSAPIClient shared] GET:@"api/account/playing"
                    parameters:nil
                    completion:^(NSDictionary *json, NSError *error) {
                        
                        if (!error) {
                            _activeGames = json[@"nowPlaying"];
                            
                            dispatch_async(dispatch_get_main_queue(), ^{
                                [_tableView reloadData];
                            });
                        }
                    }];
}

#pragma mark - Table

// Extra sections after the original ones: Puzzles, Play Stockfish (online when signed in, offline always), Study.
- (NSInteger)extraBase { return _loggedIn ? 3 : 2; }

- (NSString *)extraKindForSection:(NSInteger)section {
    NSInteger i = section - [self extraBase];
    if (i < 0) return nil;
    if (i == 0) return @"puzzles";
    return i == 1 ? @"stockfish" : (i == 2 ? @"study" : nil);
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return [self extraBase] + 3;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {

    NSString *extra = [self extraKindForSection:section];
    if (extra) {
        if ([extra isEqualToString:@"stockfish"]) return _loggedIn ? 2 : 1;   // online + offline
        return [extra isEqualToString:@"puzzles"] ? 2 : 1;
    }

    if (section == 0)
        return _quickTimes.count;

    if (_loggedIn) {
        if (section == 1) return _activeGames.count;
        if (section == 2) return 1;
    } else {
        if (section == 1) return 1;
    }

    return 0;
}

- (NSString *)tableView:(UITableView *)tableView
titleForHeaderInSection:(NSInteger)section {

    NSString *extra = [self extraKindForSection:section];
    if (extra) {
        if ([extra isEqualToString:@"puzzles"]) return @"Puzzles";
        if ([extra isEqualToString:@"stockfish"]) return @"Play the Computer";
        return @"Study";
    }

    if (_loggedIn) {
        if (section == 0) return @"Quick Play";
        if (section == 1) return @"Active Games";
        if (section == 2) return @"Offline";
    } else {
        if (section == 0) return @"Quick Play";
        if (section == 1) return @"Offline";
    }

    return nil;
}

// Casual / Rated switch, shown in the Quick Play header (casual is the default).
- (BOOL)ratedSeeks {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"lcs_rated_seeks"];
}

- (void)ratedSwitchChanged:(UISegmentedControl *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:(sender.selectedSegmentIndex == 1) forKey:@"lcs_rated_seeks"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    if (section != 0 || !_loggedIn || [self extraKindForSection:section]) return nil;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, tableView.bounds.size.width, 44)];
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(20, 10, 150, 24)];
    label.text = @"Quick Play";
    label.backgroundColor = [UIColor clearColor];
    label.font = [UIFont boldSystemFontOfSize:17];
    label.textColor = [UIColor colorWithRed:0.30 green:0.34 blue:0.42 alpha:1];
    label.shadowColor = [UIColor whiteColor];
    label.shadowOffset = CGSizeMake(0, 1);
    [header addSubview:label];
    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"Casual", @"Rated"]];
    seg.frame = CGRectMake(tableView.bounds.size.width - 20 - 150, 8, 150, 28);
    seg.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    seg.selectedSegmentIndex = [self ratedSeeks] ? 1 : 0;
    [seg addTarget:self action:@selector(ratedSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    [header addSubview:seg];
    return header;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (section == 0 && _loggedIn && ![self extraKindForSection:section]) return 44;
    return 30;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    
    static NSString *cellId = @"cell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellId];
    
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellId];
    }

    NSString *extra = [self extraKindForSection:indexPath.section];
    if (extra) {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        if ([extra isEqualToString:@"puzzles"]) cell.textLabel.text = indexPath.row == 0 ? @"Daily Puzzle" : @"Puzzle Trainer";
        else if ([extra isEqualToString:@"stockfish"]) cell.textLabel.text = (_loggedIn && indexPath.row == 0) ? @"Play Stockfish (10+0, casual)" : @"Play Stockfish Offline";
        else cell.textLabel.text = @"Analyze a Game";
        return cell;
    }
    
    if (indexPath.section == 0) {
        
        if (_isSeeking &&
            [_seekingIndexPath isEqual:indexPath]) {
            
            cell.textLabel.text = @"Cancel Seek";
            cell.accessoryType = UITableViewCellAccessoryNone;
            
        } else {
            
            cell.textLabel.text = _quickTimes[indexPath.row];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
    }
    if (_loggedIn && indexPath.section == 1) {
        NSDictionary *game = _activeGames[indexPath.row];

        cell.textLabel.text = [NSString stringWithFormat:@"%@ vs %@",
                           game[@"white"][@"name"],
                           game[@"black"][@"name"]];
    }
    else if (!_loggedIn && indexPath.section == 1) {
        cell.textLabel.text = @"Open Offline Board";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    
    if (indexPath.section == 2) {
        // cell.textLabel.text = @"Browse Lobby";
        cell.textLabel.text = @"Open Offline Board";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    
    }
    
    return cell;
}

#pragma mark - Tap handling

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    
    [tableView deselectRowAtIndexPath:indexPath animated:YES];

    NSString *extra = [self extraKindForSection:indexPath.section];
    if (extra) {
        if ([extra isEqualToString:@"puzzles"]) {
            [self.navigationController pushViewController:[[LCSPuzzleViewController alloc] initWithDaily:indexPath.row == 0] animated:YES];
        } else if ([extra isEqualToString:@"stockfish"]) {
            BOOL offline = !(_loggedIn && indexPath.row == 0);
            UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"Stockfish level (1 = easiest, 8 = hardest)"
                                                               delegate:self
                                                      cancelButtonTitle:nil
                                                 destructiveButtonTitle:nil
                                                      otherButtonTitles:@"Level 1", @"Level 2", @"Level 3", @"Level 4",
                                                                        @"Level 5", @"Level 6", @"Level 7", @"Level 8", nil];
            sheet.cancelButtonIndex = [sheet addButtonWithTitle:@"Cancel"];
            sheet.tag = offline ? 78 : 77;
            [sheet showInView:self.view];
        } else {
            [self.navigationController pushViewController:[[LCSImportViewController alloc] init] animated:YES];
        }
        return;
    }
    
// Quick play
if (indexPath.section == 0) {
    if (_isSeeking) {
        
        if ([_seekingIndexPath isEqual:indexPath]) {
            
            NSLog(@"Cancelling seek");
            
            [[LCSAPIClient shared] cancelActiveSeek];
            
            _isSeeking = NO;
            _seekingIndexPath = nil;
            
            [_tableView reloadData];
            
        }
        
        return;
    }
    
    if (_loggedIn && [self ratedSeeks]) {
        _pendingRatedIndexPath = indexPath;
        UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"Rated game"
                                                        message:@"This game will change your rating. Start a rated game?"
                                                       delegate:self
                                              cancelButtonTitle:@"Cancel"
                                              otherButtonTitles:@"Play Rated", nil];
        alert.tag = 88;
        [alert show];
        return;
    }
    [self startSeekAtIndexPath:indexPath];
    return;
}

// Active games (only when logged in)
if (_loggedIn && indexPath.section == 1) {

    NSDictionary *game = _activeGames[indexPath.row];

    NSString *gameId = game[@"gameId"];

    if (!gameId) {
        NSLog(@"No gameId found in: %@", game);
        return;
    }

    LCSGameViewController *vc =
        [[LCSGameViewController alloc] initWithGameId:gameId];

    [self.navigationController pushViewController:vc animated:YES];
    return;
}

    // Temporary chess board test
    if ((_loggedIn && indexPath.section == 2) ||
        (!_loggedIn && indexPath.section == 1)) {
        
        LCSGameViewController *vc =
        [[LCSGameViewController alloc] initWithGameId:@"test-game"];
        
        [self.navigationController pushViewController:vc animated:YES];
        
        return;
    }
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (alertView.tag == 88) {
        NSIndexPath *ip = _pendingRatedIndexPath;
        _pendingRatedIndexPath = nil;
        if (buttonIndex != alertView.cancelButtonIndex && ip) [self startSeekAtIndexPath:ip];
    }
}

- (void)startSeekAtIndexPath:(NSIndexPath *)indexPath {
    NSString *tc = _quickTimes[indexPath.row];
    
    _isSeeking = YES;
    _seekingIndexPath = indexPath;
    
    [_tableView reloadData];
    
    [self createSeek:tc];
    
    return;

}

- (void)signOut {
    
    [[NSUserDefaults standardUserDefaults]
     removeObjectForKey:@"lcs_access_token"];
    
    [[NSUserDefaults standardUserDefaults] synchronize];
    
    _loggedIn = NO;
    _activeGames = @[];
    
    [self setupNavigationBarItems];
    [_tableView reloadData];
    
    NSLog(@"Signed out successfully");
}

#pragma mark - Actions

// Lichess's Stockfish AI is always casual and never affects ratings.
- (void)startStockfishGameAtLevel:(NSInteger)level {
    [[LCSAPIClient shared] challengeAIWithLevel:level clock:600 increment:0 color:@"random"
                                     completion:^(NSString *gameId, NSString *message) {
        if (!gameId) {
            [[[UIAlertView alloc] initWithTitle:@"Can't start game" message:message delegate:nil
                              cancelButtonTitle:@"OK" otherButtonTitles:nil] show];
            return;
        }
        LCSGameViewController *vc = [[LCSGameViewController alloc] initWithGameId:gameId];
        [self.navigationController pushViewController:vc animated:YES];
    }];
}

- (void)createSeek:(NSString *)tc {
    
    if (!_loggedIn) {
        UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"Sign In Required"
                        message:@"Please sign in before starting a game."
                        delegate:nil
                        cancelButtonTitle:@"OK"
                        otherButtonTitles:nil];

        [alert show];
        return;
    }
    NSArray *parts = [tc componentsSeparatedByString:@"+"];
    
    NSInteger minutes = [[parts objectAtIndex:0] integerValue];
    NSInteger increment = (parts.count > 1) ? [[parts lastObject] integerValue] : 0;
    
    (void)minutes; // silence unused warning in legacy build
    
    // Official Board API params:
    // - time: minutes
    // - increment: seconds
    // - rated: boolean
    NSInteger timeMinutes = minutes;
    NSInteger incrementSeconds = increment;

    NSDictionary *params = @{
                             @"rated": [self ratedSeeks] ? @"true" : @"false",
                             @"time": [NSString stringWithFormat:@"%ld", (long)timeMinutes],
                             @"increment": [NSString stringWithFormat:@"%ld", (long)incrementSeconds]
                             };

    NSLog(@"SEEK REQUEST (official params): %@", params);

    // Legacy code path: still using POST directly for now; matchmaking result will be handled
    // by the authoritative /api/stream/event SSE in LCSAPIClient once the app starts the stream.
    // Prefer using -seekGameWithClock:... in LCSAPIClient for full real-time behavior.
    [[LCSAPIClient shared] seekGameWithClock:minutes
                                   increment:incrementSeconds
                                       rated:[self ratedSeeks]
                                  completion:^(NSError *error) {
                                      
                                      dispatch_async(dispatch_get_main_queue(), ^{
                                          
                                          if (error) {
                                              
                                              NSLog(@"SEEK ERROR: %@", error);
                                              
                                              _isSeeking = NO;
                                              _seekingIndexPath = nil;
                                              
                                              [_tableView reloadData];
                                              
                                          }
                                          
                                      });
                                      NSLog(@"Parsed TC %@ -> minutes=%ld increment=%ld",
                                            tc,
                                            (long)minutes,
                                            (long)increment);
}];}

- (void)gameStarted:(NSNotification *)notification {

    NSString *gameId = [notification.userInfo objectForKey:LCSAPIClientNotificationGameIdKey];

    dispatch_async(dispatch_get_main_queue(), ^{

        if (_gameFoundSound) {
            [_gameFoundSound stop];
            _gameFoundSound.currentTime = 0;
            [_gameFoundSound play];
        }

        _isSeeking = NO;
        _seekingIndexPath = nil;

        [_tableView reloadData];

        // Open the game that was just matched (unless a game screen is already showing).
        if (gameId.length > 0 &&
            self.navigationController.topViewController == self) {

            LCSGameViewController *vc =
                [[LCSGameViewController alloc] initWithGameId:gameId];
            [self.navigationController pushViewController:vc animated:YES];
        }
    });
}

@end