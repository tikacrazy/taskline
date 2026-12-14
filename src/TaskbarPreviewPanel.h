#import <Cocoa/Cocoa.h>
#import "WindowModel.h"

@interface TaskbarPreviewCloseButton : NSView {
    NSTrackingArea *_trackingArea;
    BOOL _isHovered;
}
@property (nonatomic, copy) dispatch_block_t onClick;
@end

@class TaskbarPreviewPanel;
@protocol TaskbarPreviewPanelDelegate <NSObject>
- (void)previewPanelDidRequestCloseWindow:(WindowModel *)window;
- (void)previewPanelDidRequestFocusWindow:(WindowModel *)window;
- (void)previewPanelMouseDidEnter;
- (void)previewPanelMouseDidExit;
@end

@interface TaskbarPreviewContentView : NSVisualEffectView
@property (nonatomic, weak) TaskbarPreviewPanel *panel;
@end

@interface TaskbarPreviewPanel : NSPanel {
    TaskbarPreviewContentView *_effectView;
    NSImageView *_headerIconView;
    NSTextField *_headerTitleLabel;
    TaskbarPreviewCloseButton *_closeBtn;
    NSImageView *_thumbnailImageView;
    NSTrackingArea *_panelTrackingArea;
}
@property (nonatomic, strong) WindowModel *currentWindow;
@property (nonatomic, weak) id<TaskbarPreviewPanelDelegate> previewDelegate;
@property (nonatomic, assign) CGWindowID loadingWindowId;

- (void)showForWindow:(WindowModel *)window aboveButtonScreenRect:(NSRect)btnRect onScreen:(NSScreen *)screen;
- (void)hidePreview;
- (void)handleContentClick:(NSEvent *)event;
@end
