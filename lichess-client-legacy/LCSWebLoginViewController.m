//
//  LCSWebLoginViewController.m
//  lichess-client-legacy
//

#import "LCSWebLoginViewController.h"
#import "LCSAPIClient.h"
#import <CommonCrypto/CommonDigest.h>

static NSString * const LCSOAuthClientId = @"lichess-client-legacy";
static NSString * const LCSOAuthRedirect = @"com.elyasrahimi.lichess-client-legacy://oauth";
static NSString * const LCSOAuthScopes = @"board:play challenge:write puzzle:read";

@interface LCSWebLoginViewController () <UIWebViewDelegate> {
    UIWebView *_web;
    UIActivityIndicatorView *_spinner;
    UILabel *_message;
    NSURL *_startURL;
    NSURL *_oauthURL;
    BOOL _oauth;
    NSString *_verifier;
    NSString *_state;
    BOOL _exchanging;
}
@end

@implementation LCSWebLoginViewController

- (id)initForOAuthLogin {
    self = [super init];
    if (self) {
        _oauth = YES;
        self.title = @"Sign in with Lichess";
    }
    return self;
}

- (id)initWithURL:(NSURL *)url title:(NSString *)title {
    self = [super init];
    if (self) {
        _startURL = url;
        self.title = title;
    }
    return self;
}

#pragma mark - PKCE helpers

static NSString *LCSBase64URL(NSData *data) {
    // NSData base64EncodedStringWithOptions: needs iOS 7; build base64 by hand.
    static const char tbl[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    const unsigned char *b = [data bytes];
    NSUInteger n = [data length];
    NSMutableString *out = [NSMutableString string];
    for (NSUInteger i = 0; i < n; i += 3) {
        unsigned int v = b[i] << 16 | (i + 1 < n ? b[i + 1] << 8 : 0) | (i + 2 < n ? b[i + 2] : 0);
        [out appendFormat:@"%c%c", tbl[(v >> 18) & 63], tbl[(v >> 12) & 63]];
        if (i + 1 < n) [out appendFormat:@"%c", tbl[(v >> 6) & 63]];
        if (i + 2 < n) [out appendFormat:@"%c", tbl[v & 63]];
    }
    return out;
}

static NSString *LCSRandomToken(NSUInteger bytes) {
    NSMutableData *d = [NSMutableData dataWithLength:bytes];
    unsigned char *p = [d mutableBytes];
    FILE *f = fopen("/dev/urandom", "r");
    BOOL ok = NO;
    if (f) { ok = (fread(p, 1, bytes, f) == bytes); fclose(f); }
    if (!ok) for (NSUInteger i = 0; i < bytes; i++) p[i] = (unsigned char)arc4random();
    return LCSBase64URL(d);
}

static NSString *LCSEncode(NSString *s) {
    CFStringRef e = CFURLCreateStringByAddingPercentEscapes(NULL, (__bridge CFStringRef)s, NULL,
                                                            CFSTR(":/?#[]@!$&'()*+,;="), kCFStringEncodingUTF8);
    return CFBridgingRelease(e);
}

#pragma mark - View

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor whiteColor];

    _web = [[UIWebView alloc] initWithFrame:self.view.bounds];
    _web.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _web.delegate = self;
    _web.scalesPageToFit = YES;
    [self.view addSubview:_web];

    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    _spinner.center = CGPointMake(self.view.bounds.size.width / 2, 60);
    _spinner.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    _spinner.hidesWhenStopped = YES;
    [self.view addSubview:_spinner];

    _message = [[UILabel alloc] initWithFrame:CGRectMake(10, 90, self.view.bounds.size.width - 20, 60)];
    _message.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _message.backgroundColor = [UIColor clearColor];
    _message.textAlignment = NSTextAlignmentCenter;
    _message.numberOfLines = 3;
    _message.font = [UIFont systemFontOfSize:14];
    _message.textColor = [UIColor darkGrayColor];
    _message.hidden = YES;
    [self.view addSubview:_message];

    if (_oauth) {
        self.navigationItem.rightBarButtonItem =
            [[UIBarButtonItem alloc] initWithTitle:@"Copy Link"
                                             style:UIBarButtonItemStyleBordered
                                            target:self
                                            action:@selector(copyOAuthLink)];
    }

    // Start every web sign-in from a clean session: a stale lichess session cookie makes the login POST fail.
    NSHTTPCookieStorage *jar = [NSHTTPCookieStorage sharedHTTPCookieStorage];
    for (NSHTTPCookie *c in [jar cookies]) {
        if ([c.domain hasSuffix:@"lichess.org"]) [jar deleteCookie:c];
    }

    NSURL *url = _startURL;
    if (_oauth) {
        _verifier = LCSRandomToken(32);
        _state = LCSRandomToken(16);
        NSData *hash = nil;
        unsigned char digest[CC_SHA256_DIGEST_LENGTH];
        NSData *vdata = [_verifier dataUsingEncoding:NSASCIIStringEncoding];
        CC_SHA256([vdata bytes], (CC_LONG)[vdata length], digest);
        hash = [NSData dataWithBytes:digest length:sizeof digest];

        NSString *s = [NSString stringWithFormat:
            @"https://lichess.org/oauth?response_type=code&client_id=%@&redirect_uri=%@&scope=%@&code_challenge_method=S256&code_challenge=%@&state=%@",
            LCSEncode(LCSOAuthClientId), LCSEncode(LCSOAuthRedirect), LCSEncode(LCSOAuthScopes),
            LCSBase64URL(hash), LCSEncode(_state)];
        url = [NSURL URLWithString:s];
        _oauthURL = url;
    }
    [_web loadRequest:[NSURLRequest requestWithURL:url]];
}

- (void)copyOAuthLink {
    if (!_oauthURL) return;
    [[UIPasteboard generalPasteboard] setString:[_oauthURL absoluteString]];
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"Link copied"
                                                    message:@"Open it in another browser to continue signing in. Return to this app after approving access."
                                                   delegate:nil
                                          cancelButtonTitle:@"OK"
                                          otherButtonTitles:nil];
    [alert show];
}

- (void)dealloc {
    _web.delegate = nil;
}

- (void)showMessage:(NSString *)text {
    _message.text = text;
    _message.hidden = (text.length == 0);
}

#pragma mark - UIWebViewDelegate

- (BOOL)webView:(UIWebView *)webView shouldStartLoadWithRequest:(NSURLRequest *)request navigationType:(UIWebViewNavigationType)navigationType {
    NSURL *url = request.URL;
    if (_oauth && [[url.scheme lowercaseString] isEqualToString:@"com.elyasrahimi.lichess-client-legacy"]) {
        [self handleRedirect:url];
        return NO;
    }
    return YES;
}

// Pages are rewritten for iOS 6 WebKit in LCSTLSProtocol (see LCSHTMLDowngrade.h).

- (void)webViewDidStartLoad:(UIWebView *)webView {
    [_spinner startAnimating];
}

- (void)webViewDidFinishLoad:(UIWebView *)webView {
    [_spinner stopAnimating];
}

- (void)webView:(UIWebView *)webView didFailLoadWithError:(NSError *)error {
    [_spinner stopAnimating];
    _web.alpha = 1.0f;
    if (error.code == NSURLErrorCancelled || error.code == 102) return;   // cancelled / frame load interrupted
    [self showMessage:[NSString stringWithFormat:@"Could not load the page: %@", error.localizedDescription]];
}

#pragma mark - OAuth result

- (NSDictionary *)queryOfURL:(NSURL *)url {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *pair in [(url.query ? url.query : @"") componentsSeparatedByString:@"&"]) {
        NSRange eq = [pair rangeOfString:@"="];
        if (eq.location == NSNotFound) continue;
        NSString *k = [pair substringToIndex:eq.location];
        NSString *v = [[pair substringFromIndex:eq.location + 1] stringByReplacingOccurrencesOfString:@"+" withString:@" "];
        [d setObject:[v stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding] forKey:k];
    }
    return d;
}

- (void)handleRedirect:(NSURL *)url {
    if (_exchanging) return;
    NSDictionary *q = [self queryOfURL:url];
    NSString *code = [q objectForKey:@"code"];
    if (![[q objectForKey:@"state"] isEqualToString:_state] || code.length == 0) {
        NSString *err = [q objectForKey:@"error_description"] ? [q objectForKey:@"error_description"] : [q objectForKey:@"error"];
        [self fail:err ? [NSString stringWithFormat:@"Sign-in was not completed (%@).", err] : @"Sign-in was not completed."];
        return;
    }
    _exchanging = YES;
    _web.hidden = YES;
    [_spinner startAnimating];
    [self showMessage:@"Finishing sign-in..."];

    NSString *body = [NSString stringWithFormat:
        @"grant_type=authorization_code&code=%@&code_verifier=%@&redirect_uri=%@&client_id=%@",
        LCSEncode(code), LCSEncode(_verifier), LCSEncode(LCSOAuthRedirect), LCSEncode(LCSOAuthClientId)];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://lichess.org/api/token"]];
    req.HTTPMethod = @"POST";
    req.HTTPBody = [body dataUsingEncoding:NSUTF8StringEncoding];
    [req setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];

    [NSURLConnection sendAsynchronousRequest:req queue:[NSOperationQueue mainQueue]
                           completionHandler:^(NSURLResponse *resp, NSData *data, NSError *error) {
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        NSString *token = [json isKindOfClass:[NSDictionary class]] ? json[@"access_token"] : nil;
        if (!token.length) {
            [self fail:@"Lichess did not return a token. Please try again."];
            return;
        }
        [LCSAPIClient authenticateWithToken:token completion:^(BOOL success) {
            if (!success) { [self fail:@"The new token could not be verified."]; return; }
            [[NSNotificationCenter defaultCenter] postNotificationName:@"LCSLoginChanged" object:nil];
            [self.navigationController popToRootViewControllerAnimated:YES];
        }];
    }];
}

- (void)fail:(NSString *)text {
    _exchanging = NO;
    [_spinner stopAnimating];
    _web.hidden = YES;
    [self showMessage:text];
}

@end
