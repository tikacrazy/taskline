#import <Cocoa/Cocoa.h>

/// The Start menu: a search field for apps, a customizable grid of favorite apps,
/// folders and files, and Settings and Power buttons. Type to search, use the arrow
/// keys and Return to open, Escape to close. Right-click an item to add it to Start,
/// remove it, move it or pin it to the taskbar.
@interface StartMenuPanel : NSPanel

- (void)toggleAboveView:(NSView *)anchor onScreen:(NSScreen *)screen;
- (void)showAboveView:(NSView *)anchor onScreen:(NSScreen *)screen;
- (void)closeMenu;

@end
