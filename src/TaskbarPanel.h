#import <Cocoa/Cocoa.h>
#import "WindowManager.h"
#import "TaskbarButton.h"


@interface TaskbarPanel : NSPanel

@property (nonatomic, assign) NSInteger screenIndex;
@property (nonatomic, assign) TaskbarButtonStyle currentButtonStyle;

- (instancetype)initWithScreen:(NSScreen *)screen screenIndex:(NSInteger)index;
- (void)updateLayoutWithScreen:(NSScreen *)screen;
- (void)showTaskbar;
- (void)hideTaskbar;
- (void)rebuildButtons;
- (void)toggleStartMenu;
/// Keyboard shortcut ⌃⌥1–9: acts like clicking the button at that position.
- (void)activateButtonAtIndex:(NSUInteger)index;
- (void)showTaskbarContextMenuWithEvent:(NSEvent *)event fromView:(NSView *)view;

@end
