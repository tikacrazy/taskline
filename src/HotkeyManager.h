#import <Cocoa/Cocoa.h>

/// System-wide keyboard shortcuts through Carbon's RegisterEventHotKey.
/// Needs no extra permission. Handlers run on the main thread.
@interface HotkeyManager : NSObject

+ (instancetype)shared;

/// keyCode is a virtual key code (kVK_*); modifiers are NSEventModifierFlags.
/// Returns NO if the shortcut is already taken by another app or the system.
- (BOOL)registerKeyCode:(UInt32)keyCode modifiers:(NSEventModifierFlags)modifiers handler:(void (^)(void))handler;
/// The same, in a named group that can be removed on its own.
- (BOOL)registerKeyCode:(UInt32)keyCode modifiers:(NSEventModifierFlags)modifiers group:(NSString *)group handler:(void (^)(void))handler;
- (void)unregisterGroup:(NSString *)group;
- (void)unregisterAll;

/// "⌃⌥S" style text for a shortcut.
+ (NSString *)displayStringForKeyCode:(UInt32)keyCode modifiers:(NSEventModifierFlags)modifiers;

@end
