#import "SwitcherPreview.h"
#import "TasklineUI.h"

@implementation SwitcherPreview {
    NSPanel *_panel;
    NSImageView *_view;
    NSUInteger _request;
}

+ (NSRect)frameOfWindow:(CGWindowID)windowId {
    NSArray *list = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionIncludingWindow, windowId));
    NSDictionary *bounds = [list.firstObject objectForKey:(id)kCGWindowBounds];
    CGRect r;
    if (!bounds || !CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)bounds, &r)) return NSZeroRect;
    r.origin.y = NSMaxY(NSScreen.screens.firstObject.frame) - CGRectGetMaxY(r);
    return r;
}

- (void)showWindow:(CGWindowID)windowId below:(NSWindow *)switcher {
    NSUInteger request = ++_request;
    if (windowId == 0) {
        [_panel orderOut:nil];
        _view.image = nil;
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SwitcherPreview *s = weakSelf;
        if (!s || s->_request != request) return;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            CGImageRef picture = CreateLiveWindowImage(windowId);
            NSRect frame = [SwitcherPreview frameOfWindow:windowId];
            NSImage *image = nil;
            if (picture) {
                if (CGImageGetWidth(picture) > 20) image = [[NSImage alloc] initWithCGImage:picture size:frame.size];
                CGImageRelease(picture);
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                SwitcherPreview *s2 = weakSelf;
                if (!s2 || s2->_request != request) return;
                if (image && !NSIsEmptyRect(frame) && switcher.isVisible) [s2 present:image frame:frame below:switcher];
                else [s2 showWindow:0 below:switcher];
            });
        });
    });
}

- (void)present:(NSImage *)image frame:(NSRect)frame below:(NSWindow *)switcher {
    if (!_panel) {
        _panel = [[NSPanel alloc] initWithContentRect:frame styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                              backing:NSBackingStoreBuffered defer:YES];
        _panel.opaque = NO;
        _panel.backgroundColor = NSColor.clearColor;
        _panel.hasShadow = YES;
        _panel.ignoresMouseEvents = YES;
        _panel.hidesOnDeactivate = NO;
        _panel.releasedWhenClosed = NO;
        _panel.animationBehavior = NSWindowAnimationBehaviorNone;
        _panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary |
                                    NSWindowCollectionBehaviorIgnoresCycle | NSWindowCollectionBehaviorTransient;
        _view = [[NSImageView alloc] initWithFrame:NSZeroRect];
        _view.imageScaling = NSImageScaleAxesIndependently;
        _view.accessibilityElement = NO;
        _panel.contentView = _view;
    }
    _panel.level = switcher.level - 1;
    _view.image = image;
    [_panel setFrame:frame display:YES];
    [_panel orderFrontRegardless];
    [_panel invalidateShadow];
}

- (void)hide {
    _request++;
    [_panel orderOut:nil];
    _view.image = nil;
}

@end
