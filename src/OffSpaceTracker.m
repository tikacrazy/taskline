#import "OffSpaceTracker.h"

// A scan can run while the Space is still sliding, a little before or after macOS reports the change.
static const double kSlack = 2.0;

@implementation OffSpaceTracker {
    NSSet<NSNumber *> *_present;
    NSMutableDictionary<NSNumber *, NSNumber *> *_missingSince;
    NSMutableSet<NSNumber *> *_offSpace;
    NSMutableSet<NSNumber *> *_closing;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _present = [NSSet set];
        _missingSince = [NSMutableDictionary dictionary];
        _offSpace = [NSMutableSet set];
        _closing = [NSMutableSet set];
    }
    return self;
}

- (NSSet<NSNumber *> *)updateWithPresent:(NSSet<NSNumber *> *)present
                             spaceChange:(double)spaceChange
                                     now:(double)now
                                existing:(BOOL (^)(NSNumber *))existing {
    for (NSNumber *wid in _present) {
        if ([present containsObject:wid]) continue;
        if ([_closing containsObject:wid]) [_closing removeObject:wid];
        else _missingSince[wid] = @(now);
    }
    for (NSNumber *wid in _missingSince.allKeys) {
        double since = _missingSince[wid].doubleValue;
        if ([present containsObject:wid]) {
            [_missingSince removeObjectForKey:wid];
        } else if (spaceChange > 0 && fabs(since - spaceChange) <= kSlack) {
            [_offSpace addObject:wid];
            [_missingSince removeObjectForKey:wid];
        } else if (now - since > kSlack) {
            [_missingSince removeObjectForKey:wid];
        }
    }
    for (NSNumber *wid in _offSpace.allObjects) {
        if ([present containsObject:wid] || !existing(wid)) [_offSpace removeObject:wid];
    }
    _present = [present copy];
    return [_offSpace copy];
}

- (void)windowIsClosing:(NSNumber *)windowId {
    if ([_present containsObject:windowId]) [_closing addObject:windowId];
    [_missingSince removeObjectForKey:windowId];
    [_offSpace removeObject:windowId];
}

- (BOOL)isUndecided:(NSNumber *)windowId now:(double)now {
    NSNumber *since = _missingSince[windowId];
    return since && now - since.doubleValue <= kSlack;
}

@end
