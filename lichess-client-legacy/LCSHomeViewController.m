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

@interface LCSHomeViewController () {
    UITableView *_tableView;
    NSArray *_quickTimes;
    NSArray *_activeGames;
}
@end

@implementation LCSHomeViewController

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = @"Play";

    _quickTimes = @[@"1+0", @"2+1", @"3+0", @"3+2", @"5+0", @"10+0"];
    _activeGames = @[];

    [self setupTable];
    [self loadActiveGames];
    [self setupNavigationBarItems];
}

- (void)setupNavigationBarItems {
    UIImage *profileImage = [UIImage imageNamed:@"lichess.png"];
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.frame = CGRectMake(0, 0, 32, 32);
    button.contentMode = UIViewContentModeScaleAspectFill;

    if (profileImage) {
        [button setBackgroundImage:profileImage forState:UIControlStateNormal];
        button.layer.cornerRadius = 16;
        button.layer.masksToBounds = YES;
    } else {
        [button setTitle:@"P" forState:UIControlStateNormal];
    }

    [button addTarget:self
               action:@selector(didTapProfileButton)
     forControlEvents:UIControlEventTouchUpInside];

    UIBarButtonItem *item = [[UIBarButtonItem alloc] initWithCustomView:button];
    self.navigationItem.rightBarButtonItem = item;
}

- (void)didTapProfileButton {
    // Native action-sheet style menu.
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:nil
                                                                    message:nil
                                                             preferredStyle:UIAlertControllerStyleActionSheet];

    __weak typeof(self) weakSelf = self;

    [menu addAction:[UIAlertAction actionWithTitle:@"Profile"
                                             style:UIAlertActionStyleDefault
                                           handler:^(__unused UIAlertAction *action) {
        LCSProfileViewController *vc = [LCSProfileViewController new];
        [weakSelf.navigationController pushViewController:vc animated:YES];
    }]];

    [menu addAction:[UIAlertAction actionWithTitle:@"Settings"
                                             style:UIAlertActionStyleDefault
                                           handler:^(__unused UIAlertAction *action) {
        LCSSettingsViewController *vc = [LCSSettingsViewController new];
        [weakSelf.navigationController pushViewController:vc animated:YES];
    }]];

    [menu addAction:[UIAlertAction actionWithTitle:@"Cancel"
                                             style:UIAlertActionStyleCancel
                                           handler:nil]];

    // iPad popover support.
    menu.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;

    [self presentViewController:menu animated:YES completion:nil];
}

- (void)setupTable {
    _tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleGrouped];
    _tableView.delegate = (id<UITableViewDelegate>)self;
    _tableView.dataSource = (id<UITableViewDataSource>)self;
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    
    [self.view addSubview:_tableView];
}

- (void)loadActiveGames {
    [[LCSAPIClient shared] GET:@"/api/account/playing"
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

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 3;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return _quickTimes.count;
    if (section == 1) return _activeGames.count;
    if (section == 2) return 1;
    return 0;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"Quick Play";
    if (section == 1) return @"Active Games";
    if (section == 2) return @"Lobby";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    
    static NSString *cellId = @"cell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellId];
    
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellId];
    }
    
    if (indexPath.section == 0) {
        cell.textLabel.text = _quickTimes[indexPath.row];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    
    if (indexPath.section == 1) {
        NSDictionary *game = _activeGames[indexPath.row];
        
        cell.textLabel.text = [NSString stringWithFormat:@"%@ vs %@",
                               game[@"white"][@"name"],
                               game[@"black"][@"name"]];
    }
    
    if (indexPath.section == 2) {
        cell.textLabel.text = @"Browse Lobby";
    }
    
    return cell;
}

#pragma mark - Tap handling

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    
    // Quick play
    if (indexPath.section == 0) {
        NSString *tc = _quickTimes[indexPath.row];
        [self createSeek:tc];
    }
    
    // Active game
    if (indexPath.section == 1) {
        
        NSDictionary *game = _activeGames[indexPath.row];
        
        NSString *gameId = game[@"gameId"];
        
        if (!gameId) {
            NSLog(@"No gameId found in: %@", game);
            return;
        }
        
        LCSGameViewController *vc =
        [[LCSGameViewController alloc] initWithGameId:gameId];
        
        [self.navigationController pushViewController:vc animated:YES];
    }
    
    // Lobby
    if (indexPath.section == 2) {
        NSLog(@"Lobby tapped");
    }
}

#pragma mark - Actions

- (void)createSeek:(NSString *)tc {
    
    NSArray *parts = [tc componentsSeparatedByString:@"+"];
    
    NSInteger minutes = [[parts objectAtIndex:0] integerValue];
    NSInteger increment = (parts.count > 1) ? [[parts lastObject] integerValue] : 0;
    
    NSInteger seconds = minutes * 60;
    
    // Official Board API params:
    // - time: minutes
    // - increment: seconds
    // - rated: boolean
    NSInteger timeMinutes = minutes;
    NSInteger incrementSeconds = increment;

    NSDictionary *params = @{
                             @"rated": @"false",
                             @"time": [NSString stringWithFormat:@"%ld", (long)timeMinutes],
                             @"increment": [NSString stringWithFormat:@"%ld", (long)incrementSeconds]
                             };

    NSLog(@"SEEK REQUEST (official params): %@", params);

    // Legacy code path: still using POST directly for now; matchmaking result will be handled
    // by the authoritative /api/stream/event SSE in LCSAPIClient once the app starts the stream.
    // Prefer using -seekGameWithClock:... in LCSAPIClient for full real-time behavior.
    [[LCSAPIClient shared] POST:@"/api/board/seek"
                     parameters:params
                     completion:^(NSDictionary *json, NSError *error) {
                         NSLog(@"SEEK RESPONSE: %@", json);
                         NSLog(@"SEEK ERROR: %@", error);
                     }];
}
@end