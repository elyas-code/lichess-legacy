//
//  LCSAPIClient.m
//  lichess-client-legacy
//
//  Created by Elyas Rahimi on 7/5/26.
//  Copyright (c) 2026 Elyas Rahimi. All rights reserved.
//

#import "LCSAPIClient.h"

@interface LCSAPIClient ()
@end

@implementation LCSAPIClient

+ (instancetype)shared {
    static LCSAPIClient *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[LCSAPIClient alloc] init];
        shared.baseURL = [NSURL URLWithString:@"http://192.168.100.116:3000/proxy"]; // please use this to reference lichess API temporarily until I add a toggle to switch between a proxy and official servers (only to be used with a TLS patch!)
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
- (void)seekGameWithClock:(NSInteger)clock
                increment:(NSInteger)increment
                    rated:(BOOL)rated
               completion:(void(^)(NSError *error))completion
{
    NSLog(@"SEEK REQUEST START");
    
    NSURL *url = [NSURL URLWithString:@"/api/board/seek"
                        relativeToURL:self.baseURL];
    
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = @"POST";
    
    [request setValue:@"application/x-www-form-urlencoded"
   forHTTPHeaderField:@"Content-Type"];
    
    if (self.authToken) {
        [request setValue:[NSString stringWithFormat:@"Bearer %@", self.authToken]
       forHTTPHeaderField:@"Authorization"];
    }
    
    NSString *bodyString =
    [NSString stringWithFormat:@"rated=%@&time=%ld&increment=%ld",
     rated ? @"true" : @"false",
     (long)(clock / 60),
     (long)increment];
    
    request.HTTPBody = [bodyString dataUsingEncoding:NSUTF8StringEncoding];
    
    NSLog(@"SEEK BODY: %@", bodyString);
    
    [NSURLConnection sendAsynchronousRequest:request
                                       queue:[NSOperationQueue mainQueue]
                           completionHandler:^(NSURLResponse *response,
                                               NSData *data,
                                               NSError *error)
     {
         if (error) {
             NSLog(@"SEEK ERROR: %@", error);
             if (completion) completion(error);
             return;
         }
         
         NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
         NSLog(@"SEEK STATUS: %ld", (long)http.statusCode);
         
         NSString *raw = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
         NSLog(@"SEEK RAW RESPONSE: %@", raw);
         
         if (http.statusCode == 200 || http.statusCode == 204) {
             if (completion) completion(nil);
             return;
         }
         
         NSError *err = [NSError errorWithDomain:@"API"
                                            code:http.statusCode
                                        userInfo:@{
                       NSLocalizedDescriptionKey: raw ?: @"Seek failed"
                         }];
         
         if (completion) completion(err);
     }];
}
- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response {
    NSLog(@"SEEK CONNECTED (stream open)");
}

- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)data {
    NSString *chunk = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSLog(@"SEEK STREAM CHUNK: %@", chunk);
    
    // Lichess may send multiple SSE events here
}
- (void)connectionDidFinishLoading:(NSURLConnection *)connection {
    NSLog(@"SEEK ENDED");
    
    if (self.seekCompletion) {
        self.seekCompletion(nil);
    }
}

- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error {
    NSLog(@"SEEK FAILED: %@", error);
    
    if (self.seekCompletion) {
        self.seekCompletion(error);
    }
}

@end