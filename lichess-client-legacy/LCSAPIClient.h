//
//  LCSAPIClient.h
//  lichess-client-legacy
//
//  Created by Elyas Rahimi on 7/5/26.
//  Copyright (c) 2026 Elyas Rahimi. All rights reserved.
//

#import <Foundation/Foundation.h>

@interface LCSAPIClient : NSObject

@property (nonatomic, strong) NSString *authToken;
@property (nonatomic, strong) NSURL *baseURL;
@property (nonatomic, strong) NSURLConnection *seekConnection;
@property (nonatomic, strong) NSMutableData *seekBuffer;
@property (nonatomic, copy) void (^seekCompletion)(NSError *error);

+ (instancetype)shared;

- (void)GET:(NSString *)endpoint
 parameters:(NSDictionary *)params
 completion:(void(^)(NSDictionary *json, NSError *error))completion;

- (void)POST:(NSString *)endpoint
  parameters:(NSDictionary *)params
  completion:(void(^)(NSDictionary *json, NSError *error))completion;

- (void)seekGameWithClock:(NSInteger)clock
                    increment:(NSInteger)increment
                    rated:(BOOL)rated
                    completion:(void(^)(NSError *error))completion;
@end