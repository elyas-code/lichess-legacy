//
//  LCSSettingsViewController.m
//  lichess-client-legacy
//
//  Created by Elyas Rahimi on 7/5/26.
//  Copyright (c) 2026 Elyas Rahimi. All rights reserved.
//

#import "LCSSettingsViewController.h"
#import "LCSSound.h"
#import "LCSAPIClient.h"

static NSString * const LCSProxyEnabledDefaultsKey = @"lcs_proxy_enabled";
static NSString * const LCSProxyURLDefaultsKey = @"lcs_proxy_url";

@interface LCSSettingsViewController () <
UITableViewDataSource,
UITableViewDelegate,
UITextFieldDelegate>@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UISwitch *proxySwitch;
@property (nonatomic, strong) UISwitch *soundSwitch;
@property (nonatomic, strong) UITextField *proxyURLField;
@property (nonatomic, strong) UILabel *proxyValidationLabel;
@property (nonatomic, assign) BOOL proxyEnabled;
@end

@implementation LCSSettingsViewController

- (void)viewDidLoad
{
    [super viewDidLoad];

    self.view.backgroundColor = [UIColor colorWithWhite:0.95 alpha:1.0];
    self.title = @"Settings";

    self.proxySwitch = [[UISwitch alloc] init];
    [self.proxySwitch addTarget:self action:@selector(proxySwitchChanged:) forControlEvents:UIControlEventValueChanged];

    self.soundSwitch = [[UISwitch alloc] init];
    self.soundSwitch.on = [LCSSound isEnabled];
    [self.soundSwitch addTarget:self action:@selector(soundSwitchChanged:) forControlEvents:UIControlEventValueChanged];

    self.proxyURLField = [[UITextField alloc] initWithFrame:CGRectZero];
    self.proxyURLField.borderStyle = UITextBorderStyleNone;
    self.proxyURLField.background = nil;
    self.proxyURLField.backgroundColor = [UIColor clearColor];
    self.proxyURLField.placeholder = @"Proxy URL (http:// or https://)";
    self.proxyURLField.keyboardType = UIKeyboardTypeURL;
    self.proxyURLField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.proxyURLField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.proxyURLField.delegate = self;
    self.proxyValidationLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.proxyValidationLabel.textColor = [UIColor redColor];
    self.proxyValidationLabel.font = [UIFont systemFontOfSize:13];
    self.proxyValidationLabel.numberOfLines = 0;

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleGrouped];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor colorWithWhite:0.95 alpha:1.0];
    [self.view addSubview:self.tableView];

    [self loadProxySettings];
}

- (BOOL)isValidHTTPOrHTTPSURLString:(NSString *)urlString {
    if (urlString.length == 0) return NO;

    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) return NO;
    if (!url.scheme) return NO;

    NSString *scheme = url.scheme.lowercaseString;
    if (![scheme isEqualToString:@"http"] && ![scheme isEqualToString:@"https"]) return NO;

    if (!url.host.length) return NO;
    return YES;
}

- (void)loadProxySettings {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    BOOL enabled = [d boolForKey:LCSProxyEnabledDefaultsKey];
    NSString *savedURL = [d stringForKey:LCSProxyURLDefaultsKey];

    self.proxyURLField.text = savedURL ?: @"";

    BOOL urlValid = [self isValidHTTPOrHTTPSURLString:savedURL ?: @""];
    if (enabled && !urlValid) {
        enabled = NO;
        [d setBool:NO forKey:LCSProxyEnabledDefaultsKey];
        [d synchronize];
    }

    self.proxyEnabled = enabled;
    [self.proxySwitch setOn:enabled animated:NO];
    [self applyProxyUIForEnabled:enabled];

    if (!enabled) {
        self.proxyValidationLabel.text = @"";
    }

    [self.tableView reloadData];
}

- (void)applyProxyUIForEnabled:(BOOL)enabled {
    self.proxyEnabled = enabled;

    self.proxyURLField.enabled = enabled;
    self.proxyURLField.hidden = !enabled;
    self.proxyValidationLabel.hidden = !enabled;

    if (!enabled) {
        self.proxyValidationLabel.text = @"";
    }

    if (enabled) {
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        NSString *savedURL = [d stringForKey:LCSProxyURLDefaultsKey];
        if (savedURL.length > 0 && (self.proxyURLField.text.length == 0)) {
            self.proxyURLField.text = savedURL;
        }
    }
}

- (void)proxySwitchChanged:(UISwitch *)sw {
    BOOL enabled = sw.isOn;

    if (enabled) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setBool:YES forKey:LCSProxyEnabledDefaultsKey];
    [d synchronize];

    self.proxyValidationLabel.text = @"";
    [self applyProxyUIForEnabled:YES];
    [self.tableView reloadData];

    [[LCSAPIClient shared] refreshBaseURLFromProxySettings];
    }
     else {
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        [d setBool:NO forKey:LCSProxyEnabledDefaultsKey];
        [d synchronize];

        self.proxyValidationLabel.text = @"";
        [self applyProxyUIForEnabled:NO];
        [self.tableView reloadData];

        [[LCSAPIClient shared] refreshBaseURLFromProxySettings];
    }
}

#pragma mark - UITableView

- (void)soundSwitchChanged:(UISwitch *)sw {
    [LCSSound setEnabled:sw.on];
    if (sw.on) [LCSSound playMove];   // a short sample
}

// Section 2 holds the sound switch, below the proxy settings.
static const NSInteger LCSSettingsSoundSection = 2;

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 3;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == LCSSettingsSoundSection)
        return @"Moves, captures, game start and end, low time. Follows the ring/silent switch.";
    return nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    if (section == 0)
        return self.proxyEnabled ? 2 : 1;

    if (section == 1)
        return self.proxyValidationLabel.text.length ? 1 : 0;

    if (section == LCSSettingsSoundSection)
        return 1;

    return 0;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 1) return 44.0f;
    return 44.0f;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == LCSSettingsSoundSection) {
        static NSString *soundCellId = @"SoundToggleCell";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:soundCellId];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:soundCellId];
        }
        cell.textLabel.text = @"Sounds";
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        self.soundSwitch.frame = CGRectMake(0, 0, 51, 31);
        cell.accessoryView = self.soundSwitch;
        return cell;
    }

    if (indexPath.section == 0 && indexPath.row == 0) {
        static NSString *cellId = @"ProxyToggleCell";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellId];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cellId];
        }

        cell.textLabel.text = @"Enable Proxy";
        cell.selectionStyle = UITableViewCellSelectionStyleNone;

        self.proxySwitch.frame = CGRectMake(0, 0, 51, 31);
        cell.accessoryView = self.proxySwitch;
        return cell;
    }

    if (indexPath.section == 0 && indexPath.row == 1) {
    static NSString *cellId = @"ProxyURLCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellId];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                      reuseIdentifier:cellId];
    }

    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    cell.textLabel.text = @"";

    self.proxyURLField.hidden = NO;
    self.proxyURLField.enabled = YES;

    self.proxyURLField.frame = CGRectInset(cell.contentView.bounds, 10.0f, 7.0f);
    self.proxyURLField.autoresizingMask =
        UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

    if (self.proxyURLField.superview != cell.contentView) {
        [self.proxyURLField removeFromSuperview];
        [cell.contentView addSubview:self.proxyURLField];
    }

    return cell;
}

    static NSString *cellId = @"ProxyValidationCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellId];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cellId];
    }

    cell.textLabel.text = @"";
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    self.proxyValidationLabel.hidden = NO;
    self.proxyValidationLabel.frame = CGRectMake(16, 5, cell.contentView.bounds.size.width - 32, 34);
    self.proxyValidationLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;

    BOOL alreadyAdded = NO;
    for (UIView *v in cell.contentView.subviews) {
        if (v == self.proxyValidationLabel) {
            alreadyAdded = YES;
            break;
        }
    }
    if (!alreadyAdded) {
        [cell.contentView addSubview:self.proxyValidationLabel];
    }

    return cell;
}

- (void)textFieldDidEndEditing:(UITextField *)textField
{
    NSString *url = textField.text ?: @"";

    if ([self isValidHTTPOrHTTPSURLString:url]) {
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        [d setObject:url forKey:LCSProxyURLDefaultsKey];
        [d synchronize];

        self.proxyValidationLabel.text = @"";

        if (self.proxyEnabled) {
            [[LCSAPIClient shared] refreshBaseURLFromProxySettings];
        }
    } else if (url.length > 0) {
        self.proxyValidationLabel.text = @"Enter a valid http/https proxy URL.";
    } else {
        self.proxyValidationLabel.text = @"";
    }
}

- (void)didReceiveMemoryWarning
{
    [super didReceiveMemoryWarning];
}

@end


