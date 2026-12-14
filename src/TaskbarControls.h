#import <Cocoa/Cocoa.h>
#import "TasklineUI.h"

@class TaskbarPanel;


@interface TaskbarEffectView : NSVisualEffectView
@property (nonatomic, weak) TaskbarPanel *panel;
@end

@interface TaskbarContainerView : NSView
@property (nonatomic, weak) TaskbarPanel *panel;
@end

@interface TaskbarStartButton : NSButton
- (void)updateStartIcon;
@end

@interface TaskbarTrayButton : NSButton
@end

@interface TaskbarOverflowButton : NSButton
@property (nonatomic, assign) BOOL hasFocusedWindow;
@end

@interface TaskbarTrashButton : NSButton <NSDraggingDestination>
- (void)updateTrashIcon;
@end

@interface TaskbarShowDesktopButton : NSView {
    NSTrackingArea *_trackingArea;
    BOOL _isHovered;
    BOOL _isPressed;
}
@property (nonatomic, weak) id target;
@property (nonatomic, assign) SEL action;
@end
