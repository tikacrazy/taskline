#import "WindowRecency.h"

static const NSUInteger kMaxRemembered = 500;

@implementation WindowRecency {
    NSMutableOrderedSet<NSNumber *> *_order; // most recent first
}

- (instancetype)init {
    self = [super init];
    if (self) _order = [NSMutableOrderedSet orderedSet];
    return self;
}

- (void)noteWindow:(uint32_t)windowId {
    if (windowId == 0) return;
    NSNumber *key = @(windowId);
    [_order removeObject:key];
    [_order insertObject:key atIndex:0];
    if (_order.count > kMaxRemembered) [_order removeObjectAtIndex:_order.count - 1];
}

- (void)seedWithOrder:(NSArray<NSNumber *> *)windowIds {
    for (NSNumber *n in windowIds) {
        if (n.unsignedIntValue != 0 && _order.count < kMaxRemembered) [_order addObject:n];
    }
}

- (NSArray<NSNumber *> *)sortedIds:(NSArray<NSNumber *> *)windowIds {
    NSOrderedSet<NSNumber *> *wanted = [NSOrderedSet orderedSetWithArray:windowIds];
    NSMutableOrderedSet<NSNumber *> *result = [_order mutableCopy];
    [result intersectOrderedSet:wanted];
    [result unionOrderedSet:wanted];
    return result.array;
}

@end
