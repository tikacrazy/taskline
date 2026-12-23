#import <Cocoa/Cocoa.h>

/// "Customize…" in Settings: the window switcher's shortcuts, appearance, behavior and exceptions.
@interface SwitcherSettingsController : NSWindowController
+ (instancetype)sharedController;
/// 0 shortcuts, 1 appearance, 2 behavior, 3 exceptions
- (void)showPage:(NSInteger)page;
@end
