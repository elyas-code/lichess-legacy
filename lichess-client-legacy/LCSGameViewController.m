//
//  LCSGameViewController.m
//  lichess-client-legacy
//
//  Created by Elyas Rahimi on 7/5/26.
//  Copyright (c) 2026 Elyas Rahimi. All rights reserved.
//

#import "LCSGameViewController.h"
#import "LCSAPIClient.h"

@interface LCSGameViewController () {
    NSString *_gameId;
    UILabel *_statusLabel;
}
@end

@implementation LCSGameViewController

- (id)initWithGameId:(NSString *)gameId {
    self = [super init];
    if (self) {
        _gameId = [gameId copy];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    
    self.view.backgroundColor = [UIColor whiteColor];
    self.title = @"Game";
    
    _statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 100, 280, 40)];
    _statusLabel.text = @"Loading game...";
    [self.view addSubview:_statusLabel];
    
    [self loadGame];
}

- (void)loadGame {
    
    NSString *endpoint =
    [NSString stringWithFormat:@"/api/board/game/%@", _gameId];
    
    [[LCSAPIClient shared] GET:endpoint
                    parameters:nil
                    completion:^(NSDictionary *json, NSError *error) {
                        
                        if (error) {
                            _statusLabel.text = @"Error loading game";
                            return;
                        }
                        
                        dispatch_async(dispatch_get_main_queue(), ^{
                            _statusLabel.text =
                            [NSString stringWithFormat:@"Game loaded: %@", json[@"id"]];
                        });
                        
                        NSLog(@"GAME DATA: %@", json);
                    }];
}

@end