//
//  LCSProfileViewController.m
//  lichess-client-legacy
//
//  Created by Elyas Rahimi on 7/5/26.
//  Copyright (c) 2026 Elyas Rahimi. All rights reserved.
//

#import "LCSProfileViewController.h"
#import "LCSAPIClient.h"

@interface LCSProfileViewController () <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSDictionary *profile;

@property (nonatomic, strong) NSArray *sections;
@property (nonatomic, strong) NSDictionary *ratings;
@property (nonatomic, strong) NSDictionary *perfs;
@property (nonatomic, strong) NSDictionary *count;
@property (nonatomic, strong) NSDictionary *playTime;

@end

@implementation LCSProfileViewController

- (void)viewDidLoad
{
    [super viewDidLoad];

    self.title = @"Profile";
    self.view.backgroundColor = [UIColor whiteColor];

    self.sections = @[@"Account", @"Ratings", @"Statistics", @"Time", @"Links"];

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleGrouped];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

    [self.view addSubview:self.tableView];

    [self loadAccount];
}

#pragma mark - API

- (void)loadAccount
{
    [[LCSAPIClient shared] GET:@"/api/account"
                     parameters:nil
                     completion:^(NSDictionary *json, NSError *error) {

        dispatch_async(dispatch_get_main_queue(), ^{

            if (error || ![json isKindOfClass:[NSDictionary class]]) {
                self.profile = nil;
                [self.tableView reloadData];
                return;
            }

            self.profile = json;
            self.perfs = json[@"perfs"];
            self.count = json[@"count"];
            self.playTime = json[@"playTime"];

            [self.tableView reloadData];
        });
    }];
}

#pragma mark - Helpers

- (BOOL)isLoggedIn
{
    return (self.profile != nil && self.profile[@"username"] != nil);
}

- (NSString *)safe:(id)obj
{
    if (!obj || obj == [NSNull null]) return @"";
    return [obj description];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
    return self.profile ? self.sections.count : 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    if (!self.profile) return 1;

    switch (section) {
        case 0: return 5; // account
        case 1: return 6; // ratings
        case 2: return 5; // stats
        case 3: return 2; // time
        case 4: return 1; // link
    }
    return 0;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
    if (!self.profile) return nil;
    return self.sections[section];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"cell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"cell"];
    }

    if (!self.profile) {
        cell.textLabel.text = @"Not signed in";
        cell.detailTextLabel.text = @"";
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }

    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    NSDictionary *perfs = self.perfs;
    NSDictionary *count = self.count;

    switch (indexPath.section) {

        case 0: {
            switch (indexPath.row) {
                case 0:
                    cell.textLabel.text = @"Username";
                    cell.detailTextLabel.text = [self safe:self.profile[@"username"]];
                    break;
                case 1:
                    cell.textLabel.text = @"Real Name";
                    cell.detailTextLabel.text = [self safe:self.profile[@"profile"][@"realName"]];
                    break;
                case 2:
                    cell.textLabel.text = @"Bio";
                    cell.detailTextLabel.text = [self safe:self.profile[@"profile"][@"bio"]];
                    break;
                case 3:
                    cell.textLabel.text = @"Country";
                    cell.detailTextLabel.text = [self safe:self.profile[@"profile"][@"flag"]];
                    break;
                case 4:
                    cell.textLabel.text = @"ID";
                    cell.detailTextLabel.text = [self safe:self.profile[@"id"]];
                    break;
            }
        } break;

        case 1: {
            NSArray *keys = @[@"bullet", @"blitz", @"rapid", @"classical", @"correspondence", @"puzzle"];
            NSString *key = keys[indexPath.row];
            NSDictionary *p = perfs[key];

            cell.textLabel.text = key.capitalizedString;

            if (p) {
                cell.detailTextLabel.text =
                    [NSString stringWithFormat:@"%@ (%@ games)",
                        [self safe:p[@"rating"]],
                        [self safe:p[@"games"]]];
            }
        } break;

        case 2: { 
            switch (indexPath.row) {
                case 0:
                    cell.textLabel.text = @"Games";
                    cell.detailTextLabel.text = [self safe:count[@"all"]];
                    break;
                case 1:
                    cell.textLabel.text = @"Wins";
                    cell.detailTextLabel.text = [self safe:count[@"win"]];
                    break;
                case 2:
                    cell.textLabel.text = @"Losses";
                    cell.detailTextLabel.text = [self safe:count[@"loss"]];
                    break;
                case 3:
                    cell.textLabel.text = @"Draws";
                    cell.detailTextLabel.text = [self safe:count[@"draw"]];
                    break;
                case 4:
                    cell.textLabel.text = @"Rated";
                    cell.detailTextLabel.text = [self safe:count[@"rated"]];
                    break;
            }
        } break;

        case 3: { 
            switch (indexPath.row) {
                case 0:
                    cell.textLabel.text = @"Total Play";
                    cell.detailTextLabel.text =
                        [NSString stringWithFormat:@"%@ sec",
                         [self safe:self.playTime[@"total"]]];
                    break;
                case 1:
                    cell.textLabel.text = @"TV";
                    cell.detailTextLabel.text =
                        [NSString stringWithFormat:@"%@ sec",
                         [self safe:self.playTime[@"tv"]]];
                    break;
            }
        } break;

        case 4: {
            cell.textLabel.text = @"Open Profile";
            cell.detailTextLabel.text = @"lichess.org";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleBlue;
        } break;
    }

    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    if (!self.profile) return;

    if (indexPath.section == 4) {
        NSString *urlString = self.profile[@"url"];
        if (urlString) {
            NSURL *url = [NSURL URLWithString:urlString];
            if (url) {
                [[UIApplication sharedApplication] openURL:url];
            }
        }
    }
}

@end