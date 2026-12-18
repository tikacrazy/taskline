#import "TaskbarPreviewPanel.h"
#import "TasklineUI.h"
#import "Localization.h"

// ==========================================
// 7. LIVE THUMBNAIL PREVIEW WINDOW AND PARTS
// ==========================================

@implementation TaskbarPreviewCloseButton

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.wantsLayer = YES;
        self.layer.cornerRadius = 4.0;
        self.layer.masksToBounds = YES;
        self.toolTip = L(@"Close Window");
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

- (void)mouseDown:(NSEvent *)event {
    if (self.onClick) {
        self.onClick();
    }
}

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    NSRect b = self.bounds;
    if (_isHovered) {
        [[NSColor colorWithCalibratedRed:0.90 green:0.15 blue:0.15 alpha:0.95] setFill];
        NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:b xRadius:4.0 yRadius:4.0];
        [p fill];
    } else {
        [[NSColor colorWithWhite:1.0 alpha:0.08] setFill];
        NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:b xRadius:4.0 yRadius:4.0];
        [p fill];
    }

    NSImageSymbolConfiguration *cfg = [NSImageSymbolConfiguration configurationWithPointSize:9 weight:NSFontWeightBold];
    NSImage *xImg = [[NSImage imageWithSystemSymbolName:@"xmark" accessibilityDescription:nil] imageWithSymbolConfiguration:cfg];
    if (xImg) {
        NSRect imgR = NSMakeRect((b.size.width - 12)/2.0, (b.size.height - 12)/2.0, 12, 12);
        [xImg drawInRect:imgR fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:_isHovered ? 1.0 : 0.7];
    }
}
@end





@implementation TaskbarPreviewContentView
- (void)mouseDown:(NSEvent *)event {
    [self.panel handleContentClick:event];
}
@end

@implementation TaskbarPreviewPanel

- (instancetype)init {
    NSRect r = NSMakeRect(0, 0, 240, 165);
    self = [super initWithContentRect:r
                            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                              backing:NSBackingStoreBuffered
                                defer:NO];
    if (self) {
        self.level = CGWindowLevelForKey(kCGMainMenuWindowLevelKey) + 5;
        self.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                                  NSWindowCollectionBehaviorTransient |
                                  NSWindowCollectionBehaviorIgnoresCycle;
        self.opaque = NO;
        self.backgroundColor = [NSColor clearColor];
        self.hasShadow = YES;
        self.hidesOnDeactivate = NO;

        [self setupUI];
    }
    return self;
}

- (void)setupUI {
    _effectView = [[TaskbarPreviewContentView alloc] initWithFrame:NSMakeRect(0, 0, 240, 165)];
    _effectView.panel = self;
    _effectView.material = NSVisualEffectMaterialHUDWindow;
    _effectView.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    _effectView.state = NSVisualEffectStateActive;
    _effectView.wantsLayer = YES;
    _effectView.layer.cornerRadius = 10.0;
    _effectView.layer.masksToBounds = YES;
    _effectView.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.18].CGColor;
    _effectView.layer.borderWidth = 1.0;
    self.contentView = _effectView;

    // Header bar (y: 165 - 32 = 133, h: 24)
    _headerIconView = [[NSImageView alloc] initWithFrame:NSMakeRect(10, 137, 20, 20)];
    _headerIconView.imageScaling = NSImageScaleProportionallyUpOrDown;
    [_effectView addSubview:_headerIconView];

    _headerTitleLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(36, 137, 168, 20)];
    _headerTitleLabel.editable = NO;
    _headerTitleLabel.selectable = NO;
    _headerTitleLabel.bordered = NO;
    _headerTitleLabel.backgroundColor = [NSColor clearColor];
    _headerTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _headerTitleLabel.font = [NSFont systemFontOfSize:12.0 weight:NSFontWeightSemibold];
    _headerTitleLabel.textColor = [NSColor whiteColor];
    [_effectView addSubview:_headerTitleLabel];

    _closeBtn = [[TaskbarPreviewCloseButton alloc] initWithFrame:NSMakeRect(240 - 30, 137, 20, 20)];
    __weak typeof(self) weakSelf = self;
    _closeBtn.onClick = ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf && strongSelf.currentWindow) {
            [strongSelf.previewDelegate previewPanelDidRequestCloseWindow:strongSelf.currentWindow];
            [strongSelf hidePreview];
        }
    };
    [_effectView addSubview:_closeBtn];

    // Thumbnail view (y: 8, h: 122, x: 8, w: 224)
    _thumbnailImageView = [[NSImageView alloc] initWithFrame:NSMakeRect(8, 8, 224, 122)];
    _thumbnailImageView.imageScaling = NSImageScaleProportionallyUpOrDown;
    _thumbnailImageView.wantsLayer = YES;
    _thumbnailImageView.layer.cornerRadius = 6.0;
    _thumbnailImageView.layer.masksToBounds = YES;
    _thumbnailImageView.layer.backgroundColor = [NSColor colorWithWhite:0.08 alpha:0.8].CGColor;
    _thumbnailImageView.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.10].CGColor;
    _thumbnailImageView.layer.borderWidth = 0.5;
    [_effectView addSubview:_thumbnailImageView];

    // Tracking area for hover in/out of the preview
    _panelTrackingArea = [[NSTrackingArea alloc] initWithRect:_effectView.bounds
                                                     options:(NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways)
                                                       owner:self
                                                    userInfo:nil];
    [_effectView addTrackingArea:_panelTrackingArea];
}

- (void)mouseEntered:(NSEvent *)event {
    if ([self.previewDelegate respondsToSelector:@selector(previewPanelMouseDidEnter)]) {
        [self.previewDelegate previewPanelMouseDidEnter];
    }
}

- (void)mouseExited:(NSEvent *)event {
    if ([self.previewDelegate respondsToSelector:@selector(previewPanelMouseDidExit)]) {
        [self.previewDelegate previewPanelMouseDidExit];
    }
}

- (void)handleContentClick:(NSEvent *)event {
    NSPoint loc = [_effectView convertPoint:event.locationInWindow fromView:nil];
    if (!NSPointInRect(loc, _closeBtn.frame)) {
        if (self.currentWindow && [self.previewDelegate respondsToSelector:@selector(previewPanelDidRequestFocusWindow:)]) {
            [self.previewDelegate previewPanelDidRequestFocusWindow:self.currentWindow];
        }
        [self hidePreview];
    }
}

- (void)showForWindow:(WindowModel *)window aboveButtonScreenRect:(NSRect)btnRect onScreen:(NSScreen *)screen {
    if (!window || window.isPinnedPlaceholder || window.isPinnedTag) return;
    _currentWindow = window;

    _headerIconView.image = window.appIcon;
    _headerTitleLabel.stringValue = window.windowTitle ?: window.appName ?: @"";

    CGFloat pw = 240.0;
    CGFloat ph = 165.0;

    CGFloat px = btnRect.origin.x + (btnRect.size.width - pw) / 2.0;
    CGFloat py = btnRect.origin.y + btnRect.size.height + 6.0;

    if (screen) {
        CGFloat minX = screen.frame.origin.x + 8.0;
        CGFloat maxX = screen.frame.origin.x + screen.frame.size.width - pw - 8.0;
        px = MAX(minX, MIN(px, maxX));
    }

    [self setFrame:NSMakeRect(px, py, pw, ph) display:YES];

    CGWindowID wid = window.windowId;
    _loadingWindowId = wid;
    _thumbnailImageView.image = nil;

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        CGImageRef cgImg = CreateLiveWindowImage(wid);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.loadingWindowId == wid) {
                if (cgImg) {
                    NSImage *img = [[NSImage alloc] initWithCGImage:cgImg size:NSZeroSize];
                    CGImageRelease(cgImg);
                    self->_thumbnailImageView.image = img;
                } else {
                    self->_thumbnailImageView.image = window.appIcon;
                }
            } else if (cgImg) {
                CGImageRelease(cgImg);
            }
        });
    });

    [self orderFront:nil];
}

- (void)hidePreview {
    _currentWindow = nil;
    _loadingWindowId = 0;
    [self orderOut:nil];
}

@end
