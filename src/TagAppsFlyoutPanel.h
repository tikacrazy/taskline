#import <Cocoa/Cocoa.h>

/// Frosted-glass flyout window showing all installed apps that carry a specific Finder tag.
@interface TagAppsFlyoutPanel : NSPanel

@property (nonatomic, copy, readonly) NSString *currentTagName;

- (void)toggleAboveView:(NSView *)anchor onScreen:(NSScreen *)screen forTag:(NSString *)tagName;
- (void)showAboveView:(NSView *)anchor onScreen:(NSScreen *)screen forTag:(NSString *)tagName;
- (void)closeFlyout;

@end
