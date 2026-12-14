#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

/// Lets the user pick the app's language instead of following macOS.
/// The choice is stored as AppleLanguages in the app's own defaults and takes effect after a restart.
@interface AppLanguage : NSObject

/// A pop-up listing "System Default" and every bundled language, each in its own name.
+ (NSPopUpButton *)popUpButton;

/// True while the app is quitting to restart in a new language.
@property (class, nonatomic, readonly) BOOL isRelaunching;

@end

NS_ASSUME_NONNULL_END
