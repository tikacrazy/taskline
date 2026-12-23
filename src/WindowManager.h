#import <Cocoa/Cocoa.h>
#import "WindowModel.h"

extern NSString * const WindowManagerDidUpdateWindowsNotification;

@protocol WindowManagerDelegate <NSObject>
@optional
- (void)windowManagerDidUpdateWindows:(NSArray<WindowModel *> *)windows;
@end

@interface WindowManager : NSObject

@property (nonatomic, weak) id<WindowManagerDelegate> delegate;
@property (nonatomic, strong, readonly) NSArray<WindowModel *> *currentWindows;
@property (nonatomic, strong, readonly) NSArray<WindowModel *> *hiddenWindows;
@property (nonatomic, assign, readonly) BOOL isDesktopShown;

+ (instancetype)sharedManager;

+ (BOOL)isAccessibilityTrusted;
+ (void)requestAccessibilityPermissions;

+ (BOOL)isDockAutohideEnabled;
+ (void)setDockAutohideEnabled:(BOOL)enabled;

+ (BOOL)isDockHoverDisabled;
+ (void)setDockHoverDisabled:(BOOL)disabled;

/// Sets both Dock options with a single Dock restart.
+ (void)setDockAutohide:(BOOL)autohide hoverBlocked:(BOOL)blocked;

+ (BOOL)isLaunchAtStartupEnabled;
+ (void)setLaunchAtStartupEnabled:(BOOL)enabled;
+ (void)migrateLaunchAtStartup;

/// Every real window, most recently used first. Includes minimized windows, hidden apps, apps kept in
/// the tray and windows on other Spaces that were seen before.
- (NSArray<WindowModel *> *)windowsByRecentUse;

/// From the last scan; nil when unknown.
- (WindowModel *)focusedWindowOfPid:(pid_t)pid;

- (void)startMonitoring;
- (void)stopMonitoring;
- (void)updateWindows;

- (void)hideAppWithBundleId:(NSString *)bundleId;
- (void)unhideAppWithBundleId:(NSString *)bundleId;
- (BOOL)isAppHiddenWithBundleId:(NSString *)bundleId;
- (NSSet<NSString *> *)allHiddenBundleIds;

- (void)focusWindow:(WindowModel *)win;
- (void)minimizeWindow:(WindowModel *)win;
- (void)closeWindow:(WindowModel *)win;
- (void)unminimizeWindow:(WindowModel *)win;
- (void)toggleFullScreen:(WindowModel *)win;
/// Reads over Accessibility: don't call it on the main thread.
+ (BOOL)isFullScreen:(WindowModel *)win;
- (void)showDesktop;
- (void)toggleShowDesktop;
- (void)resetDesktopShown;
- (void)reorderWindowsWithIds:(NSArray<NSNumber *> *)newOrder onScreen:(NSInteger)screenIdx;

// Pin apps to the taskbar
- (BOOL)isAppPinnedWithBundleId:(NSString *)bundleId;
- (void)pinAppWithBundleId:(NSString *)bundleId;
- (void)unpinAppWithBundleId:(NSString *)bundleId;
- (NSArray<NSString *> *)pinnedBundleIds;

@end
