#import <Cocoa/Cocoa.h>

/// The window switcher: hold the shortcut's modifier, press Tab to move, let go to switch.
@interface SwitcherController : NSObject

+ (instancetype)shared;

/// Registers the shortcuts chosen in Settings. HotkeyManager must have been cleared first.
- (void)registerShortcuts;

/// The shortcut can't be used right now because AltTab is running and uses it too.
@property (nonatomic, readonly) BOOL blockedByAltTab;

/// "⌥⇥" style names of the choices, in the order of TasklinePrefs.switcherShortcut.
+ (NSArray<NSString *> *)shortcutNames;

@end
