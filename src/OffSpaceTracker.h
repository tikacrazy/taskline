#import <Foundation/Foundation.h>

/// macOS only lists the windows on the visible Spaces. This tells windows that went out of sight
/// because the Space changed (keep them) from windows that were closed (forget them).
/// Used from one thread at a time.
@interface OffSpaceTracker : NSObject

/// Ids of windows that are on another Space, after a scan.
/// `present`: ids the scan found. `existing`: asks whether a window still exists at all.
/// `spaceChange`: time of the last Space change (0 if none). Times are in seconds.
- (NSSet<NSNumber *> *)updateWithPresent:(NSSet<NSNumber *> *)present
                             spaceChange:(double)spaceChange
                                     now:(double)now
                                existing:(BOOL (^)(NSNumber *windowId))existing;

/// Taskline is closing this window: when it disappears, it is gone, even right after a Space change.
- (void)windowIsClosing:(NSNumber *)windowId;

/// The window just disappeared and could still turn out to be on another Space.
- (BOOL)isUndecided:(NSNumber *)windowId now:(double)now;

@end
