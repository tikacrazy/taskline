#import <Cocoa/Cocoa.h>

/// The Taskline Settings window.
@interface SettingsWindowController : NSWindowController

+ (instancetype)sharedController;

/// Runs when the user clicks "Check Now".
@property (nonatomic, copy) void (^onCheckForUpdates)(void);

- (void)refresh;
@end
