#import <Cocoa/Cocoa.h>

/// Which Space each window is on. macOS has no public way to ask, so this reads it through three private
/// CoreGraphics functions, all read-only and looked up at run time. If a macOS update removes them or
/// changes what they return, everything here reports "unknown" and the switcher works without it.
@interface SpaceInfo : NSObject

/// The Spaces right now; nil when macOS doesn't tell.
+ (instancetype)current;

/// 0 when unknown or when the window isn't on any Space.
- (uint64_t)spaceOfWindow:(CGWindowID)windowId;
- (BOOL)isVisible:(uint64_t)space;
/// 1, 2, 3… in Mission Control's order over all displays; 0 for full-screen Spaces, which have no number.
- (NSInteger)numberOfSpace:(uint64_t)space;
/// Position among all Spaces, full-screen ones included, from 1; 0 when unknown.
- (NSInteger)positionOfSpace:(uint64_t)space;

@end
