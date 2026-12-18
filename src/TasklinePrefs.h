#import <Foundation/Foundation.h>

/// Posted (on the main thread) whenever a setting below changes.
extern NSString * const TasklinePrefsDidChangeNotification;

/// User settings, stored in NSUserDefaults.
@interface TasklinePrefs : NSObject

/// Show one button per app instead of one per window.
@property (class, nonatomic) BOOL groupWindowsByApp;
/// Hide the whole app instead of minimizing a single window when clicking an active taskbar button.
@property (class, nonatomic) BOOL hideOnTaskbarClick;
/// Force-quit apps that block macOS Restart/Shut Down (e.g. Claude, background terminals).
@property (class, nonatomic) BOOL forceQuitOnShutdown;
/// Slide the taskbar off screen until the pointer reaches the bottom edge.
@property (class, nonatomic) BOOL autoHideTaskbar;
/// ⌃⌥1–9, ⌃⌥D, ⌃⌥S, ⌃⌥T.
@property (class, nonatomic) BOOL keyboardShortcutsEnabled;
/// Put the Dock back the way it was when Taskline quits (and hide it again on the next launch).
@property (class, nonatomic) BOOL restoreDockOnQuit;
/// Look for a new release on GitHub once a day.
@property (class, nonatomic) BOOL checkForUpdatesAutomatically;
/// Paths of the apps, folders and files shown in the Start menu (may start with ~).
@property (class, nonatomic, copy) NSArray<NSString *> *startItems;
/// Finder tag names pinned to the taskbar.
@property (class, nonatomic, copy) NSArray<NSString *> *pinnedTags;

+ (NSArray<NSString *> *)defaultStartItems;
+ (void)addStartItem:(NSString *)path;
+ (void)removeStartItem:(NSString *)path;

+ (void)pinTag:(NSString *)tagName;
+ (void)unpinTag:(NSString *)tagName;
+ (BOOL)isTagPinned:(NSString *)tagName;

/// Height that windows must stay clear of at the bottom of the screen.
+ (CGFloat)reservedBottomHeight;

@end
