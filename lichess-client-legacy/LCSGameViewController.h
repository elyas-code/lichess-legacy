//
//  LCSGameViewController.h
//  lichess-client-legacy
//
//  Created by Elyas Rahimi on 7/5/26.
//  Copyright (c) 2026 Elyas Rahimi. All rights reserved.
//

#import <UIKit/UIKit.h>

@interface LCSGameViewController : UIViewController

- (id)initWithGameId:(NSString *)gameId;

// Offline game against the bundled Stockfish (no network, no account). level 1...8.
- (id)initWithEngineLevel:(NSInteger)level;


@end