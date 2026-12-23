#import <Cocoa/Cocoa.h>

/// Shows the selected window at its real size and place, behind the switcher. The picture stays in memory only.
@interface SwitcherPreview : NSObject
/// Shows a window after a short pause, so moving quickly through the list doesn't flicker. 0 hides the preview.
- (void)showWindow:(CGWindowID)windowId below:(NSWindow *)switcher;
- (void)hide;
/// Position of a window in screen coordinates; NSZeroRect when macOS doesn't list it.
+ (NSRect)frameOfWindow:(CGWindowID)windowId;
@end
