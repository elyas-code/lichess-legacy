//
//  LCSSettingsViewController.m
//  lichess-client-legacy
//
//  Created by Elyas Rahimi on 7/5/26.
//  Copyright (c) 2026 Elyas Rahimi. All rights reserved.
//

#import "LCSSettingsViewController.h"
#import "LCSAPIClient.h"

static NSString * const LCSProxyEnabledDefaultsKey = @"lcs_proxy_enabled";
static NSString * const LCSProxyURLDefaultsKey = @"lcs_proxy_url";

@interface LCSSettingsViewController ()
@property (nonatomic, strong) UISwitch *proxySwitch;
@property (nonatomic, strong) UITextField *proxyURLField;
@property (nonatomic, strong) UILabel *proxyValidationLabel;
@end

@implementation LCSSettingsViewController

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.title = @"Settings";

    CGFloat width = self.view.bounds.size.width;

    UILabel *enableLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 120, width - 32 - 120, 30)];
    enableLabel.text = @"Enable Proxy";
    enableLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];

    self.proxySwitch = [[UISwitch alloc] initWithFrame:CGRectMake(width - 16 - 60, 112, 60, 44)];
    [self.proxySwitch addTarget:self action:@selector(proxySwitchChanged:) forControlEvents:UIControlEventValueChanged];

    self.proxyURLField = [[UITextField alloc] initWithFrame:CGRectMake(16, 170, width - 32, 40)];
    self.proxyURLField.borderStyle = UITextBorderStyleRoundedRect;
    self.proxyURLField.placeholder = @"https://proxy.example.com";
    self.proxyURLField.keyboardType = UIKeyboardTypeURL;
    self.proxyURLField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.proxyURLField.autocorrectionType = UITextAutocorrectionTypeNo;

    self.proxyValidationLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 216, width - 32, 40)];
    self.proxyValidationLabel.textColor = [UIColor systemRedColor];
    self.proxyValidationLabel.font = [UIFont systemFontOfSize:13];
    self.proxyValidationLabel.numberOfLines = 0;

    [self.view addSubview:enableLabel];
    [self.view addSubview:self.proxySwitch];
    [self.view addSubview:self.proxyURLField];
    [self.view addSubview:self.proxyValidationLabel];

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

    // Validate saved URL if proxy is enabled previously.
    BOOL urlValid = [self isValidHTTPOrHTTPSURLString:savedURL ?: @""];
    if (enabled && !urlValid) {
        enabled = NO;
        [d setBool:NO forKey:LCSProxyEnabledDefaultsKey];
        [d synchronize];
    }

    self.proxySwitch.on = enabled;
    [self applyProxyUIForEnabled:enabled];

    if (!enabled) {
        self.proxyValidationLabel.text = @"";
    }
}

- (void)applyProxyUIForEnabled:(BOOL)enabled {
    self.proxyURLField.enabled = enabled;
    self.proxyURLField.hidden = !enabled;
    self.proxyValidationLabel.hidden = !enabled ? YES : NO;

    if (!enabled) {
        self.proxyValidationLabel.text = @"";
    }
}

- (void)proxySwitchChanged:(UISwitch *)sw {
    BOOL enabled = sw.isOn;

    if (enabled) {
        NSString *candidate = self.proxyURLField.text ?: @"";
        if (![self isValidHTTPOrHTTPSURLString:candidate]) {
            self.proxyValidationLabel.text = @"Enter a valid http/https proxy URL.";
            // Prevent enabling.
            [sw setOn:NO animated:YES];
            [self applyProxyUIForEnabled:NO];
            return;
        }

        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        [d setBool:YES forKey:LCSProxyEnabledDefaultsKey];
        [d setObject:candidate forKey:LCSProxyURLDefaultsKey];
        [d synchronize];

        self.proxyValidationLabel.text = @"";
        [self applyProxyUIForEnabled:YES];
        [[LCSAPIClient shared] refreshBaseURLFromProxySettings];
    } else {
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        [d setBool:NO forKey:LCSProxyEnabledDefaultsKey];
        [d synchronize];

        self.proxyValidationLabel.text = @"";
        [self applyProxyUIForEnabled:NO];
        [[LCSAPIClient shared] refreshBaseURLFromProxySettings];
    }
}

- (void)didReceiveMemoryWarning
{
    [super didReceiveMemoryWarning];
}

@end

