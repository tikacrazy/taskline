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
