#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

/// Small helpers that build a settings window in the style of macOS System Settings:
/// a header, section titles and rounded cards of rows with the control on the right.
@interface SettingsKit : NSObject

/// App icon, name and a secondary line (for example the version).
+ (NSView *)headerWithTitle:(NSString *)title subtitle:(NSString *)subtitle;

/// A section title with an SF Symbol in a colored rounded square.
+ (NSView *)sectionTitle:(NSString *)title symbol:(NSString *)symbol color:(NSColor *)color;

/// A rounded card holding rows separated by thin lines.
+ (NSView *)cardWithRows:(NSArray<NSView *> *)rows;

/// A row: title (and optional smaller subtitle) on the left, control on the right.
+ (NSView *)rowWithTitle:(NSString *)title subtitle:(nullable NSString *)subtitle control:(nullable NSView *)control;

/// A row whose only content is a wrapping secondary note.
+ (NSView *)noteRow:(NSString *)text;

/// A small switch wired to target/action.
+ (NSSwitch *)switchWithTarget:(id)target action:(SEL)action;

/// Keys drawn like keycaps, for example @[@"⌃", @"⌥", @"S"].
+ (NSView *)keycaps:(NSArray<NSString *> *)keys;

/// Vertical stack of all views, with spacing tuned for sections and cards.
+ (NSStackView *)formWithViews:(NSArray<NSView *> *)views width:(CGFloat)width;

/// Puts the form into the window's content view and sizes the window to fit.
+ (void)installForm:(NSStackView *)form inWindow:(NSWindow *)window;

@end

NS_ASSUME_NONNULL_END
