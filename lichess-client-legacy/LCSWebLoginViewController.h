//
//  LCSWebLoginViewController.h
//  lichess-client-legacy
//
//  In-app web view (loads through the bundled TLS 1.2 stack) with two modes:
//   - OAuth sign-in (authorization code + PKCE, no client secret): the user logs in on
//     lichess.org and approves the scopes, the app receives a token and stores it.
//   - Plain page (used to create a personal API token on lichess.org).
//

#import <UIKit/UIKit.h>

@interface LCSWebLoginViewController : UIViewController

// Sign in with Lichess (web).
- (id)initForOAuthLogin;

// Opens any https://lichess.org page, e.g. the personal token creation form.
- (id)initWithURL:(NSURL *)url title:(NSString *)title;

@end
