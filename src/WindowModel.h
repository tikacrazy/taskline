#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>

@interface WindowModel : NSObject

@property (nonatomic, assign) pid_t pid;
@property (nonatomic, assign) CGWindowID windowId;
@property (nonatomic, copy) NSString *appBundleId;
@property (nonatomic, copy) NSString *appName;
@property (nonatomic, strong) NSImage *appIcon;
@property (nonatomic, copy) NSString *windowTitle;
@property (nonatomic, assign) AXUIElementRef windowRef;
@property (nonatomic, assign) BOOL isMinimized;
@property (nonatomic, assign) BOOL isFocused;
@property (nonatomic, copy) NSString *badgeValue;
@property (nonatomic, assign) NSInteger screenIndex;
@property (nonatomic, strong) NSRunningApplication *app;
/// The window is on a Space that isn't visible right now.
@property (nonatomic, assign) BOOL isOnOtherSpace;
@property (nonatomic, assign) BOOL isFullScreen;
/// Number of its Space, 0 = unknown, and its place among all Spaces (window switcher only).
@property (nonatomic, assign) NSInteger spaceNumber;
@property (nonatomic, assign) NSInteger spacePosition;
/// On a Space not visited since Taskline started: windowRef is still missing (window switcher only).
@property (nonatomic, assign) BOOL isUnvisited;
/// Stands for a running app that has no windows (window switcher only).
@property (nonatomic, assign) BOOL isWindowless;
/// A background tab of `tabParent` (window switcher only). tabElement is its AXUIElementRef.
@property (nonatomic, strong) id tabElement;
@property (nonatomic, strong) WindowModel *tabParent;
@property (nonatomic, assign) BOOL isPinnedPlaceholder;
@property (nonatomic, assign) BOOL isPinnedTag;
@property (nonatomic, copy) NSString *pinnedTagName;
/// Set on a button that stands for several windows of one app ("group windows by app").
@property (nonatomic, copy) NSArray<WindowModel *> *groupedWindows;
@property (nonatomic, readonly) NSUInteger windowCount;

- (instancetype)initWithPID:(pid_t)pid
                appBundleId:(NSString *)appBundleId
                    appName:(NSString *)appName
                    appIcon:(NSImage *)appIcon
                windowTitle:(NSString *)windowTitle
                  windowRef:(AXUIElementRef)windowRef
                isMinimized:(BOOL)isMinimized
                  isFocused:(BOOL)isFocused
                screenIndex:(NSInteger)screenIndex
                        app:(NSRunningApplication *)app;

/// One model standing for all of an app's windows. Focus and actions go to the frontmost one.
+ (instancetype)groupModelForWindows:(NSArray<WindowModel *> *)windows;
/// A stable id for an app's group button, so the button keeps its place as focus moves.
+ (CGWindowID)groupIdForBundleId:(NSString *)bundleId;

- (BOOL)isEqualToWindowModel:(WindowModel *)other;

@end
