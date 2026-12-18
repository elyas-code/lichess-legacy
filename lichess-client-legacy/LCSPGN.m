//
//  LCSPGN.m
//  lichess-client-legacy
//

#import "LCSPGN.h"
#import "LCSMoveChecker.h"

@implementation LCSPGN {
    NSDictionary *_headers;
    NSArray *_sans;
    NSArray *_ucis;
}

@synthesize headers = _headers;
@synthesize sans = _sans;
@synthesize ucis = _ucis;

+ (LCSPGN *)parse:(NSString *)text error:(NSString **)error {
    if (text.length == 0) {
        if (error) *error = @"Nothing to parse.";
        return nil;
    }
    NSMutableDictionary *headers = [NSMutableDictionary dictionary];
    NSMutableString *body = [NSMutableString string];

    // Headers: lines like [White "Magnus"]; everything else is movetext.
    for (NSString *rawLine in [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        NSString *line = [rawLine stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if ([line hasPrefix:@"["] && [line hasSuffix:@"]"]) {
            NSRange q1 = [line rangeOfString:@"\""];
            NSRange q2 = [line rangeOfString:@"\"" options:NSBackwardsSearch];
            NSRange sp = [line rangeOfString:@" "];
            if (q1.location != NSNotFound && q2.location > q1.location && sp.location != NSNotFound && sp.location > 1) {
                NSString *key = [line substringWithRange:NSMakeRange(1, sp.location - 1)];
                NSString *val = [line substringWithRange:NSMakeRange(q1.location + 1, q2.location - q1.location - 1)];
                [headers setObject:val forKey:key];
            }
            continue;
        }
        if ([line hasPrefix:@"%"]) continue;
        // A second game starts here; only the first one is used.
        if ([body length] > 0 && [line hasPrefix:@"[Event "]) break;
        [body appendString:line];
        [body appendString:@" "];
    }

    if ([headers objectForKey:@"FEN"] && ![[headers objectForKey:@"FEN"] hasPrefix:@"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq"]) {
        if (error) *error = @"Games that start from a custom position are not supported yet.";
        return nil;
    }

    // Strip {comments}, ;line comments, (variations, nested).
    NSMutableString *clean = [NSMutableString string];
    NSInteger brace = 0, paren = 0;
    BOOL lineComment = NO;
    for (NSUInteger i = 0; i < body.length; i++) {
        unichar c = [body characterAtIndex:i];
        if (lineComment) continue;           // lines were already joined, so ';' ends the text
        if (c == ';' && brace == 0) { lineComment = YES; continue; }
        if (c == '{') { brace++; continue; }
        if (c == '}') { if (brace > 0) brace--; continue; }
        if (brace > 0) continue;
        if (c == '(') { paren++; continue; }
        if (c == ')') { if (paren > 0) paren--; continue; }
        if (paren > 0) continue;
        [clean appendFormat:@"%C", c];
    }

    LCSMoveChecker *checker = [[LCSMoveChecker alloc] init];
    NSMutableArray *sans = [NSMutableArray array];
    NSMutableArray *ucis = [NSMutableArray array];

    for (NSString *tok in [clean componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
        if (tok.length == 0) continue;
        if ([tok hasPrefix:@"$"]) continue;                                   // NAG
        if ([tok isEqualToString:@"1-0"] || [tok isEqualToString:@"0-1"] ||
            [tok isEqualToString:@"1/2-1/2"] || [tok isEqualToString:@"*"]) break;

        // Drop a leading move number: "12." / "12..." / "12.Nf3"
        NSString *move = tok;
        NSRange dot = [move rangeOfString:@"."];
        if (dot.location != NSNotFound) {
            NSString *num = [move substringToIndex:dot.location];
            if ([num length] > 0 && [[num stringByTrimmingCharactersInSet:[NSCharacterSet decimalDigitCharacterSet]] length] == 0) {
                NSUInteger k = dot.location;
                while (k < move.length && [move characterAtIndex:k] == '.') k++;
                move = [move substringFromIndex:k];
            }
        }
        if (move.length == 0) continue;
        if ([move isEqualToString:@"--"] || [move isEqualToString:@"Z0"]) {
            if (error) *error = @"Null moves are not supported.";
            return nil;
        }

        NSString *uci = [checker uciForSAN:move];
        if (!uci) {
            if (error) {
                *error = [NSString stringWithFormat:@"Could not read move %lu: \"%@\".",
                          (unsigned long)(ucis.count / 2 + 1), move];
            }
            return nil;
        }
        NSString *san = [checker sanForUCI:uci];
        [checker applyUCI:uci];
        [ucis addObject:uci];
        [sans addObject:san];
    }

    if (ucis.count == 0) {
        if (error) *error = @"No moves found. Paste a PGN or a list like \"1. e4 e5 2. Nf3\".";
        return nil;
    }
    LCSPGN *g = [[LCSPGN alloc] init];
    g->_headers = headers;
    g->_sans = sans;
    g->_ucis = ucis;
    return g;
}

+ (NSString *)lichessGameIdFromString:(NSString *)text {
    NSString *t = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSRange q = [t rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"?#"]];
    if (q.location != NSNotFound) t = [t substringToIndex:q.location];
    NSArray *parts = [t componentsSeparatedByString:@"/"];
    for (NSInteger i = (NSInteger)parts.count - 1; i >= 0; i--) {
        NSString *p = [parts objectAtIndex:i];
        if (p.length == 0 || [p isEqualToString:@"black"] || [p isEqualToString:@"white"]) continue;
        NSCharacterSet *alnum = [NSCharacterSet alphanumericCharacterSet];
        if ([[p stringByTrimmingCharactersInSet:alnum] length] != 0) return nil;
        if (p.length == 8 || p.length == 12) return [p substringToIndex:8];
        return nil;
    }
    return nil;
}

@end
