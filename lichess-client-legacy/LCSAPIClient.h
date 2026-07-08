//
//  LCSAPIClient.h
//  lichess-client-legacy
//
//  Created by Elyas Rahimi on 7/5/26.
//  Copyright (c) 2026 Elyas Rahimi. All rights reserved.
//

#import <Foundation/Foundation.h>

extern NSString * const LCSAPIClientStreamOpenedNotification;
extern NSString * const LCSAPIClientStreamClosedNotification;
extern NSString * const LCSAPIClientStreamFailedNotification;
extern NSString * const LCSAPIClientStreamEventNotification;
extern NSString * const LCSAPIClientGameStartNotification;
extern NSString * const LCSAPIClientChallengeNotification;
extern NSString * const LCSAPIClientNotificationStreamKey;
extern NSString * const LCSAPIClientNotificationEventTypeKey;
extern NSString * const LCSAPIClientNotificationPayloadKey;
extern NSString * const LCSAPIClientNotificationGameIdKey;


@interface LCSAPIClient : NSObject

@property (nonatomic, strong) NSString *authToken;
@property (nonatomic, strong) NSURL *baseURL;

// Updates internal baseURL using persisted proxy settings.
- (void)refreshBaseURLFromProxySettings;

@property (nonatomic, strong) NSURLConnection *boardEventConnection;
@property (nonatomic, strong) NSMutableData *boardEventBuffer;
@property (nonatomic, strong) NSMutableString *boardEventSSETextBuffer;
@property (nonatomic, strong) NSURLConnection *seekConnection;
@property (nonatomic, strong) NSMutableData *seekNDJSONBufferData;
@property (nonatomic, copy) void (^seekCompletion)(NSError *error);
@property (nonatomic, assign) BOOL isSeeking;
@property (nonatomic, copy) NSString *pendingGameId;
@property (nonatomic, assign) NSInteger seekHTTPStatusCode;
@property (nonatomic, assign) BOOL seekIsCorrespondence;


@property (nonatomic, copy) NSString *pendingSeekVariant;
@property (nonatomic, copy) NSString *pendingSeekRatingRange;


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

- (void)seekGameWithClock:(NSInteger)clock
                increment:(NSInteger)increment
                    rated:(BOOL)rated
                  variant:(NSString *)variant
              ratingRange:(NSString *)ratingRange
               completion:(void(^)(NSError *error))completion;

- (void)startBoardEventStream;
- (void)cancelActiveSeek;
- (void)prepareGameStreamForGameId:(NSString *)gameId;

- (void)handleBoardEventFromSSE:(NSString *)eventType data:(NSString *)dataStr;
+ (void)authenticateWithToken:(NSString *)code
                  completion:(void (^)(BOOL success))completion;
@end
