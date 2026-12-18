//
//  LCSPGN.h
//  lichess-client-legacy
//
//  Parses one PGN game (headers + mainline moves) using the verified rules core.
//  Comments, variations, NAGs and move numbers are ignored.
//

#import <Foundation/Foundation.h>

@interface LCSPGN : NSObject

@property (nonatomic, readonly) NSDictionary *headers;   // Event, White, Black, Result, ...
@property (nonatomic, readonly) NSArray *sans;           // "e4", "Nf6", ...
@property (nonatomic, readonly) NSArray *ucis;           // "e2e4", ...

// Returns nil and sets *error to a readable message when the text has no usable game.
+ (LCSPGN *)parse:(NSString *)text error:(NSString **)error;

// Pulls a lichess game id (8 or 12 chars) out of a URL or bare id; nil if none.
+ (NSString *)lichessGameIdFromString:(NSString *)text;

@end
