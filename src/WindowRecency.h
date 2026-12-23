#import <Foundation/Foundation.h>

/// Remembers which window was used most recently. Main thread only.
@interface WindowRecency : NSObject

/// The window just got the focus. Zero is ignored.
- (void)noteWindow:(uint32_t)windowId;
/// Adds windows not seen before behind the known ones, keeping their order.
- (void)seedWithOrder:(NSArray<NSNumber *> *)windowIds;
/// The given ids, most recently used first. Unknown ids go last, in the order given.
- (NSArray<NSNumber *> *)sortedIds:(NSArray<NSNumber *> *)windowIds;

@end
