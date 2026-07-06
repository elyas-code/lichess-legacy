//
//  LCSProfileViewController.m
//  lichess-client-legacy
//
//  Created by Elyas Rahimi on 7/5/26.
//  Copyright (c) 2026 Elyas Rahimi. All rights reserved.
//

#import "LCSProfileViewController.h"
#import "LCSAPIClient.h"

@interface LCSProfileViewController ()
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *usernameLabel;
@property (nonatomic, strong) UILabel *displayNameLabel;
@end

@implementation LCSProfileViewController

- (void)viewDidLoad
{
    [super viewDidLoad];

    self.view.backgroundColor = [UIColor whiteColor];
    // Use legacy-compatible UIKit APIs (no dynamic system colors/weights).
    self.title = @"Profile";


    CGFloat width = self.view.bounds.size.width;

    self.titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 120, width - 32, 26)];
self.titleLabel.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    self.titleLabel.text = @"Signed out";

    self.usernameLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 160, width - 32, 22)];
    self.usernameLabel.font = [UIFont systemFontOfSize:16];

    self.displayNameLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 190, width - 32, 22)];
    self.displayNameLabel.font = [UIFont systemFontOfSize:16];

    [self.view addSubview:self.titleLabel];
    [self.view addSubview:self.usernameLabel];
    [self.view addSubview:self.displayNameLabel];

    [self loadAccount];
}

- (void)loadAccount
{
    // /api/account returns authenticated account info when logged in.
    // On error/unauth, we must fall back to anonymous/signed-out.
    [[LCSAPIClient shared] GET:@"/api/account"
                     parameters:nil
                     completion:^(NSDictionary *json, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error || !json || ![json isKindOfClass:[NSDictionary class]]) {
                self.titleLabel.text = @"Signed out";
                self.usernameLabel.text = @"";
                self.displayNameLabel.text = @"";
                return;
            }

            // Fallback to anonymous if expected profile fields are not present.
            NSString *username = json[@"username"];
            NSString *displayName = json[@"displayName"] ?: json[@"name"];

            if (username.length == 0 && displayName.length == 0) {
                self.titleLabel.text = @"Signed out";
                self.usernameLabel.text = @"";
                self.displayNameLabel.text = @"";
                return;
            }

            self.titleLabel.text = @"Signed in";
            self.usernameLabel.text = username.length > 0 ? [NSString stringWithFormat:@"Username: %@", username] : @"";
            self.displayNameLabel.text = displayName.length > 0 ? [NSString stringWithFormat:@"Name: %@", displayName] : @"";
        });
    }];
}

- (void)didReceiveMemoryWarning
{
    [super didReceiveMemoryWarning];
}

@end

