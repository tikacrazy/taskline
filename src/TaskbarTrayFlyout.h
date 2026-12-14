#import <Cocoa/Cocoa.h>
#import "WindowModel.h"

@class TaskbarPanel;

@interface TrayItemData : NSObject
@property (nonatomic, copy) NSString *appName;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, strong) NSImage *appIcon;
@property (nonatomic, copy) NSString *bundleId;
@property (nonatomic, strong) WindowModel *windowModel;
@end

@interface TaskbarTrayRowView : NSView
@property (nonatomic, strong) TrayItemData *data;
@property (nonatomic, copy) void (^onClickHandler)(void);
@property (nonatomic, copy) void (^onUnhideHandler)(void);
- (instancetype)initWithFrame:(NSRect)frameRect data:(TrayItemData *)data;
@end

@class TaskbarPanel;
@interface TaskbarTrayFlyoutPanel : NSPanel
@property (nonatomic, weak) TaskbarPanel *taskbarPanel;
- (instancetype)initWithTaskbarPanel:(TaskbarPanel *)panel;
- (void)showAboveButton:(NSButton *)trayButton inScreen:(NSScreen *)screen;
- (void)closeFlyout;
- (void)refreshContent;
@end
