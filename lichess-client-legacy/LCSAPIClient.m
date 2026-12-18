//
//  LCSAPIClient.m
//  lichess-client-legacy
//
//  Created by Elyas Rahimi on 7/5/26.
//  Copyright (c) 2026 Elyas Rahimi. All rights reserved.
//

#import "LCSAPIClient.h"

NSString * const LCSAPIClientStreamOpenedNotification   = @"LCSAPIClientStreamOpenedNotification";
NSString * const LCSAPIClientStreamClosedNotification   = @"LCSAPIClientStreamClosedNotification";
NSString * const LCSAPIClientStreamFailedNotification   = @"LCSAPIClientStreamFailedNotification";
NSString * const LCSAPIClientStreamEventNotification    = @"LCSAPIClientStreamEventNotification";
NSString * const LCSAPIClientGameStartNotification     = @"LCSAPIClientGameStartNotification";
NSString * const LCSAPIClientChallengeNotification     = @"LCSAPIClientChallengeNotification";

NSString * const LCSAPIClientNotificationStreamKey    = @"LCSAPIClientNotificationStreamKey";
NSString * const LCSAPIClientNotificationEventTypeKey = @"LCSAPIClientNotificationEventTypeKey";
NSString * const LCSAPIClientNotificationPayloadKey   = @"LCSAPIClientNotificationPayloadKey";
NSString * const LCSAPIClientNotificationGameIdKey    = @"LCSAPIClientNotificationGameIdKey";

@interface LCSAPIClient ()
@end


@implementation LCSAPIClient

+ (instancetype)shared {
    static LCSAPIClient *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[LCSAPIClient alloc] init];
        shared.baseURL = [NSURL URLWithString:@"https://lichess.org"];
        [shared refreshBaseURLFromProxySettings];
        shared.authToken =
        [[NSUserDefaults standardUserDefaults]
            objectForKey:@"lcs_access_token"];
    });

    return shared;
}


#pragma mark - Proxy + Base URL

static NSString * const LCSProxyEnabledDefaultsKey = @"lcs_proxy_enabled";
static NSString * const LCSProxyURLDefaultsKey = @"lcs_proxy_url";

- (BOOL)isValidHTTPOrHTTPSURLString:(NSString *)urlString {
    if (urlString.length == 0) return NO;
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) return NO;
    if (!url.scheme) return NO;
    NSString *scheme = url.scheme.lowercaseString;
    if (![scheme isEqualToString:@"http"] && ![scheme isEqualToString:@"https"]) return NO;
    return (url.host.length > 0);
}

- (void)refreshBaseURLFromProxySettings {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    BOOL enabled = [d boolForKey:LCSProxyEnabledDefaultsKey];
    NSString *proxyURL = [d stringForKey:LCSProxyURLDefaultsKey];

    // Fallback to official if not enabled.
    if (!enabled) {
        self.baseURL = [NSURL URLWithString:@"https://lichess.org"];
        return;
    }

    // Proxy is flexible: accept full proxy base URL like https://host:port/proxy
    // but only use it when it is a valid http/https URL.
    if (![self isValidHTTPOrHTTPSURLString:proxyURL ?: @""]) {
        self.baseURL = [NSURL URLWithString:@"https://lichess.org"];
        return;
    }

    self.baseURL = [NSURL URLWithString:proxyURL];
}

#pragma mark - URL Encode

- (NSString *)urlEncode:(NSString *)string {
    return (__bridge_transfer NSString *)CFURLCreateStringByAddingPercentEscapes(
                                                                                 NULL,
                                                                                 (__bridge CFStringRef)string,
                                                                                 NULL,
                                                                                 CFSTR(":/?&=;+!@#$()*,"),
                                                                                 kCFStringEncodingUTF8
                                                                                 );
}

#pragma mark - Request Builder

- (NSMutableURLRequest *)requestWithEndpoint:(NSString *)endpoint
                                      method:(NSString *)method
                                  parameters:(NSDictionary *)params
{
    [self refreshBaseURLFromProxySettings];

    NSString *cleanEndpoint = endpoint;


    if (![cleanEndpoint hasPrefix:@"/"]) {
        cleanEndpoint = [@"/" stringByAppendingString:cleanEndpoint];
    }

    NSString *urlString = [[self.baseURL absoluteString] stringByAppendingString:cleanEndpoint];
    NSURL *url = [NSURL URLWithString:urlString];

    
    // GET query
    if ([method isEqualToString:@"GET"] && params.count > 0) {
        NSMutableArray *queryItems = [NSMutableArray array];
        
        for (NSString *key in params) {
            NSString *value = [[params objectForKey:key] description];
            NSString *item = [NSString stringWithFormat:@"%@=%@",
                              [self urlEncode:key],
                              [self urlEncode:value]];
            [queryItems addObject:item];
        }
        
        NSString *query = [queryItems componentsJoinedByString:@"&"];
        urlString = [urlString stringByAppendingFormat:@"?%@", query];
    }
    
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlString]];   // includes the GET query
    
    [request setHTTPMethod:method];
    [request setValue:@"application/json"
forHTTPHeaderField:@"Accept"];
    // auth header (optional for later)
    if (self.authToken) {
        NSString *auth = [NSString stringWithFormat:@"Bearer %@", self.authToken];
        [request setValue:auth forHTTPHeaderField:@"Authorization"];
    }
    
    // POST body
    if ([method isEqualToString:@"POST"] && params.count > 0) {
        
        NSMutableArray *bodyParts = [NSMutableArray array];
        
        for (NSString *key in params) {
            
            NSString *value = [[params objectForKey:key] description];
            
            NSString *encodedKey = [self urlEncode:key];
            NSString *encodedValue = [self urlEncode:value];
            
            NSString *part = [NSString stringWithFormat:@"%@=%@",
                              encodedKey,
                              encodedValue];
            
            [bodyParts addObject:part];
        }
        
        NSString *body = [bodyParts componentsJoinedByString:@"&"];
        NSData *bodyData = [body dataUsingEncoding:NSUTF8StringEncoding];
        
        [request setHTTPBody:bodyData];
        
        [request setValue:@"application/x-www-form-urlencoded"
       forHTTPHeaderField:@"Content-Type"];
    }
    
    return request;
}

#pragma mark - GET

- (void)GET:(NSString *)endpoint
 parameters:(NSDictionary *)params
 completion:(void(^)(NSDictionary *json, NSError *error))completion
{
    NSMutableURLRequest *request =
    [self requestWithEndpoint:endpoint method:@"GET" parameters:params];
    
    [self execute:request completion:completion];
}

#pragma mark - POST

- (void)POST:(NSString *)endpoint
  parameters:(NSDictionary *)params
  completion:(void(^)(NSDictionary *json, NSError *error))completion
{
    NSMutableURLRequest *request =
    [self requestWithEndpoint:endpoint method:@"POST" parameters:params];
    
    [self execute:request completion:completion];
}

#pragma mark - Text GET / AI challenge

- (void)GETText:(NSString *)endpoint
     parameters:(NSDictionary *)params
         accept:(NSString *)accept
     completion:(void(^)(NSString *text, NSString *errorMessage))completion
{
    NSMutableURLRequest *request = [self requestWithEndpoint:endpoint method:@"GET" parameters:params];
    [request setValue:(accept ? accept : @"text/plain") forHTTPHeaderField:@"Accept"];

    [NSURLConnection sendAsynchronousRequest:request
                                       queue:[NSOperationQueue mainQueue]
                           completionHandler:^(NSURLResponse *response, NSData *data, NSError *error) {
        NSInteger status = [response isKindOfClass:[NSHTTPURLResponse class]] ? [(NSHTTPURLResponse *)response statusCode] : 0;
        if (error || !data) {
            completion(nil, @"Network error - check your connection");
            return;
        }
        NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if (status == 404) { completion(nil, @"Game not found"); return; }
        if (status == 429) { completion(nil, @"Rate limited by Lichess - wait a minute and retry"); return; }
        if (status < 200 || status >= 300 || !text) { completion(nil, [NSString stringWithFormat:@"Lichess returned HTTP %ld", (long)status]); return; }
        completion(text, nil);
    }];
}

- (void)challengeAIWithLevel:(NSInteger)level
                       clock:(NSInteger)clockSeconds
                   increment:(NSInteger)incrementSeconds
                       color:(NSString *)color
                  completion:(void(^)(NSString *gameId, NSString *errorMessage))completion
{
    NSMutableDictionary *p = [NSMutableDictionary dictionary];
    [p setObject:[NSString stringWithFormat:@"%ld", (long)MAX(1, MIN(8, level))] forKey:@"level"];
    [p setObject:[NSString stringWithFormat:@"%ld", (long)clockSeconds] forKey:@"clock.limit"];
    [p setObject:[NSString stringWithFormat:@"%ld", (long)incrementSeconds] forKey:@"clock.increment"];
    [p setObject:(color ? color : @"random") forKey:@"color"];

    [self POST:@"/api/challenge/ai" parameters:p completion:^(NSDictionary *json, NSError *error) {
        NSString *gid = [json isKindOfClass:[NSDictionary class]] ? json[@"id"] : nil;
        if (gid.length) { completion(gid, nil); return; }
        NSString *msg = [json isKindOfClass:[NSDictionary class]] ? json[@"error"] : nil;
        if (!msg && [json isKindOfClass:[NSDictionary class]]) msg = @"Lichess refused the request (does the token have the challenge:write scope?)";
        completion(nil, msg ? msg : @"Could not start the game - check connection");
    }];
}

#pragma mark - Execute

- (void)execute:(NSURLRequest *)request
     completion:(void(^)(NSDictionary *json, NSError *error))completion {

    [self refreshBaseURLFromProxySettings];

    [NSURLConnection sendAsynchronousRequest:request
                                       queue:[NSOperationQueue mainQueue]
                           completionHandler:^(NSURLResponse *response,
                                               NSData *data,
                                               NSError *error)
     {
         if (error) {
             NSLog(@"API ERROR: %@", error);
             completion(nil, error);
             return;
         }
         
         if (!data) {
             NSError *err =
             [NSError errorWithDomain:@"API"
                                 code:0
                             userInfo:@{NSLocalizedDescriptionKey:@"No data"}];
             completion(nil, err);
             return;
         }
         
         BOOL isSeek = ([request.URL.path rangeOfString:@"seek"].location != NSNotFound);
         NSString *raw = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
         NSLog(@"RAW RESPONSE: %@", raw);
         
         if (isSeek) {
             // Seek is handled asynchronously via the event stream.
             NSLog(@"SEEK REGISTERED (waiting for event stream confirmation)");
             completion(nil, nil);
             return;
         }
         
         NSError *jsonError = nil;
         NSDictionary *json =
         [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
         
         if (jsonError) {
             NSLog(@"JSON ERROR: %@", jsonError);
             completion(nil, jsonError);
             return;
         }
         
         completion(json, nil);
     }];
     NSLog(@"[SEEK] STARTED REQUEST → %@", request.URL.absoluteString);
}

#pragma mark - Board Event Stream (SSE)


// SSE protocol assumptions:
// - Server-Sent Events are separated by a blank line (\n\n).
// - Each event block contains fields like: "event: <type>" and "data: <json>".
// - We only need minimal fields for gameStart/challenge.

- (void)startBoardEventStream {
    if (self.boardEventConnection) {
        NSLog(@"[SSE] Board event stream already running");
        return;
    }

    [self refreshBaseURLFromProxySettings];

    NSURL *url = [self URLForEndpoint:@"/api/stream/event"];


    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = @"GET";
    
    [request setValue:@"text/event-stream"
    forHTTPHeaderField:@"Accept"];
    
    if (self.authToken) {
        NSString *auth = [NSString stringWithFormat:@"Bearer %@", self.authToken];
        [request setValue:auth forHTTPHeaderField:@"Authorization"];
    }

    self.boardEventBuffer = [NSMutableData data];
    self.boardEventSSETextBuffer = [NSMutableString string];

    NSLog(@"[SSE] Opening GET %@", url.absoluteString);

    self.boardEventConnection =
    [[NSURLConnection alloc] initWithRequest:request delegate:self startImmediately:YES];
}

- (void)cancelActiveSeek {
    NSLog(@"[SEEK] Cancel requested - closing SSE connection");
    
    self.isSeeking = NO;
    
    if (self.seekConnection) {
        [self.seekConnection cancel];
        self.seekConnection = nil;
    }
    
    [self stopBoardEventStream];
    
    self.boardEventSSETextBuffer = [NSMutableString string];
    
    if (self.seekCompletion) {
        void (^completion)(NSError *) = self.seekCompletion;
        self.seekCompletion = nil;
        
        NSError *canceled =
        [NSError errorWithDomain:@"API"
                            code:-999
                        userInfo:@{
      NSLocalizedDescriptionKey : @"Seek cancelled"
         }];
        
        completion(canceled);
    }
}
- (void)handleBoardEventFromSSE:(NSString *)eventType data:(NSString *)dataStr {
    if (!eventType) return;

    NSData *jsonData = [dataStr dataUsingEncoding:NSUTF8StringEncoding];
    NSError *jsonErr = nil;
    NSDictionary *json = nil;
    if (jsonData.length > 0) {
        json = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:&jsonErr];
    }

    NSLog(@"[SSE] event=%@ jsonErr=%@ payload=%@", eventType, jsonErr, json ?: dataStr);

    NSDictionary *userInfo = nil;
    if ([eventType isEqualToString:@"gameStart"]) {
        NSString *gameId = nil;
        // lichess board stream uses payload like: {"gameId":"..."} or nested keys depending on endpoint.
        if ([json isKindOfClass:[NSDictionary class]]) {
            id gid = [json objectForKey:@"gameId"];
            if ([gid isKindOfClass:[NSString class]]) {
                gameId = gid;
            }
            if (!gameId) {
                id game = [json objectForKey:@"game"];
                if ([game isKindOfClass:[NSDictionary class]]) {
                    id nested = [game objectForKey:@"id"];
                    if ([nested isKindOfClass:[NSString class]]) {
                        gameId = nested;
                    }
                }
            }
        }

        userInfo = @{ LCSAPIClientNotificationEventTypeKey : (eventType ? eventType : @"gameStart"),
                      LCSAPIClientNotificationPayloadKey : (json ? json : @{}),
                      LCSAPIClientNotificationGameIdKey : (gameId ? gameId : @"") };

        [[NSNotificationCenter defaultCenter] postNotificationName:LCSAPIClientGameStartNotification
                                                            object:nil
                                                          userInfo:userInfo];

        self.isSeeking = NO;

if (gameId.length > 0) {

    [self prepareGameStreamForGameId:gameId];

    if (self.seekCompletion) {

        void (^completion)(NSError *) = self.seekCompletion;
        self.seekCompletion = nil;
        completion(nil);
    }
}
    } else if ([eventType isEqualToString:@"challenge"]) {
        userInfo = @{ LCSAPIClientNotificationEventTypeKey : (eventType ? eventType : @"challenge"),
                      LCSAPIClientNotificationPayloadKey : (json ? json : @{}),
                      LCSAPIClientNotificationGameIdKey : @"" };

        [[NSNotificationCenter defaultCenter] postNotificationName:LCSAPIClientChallengeNotification
                                                            object:nil
                                                          userInfo:userInfo];
    }
    else if ([eventType isEqualToString:@"gameFinish"]) {
        
        NSLog(@"[SSE] Game finished, closing board event stream");
        
        NSDictionary *userInfo = @{
                                   LCSAPIClientNotificationEventTypeKey : eventType,
                                   LCSAPIClientNotificationPayloadKey : (json ? json : @{})
                                   };
        
        [[NSNotificationCenter defaultCenter]
         postNotificationName:LCSAPIClientStreamEventNotification
         object:nil
         userInfo:userInfo];
        
        // Close SSE connection
        if (self.boardEventConnection) {
            [self.boardEventConnection cancel];
            self.boardEventConnection = nil;
        }
        
        self.boardEventSSETextBuffer = [NSMutableString string];
        
        return;
    }
    else {
        userInfo = @{ LCSAPIClientNotificationEventTypeKey : (eventType ? eventType : @""),
                      LCSAPIClientNotificationPayloadKey : (json ? json : @{}),
                      LCSAPIClientNotificationGameIdKey : @"" };

        [[NSNotificationCenter defaultCenter] postNotificationName:LCSAPIClientStreamEventNotification
                                                            object:nil
                                                          userInfo:userInfo];
    }
}

#pragma mark - NSURLConnection Delegate (SSE)

- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response
{
    NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
NSLog(@"[SEEK] didReceiveResponse status=%ld", (long)((NSHTTPURLResponse *)response).statusCode);
    if (connection == self.boardEventConnection) {

        NSLog(@"[SSE] Connection opened status=%ld", (long)http.statusCode);

        [[NSNotificationCenter defaultCenter]
            postNotificationName:LCSAPIClientStreamOpenedNotification
                          object:nil
                        userInfo:@{
                            LCSAPIClientNotificationPayloadKey :
                                @{@"status" : @(http.statusCode)}
                        }];

        return;
    }

    if (connection == self.seekConnection) {

        self.seekHTTPStatusCode = http.statusCode;
        if (http.statusCode != 200) {
            
            NSLog(@"[SEEK] rejected with status %ld, closing SSE",
                  (long)http.statusCode);
            
            [self stopBoardEventStream];
        }
        NSString *contentType =
            [[http allHeaderFields] objectForKey:@"Content-Type"];

        self.seekIsCorrespondence =
            [contentType rangeOfString:@"application/json"].location != NSNotFound;

        NSLog(@"[SEEK] status=%ld content-type=%@ correspondence=%@",
              (long)http.statusCode,
              contentType,
              self.seekIsCorrespondence ? @"YES" : @"NO");

        self.seekNDJSONBufferData = [NSMutableData data];

        return;
    }


}

- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)data {


    if (connection == self.boardEventConnection) {

        NSString *chunk = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if (!chunk) return;

        [self.boardEventSSETextBuffer appendString:chunk];
        // Parse any complete SSE blocks separated by double-newline.
        // Keep remainder in buffer if it doesn't end with blank line.
        NSString *bufferStr = self.boardEventSSETextBuffer;
        NSArray *blocks = [bufferStr componentsSeparatedByString:@"\n\n"];

        // If the buffer doesn't end with delimiter, last element is incomplete; keep it.
        BOOL endsWithDelimiter = [bufferStr hasSuffix:@"\n\n"];
        NSUInteger completeCount = endsWithDelimiter ? blocks.count : (blocks.count > 0 ? blocks.count - 1 : 0);

        for (NSUInteger i = 0; i < completeCount; i++) {
            NSString *block = blocks[i];
            if (block.length == 0) continue;

            // Extract "event:" and "data:" lines.
            NSString *eventType = nil;
            NSMutableString *dataStr = [NSMutableString string];


            NSArray *lines = [block componentsSeparatedByString:@"\n"];
            for (NSString *line in lines) {
                if ([line hasPrefix:@"event:"]) {
                    eventType = [[line substringFromIndex:6] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                } else if ([line hasPrefix:@"data:"]) {
                    NSString *d = [[line substringFromIndex:5] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                    if (dataStr.length > 0) [dataStr appendString:@"\n"];
                    [dataStr appendString:d];
                }
            }

            if (eventType && dataStr.length > 0) {
                [self handleBoardEventFromSSE:eventType data:dataStr];
            }
            else if (block.length > 0) {

    // Lichess board event stream sends raw JSON lines, not SSE event/data pairs
    NSData *jsonData = [block dataUsingEncoding:NSUTF8StringEncoding];

    NSError *error = nil;
    NSDictionary *json =
    [NSJSONSerialization JSONObjectWithData:jsonData
                                    options:0
                                      error:&error];

    if (!error && [json isKindOfClass:[NSDictionary class]]) {

        NSString *type = json[@"type"];

        NSLog(@"[SSE JSON] type=%@", type);

        if (type) {
            [self handleBoardEventFromSSE:type
                                     data:block];
        }

    }
    else {
        NSLog(@"[SSE JSON] parse error %@", error);
    }
}
        }

        if (!endsWithDelimiter && blocks.count > 0) {
            NSString *remainder = blocks.lastObject;
            if (!remainder) remainder = @"";
            self.boardEventSSETextBuffer = [NSMutableString stringWithString:remainder];
        } else {
            self.boardEventSSETextBuffer = [NSMutableString string];
        }
        NSLog(@"[SSE RAW] %@", chunk);
        return;
    }

if (connection == self.seekConnection) {
    NSLog(@"[SEEK] didReceiveData %lu bytes", (unsigned long)data.length);

    if (!self.seekIsCorrespondence) {

        // Real-time seeks only send heartbeat newlines.
        // Ignore every chunk completely.

        return;
    }

    // Correspondence seek:
    // accumulate the JSON body until the connection closes.

    [self.seekNDJSONBufferData appendData:data];

    return;
}
}


- (void)connectionDidFinishLoading:(NSURLConnection *)connection {
    if (connection == self.boardEventConnection) {
        NSLog(@"[SSE] Connection closed normally");
        [[NSNotificationCenter defaultCenter] postNotificationName:LCSAPIClientStreamClosedNotification object:nil];
        self.boardEventConnection = nil;
        return;
    }

    if (connection == self.seekConnection) {
        if (self.seekHTTPStatusCode != 200) {
            NSString *body =
            [[NSString alloc] initWithData:self.seekNDJSONBufferData
                                  encoding:NSUTF8StringEncoding];
            
            NSLog(@"[SEEK] rejected body: %@", body);

            
            NSError *error =
            [NSError errorWithDomain:@"LCSAPI"
                                code:self.seekHTTPStatusCode
                            userInfo:@{
           NSLocalizedDescriptionKey:
             @"Seek request rejected"
             }];
            
            if (self.seekCompletion) {
                void (^completion)(NSError *) = self.seekCompletion;
                self.seekCompletion = nil;
                completion(error);
            }
            
            self.seekNDJSONBufferData = nil;
            return;
            
        }
        
    NSLog(@"[SEEK] finished");

    self.seekConnection = nil;

    if (self.seekIsCorrespondence) {

        NSError *error = nil;

        NSDictionary *json =
            [NSJSONSerialization JSONObjectWithData:self.seekNDJSONBufferData
                                            options:0
                                              error:&error];

        if (!error) {

            NSString *gameId = json[@"id"];

            if (gameId.length > 0) {

                self.isSeeking = NO;

                [self prepareGameStreamForGameId:gameId];

                if (self.seekCompletion) {

                    void (^completion)(NSError *) = self.seekCompletion;
                    self.seekCompletion = nil;
                    completion(nil);
                }
            }
        }
        else {

            NSLog(@"[SEEK] JSON parse error %@", error);

            if (self.seekCompletion) {

                void (^completion)(NSError *) = self.seekCompletion;
                self.seekCompletion = nil;
                completion(error);
            }
        }

        self.seekNDJSONBufferData = nil;

        return;
    }

    //
    // Real-time seek:
    //
    // The server closes the NDJSON stream when a match is found.
    // We DO NOT complete here.
    // We wait for "gameStart" on the board event stream.
    //

    NSLog(@"[SEEK] realtime stream closed - waiting for gameStart");

    return;
    }
}


- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error {
    if (connection == self.boardEventConnection) {
        NSLog(@"[SSE] Connection failed: %@", error);
        [[NSNotificationCenter defaultCenter] postNotificationName:LCSAPIClientStreamFailedNotification
                                                            object:nil
                                                          userInfo:@{LCSAPIClientNotificationPayloadKey : error ?: [NSNull null]}];
        self.boardEventConnection = nil;
    } else if (connection == self.seekConnection) {
        [self stopBoardEventStream];
        NSLog(@"[SEEK] seekConnection failed: %@", error);
        self.seekConnection = nil;
        self.seekNDJSONBufferData = [NSMutableData data];

        if (self.isSeeking) {
            self.isSeeking = NO;
            if (self.seekCompletion) {
                void (^completion)(NSError *) = self.seekCompletion;
                self.seekCompletion = nil;
                completion(error);
            }
        }
    }
}

#pragma mark - Seek (official Board API params)

- (void)seekGameWithClock:(NSInteger)clock
                increment:(NSInteger)increment
                    rated:(BOOL)rated
                  completion:(void(^)(NSError *error))completion
{
    [self refreshBaseURLFromProxySettings];

    if (rated) {
        NSLog(@"[SEEK] rated seek requested - forcing casual (rated=false)");
    }
    NSInteger timeMinutes = clock;

    self.isSeeking = YES;
    self.seekCompletion = completion;
    self.seekHTTPStatusCode = 0;

    // The game id for a real-time seek is never delivered on this connection -
    // per the API docs, a real-time seek's application/x-ndjson body is just
    // periodic blank lines, and the connection closes with no data at all once
    // an opponent is found. The actual match is announced as a "gameStart"
    // event on the separate board event stream, so that stream has to be
    // running for a seek to ever resolve to a game id.
    [self startBoardEventStream];

    NSURL *url = [self URLForEndpoint:@"/api/board/seek"];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = @"POST";

    [request setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    // Per the official client: accept both - a correspondence seek resolves
    // with an application/json {"id": ...} body, a real-time seek streams
    // application/x-ndjson.
    [request setValue:@"application/json, application/x-ndjson" forHTTPHeaderField:@"Accept"];

    if (self.authToken) {
        [request setValue:[NSString stringWithFormat:@"Bearer %@", self.authToken] forHTTPHeaderField:@"Authorization"];
    }

NSString *bodyString =
    [NSString stringWithFormat:
        @"rated=%@&variant=standard&ratingRange=&time=%ld&increment=%ld&color=random",
        @"false",   // casual only: this client never creates rated games
        (long)timeMinutes,
        (long)increment];
    request.HTTPBody = [bodyString dataUsingEncoding:NSUTF8StringEncoding];
    NSLog(@"[SEEK] POST /api/board/seek body=%@", bodyString);

    self.seekNDJSONBufferData = [NSMutableData data];

    // Stream/parse the NDJSON directly from the seek endpoint.
    // connection callback should arrive when a match is accepted (or server closes).
    self.seekConnection = [[NSURLConnection alloc] initWithRequest:request delegate:self startImmediately:YES];
    
}


- (void)prepareGameStreamForGameId:(NSString *)gameId {
    NSLog(@"[GAME] preparing game stream for gameId=%@ (stub)", gameId);

    // placeholder: existing codebase will open /api/board/game/stream/{gameId}.
    // leave as stub for now.
}

- (NSURL *)URLForEndpoint:(NSString *)endpoint
{
    NSString *base = [self.baseURL absoluteString];

    if ([base hasSuffix:@"/"])
        base = [base substringToIndex:base.length - 1];

    if (![endpoint hasPrefix:@"/"])
        endpoint = [@"/" stringByAppendingString:endpoint];

    return [NSURL URLWithString:[base stringByAppendingString:endpoint]];
}

+ (void)authenticateWithToken:(NSString *)token
                   completion:(void (^)(BOOL success))completion
{
    NSString *urlString =
        [NSString stringWithFormat:@"%@/api/account",
                                   [[self shared] baseURL]];

    NSMutableURLRequest *request =
        [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlString]];

    request.HTTPMethod = @"GET";

    [request setValue:[NSString stringWithFormat:@"Bearer %@", token]
   forHTTPHeaderField:@"Authorization"];

    [NSURLConnection sendAsynchronousRequest:request
                                       queue:[NSOperationQueue mainQueue]
                           completionHandler:^(NSURLResponse *response,
                                               NSData *data,
                                               NSError *error)
    {
        NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;

        if (!error && http.statusCode == 200) {

            [LCSAPIClient shared].authToken = token;

            [[NSUserDefaults standardUserDefaults]
                setObject:token
                    forKey:@"lcs_access_token"];

            [[NSUserDefaults standardUserDefaults] synchronize];

            completion(YES);

        } else {

            completion(NO);

        }
    }];
}
- (void)stopBoardEventStream {
    
    if (self.boardEventConnection) {
        NSLog(@"[SSE] Closing board event stream");
        
        [self.boardEventConnection cancel];
        self.boardEventConnection = nil;
    }
    
    self.boardEventSSETextBuffer = [NSMutableString string];
    self.boardEventBuffer = [NSMutableData data];
}
@end