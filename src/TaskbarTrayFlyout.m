#import "TaskbarTrayFlyout.h"
#import "TaskbarPanel.h"
#import "WindowManager.h"
#import "TasklineUI.h"
#import "Localization.h"

// ==============================================================================
// HIDDEN APPS (SYSTEM TRAY FLYOUT, FROSTED GLASS)
// ==============================================================================


@implementation TrayItemData
@end


@implementation TaskbarTrayRowView {
    BOOL _isHovered;
    NSTrackingArea *_trackingArea;
    NSImageView *_iconView;
    NSTextField *_titleLabel;
    NSTextField *_subtitleLabel;
    NSButton *_unhideBtn;
}

- (instancetype)initWithFrame:(NSRect)frameRect data:(TrayItemData *)data {
    self = [super initWithFrame:frameRect];
    if (self) {
        _data = data;
        self.wantsLayer = YES;
        self.layer.cornerRadius = 8.0;
        self.layer.masksToBounds = YES;

        _iconView = [[NSImageView alloc] initWithFrame:NSMakeRect(8, 8, 32, 32)];
        _iconView.image = data.appIcon;
        _iconView.imageScaling = NSImageScaleProportionallyUpOrDown;
        [self addSubview:_iconView];

        _titleLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(48, 24, frameRect.size.width - 130, 18)];
        _titleLabel.stringValue = data.appName ?: @"";
        _titleLabel.font = [NSFont systemFontOfSize:13.0 weight:NSFontWeightSemibold];
        _titleLabel.textColor = [NSColor labelColor];
        _titleLabel.editable = NO;
        _titleLabel.selectable = NO;
        _titleLabel.bordered = NO;
        _titleLabel.drawsBackground = NO;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_titleLabel];

        _subtitleLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(48, 6, frameRect.size.width - 130, 16)];
        _subtitleLabel.stringValue = data.subtitle ?: @"";
        _subtitleLabel.font = [NSFont systemFontOfSize:11.0 weight:NSFontWeightRegular];
        _subtitleLabel.textColor = [NSColor secondaryLabelColor];
        _subtitleLabel.editable = NO;
        _subtitleLabel.selectable = NO;
        _subtitleLabel.bordered = NO;
        _subtitleLabel.drawsBackground = NO;
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_subtitleLabel];

        _unhideBtn = [[NSButton alloc] initWithFrame:NSMakeRect(frameRect.size.width - 76, 11, 68, 26)];
        _unhideBtn.title = L(@"Show");
        _unhideBtn.font = [NSFont systemFontOfSize:11.0 weight:NSFontWeightMedium];
        _unhideBtn.bordered = NO;
        _unhideBtn.wantsLayer = YES;
        _unhideBtn.layer.cornerRadius = 6.0;
        _unhideBtn.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.12].CGColor;
        _unhideBtn.contentTintColor = [NSColor colorWithWhite:0.95 alpha:1.0];
        _unhideBtn.target = self;
        _unhideBtn.action = @selector(onUnhideClicked:);
        [self addSubview:_unhideBtn];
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
    self.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.10].CGColor;
}

- (void)mouseExited:(NSEvent *)event {
    _isHovered = NO;
    self.layer.backgroundColor = [NSColor clearColor].CGColor;
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint locInView = [self convertPoint:event.locationInWindow fromView:nil];
    if (NSPointInRect(locInView, _unhideBtn.frame)) {
        return;
    }
    if (self.onClickHandler) {
        self.onClickHandler();
    }
}

- (void)onUnhideClicked:(id)sender {
    if (self.onUnhideHandler) {
        self.onUnhideHandler();
    }
}
@end



@implementation TaskbarTrayFlyoutPanel {
    NSVisualEffectView *_effectView;
    id _globalMonitor;
    id _localMonitor;
    NSButton *_currentTrayButton;
    NSScreen *_currentScreen;
}

- (instancetype)initWithTaskbarPanel:(TaskbarPanel *)panel {
    self = [super initWithContentRect:NSMakeRect(0, 0, 310, 200)
                            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                              backing:NSBackingStoreBuffered
                                defer:NO];
    if (self) {
        _taskbarPanel = panel;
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
    if (event.keyCode == 53) { // Escape
        [self closeFlyout];
        return;
    }
    [super keyDown:event];
}

- (void)showAboveButton:(NSButton *)trayButton inScreen:(NSScreen *)screen {
    _currentTrayButton = trayButton;
    _currentScreen = screen;
    [self refreshContent];
    [self orderFront:nil];

    NSRect btnScreenRect = [trayButton.window convertRectToScreen:trayButton.frame];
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

- (void)refreshContent {
    for (NSView *v in [_effectView.subviews copy]) {
        [v removeFromSuperview];
    }

    NSMutableArray<TrayItemData *> *items = [NSMutableArray array];
    NSArray<WindowModel *> *hiddenWins = [WindowManager sharedManager].hiddenWindows;
    NSSet<NSString *> *allHiddenBids = [[WindowManager sharedManager] allHiddenBundleIds];
    NSMutableSet<NSString *> *handledBids = [NSMutableSet set];

    for (WindowModel *win in hiddenWins) {
        TrayItemData *it = [[TrayItemData alloc] init];
        it.appName = win.appName ?: L(@"App");
        if (win.windowTitle && win.windowTitle.length > 0 && ![win.windowTitle isEqualToString:win.appName]) {
            it.subtitle = win.windowTitle;
        } else {
            it.subtitle = L(@"Running in background");
        }
        it.appIcon = win.appIcon;
        it.bundleId = win.appBundleId;
        it.windowModel = win;
        [items addObject:it];
        if (win.appBundleId) [handledBids addObject:win.appBundleId];
    }

    for (NSString *bid in allHiddenBids) {
        if (![handledBids containsObject:bid]) {
            TrayItemData *it = [[TrayItemData alloc] init];
            NSURL *appUrl = [[NSWorkspace sharedWorkspace] URLForApplicationWithBundleIdentifier:bid];
            NSString *name = nil;
            NSImage *icon = nil;
            if (appUrl) {
                name = [[NSFileManager defaultManager] displayNameAtPath:appUrl.path];
                icon = [[NSWorkspace sharedWorkspace] iconForFile:appUrl.path];
            }
            if (!name || [name isEqualToString:bid]) {
                if ([bid isEqualToString:@"com.docker.docker"] || [bid containsString:@"docker"]) {
                    name = @"Docker Desktop";
                } else if ([bid containsString:@"termius"]) {
                    name = @"Termius";
                } else if ([bid containsString:@"openai"]) {
                    name = @"ChatGPT";
                } else {
                    name = bid;
                }
            }
            if ([name hasSuffix:@".app"]) {
                name = [name substringToIndex:name.length - 4];
            }
            it.appName = name;
            it.subtitle = L(@"Pinned to tray");
            it.appIcon = icon ?: [NSImage imageWithSystemSymbolName:@"app.dashed" accessibilityDescription:nil];
            it.bundleId = bid;
            it.windowModel = nil;
            [items addObject:it];
            [handledBids addObject:bid];
        }
    }

    CGFloat panelW = 310.0;
    CGFloat headerH = 42.0;
    CGFloat contentH = (items.count == 0) ? 90.0 : (items.count * 52.0 + 8.0);
    CGFloat totalH = headerH + contentH;

    NSRect btnScreenRect = [_currentTrayButton.window convertRectToScreen:_currentTrayButton.frame];
    CGFloat panelX = btnScreenRect.origin.x + (btnScreenRect.size.width - panelW) / 2.0;
    CGFloat panelY = btnScreenRect.origin.y + btnScreenRect.size.height + 6.0;

    NSScreen *scr = _currentScreen ?: [NSScreen mainScreen];
    NSRect scrFrame = scr.frame;
    if (panelX + panelW > NSMaxX(scrFrame) - 10.0) {
        panelX = NSMaxX(scrFrame) - panelW - 10.0;
    }
    if (panelX < scrFrame.origin.x + 10.0) {
        panelX = scrFrame.origin.x + 10.0;
    }

    [self setFrame:NSMakeRect(panelX, panelY, panelW, totalH) display:YES animate:NO];
    _effectView.frame = self.contentView.bounds;

    // Header
    NSView *headerView = [[NSView alloc] initWithFrame:NSMakeRect(0, totalH - headerH, panelW, headerH)];

    NSImageView *hdrIcon = [[NSImageView alloc] initWithFrame:NSMakeRect(14, 12, 18, 18)];
    NSImageSymbolConfiguration *hdrCfg = [NSImageSymbolConfiguration configurationWithPointSize:14 weight:NSFontWeightSemibold];
    hdrIcon.image = [[NSImage imageWithSystemSymbolName:@"chevron.up.circle.fill" accessibilityDescription:nil] imageWithSymbolConfiguration:hdrCfg];
    hdrIcon.contentTintColor = [NSColor colorWithCalibratedRed:0.25 green:0.65 blue:1.0 alpha:0.95];
    [headerView addSubview:hdrIcon];

    NSTextField *hdrTitle = [[NSTextField alloc] initWithFrame:NSMakeRect(38, 11, 180, 20)];
    hdrTitle.stringValue = L(@"System Tray");
    hdrTitle.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightSemibold];
    hdrTitle.textColor = [NSColor labelColor];
    hdrTitle.editable = NO;
    hdrTitle.selectable = NO;
    hdrTitle.bordered = NO;
    hdrTitle.drawsBackground = NO;
    [headerView addSubview:hdrTitle];

    if (items.count > 0) {
        NSButton *unhideAllBtn = [[NSButton alloc] initWithFrame:NSMakeRect(panelW - 84, 9, 72, 24)];
        unhideAllBtn.title = L(@"Show All");
        unhideAllBtn.font = [NSFont systemFontOfSize:11.0 weight:NSFontWeightMedium];
        unhideAllBtn.bordered = NO;
        unhideAllBtn.wantsLayer = YES;
        unhideAllBtn.layer.cornerRadius = 5.0;
        unhideAllBtn.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.10].CGColor;
        unhideAllBtn.contentTintColor = [NSColor colorWithWhite:0.9 alpha:1.0];
        unhideAllBtn.target = self;
        unhideAllBtn.action = @selector(unhideAllClicked:);
        [headerView addSubview:unhideAllBtn];
    }
    [_effectView addSubview:headerView];

    // Divider
    NSView *divider = [[NSView alloc] initWithFrame:NSMakeRect(12, totalH - headerH - 1, panelW - 24, 1)];
    divider.wantsLayer = YES;
    divider.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.10].CGColor;
    [_effectView addSubview:divider];

    // List or Empty
    if (items.count == 0) {
        NSView *emptyView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, panelW, contentH)];

        NSTextField *empTitle = [[NSTextField alloc] initWithFrame:NSMakeRect(16, 44, panelW - 32, 20)];
        empTitle.stringValue = L(@"The tray is empty");
        empTitle.alignment = NSTextAlignmentCenter;
        empTitle.font = [NSFont systemFontOfSize:13.0 weight:NSFontWeightMedium];
        empTitle.textColor = [NSColor secondaryLabelColor];
        empTitle.editable = NO;
        empTitle.selectable = NO;
        empTitle.bordered = NO;
        empTitle.drawsBackground = NO;
        [emptyView addSubview:empTitle];

        NSTextField *empSub = [[NSTextField alloc] initWithFrame:NSMakeRect(16, 22, panelW - 32, 18)];
        empSub.stringValue = L(@"Right-click an app on the taskbar to hide it here");
        empSub.alignment = NSTextAlignmentCenter;
        empSub.font = [NSFont systemFontOfSize:11.0 weight:NSFontWeightRegular];
        empSub.textColor = [NSColor tertiaryLabelColor];
        empSub.editable = NO;
        empSub.selectable = NO;
        empSub.bordered = NO;
        empSub.drawsBackground = NO;
        [emptyView addSubview:empSub];

        [_effectView addSubview:emptyView];
    } else {
        CGFloat startY = totalH - headerH - 6.0;
        __weak typeof(self) weakSelf = self;
        for (NSInteger i = 0; i < items.count; i++) {
            TrayItemData *it = items[i];
            CGFloat rowY = startY - (i + 1) * 52.0;
            TaskbarTrayRowView *row = [[TaskbarTrayRowView alloc] initWithFrame:NSMakeRect(8, rowY, panelW - 16, 48) data:it];

            row.onClickHandler = ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;
                if (it.windowModel) {
                    [[WindowManager sharedManager] focusWindow:it.windowModel];
                } else if (it.bundleId) {
                    NSURL *appUrl = [[NSWorkspace sharedWorkspace] URLForApplicationWithBundleIdentifier:it.bundleId];
                    if (appUrl) {
                        NSWorkspaceOpenConfiguration *cfg = [NSWorkspaceOpenConfiguration configuration];
                        [[NSWorkspace sharedWorkspace] openApplicationAtURL:appUrl configuration:cfg completionHandler:nil];
                    }
                }
                [strongSelf closeFlyout];
            };

            row.onUnhideHandler = ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;
                if (it.bundleId) {
                    [[WindowManager sharedManager] unhideAppWithBundleId:it.bundleId];
                }
                [strongSelf refreshContent];
            };

            [_effectView addSubview:row];
        }
    }
}

- (void)unhideAllClicked:(id)sender {
    NSSet<NSString *> *all = [[WindowManager sharedManager] allHiddenBundleIds];
    for (NSString *bid in [all copy]) {
        [[WindowManager sharedManager] unhideAppWithBundleId:bid];
    }
    [self closeFlyout];
}

@end
