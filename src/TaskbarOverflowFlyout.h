#import <Cocoa/Cocoa.h>
#import "WindowModel.h"

@interface TaskbarOverflowRowView : NSView
@property (nonatomic, strong) WindowModel *windowModel;
@property (nonatomic, copy) void (^onClickHandler)(void);
@end

@interface TaskbarOverflowFlyoutPanel : NSPanel
- (void)showAboveButton:(NSButton *)overflowButton inScreen:(NSScreen *)screen windows:(NSArray<WindowModel *> *)windows;
- (void)refreshWithWindows:(NSArray<WindowModel *> *)windows;
- (void)closeFlyout;
@end
