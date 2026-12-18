//
//  LCSLoginViewController.m
//  lichess-client-legacy
//
//  Created by Elyas Rahimi on 7/5/26.
//  Copyright (c) 2026 Elyas Rahimi. All rights reserved.
//

#import "LCSLoginViewController.h"
#import "LCSAPIClient.h"
#import "LCSWebLoginViewController.h"

@interface LCSLoginViewController () <UITableViewDelegate, UITableViewDataSource>

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UITextField *tokenField;

@end

@implementation LCSLoginViewController

- (void)viewDidLoad
{
    [super viewDidLoad];

    self.title = @"Sign In";

    self.tableView = [[UITableView alloc]
                      initWithFrame:self.view.bounds
                      style:UITableViewStyleGrouped];

    self.tableView.delegate = self;
    self.tableView.dataSource = self;
    self.tableView.autoresizingMask =
        UIViewAutoresizingFlexibleWidth |
        UIViewAutoresizingFlexibleHeight;

    [self.view addSubview:self.tableView];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView
 numberOfRowsInSection:(NSInteger)section
{
    return section == 0 ? 1 : 3;
}

- (NSString *)tableView:(UITableView *)tableView
titleForHeaderInSection:(NSInteger)section
{
    return section == 0 ? @"Sign in on lichess.org" : @"Or use a personal API token";
}

- (NSString *)tableView:(UITableView *)tableView
titleForFooterInSection:(NSInteger)section
{
    return section == 0
        ? @"Opens the Lichess login page inside the app and asks you to allow: play games with the board API, challenge the computer, and read puzzles."
        : @"Create a token (with the same permissions), paste it here and tap Save. It is stored on this device only.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    UITableViewCell *cell =
        [[UITableViewCell alloc]
            initWithStyle:UITableViewCellStyleDefault
          reuseIdentifier:nil];

    if (indexPath.section == 0) {

        cell.textLabel.text = @"Sign in with Lichess";
        cell.accessoryType =
            UITableViewCellAccessoryDisclosureIndicator;

    } else if (indexPath.row == 0) {

        cell.textLabel.text = @"Create a token on lichess.org";
        cell.accessoryType =
            UITableViewCellAccessoryDisclosureIndicator;

    } else if (indexPath.row == 1) {

        self.tokenField =
            [[UITextField alloc]
                initWithFrame:CGRectMake(15, 8, 280, 30)];

        self.tokenField.placeholder = @"Paste API token";
        self.tokenField.secureTextEntry = YES;
        self.tokenField.returnKeyType = UIReturnKeyDone;
        self.tokenField.delegate = (id<UITextFieldDelegate>)self;
        self.tokenField.autocapitalizationType =
            UITextAutocapitalizationTypeNone;
        self.tokenField.autocorrectionType =
            UITextAutocorrectionTypeNo;
        self.tokenField.clearButtonMode =
            UITextFieldViewModeWhileEditing;

        // The saved token is never shown again.
        if ([[NSUserDefaults standardUserDefaults] objectForKey:@"lcs_access_token"]) {
            self.tokenField.placeholder = @"Token saved - paste to replace";
        }

        [cell.contentView addSubview:self.tokenField];

    } else {

        cell.textLabel.text = @"Save Token";
        cell.accessoryType =
            UITableViewCellAccessoryDisclosureIndicator;
    }

    return cell;
}

- (void)tableView:(UITableView *)tableView
didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    if (indexPath.section == 0) {

        [self.navigationController pushViewController:[[LCSWebLoginViewController alloc] initForOAuthLogin] animated:YES];

    } else if (indexPath.row == 0) {

        [self openTokenPage];

    } else if (indexPath.row == 2) {

        [self saveToken];
    }

    [tableView deselectRowAtIndexPath:indexPath
                             animated:YES];
}

#pragma mark - Actions

- (void)openTokenPage
{
    // Prefilled "create personal token" form; the page loads in the app's own web view.
    NSString *urlString =
        @"https://lichess.org/account/oauth/token/create?scopes[]=board:play&scopes[]=challenge:write&scopes[]=puzzle:read&description=Legacy+iOS+client";
    NSURL *url = [NSURL URLWithString:urlString];
    if (url) {
        [self.navigationController pushViewController:
            [[LCSWebLoginViewController alloc] initWithURL:url title:@"Create Token"] animated:YES];
    }
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField
{
    [textField resignFirstResponder];
    return YES;
}

- (void)saveToken
{
    NSString *token =
        [self.tokenField.text
            stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceAndNewlineCharacterSet]];

    if (token.length == 0) {
        [[[UIAlertView alloc] initWithTitle:@"No token"
                                    message:@"Paste your personal API token first."
                                   delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil] show];
        return;
    }

    [LCSAPIClient authenticateWithToken:token
                             completion:^(BOOL success) {

        dispatch_async(dispatch_get_main_queue(), ^{

            if (success) {

                NSLog(@"API token verified.");

                [self.navigationController
                    popViewControllerAnimated:YES];

                [[NSNotificationCenter defaultCenter]
                    postNotificationName:@"LCSLoginChanged"
                                  object:nil];

            } else {

                NSLog(@"Invalid API token.");

                UIAlertView *alert =
                    [[UIAlertView alloc]
                        initWithTitle:@"Invalid Token"
                              message:@"The API token could not be verified."
                             delegate:nil
                    cancelButtonTitle:@"OK"
                    otherButtonTitles:nil];

                [alert show];
            }

        });

    }];
}

@end