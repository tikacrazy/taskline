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
@property (nonatomic, assign) BOOL isPinnedPlaceholder;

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

- (BOOL)isEqualToWindowModel:(WindowModel *)other;

@end
