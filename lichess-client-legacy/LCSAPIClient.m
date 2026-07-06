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
@property (nonatomic, assign) NSInteger seekHTTPStatusCode;
@end


@implementation LCSAPIClient

+ (instancetype)shared {
    static LCSAPIClient *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[LCSAPIClient alloc] init];
        shared.baseURL = [NSURL URLWithString:@"http://192.168.100.116:3001/proxy"]; // please use this to reference lichess API temporarily until I add a toggle to switch between a proxy and official servers (only to be used with a TLS patch!)
    });
    return shared;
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
    
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    
    [request setHTTPMethod:method];
    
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

#pragma mark - Execute

- (void)execute:(NSURLRequest *)request
     completion:(void(^)(NSDictionary *json, NSError *error))completion
{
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

    NSURL *url = [NSURL URLWithString:@"/api/stream/event" relativeToURL:self.baseURL];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = @"GET";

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

    if (self.boardEventConnection) {
        [self.boardEventConnection cancel];
        self.boardEventConnection = nil;
    }

    if (self.seekConnection) {
        [self.seekConnection cancel];
        self.seekConnection = nil;
    }

    if (self.seekCompletion) {
        void (^completion)(NSError *) = self.seekCompletion;
        self.seekCompletion = nil;
        NSError *canceled = [NSError errorWithDomain:@"API"
                                               code:-999
                                           userInfo:@{NSLocalizedDescriptionKey : @"Seek cancelled"}];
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
        }
    } else if ([eventType isEqualToString:@"challenge"]) {
        userInfo = @{ LCSAPIClientNotificationEventTypeKey : (eventType ? eventType : @"challenge"),
                      LCSAPIClientNotificationPayloadKey : (json ? json : @{}),
                      LCSAPIClientNotificationGameIdKey : @"" };

        [[NSNotificationCenter defaultCenter] postNotificationName:LCSAPIClientChallengeNotification
                                                            object:nil
                                                          userInfo:userInfo];
    } else {
        userInfo = @{ LCSAPIClientNotificationEventTypeKey : (eventType ? eventType : @""),
                      LCSAPIClientNotificationPayloadKey : (json ? json : @{}),
                      LCSAPIClientNotificationGameIdKey : @"" };

        [[NSNotificationCenter defaultCenter] postNotificationName:LCSAPIClientStreamEventNotification
                                                            object:nil
                                                          userInfo:userInfo];
    }
}

#pragma mark - NSURLConnection Delegate (SSE)

- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response {
    NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;

    if (connection == self.boardEventConnection) {
        NSLog(@"[SSE] Connection opened status=%ld", (long)http.statusCode);
        [[NSNotificationCenter defaultCenter] postNotificationName:LCSAPIClientStreamOpenedNotification
                                                            object:nil
                                                          userInfo:@{LCSAPIClientNotificationPayloadKey : http ? @{@"status" : @(http.statusCode)} : @{}}];
    } else if (connection == self.seekConnection) {
        self.seekHTTPStatusCode = http.statusCode;
        NSLog(@"[SEEK] Connection opened status=%ld", (long)http.statusCode);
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
        }

        if (!endsWithDelimiter && blocks.count > 0) {
            NSString *remainder = blocks.lastObject;
            if (!remainder) remainder = @"";
            self.boardEventSSETextBuffer = [NSMutableString stringWithString:remainder];
        } else {
            self.boardEventSSETextBuffer = [NSMutableString string];
        }
        return;
    }

    if (connection == self.seekConnection) {
        if (!self.seekNDJSONBufferData) self.seekNDJSONBufferData = [NSMutableData data];
        [self.seekNDJSONBufferData appendData:data];

        NSString *bufStr = [[NSString alloc] initWithData:self.seekNDJSONBufferData encoding:NSUTF8StringEncoding];
        if (!bufStr) return;

        NSArray *lines = [bufStr componentsSeparatedByString:@"\n"];
        BOOL endsWithNewline = [bufStr hasSuffix:@"\n"];
        NSUInteger lastIndexToParse = endsWithNewline ? (lines.count - 1) : (lines.count > 0 ? lines.count - 2 : 0);
        if ((NSInteger)lastIndexToParse < 0) return;

        for (NSUInteger i = 0; i <= lastIndexToParse; i++) {
            NSString *line = lines[i];
            NSString *trim = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (trim.length == 0) continue;

            NSError *jsonErr = nil;
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:[trim dataUsingEncoding:NSUTF8StringEncoding]
                                                                   options:0
                                                                     error:&jsonErr];
            if (jsonErr) {
                NSLog(@"[SEEK] NDJSON parse error: %@ line=%@", jsonErr, trim);
                continue;
            }

            NSString *gameId = nil;
            id gid = [json objectForKey:@"id"];

            if ([gid isKindOfClass:[NSString class]]) gameId = gid;

            if (gameId.length > 0) {
                NSLog(@"[SEEK] accepted gameId=%@", gameId);
                self.isSeeking = NO;
                [self prepareGameStreamForGameId:gameId];

                if (self.seekCompletion) {
                    void (^completion)(NSError *) = self.seekCompletion;
                    self.seekCompletion = nil;
                    completion(nil);
                }

                [self.seekConnection cancel];
                self.seekConnection = nil;
                self.seekNDJSONBufferData = [NSMutableData data];
                return;
            }
        }

        if (!endsWithNewline && lines.count > 0) {
            NSString *remainder = lines.lastObject;
            if (!remainder) remainder = @"";
            self.seekNDJSONBufferData = [[remainder dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
        } else {
            self.seekNDJSONBufferData = [NSMutableData data];
        }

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
        NSLog(@"[SEEK] seekConnection finished (status=%ld)", (long)self.seekHTTPStatusCode);
        self.seekConnection = nil;
        self.seekNDJSONBufferData = [NSMutableData data];

        if (self.isSeeking) {
            if (self.seekHTTPStatusCode != 0 && self.seekHTTPStatusCode != 200) {
                // A non-2xx status means the seek itself was rejected (bad
                // params, etc.) - this is a genuine failure.
                self.isSeeking = NO;
                if (self.seekCompletion) {
                    void (^completion)(NSError *) = self.seekCompletion;
                    self.seekCompletion = nil;
                    NSError *rejectedErr = [NSError errorWithDomain:@"API"
                                                                code:self.seekHTTPStatusCode
                                                            userInfo:@{NSLocalizedDescriptionKey : @"Seek was rejected by the server"}];
                    completion(rejectedErr);
                }
            } else {
                // A clean close on a 200 seek connection is the *expected*
                // way lichess reports a real-time-seek match: the
                // application/x-ndjson body is just periodic blank lines,
                // and the connection closes with no data at all as soon as
                // an opponent is found. The actual game id is announced
                // separately as a "gameStart" event on the board event
                // stream (see handleBoardEventFromSSE:data:), which is what
                // clears isSeeking and delivers the game id from here on.
                NSLog(@"[SEEK] stream closed cleanly - awaiting gameStart on the board event stream");
                if (self.seekCompletion) {
                    void (^completion)(NSError *) = self.seekCompletion;
                    self.seekCompletion = nil;
                    completion(nil);
                }
            }
        }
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
    NSInteger timeMinutes = clock / 60;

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

    NSURL *url = [NSURL URLWithString:@"/api/board/seek" relativeToURL:self.baseURL];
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

    // Match the official cURL body shape.
    NSString *bodyString = [NSString stringWithFormat:@"rated=%@&time=%ld&increment=%ld",
                             rated ? @"true" : @"false",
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


@end