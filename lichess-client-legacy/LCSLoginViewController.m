//
//  LCSLoginViewController.m
//  lichess-client-legacy
//
//  Created by Elyas Rahimi on 7/5/26.
//  Copyright (c) 2026 Elyas Rahimi. All rights reserved.
//

#import "LCSLoginViewController.h"
#import "LCSAPIClient.h"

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
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView
 numberOfRowsInSection:(NSInteger)section
{
    return 3;
}

- (NSString *)tableView:(UITableView *)tableView
titleForHeaderInSection:(NSInteger)section
{
    return @"Lichess API Token";
}

- (NSString *)tableView:(UITableView *)tableView
titleForFooterInSection:(NSInteger)section
{
    return @"Generate a Personal API Token on Lichess, then paste it here.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    UITableViewCell *cell =
        [[UITableViewCell alloc]
            initWithStyle:UITableViewCellStyleDefault
          reuseIdentifier:nil];

    if (indexPath.row == 0) {

        cell.textLabel.text = @"Get API Token";
        cell.accessoryType =
            UITableViewCellAccessoryDisclosureIndicator;

    } else if (indexPath.row == 1) {

        self.tokenField =
            [[UITextField alloc]
                initWithFrame:CGRectMake(15, 8, 280, 30)];

        self.tokenField.placeholder = @"Personal API Token";
        self.tokenField.autocapitalizationType =
            UITextAutocapitalizationTypeNone;
        self.tokenField.autocorrectionType =
            UITextAutocorrectionTypeNo;
        self.tokenField.clearButtonMode =
            UITextFieldViewModeWhileEditing;

        NSString *savedToken =
            [[NSUserDefaults standardUserDefaults]
                objectForKey:@"lcs_access_token"];

        if (savedToken) {
            self.tokenField.text = savedToken;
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
    if (indexPath.row == 0) {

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
    NSURL *baseURL = [[LCSAPIClient shared] baseURL];

    NSString *urlString =
        [NSString stringWithFormat:@"%@/account/oauth/token",
            [baseURL absoluteString]];

    NSURL *url = [NSURL URLWithString:urlString];

    if (url) {
        [[UIApplication sharedApplication] openURL:url];
    }
}

- (void)saveToken
{
    NSString *token =
        [self.tokenField.text
            stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceAndNewlineCharacterSet]];

    if (token.length == 0) {
        NSLog(@"No token entered.");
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