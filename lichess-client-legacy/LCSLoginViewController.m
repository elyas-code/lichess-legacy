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

    // Keep every row reachable while the keyboard is up.
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardChanged:)
                                                 name:UIKeyboardWillShowNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardChanged:)
                                                 name:UIKeyboardWillHideNotification object:nil];
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)keyboardChanged:(NSNotification *)note
{
    CGFloat h = 0;
    if ([note.name isEqualToString:UIKeyboardWillShowNotification]) {
        CGRect kb = [[note.userInfo objectForKey:UIKeyboardFrameEndUserInfoKey] CGRectValue];
        kb = [self.view convertRect:[self.view.window convertRect:kb fromWindow:nil] fromView:nil];
        h = MAX(0, CGRectGetMaxY(self.view.bounds) - kb.origin.y);
    }
    UIEdgeInsets inset = UIEdgeInsetsMake(0, 0, h, 0);
    self.tableView.contentInset = inset;
    self.tableView.scrollIndicatorInsets = inset;
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView
 numberOfRowsInSection:(NSInteger)section
{
    return section == 0 ? 3 : 1;
}

- (NSString *)tableView:(UITableView *)tableView
titleForHeaderInSection:(NSInteger)section
{
    return section == 0 ? @"Personal API token" : @"Or sign in on lichess.org";
}

- (NSString *)tableView:(UITableView *)tableView
titleForFooterInSection:(NSInteger)section
{
    return section == 0
        ? @"Create a token (board play, challenges, puzzles) on lichess.org, paste it here and tap Save. It is stored on this device only."
        : @"Opens the Lichess login page inside the app. Lichess may block this on iOS 6 (bot check); use a token if it does.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    UITableViewCell *cell =
        [[UITableViewCell alloc]
            initWithStyle:UITableViewCellStyleDefault
          reuseIdentifier:nil];

    if (indexPath.section == 1) {

        cell.textLabel.text = @"Sign in with Lichess";
        cell.accessoryType =
            UITableViewCellAccessoryDisclosureIndicator;

    } else if (indexPath.row == 2) {

        cell.textLabel.text = @"Create a token on lichess.org";
        cell.accessoryType =
            UITableViewCellAccessoryDisclosureIndicator;

    } else if (indexPath.row == 0) {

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

    } else {   // row 1

        cell.textLabel.text = @"Save Token";
        cell.accessoryType =
            UITableViewCellAccessoryDisclosureIndicator;
    }

    return cell;
}

- (void)tableView:(UITableView *)tableView
didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    if (indexPath.section == 1) {

        [self.navigationController pushViewController:[[LCSWebLoginViewController alloc] initForOAuthLogin] animated:YES];

    } else if (indexPath.row == 2) {

        [self openTokenPage];

    } else if (indexPath.row == 1) {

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