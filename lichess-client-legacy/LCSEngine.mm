//
//  LCSEngine.mm
//  lichess-client-legacy
//

#import "LCSEngine.h"
#include <streambuf>
#include <iostream>
#include <string>
#include <deque>
#include <mutex>
#include <condition_variable>

int lcs_stockfish_main(int argc, char *argv[]);

namespace {

// std::cin replacement: blocks until the app pushes a command line.
class InBuf : public std::streambuf {
public:
    void push(const std::string &line) {
        std::lock_guard<std::mutex> lock(m_);
        q_.push_back(line + "\n");
        cv_.notify_one();
    }
protected:
    int_type underflow() {
        if (gptr() < egptr()) return traits_type::to_int_type(*gptr());
        std::unique_lock<std::mutex> lock(m_);
        while (q_.empty()) cv_.wait(lock);
        cur_ = q_.front();
        q_.pop_front();
        setg(&cur_[0], &cur_[0], &cur_[0] + cur_.size());
        return traits_type::to_int_type(*gptr());
    }
private:
    std::mutex m_;
    std::condition_variable cv_;
    std::deque<std::string> q_;
    std::string cur_;
};

// std::cout replacement: hands every complete line to a callback.
class OutBuf : public std::streambuf {
public:
    void (^onLine)(NSString *);
protected:
    int_type overflow(int_type c) {
        if (c == traits_type::eof()) return traits_type::not_eof(c);
        if (c == '\n') {
            if (onLine) {
                NSString *s = [[NSString alloc] initWithBytes:line_.data() length:line_.size() encoding:NSUTF8StringEncoding];
                if (s) onLine(s);
            }
            line_.clear();
        } else if (c != '\r') {
            line_.push_back((char)c);
        }
        return c;
    }
private:
    std::string line_;
};

InBuf gIn;
OutBuf gOut;

} // namespace

#pragma mark -

@interface LCSEngine () {
    BOOL _started;
    NSMutableArray *_queue;            // pending requests (dictionaries)
    NSMutableDictionary *_current;     // running request
    NSMutableDictionary *_best;        // last info line for the running request
}
@end

@implementation LCSEngine

+ (LCSEngine *)shared {
    static LCSEngine *e;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ e = [[LCSEngine alloc] init]; });
    return e;
}

- (id)init {
    self = [super init];
    if (self) _queue = [NSMutableArray array];
    return self;
}

- (void)startIfNeeded {
    if (_started) return;
    _started = YES;
    __weak LCSEngine *weakSelf = self;
    gOut.onLine = ^(NSString *line) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf handleLine:line]; });
    };
    std::cin.rdbuf(&gIn);
    std::cout.rdbuf(&gOut);
    NSThread *t = [[NSThread alloc] initWithTarget:self selector:@selector(engineMain) object:nil];
    [t setStackSize:4 * 1024 * 1024];
    [t start];
}

- (void)engineMain {
    @autoreleasepool {
        char arg0[] = "stockfish";
        char *argv[] = { arg0, NULL };
        lcs_stockfish_main(1, argv);
    }
}

- (void)send:(NSString *)cmd {
    gIn.push(std::string([cmd UTF8String]));
}

#pragma mark - Requests

- (void)analyzeFEN:(NSString *)fen moveTimeMS:(NSInteger)ms completion:(void (^)(NSDictionary *))completion {
    [self startIfNeeded];
    NSMutableDictionary *req = [NSMutableDictionary dictionary];
    [req setObject:fen forKey:@"fen"];
    [req setObject:[NSNumber numberWithInteger:ms] forKey:@"ms"];
    [req setObject:[completion copy] forKey:@"done"];
    [_queue addObject:req];
    [self startNext];
}

- (void)bestMoveForFEN:(NSString *)fen moveTimeMS:(NSInteger)ms skillLevel:(NSInteger)skill
           completion:(void (^)(NSString *))completion {
    [self startIfNeeded];
    NSMutableDictionary *req = [NSMutableDictionary dictionary];
    [req setObject:fen forKey:@"fen"];
    [req setObject:[NSNumber numberWithInteger:ms] forKey:@"ms"];
    [req setObject:[NSNumber numberWithInteger:MAX(0, MIN(20, skill))] forKey:@"skill"];
    [req setObject:[^(NSDictionary *info) {
        NSString *m = [info objectForKey:@"bestmove"];
        if (completion) completion(m);
    } copy] forKey:@"done"];
    [_queue addObject:req];
    [self startNext];
}

- (void)startNext {
    if (_current || _queue.count == 0) return;
    _current = [_queue objectAtIndex:0];
    [_queue removeObjectAtIndex:0];
    _best = nil;
    NSNumber *skill = [_current objectForKey:@"skill"];
    [self send:[NSString stringWithFormat:@"setoption name Skill Level value %ld", (long)(skill ? [skill integerValue] : 20)]];
    [self send:[NSString stringWithFormat:@"position fen %@", [_current objectForKey:@"fen"]]];
    [self send:[NSString stringWithFormat:@"go movetime %ld", (long)[[_current objectForKey:@"ms"] integerValue]]];
}

- (void)cancelAll {
    [_queue removeAllObjects];
    if (_current) {
        [_current setObject:[NSNumber numberWithBool:YES] forKey:@"cancelled"];
        [self send:@"stop"];
    }
}

#pragma mark - Engine output

- (void)handleLine:(NSString *)line {
    if ([line hasPrefix:@"info "] && _current) {
        NSArray *t = [line componentsSeparatedByString:@" "];
        NSInteger depth = 0, multipv = 1, cp = 0, mate = 0;
        BOOL haveScore = NO;
        NSMutableArray *pv = [NSMutableArray array];
        for (NSUInteger i = 1; i < t.count; i++) {
            NSString *k = [t objectAtIndex:i];
            if ([k isEqualToString:@"depth"] && i + 1 < t.count) depth = [[t objectAtIndex:++i] integerValue];
            else if ([k isEqualToString:@"multipv"] && i + 1 < t.count) multipv = [[t objectAtIndex:++i] integerValue];
            else if ([k isEqualToString:@"score"] && i + 2 < t.count) {
                NSString *kind = [t objectAtIndex:++i];
                NSInteger v = [[t objectAtIndex:++i] integerValue];
                if ([kind isEqualToString:@"cp"]) { cp = v; mate = 0; haveScore = YES; }
                else if ([kind isEqualToString:@"mate"]) { mate = v; cp = v > 0 ? 10000 - v : -10000 - v; haveScore = YES; }
            } else if ([k isEqualToString:@"pv"]) {
                for (i = i + 1; i < t.count; i++) if ([[t objectAtIndex:i] length]) [pv addObject:[t objectAtIndex:i]];
            }
        }
        // Skip partial results from aspiration-window fail-highs/lows (short, unreliable lines).
        BOOL partial = ([line rangeOfString:@" lowerbound"].location != NSNotFound ||
                        [line rangeOfString:@" upperbound"].location != NSNotFound);
        if (haveScore && !partial && multipv == 1 && pv.count) {
            // UCI scores are from the side to move; report from White's point of view.
            BOOL black = ([[_current objectForKey:@"fen"] rangeOfString:@" b "].location != NSNotFound);
            _best = [NSMutableDictionary dictionaryWithObjectsAndKeys:
                     [NSNumber numberWithInteger:black ? -cp : cp], @"cp",
                     [NSNumber numberWithInteger:black ? -mate : mate], @"mate",
                     [NSNumber numberWithInteger:depth], @"depth",
                     pv, @"pv", nil];
        }
    } else if ([line hasPrefix:@"bestmove"] && _current) {
        NSDictionary *req = _current;
        NSMutableDictionary *result = _best;
        NSArray *bt = [line componentsSeparatedByString:@" "];
        NSString *move = bt.count > 1 ? [bt objectAtIndex:1] : nil;
        if (move.length < 4 || [move isEqualToString:@"(none)"]) move = nil;
        if ([req objectForKey:@"skill"]) {
            // Move requests only need the move that the engine chose (it may differ from the PV at low skill).
            result = move ? [NSMutableDictionary dictionaryWithObject:move forKey:@"bestmove"] : nil;
        }
        _current = nil;
        _best = nil;
        void (^done)(NSDictionary *) = [req objectForKey:@"done"];
        if (![req objectForKey:@"cancelled"] && done) done(result);
        [self startNext];
    }
}

@end
