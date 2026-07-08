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
@property (nonatomic, strong) UITextField *codeField;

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
    if (section == 0)
        return 1;

    return 2;
}


- (NSString *)tableView:(UITableView *)tableView
titleForHeaderInSection:(NSInteger)section
{
    if (section == 0)
        return @"Lichess OAuth";

    return @"Manual Code";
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
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;

    } else {

        if (indexPath.row == 0) {

            self.codeField =
            [[UITextField alloc]
             initWithFrame:CGRectMake(15, 8, 280, 30)];

            self.codeField.placeholder = @"OAuth code";
            self.codeField.clearButtonMode =
            UITextFieldViewModeWhileEditing;

            [cell.contentView addSubview:self.codeField];

        } else {

            cell.textLabel.text = @"Submit Code";
            cell.accessoryType =
            UITableViewCellAccessoryDisclosureIndicator;

        }
    }


    return cell;
}


- (void)tableView:(UITableView *)tableView
didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{

NSLog(@"Selected section %ld row %ld",
          (long)indexPath.section,
          (long)indexPath.row);

    if (indexPath.section == 0) {

        [self openOAuth];

    } else if (indexPath.row == 1) {

        [self submitCode];

    }

    [tableView deselectRowAtIndexPath:indexPath animated:YES];
}


#pragma mark - OAuth


- (void)openOAuth
{
    NSString *baseURL = [[LCSAPIClient shared] baseURL].absoluteString;

    NSString *scope =
    @"preference:read "
    "preference:write "
    "email:read "
    "challenge:read "
    "challenge:write "
    "follow:read "
    "follow:write "
    "study:read "
    "study:write "
    "msg:write "
    "board:play";

    NSString *encodedScope =
[scope stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding];


    NSString *oauthURL =
    [NSString stringWithFormat:
     @"%@/oauth?"
     "response_type=code&"
     "client_id=lichess-ios-legacy&"
     "redirect_uri=com.elyasrahimi.lichess-client-legacy://oauth/callback&"
     "scope=%@",
     baseURL,
     encodedScope];


    NSURL *url = [NSURL URLWithString:oauthURL];

    if (url) {
        [[UIApplication sharedApplication] openURL:url];
    }
}

- (void)submitCode
{
    NSString *code = self.codeField.text;

    [LCSAPIClient authenticateWithCode:code
                         completion:^(BOOL success) {

    dispatch_async(dispatch_get_main_queue(), ^{

        if (success) {

            NSLog(@"Logged in!");

            [self.navigationController popViewControllerAnimated:YES];

            [[NSNotificationCenter defaultCenter]
             postNotificationName:@"LCSLoginChanged"
             object:nil];

        } else {

            NSLog(@"Login failed");

        }

    });

}];
}


@end