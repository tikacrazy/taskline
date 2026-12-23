#import <Cocoa/Cocoa.h>

/// The window switcher: hold a shortcut's modifier, press its key to move, let go to switch.
@interface SwitcherController : NSObject

+ (instancetype)shared;

/// Registers the shortcuts from SwitcherConfig, replacing the ones registered before.
- (void)registerShortcuts;

/// Why a shortcut doesn't work, in the user's language; nil when it's fine.
- (NSString *)problemWithShortcut:(NSInteger)index;

/// While Settings records a shortcut the switcher's own shortcuts are off, and ⌘⇥ and ⌘`, which macOS
/// would take, arrive in the handler. Pass nil when done.
- (void)recordKeys:(void (^)(NSInteger keyCode))handler;

@end
