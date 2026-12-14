#import "TaskbarOverflowFlyout.h"
#import "WindowManager.h"
#import "TasklineUI.h"
#import "Localization.h"

// ROW IN THE OVERFLOW (...) FLYOUT

@implementation TaskbarOverflowRowView {
    BOOL _isHovered;
    NSTrackingArea *_trackingArea;
}

- (instancetype)initWithFrame:(NSRect)frameRect windowModel:(WindowModel *)win {
    self = [super initWithFrame:frameRect];
    if (self) {
        _windowModel = win;
        self.wantsLayer = YES;
        self.layer.cornerRadius = 7.0;

        if (win.isFocused) {
            NSView *accent = [[NSView alloc] initWithFrame:NSMakeRect(2, 10, 3, frameRect.size.height - 20)];
            accent.wantsLayer = YES;
            accent.layer.cornerRadius = 1.5;
            accent.layer.backgroundColor = [NSColor colorWithCalibratedRed:0.25 green:0.75 blue:1.0 alpha:1.0].CGColor;
            [self addSubview:accent];
        }

        NSImageView *iconView = [[NSImageView alloc] initWithFrame:NSMakeRect(10, (frameRect.size.height - 26.0) / 2.0, 26, 26)];
        iconView.image = win.appIcon;
        iconView.imageScaling = NSImageScaleProportionallyUpOrDown;
        if (win.isMinimized) iconView.alphaValue = 0.65;
        [self addSubview:iconView];

        CGFloat textX = 44.0;
        CGFloat textW = frameRect.size.width - textX - 10.0;

        NSTextField *appLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(textX, frameRect.size.height - 21.0, textW, 16)];
        appLabel.stringValue = win.appName ?: L(@"App");
        appLabel.font = [NSFont systemFontOfSize:12.5 weight:(win.isFocused ? NSFontWeightSemibold : NSFontWeightMedium)];
        appLabel.textColor = win.isFocused ? [NSColor whiteColor] : [NSColor labelColor];
        appLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        appLabel.editable = NO;
        appLabel.selectable = NO;
        appLabel.bordered = NO;
        appLabel.drawsBackground = NO;
        [self addSubview:appLabel];

        NSTextField *titleLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(textX, 5.0, textW, 14)];
        titleLabel.stringValue = (win.windowTitle.length > 0) ? win.windowTitle : (win.appName ?: @"");
        titleLabel.font = [NSFont systemFontOfSize:11.0 weight:NSFontWeightRegular];
        titleLabel.textColor = [NSColor secondaryLabelColor];
        titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        titleLabel.editable = NO;
        titleLabel.selectable = NO;
        titleLabel.bordered = NO;
        titleLabel.drawsBackground = NO;
        [self addSubview:titleLabel];
    }
    return self;
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_trackingArea) [self removeTrackingArea:_trackingArea];
    _trackingArea = [[NSTrackingArea alloc] initWithRect:self.bounds
                                                 options:(NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways)
                                                   owner:self
                                                userInfo:nil];
    [self addTrackingArea:_trackingArea];
}

- (void)mouseEntered:(NSEvent *)event {
    _isHovered = YES;
    [self setNeedsDisplay:YES];
}

- (void)mouseExited:(NSEvent *)event {
    _isHovered = NO;
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirtyRect {
    if (_isHovered) {
        [[NSColor colorWithWhite:1.0 alpha:0.13] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:7.0 yRadius:7.0] fill];
    } else if (_windowModel.isFocused) {
        [[NSColor colorWithWhite:1.0 alpha:0.08] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:7.0 yRadius:7.0] fill];
    }
    [super drawRect:dirtyRect];
}

- (void)mouseUp:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    if (NSPointInRect(pt, self.bounds) && self.onClickHandler) {
        self.onClickHandler();
    }
}
@end

// FROSTED OVERFLOW (...) FLYOUT

@implementation TaskbarOverflowFlyoutPanel {
    NSVisualEffectView *_effectView;
    id _globalMonitor;
    id _localMonitor;
    NSButton *_currentButton;
    NSScreen *_currentScreen;
    NSArray<WindowModel *> *_windows;
}

- (instancetype)init {
    self = [super initWithContentRect:NSMakeRect(0, 0, 330, 200)
                            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                              backing:NSBackingStoreBuffered
                                defer:NO];
    if (self) {
        self.level = CGWindowLevelForKey(kCGMainMenuWindowLevelKey) + 10;
        self.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                                  NSWindowCollectionBehaviorTransient |
                                  NSWindowCollectionBehaviorIgnoresCycle;
        self.opaque = NO;
        self.backgroundColor = [NSColor clearColor];
        self.hasShadow = YES;
        self.hidesOnDeactivate = NO;

        _effectView = [[NSVisualEffectView alloc] initWithFrame:self.contentView.bounds];
        _effectView.material = NSVisualEffectMaterialHUDWindow;
        _effectView.blendingMode = NSVisualEffectBlendingModeBehindWindow;
        _effectView.state = NSVisualEffectStateActive;
        _effectView.wantsLayer = YES;
        _effectView.layer.cornerRadius = 12.0;
        _effectView.layer.masksToBounds = YES;
        _effectView.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.18].CGColor;
        _effectView.layer.borderWidth = 1.0;
        self.contentView = _effectView;
    }
    return self;
}

- (BOOL)canBecomeKeyWindow {
    return YES;
}

- (void)keyDown:(NSEvent *)event {
    if (event.keyCode == 53) {
        [self closeFlyout];
        return;
    }
    [super keyDown:event];
}

- (void)showAboveButton:(NSButton *)overflowButton inScreen:(NSScreen *)screen windows:(NSArray<WindowModel *> *)windows {
    _currentButton = overflowButton;
    _currentScreen = screen;
    [self refreshWithWindows:windows];
    [self orderFront:nil];

    NSRect btnScreenRect = [overflowButton.window convertRectToScreen:overflowButton.frame];
    __weak typeof(self) weakSelf = self;
    if (_globalMonitor) [NSEvent removeMonitor:_globalMonitor];
    _globalMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:(NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown) handler:^(NSEvent *event) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf && strongSelf.isVisible) {
            NSPoint pt = [NSEvent mouseLocation];
            if (!NSPointInRect(pt, strongSelf.frame) && !NSPointInRect(pt, btnScreenRect)) {
                [strongSelf closeFlyout];
            }
        }
    }];

    if (_localMonitor) [NSEvent removeMonitor:_localMonitor];
    _localMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:(NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown) handler:^NSEvent *(NSEvent *event) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf && strongSelf.isVisible && event.window != strongSelf) {
            NSPoint pt = [NSEvent mouseLocation];
            if (!NSPointInRect(pt, strongSelf.frame) && !NSPointInRect(pt, btnScreenRect)) {
                [strongSelf closeFlyout];
            }
        }
        return event;
    }];
}

- (void)closeFlyout {
    if (_globalMonitor) {
        [NSEvent removeMonitor:_globalMonitor];
        _globalMonitor = nil;
    }
    if (_localMonitor) {
        [NSEvent removeMonitor:_localMonitor];
        _localMonitor = nil;
    }
    [self orderOut:nil];
}

- (void)refreshWithWindows:(NSArray<WindowModel *> *)windows {
    _windows = windows ?: @[];
    for (NSView *v in [_effectView.subviews copy]) {
        [v removeFromSuperview];
    }

    if (_windows.count == 0) {
        [self closeFlyout];
        return;
    }

    CGFloat panelW = 330.0;
    CGFloat headerH = 36.0;
    CGFloat rowH = 44.0;
    CGFloat rowStep = 48.0;
    CGFloat listContentH = _windows.count * rowStep + 6.0;
    CGFloat maxListH = 380.0;
    CGFloat visibleListH = MIN(listContentH, maxListH);
    CGFloat totalH = headerH + visibleListH + 8.0;

    NSRect btnScreenRect = _currentButton ? [_currentButton.window convertRectToScreen:_currentButton.frame] : NSZeroRect;
    NSRect scrFrame = _currentScreen ? _currentScreen.frame : [NSScreen mainScreen].frame;

    CGFloat x = NSMidX(btnScreenRect) - panelW / 2.0;
    if (x + panelW > NSMaxX(scrFrame) - 8.0) x = NSMaxX(scrFrame) - panelW - 8.0;
    if (x < NSMinX(scrFrame) + 8.0) x = NSMinX(scrFrame) + 8.0;
    CGFloat y = NSMaxY(btnScreenRect) + 8.0;

    [self setFrame:NSMakeRect(x, y, panelW, totalH) display:YES];
    _effectView.frame = self.contentView.bounds;

    NSTextField *header = [[NSTextField alloc] initWithFrame:NSMakeRect(14, totalH - 26, panelW - 28, 18)];
    header.stringValue = [NSString stringWithFormat:L(@"More Windows (%lu)"), (unsigned long)_windows.count];
    header.font = [NSFont systemFontOfSize:12.0 weight:NSFontWeightSemibold];
    header.textColor = [NSColor secondaryLabelColor];
    header.editable = NO;
    header.selectable = NO;
    header.bordered = NO;
    header.drawsBackground = NO;
    [_effectView addSubview:header];

    NSView *divider = [[NSView alloc] initWithFrame:NSMakeRect(12, totalH - headerH, panelW - 24, 1)];
    divider.wantsLayer = YES;
    divider.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.10].CGColor;
    [_effectView addSubview:divider];

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 4, panelW, visibleListH)];
    scroll.drawsBackground = NO;
    scroll.hasVerticalScroller = (listContentH > maxListH);
    scroll.autohidesScrollers = YES;

    NSView *doc = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, panelW, listContentH)];
    __weak typeof(self) weakSelf = self;
    for (NSInteger i = 0; i < _windows.count; i++) {
        WindowModel *win = _windows[i];
        CGFloat rowY = listContentH - 4.0 - (i + 1) * rowStep;
        TaskbarOverflowRowView *row = [[TaskbarOverflowRowView alloc] initWithFrame:NSMakeRect(8, rowY, panelW - 16, rowH) windowModel:win];
        row.onClickHandler = ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            [[WindowManager sharedManager] focusWindow:win];
            [strongSelf closeFlyout];
        };
        [doc addSubview:row];
    }

    scroll.documentView = doc;
    // Scroll to the top of the list
    [doc scrollPoint:NSMakePoint(0, MAX(0, listContentH - visibleListH))];
    [_effectView addSubview:scroll];
}
@end
