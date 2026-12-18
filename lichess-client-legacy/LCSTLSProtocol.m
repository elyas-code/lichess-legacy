//
//  LCSTLSProtocol.m
//  lichess-client-legacy
//

#import "LCSTLSProtocol.h"
#import "LCSHTTPS.h"
#import "LCSHTMLDowngrade.h"
#import <sys/socket.h>

@interface LCSTLSProtocol () {
    lcs_https_request _req;
    NSThread *_clientThread;
    volatile BOOL _stopped;
    volatile BOOL _redirected;
    BOOL _buffering;                       // web page: collect it, rewrite for iOS 6, then deliver
    NSMutableData *_pageData;
    NSHTTPURLResponse *_pageResponse;
}
- (int)workerGotStatus:(int)status headers:(const char *)raw length:(size_t)len;
- (int)workerGotData:(const unsigned char *)data length:(size_t)len;
- (void)failWithCode:(NSInteger)code message:(NSString *)message;
- (void)onClientThread:(void (^)(void))block;
- (void)deliverRewrittenPage;
@end

@implementation LCSTLSProtocol

+ (void)registerProtocol {
    [NSURLProtocol registerClass:self];
}

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    NSURL *url = request.URL;
    if (![[url.scheme lowercaseString] isEqualToString:@"https"]) return NO;
    NSString *host = [url.host lowercaseString];
    // lichess1.org serves the site's CSS, scripts and images.
    return [host isEqualToString:@"lichess.org"] || [host hasSuffix:@".lichess.org"] ||
           [host isEqualToString:@"lichess1.org"] || [host hasSuffix:@".lichess1.org"];
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}

#pragma mark - Loading

- (void)startLoading {
    _clientThread = [NSThread currentThread];
    _stopped = NO;
    memset(&_req, 0, sizeof(_req));
    _req.fd = -1;
    NSThread *worker = [[NSThread alloc] initWithTarget:self selector:@selector(runRequest) object:nil];
    [worker setStackSize:512 * 1024];     // BearSSL keeps big buffers on the heap, but be generous
    [worker start];
}

- (void)stopLoading {
    _stopped = YES;
    _req.cancel = 1;
    int fd = _req.fd;
    if (fd >= 0) {
        shutdown(fd, SHUT_RDWR);          // unblocks a pending recv()
    }
}

#pragma mark - Worker thread

static int LCSTLSOnHeaders(void *ctx, int status, const char *raw, size_t len) {
    LCSTLSProtocol *self = (__bridge LCSTLSProtocol *)ctx;
    return [self workerGotStatus:status headers:raw length:len];
}

static int LCSTLSOnData(void *ctx, const unsigned char *data, size_t len) {
    LCSTLSProtocol *self = (__bridge LCSTLSProtocol *)ctx;
    return [self workerGotData:data length:len];
}

- (void)runRequest {
    @autoreleasepool {
        NSURLRequest *request = self.request;
        NSURL *url = request.URL;

        // CA bundle (loaded once).
        static dispatch_once_t once;
        static int rootCount = 0;
        static char rootErr[256];
        dispatch_once(&once, ^{
            NSString *path = [[NSBundle mainBundle] pathForResource:@"cacert" ofType:@"pem"];
            rootErr[0] = 0;
            rootCount = lcs_https_load_roots([path UTF8String], rootErr, sizeof rootErr);
        });
        if (rootCount <= 0) {
            [self failWithCode:NSURLErrorSecureConnectionFailed
                       message:[NSString stringWithFormat:@"No trusted root certificates (%s)", rootErr]];
            return;
        }

        // Request line target (path + query, still percent-encoded).
        NSString *abs = [url absoluteString];
        NSRange scheme = [abs rangeOfString:@"://"];
        NSString *target = @"/";
        if (scheme.location != NSNotFound) {
            NSRange slash = [abs rangeOfString:@"/" options:0
                                         range:NSMakeRange(NSMaxRange(scheme), abs.length - NSMaxRange(scheme))];
            if (slash.location != NSNotFound) {
                target = [abs substringFromIndex:slash.location];
                NSRange frag = [target rangeOfString:@"#"];
                if (frag.location != NSNotFound) target = [target substringToIndex:frag.location];
            }
        }

        // Headers.
        NSMutableArray *headerData = [NSMutableArray array];     // keeps the C strings alive
        NSMutableArray *lines = [NSMutableArray array];
        BOOL haveUA = NO, haveCookie = NO, haveAuth = NO;
        for (NSString *name in request.allHTTPHeaderFields) {
            NSString *value = [request.allHTTPHeaderFields objectForKey:name];
            NSString *lname = [name lowercaseString];
            if ([lname isEqualToString:@"accept-encoding"]) continue;      // bodies are not decompressed here
            if ([lname isEqualToString:@"user-agent"]) haveUA = YES;
            if ([lname isEqualToString:@"cookie"]) haveCookie = YES;
            if ([lname isEqualToString:@"authorization"]) haveAuth = YES;
            [lines addObject:[NSString stringWithFormat:@"%@: %@", name, value]];
        }
        if (!haveUA) [lines addObject:@"User-Agent: lichess-client-legacy"];
        [lines addObject:@"Accept-Encoding: identity"];
        // Web pages (the sign-in web view) need the lichess session cookies; API calls use a Bearer token instead.
        if (!haveCookie && !haveAuth && request.HTTPShouldHandleCookies) {
            NSArray *cookies = [[NSHTTPCookieStorage sharedHTTPCookieStorage] cookiesForURL:url];
            NSString *cookieHeader = [[NSHTTPCookie requestHeaderFieldsWithCookies:cookies] objectForKey:@"Cookie"];
            if (cookieHeader.length) [lines addObject:[NSString stringWithFormat:@"Cookie: %@", cookieHeader]];
        }

        const char **headerPtrs = calloc(lines.count + 1, sizeof(char *));
        for (NSUInteger i = 0; i < lines.count; i++) {
            NSMutableData *d = [[[lines objectAtIndex:i] dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
            [d appendBytes:"\0" length:1];
            [headerData addObject:d];
            headerPtrs[i] = (const char *)[d bytes];
        }

        // Body.
        NSData *body = request.HTTPBody;
        if (!body && request.HTTPBodyStream) {
            NSMutableData *acc = [NSMutableData data];
            NSInputStream *in = request.HTTPBodyStream;
            [in open];
            uint8_t buf[2048];
            NSInteger n;
            while ((n = [in read:buf maxLength:sizeof buf]) > 0) [acc appendBytes:buf length:(NSUInteger)n];
            [in close];
            body = acc;
        }

        NSString *method = request.HTTPMethod.length ? request.HTTPMethod : @"GET";
        NSLog(@"[TLS] %@ %@%@ body=%lu bytes (%@)", method, url.host, target,
              (unsigned long)[body length], request.HTTPBody ? @"HTTPBody" : (request.HTTPBodyStream ? @"stream" : @"none"));
        NSNumber *port = url.port;

        _req.method = [method UTF8String];
        _req.host = [url.host UTF8String];
        _req.port = port ? [port intValue] : 443;
        _req.path = [target UTF8String];
        _req.headers = headerPtrs;
        _req.body = (const unsigned char *)[body bytes];
        _req.body_len = [body length];
        _req.idle_timeout_s = (int)MAX(request.timeoutInterval, 15.0);

        lcs_https_handler handler;
        handler.ctx = (__bridge void *)self;
        handler.on_headers = LCSTLSOnHeaders;
        handler.on_data = LCSTLSOnData;

        char err[256] = "";
        int rc = lcs_https_perform(&_req, &handler, err, sizeof err);
        free(headerPtrs);

        if (_stopped || _redirected || rc == LCS_HTTPS_CANCELLED) {
            return;       // cancelled by the client; nothing more to report
        }
        if (rc == LCS_HTTPS_OK) {
            if (_buffering) [self deliverRewrittenPage];
            [self onClientThread:^{
                if (!_stopped) [self.client URLProtocolDidFinishLoading:self];
            }];
            return;
        }

        NSInteger code = NSURLErrorNetworkConnectionLost;
        if (rc == LCS_HTTPS_CONNECT) code = NSURLErrorCannotConnectToHost;
        else if (rc == LCS_HTTPS_TLS) code = NSURLErrorSecureConnectionFailed;
        NSLog(@"[TLS] %@ failed: %s", url.host, err);
        [self failWithCode:code message:[NSString stringWithUTF8String:err]];
    }
}

- (void)failWithCode:(NSInteger)code message:(NSString *)message {
    NSError *error = [NSError errorWithDomain:NSURLErrorDomain
                                         code:code
                                     userInfo:[NSDictionary dictionaryWithObject:message ? message : @"TLS error"
                                                                          forKey:NSLocalizedDescriptionKey]];
    [self onClientThread:^{
        if (!_stopped) [self.client URLProtocol:self didFailWithError:error];
    }];
}

- (int)workerGotStatus:(int)status headers:(const char *)raw length:(size_t)len {
    if (_stopped) return 1;
    NSString *text = [[NSString alloc] initWithBytes:raw length:len encoding:NSUTF8StringEncoding];
    if (!text) text = [[NSString alloc] initWithBytes:raw length:len encoding:NSISOLatin1StringEncoding];
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    for (NSString *line in [text componentsSeparatedByString:@"\r\n"]) {
        NSRange colon = [line rangeOfString:@":"];
        if (colon.location == NSNotFound || colon.location == 0) continue;
        NSString *name = [line substringToIndex:colon.location];
        NSString *value = [[line substringFromIndex:colon.location + 1]
                           stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        NSString *existing = [fields objectForKey:name];
        [fields setObject:(existing ? [NSString stringWithFormat:@"%@, %@", existing, value] : value) forKey:name];
    }
    {
        NSMutableArray *sent = [NSMutableArray array], *got = [NSMutableArray array];
        for (NSHTTPCookie *c in [[NSHTTPCookieStorage sharedHTTPCookieStorage] cookiesForURL:self.request.URL]) [sent addObject:c.name];
        for (NSHTTPCookie *c in [NSHTTPCookie cookiesWithResponseHeaderFields:fields forURL:self.request.URL]) [got addObject:[NSString stringWithFormat:@"%@(sec=%d,dom=%@,path=%@)", c.name, c.isSecure, c.domain, c.path]];
        NSLog(@"[TLS-DBG] %@ %d jar=%@ setCookies=%@ origin=%@ referer=%@", self.request.HTTPMethod, status, [sent componentsJoinedByString:@","], [got componentsJoinedByString:@","], [self.request valueForHTTPHeaderField:@"Origin"], [self.request valueForHTTPHeaderField:@"Referer"]);
    }
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL
                                                              statusCode:status
                                                             HTTPVersion:@"HTTP/1.1"
                                                            headerFields:fields];

    BOOL handleCookies = self.request.HTTPShouldHandleCookies &&
                         ![self.request valueForHTTPHeaderField:@"Authorization"];
    if (handleCookies && [fields objectForKey:@"Set-Cookie"]) {
        NSArray *cookies = [NSHTTPCookie cookiesWithResponseHeaderFields:fields forURL:self.request.URL];
        [[NSHTTPCookieStorage sharedHTTPCookieStorage] setCookies:cookies forURL:self.request.URL
                                                  mainDocumentURL:self.request.mainDocumentURL];
    }

    // Follow redirects the way NSURLConnection does: tell the client, which issues the new request.
    NSString *location = nil;
    for (NSString *k in fields) if ([[k lowercaseString] isEqualToString:@"location"]) location = [fields objectForKey:k];
    if ((status == 301 || status == 302 || status == 303 || status == 307 || status == 308) && location.length) {
        NSURL *target = [NSURL URLWithString:location relativeToURL:self.request.URL];
        if (target) {
            NSMutableURLRequest *next = [self.request mutableCopy];
            [next setURL:[target absoluteURL]];
            NSString *method = self.request.HTTPMethod;
            if (status == 303 || ((status == 301 || status == 302) && [method isEqualToString:@"POST"])) {
                [next setHTTPMethod:@"GET"];
                [next setHTTPBody:nil];
                [next setValue:nil forHTTPHeaderField:@"Content-Type"];
                [next setValue:nil forHTTPHeaderField:@"Content-Length"];
            }
            _redirected = YES;
            [self onClientThread:^{
                [self.client URLProtocol:self wasRedirectedToRequest:next redirectResponse:response];
            }];
            return 1;      // stop reading this (redirect) response
        }
    }
    // HTML pages for the web view (sign-in etc.): rewrite them so iOS 6's WebKit can show them.
    NSString *ctype = nil;
    for (NSString *k in fields) if ([[k lowercaseString] isEqualToString:@"content-type"]) ctype = [fields objectForKey:k];
    if (handleCookies && status >= 200 && status < 600 && [[ctype lowercaseString] rangeOfString:@"text/html"].location != NSNotFound) {
        _buffering = YES;
        _pageData = [NSMutableData data];
        _pageResponse = response;
        return 0;
    }
    [self onClientThread:^{
        if (!_stopped) {
            [self.client URLProtocol:self didReceiveResponse:response
                  cacheStoragePolicy:NSURLCacheStorageNotAllowed];
        }
    }];
    return 0;
}

- (void)deliverRewrittenPage {
    size_t outLen = 0;
    char *out = lcs_html_downgrade([_pageData bytes], [_pageData length], &outLen);
    NSData *page = [NSData dataWithBytesNoCopy:out length:outLen freeWhenDone:YES];

    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    for (NSString *k in [_pageResponse allHeaderFields]) {
        NSString *lk = [k lowercaseString];
        if ([lk isEqualToString:@"content-length"] || [lk isEqualToString:@"content-type"] ||
            [lk hasPrefix:@"content-security-policy"] || [lk isEqualToString:@"x-webkit-csp"] ||
            [lk isEqualToString:@"content-encoding"]) continue;
        [fields setObject:[[_pageResponse allHeaderFields] objectForKey:k] forKey:k];
    }
    [fields setObject:@"text/html; charset=utf-8" forKey:@"Content-Type"];
    [fields setObject:[NSString stringWithFormat:@"%lu", (unsigned long)[page length]] forKey:@"Content-Length"];
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL
                                                              statusCode:(NSInteger)[_pageResponse statusCode]
                                                             HTTPVersion:@"HTTP/1.1"
                                                            headerFields:fields];
    [self onClientThread:^{
        if (_stopped) return;
        [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
        [self.client URLProtocol:self didLoadData:page];
    }];
    _pageData = nil;
}

- (int)workerGotData:(const unsigned char *)data length:(size_t)len {
    if (_stopped) return 1;
    if (_buffering) {
        [_pageData appendBytes:data length:len];
        return 0;
    }
    NSData *chunk = [NSData dataWithBytes:data length:len];
    [self onClientThread:^{
        if (!_stopped) [self.client URLProtocol:self didLoadData:chunk];
    }];
    return 0;
}

#pragma mark - Thread hop

- (void)onClientThread:(void (^)(void))block {
    [self performSelector:@selector(runBlock:)
                 onThread:_clientThread
               withObject:[block copy]
            waitUntilDone:NO
                    modes:[NSArray arrayWithObject:NSRunLoopCommonModes]];
}

- (void)runBlock:(void (^)(void))block {
    block();
}

@end
