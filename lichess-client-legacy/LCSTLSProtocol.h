//
//  LCSTLSProtocol.h
//  lichess-client-legacy
//
//  NSURLProtocol that serves https://lichess.org, lichess1.org (assets) and subdomains through the
//  bundled BearSSL TLS 1.2 client, so the app talks to the official servers
//  directly even though iOS 6 / OS X 10.8 only speak TLS 1.0 and lack modern
//  root certificates. Everything that uses NSURLConnection keeps working.
//
//  Trusted roots come from cacert.pem in the app bundle.
//

#import <Foundation/Foundation.h>

@interface LCSTLSProtocol : NSURLProtocol

// Call once at launch, before any networking.
+ (void)registerProtocol;

@end
