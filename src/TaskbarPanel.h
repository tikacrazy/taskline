#import <Cocoa/Cocoa.h>
#import "WindowManager.h"
#import "TaskbarButton.h"

extern NSString * const TaskbarButtonStyleDidChangeNotification;

@interface TaskbarPanel : NSPanel

@property (nonatomic, assign) NSInteger screenIndex;
@property (nonatomic, assign) TaskbarButtonStyle currentButtonStyle;

- (instancetype)initWithScreen:(NSScreen *)screen screenIndex:(NSInteger)index;
- (void)updateLayoutWithScreen:(NSScreen *)screen;
- (void)showTaskbar;
- (void)hideTaskbar;
- (void)rebuildButtons;

@end
