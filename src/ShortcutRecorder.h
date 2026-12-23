#import <Cocoa/Cocoa.h>

/// A button that records a keyboard shortcut: click it, then press the keys.
/// Escape cancels; Delete clears the shortcut.
@interface ShortcutRecorder : NSButton

@property (nonatomic, assign) NSInteger keyCode; // -1 = none
@property (nonatomic, assign) NSEventModifierFlags modifiers;
@property (nonatomic, copy) void (^onChange)(NSInteger keyCode, NSEventModifierFlags modifiers);

@end
