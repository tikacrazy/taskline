#import <Cocoa/Cocoa.h>
#import "WindowModel.h"

typedef NS_ENUM(NSInteger, TaskbarButtonStyle) {
    TaskbarButtonStyleIconOnly = 0,    // Icon only (46px wide)
    TaskbarButtonStyleShortTitle = 1   // Icon with truncated title (125px wide)
};

@class TaskbarButton;

@protocol TaskbarButtonDelegate <NSObject>
- (void)taskbarButtonClicked:(TaskbarButton *)button;
@optional
- (void)taskbarButtonCloseClicked:(TaskbarButton *)button;
- (void)taskbarButtonDidBeginDrag:(TaskbarButton *)button withLocation:(NSPoint)location;
- (void)taskbarButtonDidDrag:(TaskbarButton *)button withDeltaX:(CGFloat)deltaX location:(NSPoint)location;
- (void)taskbarButtonDidEndDrag:(TaskbarButton *)button;

// Live Thumbnail Preview (Peek)
- (void)taskbarButton:(TaskbarButton *)button requestPreviewForWindow:(WindowModel *)window;
- (void)taskbarButtonDidEndHover:(TaskbarButton *)button;
- (BOOL)taskbarButtonShouldShowPreviewImmediately:(TaskbarButton *)button;
@end

@interface TaskbarButton : NSView

@property (nonatomic, strong) WindowModel *windowModel;
@property (nonatomic, assign) TaskbarButtonStyle buttonStyle;
@property (nonatomic, weak) id<TaskbarButtonDelegate> delegate;

- (instancetype)initWithWindowModel:(WindowModel *)model style:(TaskbarButtonStyle)style;
- (void)updateWithWindowModel:(WindowModel *)model style:(TaskbarButtonStyle)style;

@end
