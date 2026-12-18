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
    }
    [_web loadRequest:[NSURLRequest requestWithURL:url]];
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

// iOS 6's WebKit cannot parse lichess.org's modern CSS, so the page would render as an unstyled mess.
// After each page loads, replace the site's stylesheets with a small readable mobile stylesheet
// (the pages used here are simple forms: login, authorize, token creation).
static NSString * const LCSReadableCSS =
    @"html,body{margin:0;padding:0;background:#fff;color:#222;font:16px/1.45 Helvetica,Arial,sans-serif;-webkit-text-size-adjust:100%}"
    @"body{padding:14px}"
    @"#top,header,footer,nav,#blind-mode,.blind-mode,.site-buttons,#friend_box,#clinput,.sub-nav,.auth-tabs .register,.password-reveal,.toggle-password,.cookie-notice,.noscript,.flair,.ads,#reconnecting{display:none!important}"
    @"h1,h2{font-size:22px;margin:10px 0 14px;font-weight:bold}h3{font-size:18px}"
    @"p,li,.form-help,small{font-size:15px;color:#444}"
    @"form,.form3,.form-group{margin:0 0 14px}"
    @"label,.form-label{display:block;font-weight:bold;margin:12px 0 5px}"
    @"input[type=text],input[type=password],input[type=email],input[type=number],input[type=search],input:not([type]),textarea,select{display:block;width:100%;-webkit-box-sizing:border-box;box-sizing:border-box;font-size:17px;padding:11px;border:1px solid #999;border-radius:7px;background:#fff;color:#000}"
    @"button,button:empty{display:none!important}"
    @"button.submit,button[type=submit],.button,input[type=submit]{display:block!important;width:100%;-webkit-box-sizing:border-box;box-sizing:border-box;font-size:17px;font-weight:bold;text-align:center;text-decoration:none;padding:13px;margin:10px 0;border:0;border-radius:7px;background:#3893e8;color:#fff}"
    @".button-red,.button-negative,.button-empty,button.button-empty{background:#e5e5e5;color:#333}"
    @"a{color:#1a6fc4}img{max-width:100%}ul{padding-left:22px}table{width:100%}"
    @".error,.form-group .error,.error-box{color:#b00;font-weight:bold}"
    @"input[type=checkbox],input[type=radio]{display:inline-block;width:auto;margin-right:8px}";

- (void)applyReadableStyle {
    NSString *js = [NSString stringWithFormat:
        @"(function(){try{"
        @"var n=document.querySelectorAll('link[rel=stylesheet],style');"
        @"for(var i=n.length-1;i>=0;i--){n[i].parentNode.removeChild(n[i]);}"
        @"var m=document.querySelector('meta[name=viewport]');"
        @"if(!m){m=document.createElement('meta');m.name='viewport';document.head.appendChild(m);}"
        @"m.content='width=device-width,initial-scale=1,maximum-scale=1';"
        @"var s=document.createElement('style');s.innerHTML='%@';document.head.appendChild(s);"
        @"}catch(e){}})();", LCSReadableCSS];
    [_web stringByEvaluatingJavaScriptFromString:js];
}

- (void)webViewDidStartLoad:(UIWebView *)webView {
    [_spinner startAnimating];
    _web.alpha = 0.0f;                  // hide the unstyled page until it has been restyled
}

- (void)webViewDidFinishLoad:(UIWebView *)webView {
    [self applyReadableStyle];
    [_spinner stopAnimating];
    [UIView animateWithDuration:0.15 animations:^{ _web.alpha = 1.0f; }];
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
