#import "TaskbarButton.h"
#import "Localization.h"
#import "WindowManager.h"
#import "TasklineUI.h"
#import "TasklinePrefs.h"

@interface TaskbarButton () {
    NSImageView *_iconView;
    NSTextField *_titleLabel;
    NSTextField *_badgeLabel;
    NSTrackingArea *_trackingArea;
    NSTimer *_previewTimer;
    BOOL _isHovered;
}
@end

@implementation TaskbarButton

- (instancetype)initWithWindowModel:(WindowModel *)model style:(TaskbarButtonStyle)style {
    CGFloat w = (style == TaskbarButtonStyleIconOnly) ? 48.0 : 150.0;
    self = [super initWithFrame:NSMakeRect(0, 0, w, 48)];
    if (self) {
        _windowModel = model;
        _buttonStyle = style;
        [self setupUI];
        [self updateWithWindowModel:model style:style];
    }
    return self;
}

- (void)setupUI {
    self.wantsLayer = YES;
    self.layer.cornerRadius = 7.0;
    self.layer.masksToBounds = NO;

    // Large, crisp icon (40x40), centered in the 48px button
    _iconView = [[NSImageView alloc] initWithFrame:NSMakeRect(4, 4, 40, 40)];
    _iconView.imageScaling = NSImageScaleProportionallyUpOrDown;
    [self addSubview:_iconView];

    _titleLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(48, 14, 94, 20)];
    _titleLabel.editable = NO;
    _titleLabel.selectable = NO;
    _titleLabel.bordered = NO;
    _titleLabel.backgroundColor = [NSColor clearColor];
    _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _titleLabel.font = [NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium];
    _titleLabel.textColor = [NSColor whiteColor];
    [self addSubview:_titleLabel];

    // Notification count badge (red)
    _badgeLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 18, 18)];
    _badgeLabel.editable = NO;
    _badgeLabel.selectable = NO;
    _badgeLabel.bordered = NO;
    _badgeLabel.alignment = NSTextAlignmentCenter;
    _badgeLabel.font = [NSFont systemFontOfSize:10.5 weight:NSFontWeightBold];
    _badgeLabel.textColor = [NSColor whiteColor];
    _badgeLabel.wantsLayer = YES;
    _badgeLabel.layer.backgroundColor = [NSColor colorWithCalibratedRed:1.0 green:0.23 blue:0.20 alpha:1.0].CGColor;
    _badgeLabel.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.95].CGColor;
    _badgeLabel.layer.borderWidth = 1.5;
    _badgeLabel.layer.cornerRadius = 9.0;
    _badgeLabel.layer.masksToBounds = YES;
    _badgeLabel.layer.zPosition = 50;
    _badgeLabel.hidden = YES;
    [self addSubview:_badgeLabel positioned:NSWindowAbove relativeTo:nil];
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_trackingArea) {
        [self removeTrackingArea:_trackingArea];
    }
    _trackingArea = [[NSTrackingArea alloc] initWithRect:self.bounds
                                                 options:(NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways)
                                                   owner:self
                                                userInfo:nil];
    [self addTrackingArea:_trackingArea];
}

- (void)mouseEntered:(NSEvent *)event {
    _isHovered = YES;
    [self setNeedsDisplay:YES];

    if (_windowModel && !_windowModel.isPinnedPlaceholder && !_windowModel.isPinnedTag) {
        if (_previewTimer) {
            [_previewTimer invalidate];
            _previewTimer = nil;
        }

        BOOL immediate = NO;
        if ([self.delegate respondsToSelector:@selector(taskbarButtonShouldShowPreviewImmediately:)]) {
            immediate = [self.delegate taskbarButtonShouldShowPreviewImmediately:self];
        }

        NSTimeInterval delay = immediate ? 0.05 : 0.35;
        __weak typeof(self) weakSelf = self;
        _previewTimer = [NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer * _Nonnull timer) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf && strongSelf->_isHovered) {
                if ([strongSelf.delegate respondsToSelector:@selector(taskbarButton:requestPreviewForWindow:)]) {
                    [strongSelf.delegate taskbarButton:strongSelf requestPreviewForWindow:strongSelf.windowModel];
                }
            }
        }];
    }
}

- (void)mouseExited:(NSEvent *)event {
    _isHovered = NO;
    if (_previewTimer) {
        [_previewTimer invalidate];
        _previewTimer = nil;
    }
    if ([self.delegate respondsToSelector:@selector(taskbarButtonDidEndHover:)]) {
        [self.delegate taskbarButtonDidEndHover:self];
    }
    [self setNeedsDisplay:YES];
}

- (void)setFrameSize:(NSSize)newSize {
    [super setFrameSize:newSize];
    [self layoutButtonContents];
}

- (void)layoutButtonContents {
    CGFloat w = self.bounds.size.width;
    if (w <= 0) {
        w = (_buttonStyle == TaskbarButtonStyleIconOnly) ? 48.0 : 150.0;
    }

    if (_buttonStyle == TaskbarButtonStyleIconOnly || w <= 68.0) {
        CGFloat iconSize = MIN(40.0, MAX(24.0, w - 8.0));
        CGFloat iconX = (w - iconSize) / 2.0;
        CGFloat iconY = (48.0 - iconSize) / 2.0;
        _iconView.frame = NSMakeRect(iconX, iconY, iconSize, iconSize);
        _titleLabel.hidden = YES;
    } else {
        _iconView.frame = NSMakeRect(8, 7, 34, 34);
        _titleLabel.frame = NSMakeRect(48, 14, MAX(0, w - 56.0), 20);
        _titleLabel.hidden = NO;
    }

    if (!_badgeLabel.hidden) {
        CGFloat badgeW = _badgeLabel.frame.size.width;
        CGFloat badgeH = _badgeLabel.frame.size.height;
        CGFloat badgeX = NSMaxX(_iconView.frame) - badgeW + 3.0;
        CGFloat badgeY = NSMaxY(_iconView.frame) - badgeH + 3.0;
        _badgeLabel.frame = NSMakeRect(badgeX, badgeY, badgeW, badgeH);
    }
}

- (void)updateWithWindowModel:(WindowModel *)model style:(TaskbarButtonStyle)style {
    _windowModel = model;
    _buttonStyle = style;

    _iconView.image = model.appIcon;
    _titleLabel.stringValue = model.windowTitle ?: model.appName ?: @"";
    if (model.isPinnedTag) {
        self.toolTip = [NSString stringWithFormat:L(@"%@ (Tag)"), model.pinnedTagName];
    } else if (model.isPinnedPlaceholder) {
        self.toolTip = [NSString stringWithFormat:L(@"%@ (Pinned)"), model.appName];
    } else if (model.windowCount > 1) {
        _titleLabel.stringValue = [NSString stringWithFormat:@"%@ (%lu)", model.appName, (unsigned long)model.windowCount];
        self.toolTip = [NSString stringWithFormat:L(@"%@ — %lu windows"), model.appName, (unsigned long)model.windowCount];
    } else {
        self.toolTip = [NSString stringWithFormat:@"%@\n%@", model.appName, model.windowTitle];
    }

    if (model.isFocused) {
        _titleLabel.textColor = [NSColor whiteColor];
        _titleLabel.font = [NSFont systemFontOfSize:12.0 weight:NSFontWeightSemibold];
    } else {
        _titleLabel.textColor = [NSColor colorWithWhite:0.85 alpha:1.0];
        _titleLabel.font = [NSFont systemFontOfSize:12.0 weight:NSFontWeightRegular];
    }

    if (model.isPinnedTag) {
        self.alphaValue = 0.95;
    } else if (model.isPinnedPlaceholder) {
        self.alphaValue = 0.90;
    } else {
        self.alphaValue = model.isMinimized ? 0.6 : 1.0;
    }

    // Show the notification badge (count or red dot)
    if (model.badgeValue && model.badgeValue.length > 0) {
        NSString *badgeText = model.badgeValue;
        if ([badgeText intValue] > 99) {
            badgeText = @"99+";
        }
        _badgeLabel.stringValue = badgeText;

        NSDictionary *attrs = @{ NSFontAttributeName: _badgeLabel.font };
        NSSize tSize = [badgeText sizeWithAttributes:attrs];
        CGFloat badgeW = MAX(18.0, tSize.width + 8.0);
        CGFloat badgeH = 18.0;
        _badgeLabel.frame = NSMakeRect(0, 0, badgeW, badgeH);
        _badgeLabel.layer.cornerRadius = badgeH / 2.0;
        _badgeLabel.hidden = NO;
        [_badgeLabel.superview addSubview:_badgeLabel positioned:NSWindowAbove relativeTo:nil];
    } else {
        _badgeLabel.hidden = YES;
    }

    [self layoutButtonContents];
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];

    NSRect bounds = self.bounds;

    // No background in the normal state (fully transparent)
    NSColor *bgColor = nil;
    if (_windowModel.isFocused) {
        bgColor = [NSColor colorWithWhite:1.0 alpha:0.18];
    } else if (_isHovered) {
        bgColor = [NSColor colorWithWhite:1.0 alpha:0.10];
    }

    if (bgColor) {
        [bgColor setFill];
        NSBezierPath *bgPath = [NSBezierPath bezierPathWithRoundedRect:bounds xRadius:5.0 yRadius:5.0];
        [bgPath fill];
    }

    // Accent line marking the active window, along the bottom edge
    if (_windowModel.isPinnedPlaceholder || _windowModel.isPinnedTag) {
        // Pinned apps/tags that aren't running get no active line
    } else if (_windowModel.isFocused) {
        CGFloat indWidth = (_buttonStyle == TaskbarButtonStyleIconOnly || bounds.size.width <= 68.0)
            ? MAX(14.0, bounds.size.width - 20.0)
            : MAX(16.0, bounds.size.width - 24.0);
        CGFloat indX = (bounds.size.width - indWidth) / 2.0;
        NSRect indicatorRect = NSMakeRect(indX, 0.0, indWidth, 3.0);
        [self drawStackMarkIfNeededInBounds:bounds];
        [[NSColor colorWithCalibratedRed:0.25 green:0.75 blue:1.0 alpha:1.0] setFill];
        NSBezierPath *indPath = [NSBezierPath bezierPathWithRoundedRect:indicatorRect xRadius:1.5 yRadius:1.5];
        [indPath fill];
    } else {
        [self drawStackMarkIfNeededInBounds:bounds];
    }
    if (!_windowModel.isPinnedPlaceholder && !_windowModel.isPinnedTag && !_windowModel.isFocused && _isHovered) {
        CGFloat indWidth = (_buttonStyle == TaskbarButtonStyleIconOnly || bounds.size.width <= 68.0)
            ? MAX(10.0, bounds.size.width - 28.0)
            : MAX(12.0, bounds.size.width - 28.0);
        CGFloat indX = (bounds.size.width - indWidth) / 2.0;
        NSRect indicatorRect = NSMakeRect(indX, 0.0, indWidth, 2.0);
        [[NSColor colorWithWhite:0.7 alpha:0.5] setFill];
        NSBezierPath *indPath = [NSBezierPath bezierPathWithRoundedRect:indicatorRect xRadius:1.0 yRadius:1.0];
        [indPath fill];
    }
}

// A group of several windows gets a faint "stacked" edge on its right side.
- (void)drawStackMarkIfNeededInBounds:(NSRect)bounds {
    if (_windowModel.windowCount < 2) return;
    [[NSColor colorWithWhite:1.0 alpha:0.28] setFill];
    NSRect mark = NSMakeRect(NSMaxX(bounds) - 3.0, 10.0, 2.0, bounds.size.height - 20.0);
    [[NSBezierPath bezierPathWithRoundedRect:mark xRadius:1.0 yRadius:1.0] fill];
}

- (void)mouseDown:(NSEvent *)event {
    if (_previewTimer) {
        [_previewTimer invalidate];
        _previewTimer = nil;
    }
    if ([self.delegate respondsToSelector:@selector(taskbarButtonDidEndHover:)]) {
        [self.delegate taskbarButtonDidEndHover:self];
    }

    NSPoint startScreenLoc = [self.window convertPointToScreen:event.locationInWindow];
    BOOL isDragging = NO;

    while (YES) {
        NSEvent *nextEvent = [self.window nextEventMatchingMask:(NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp)];
        if (!nextEvent) continue;

        if (nextEvent.type == NSEventTypeLeftMouseDragged) {
            NSPoint currentScreenLoc = [self.window convertPointToScreen:nextEvent.locationInWindow];
            CGFloat deltaX = currentScreenLoc.x - startScreenLoc.x;

            // The taskbar replaced this button while the mouse was held down -> ignore the drag
            if (!isDragging && self.superview == nil) continue;

            if (!isDragging && fabs(deltaX) > 4.0) {
                isDragging = YES;
                if ([self.delegate respondsToSelector:@selector(taskbarButtonDidBeginDrag:withLocation:)]) {
                    [self.delegate taskbarButtonDidBeginDrag:self withLocation:nextEvent.locationInWindow];
                }
            }

            if (isDragging) {
                if ([self.delegate respondsToSelector:@selector(taskbarButtonDidDrag:withDeltaX:location:)]) {
                    [self.delegate taskbarButtonDidDrag:self withDeltaX:deltaX location:nextEvent.locationInWindow];
                }
            }
        } else if (nextEvent.type == NSEventTypeLeftMouseUp) {
            if (isDragging) {
                if ([self.delegate respondsToSelector:@selector(taskbarButtonDidEndDrag:)]) {
                    [self.delegate taskbarButtonDidEndDrag:self];
                }
            } else {
                // Plain click -> focus the window or launch the pinned app
                if ([self.delegate respondsToSelector:@selector(taskbarButtonClicked:)]) {
                    [self.delegate taskbarButtonClicked:self];
                }
            }
            break;
        }
    }
}

- (void)rightMouseDown:(NSEvent *)event {
    if (_previewTimer) {
        [_previewTimer invalidate];
        _previewTimer = nil;
    }
    if ([self.delegate respondsToSelector:@selector(taskbarButtonDidEndHover:)]) {
        [self.delegate taskbarButtonDidEndHover:self];
    }

    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"WindowMenu"];
    const CGFloat kCanvas = 28.0;
    const CGFloat kBadge = 24.0;
    const CGFloat kFont = 13.5;

    if (_windowModel.isPinnedTag) {
        NSString *tagName = _windowModel.pinnedTagName ?: L(@"Tag");
        NSString *openTitle = [NSString stringWithFormat:L(@"Open \"%@\""), tagName];
        NSMenuItem *openItem = [[NSMenuItem alloc] initWithTitle:openTitle action:@selector(menuOpenPinnedTag:) keyEquivalent:@""];
        openItem.target = self;
        openItem.image = MakeSymbolBadgeMenuIcon(@"tag.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.25 green:0.58 blue:0.98 alpha:0.90], [NSColor whiteColor]);
        StyleMenuItem(openItem, kFont, NO);
        [menu addItem:openItem];

        [menu addItem:[NSMenuItem separatorItem]];

        NSMenuItem *unpinItem = [[NSMenuItem alloc] initWithTitle:L(@"Unpin Tag from Taskbar") action:@selector(menuUnpinTag:) keyEquivalent:@""];
        unpinItem.target = self;
        unpinItem.image = MakeSymbolBadgeMenuIcon(@"pin.slash.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.55 green:0.55 blue:0.62 alpha:0.90], [NSColor whiteColor]);
        StyleMenuItem(unpinItem, kFont, NO);
        [menu addItem:unpinItem];

        [NSMenu popUpContextMenu:menu withEvent:event forView:self];
        return;
    }

    if (_windowModel.isPinnedPlaceholder) {
        NSString *appName = _windowModel.appName ?: L(@"app");
        NSString *openTitle = [NSString stringWithFormat:L(@"Open %@"), appName];
        NSMenuItem *openItem = [[NSMenuItem alloc] initWithTitle:openTitle action:@selector(menuOpenPinnedApp:) keyEquivalent:@""];
        openItem.target = self;
        openItem.image = MakeSymbolBadgeMenuIcon(@"arrow.up.forward.app", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.20 green:0.55 blue:0.95 alpha:0.90], [NSColor whiteColor]);
        StyleMenuItem(openItem, kFont, NO);
        [menu addItem:openItem];

        [menu addItem:[NSMenuItem separatorItem]];

        NSMenuItem *unpinItem = [[NSMenuItem alloc] initWithTitle:L(@"Unpin from Taskbar") action:@selector(menuUnpinApp:) keyEquivalent:@""];
        unpinItem.target = self;
        unpinItem.image = MakeSymbolBadgeMenuIcon(@"pin.slash.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.55 green:0.55 blue:0.62 alpha:0.90], [NSColor whiteColor]);
        StyleMenuItem(unpinItem, kFont, NO);
        [menu addItem:unpinItem];

        [NSMenu popUpContextMenu:menu withEvent:event forView:self];
        return;
    }

    // 0. A group lists its windows first
    if (_windowModel.groupedWindows.count > 1) {
        for (WindowModel *member in _windowModel.groupedWindows) {
            NSString *title = member.windowTitle.length > 0 ? member.windowTitle : member.appName;
            if (title.length > 60) title = [[title substringToIndex:57] stringByAppendingString:@"…"];
            NSMenuItem *wItem = [[NSMenuItem alloc] initWithTitle:title action:@selector(menuFocusMember:) keyEquivalent:@""];
            wItem.target = self;
            wItem.representedObject = member;
            wItem.state = member.isFocused ? NSControlStateValueOn : NSControlStateValueOff;
            StyleMenuItem(wItem, kFont, NO);
            [menu addItem:wItem];
        }
        [menu addItem:[NSMenuItem separatorItem]];
    }

    // 1. Switch to window
    NSMenuItem *focusItem = [[NSMenuItem alloc] initWithTitle:L(@"Switch to Window") action:@selector(menuFocus:) keyEquivalent:@""];
    focusItem.target = self;
    focusItem.image = MakeSymbolBadgeMenuIcon(@"macwindow.on.rectangle", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.20 green:0.55 blue:0.95 alpha:0.90], [NSColor whiteColor]);
    StyleMenuItem(focusItem, kFont, NO);
    [menu addItem:focusItem];

    // 2. Minimize
    NSMenuItem *minItem = [[NSMenuItem alloc] initWithTitle:L(@"Minimize") action:@selector(menuMinimize:) keyEquivalent:@""];
    minItem.target = self;
    minItem.image = MakeSymbolBadgeMenuIcon(@"minus", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.95 green:0.65 blue:0.20 alpha:0.90], [NSColor whiteColor]);
    StyleMenuItem(minItem, kFont, NO);
    [menu addItem:minItem];

    // 3. Close window
    NSMenuItem *closeItem = [[NSMenuItem alloc] initWithTitle:L(@"Close Window") action:@selector(menuClose:) keyEquivalent:@""];
    closeItem.target = self;
    closeItem.image = MakeSymbolBadgeMenuIcon(@"xmark", kCanvas, kBadge, 11.5, [NSColor colorWithCalibratedRed:0.92 green:0.32 blue:0.32 alpha:0.90], [NSColor whiteColor]);
    StyleMenuItem(closeItem, kFont, NO);
    [menu addItem:closeItem];

    [menu addItem:[NSMenuItem separatorItem]];

    // 4. Pin / unpin app
    BOOL isPinned = [[WindowManager sharedManager] isAppPinnedWithBundleId:_windowModel.appBundleId];
    if (isPinned) {
        NSMenuItem *unpinItem = [[NSMenuItem alloc] initWithTitle:L(@"Unpin from Taskbar") action:@selector(menuUnpinApp:) keyEquivalent:@""];
        unpinItem.target = self;
        unpinItem.image = MakeSymbolBadgeMenuIcon(@"pin.slash.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.55 green:0.55 blue:0.62 alpha:0.90], [NSColor whiteColor]);
        StyleMenuItem(unpinItem, kFont, NO);
        [menu addItem:unpinItem];
    } else {
        NSMenuItem *pinItem = [[NSMenuItem alloc] initWithTitle:L(@"Pin to Taskbar") action:@selector(menuPinApp:) keyEquivalent:@""];
        pinItem.target = self;
        pinItem.image = MakeSymbolBadgeMenuIcon(@"pin.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.35 green:0.45 blue:0.95 alpha:0.90], [NSColor whiteColor]);
        StyleMenuItem(pinItem, kFont, NO);
        [menu addItem:pinItem];
    }

    [menu addItem:[NSMenuItem separatorItem]];

    // 5. Hide in the System Tray
    NSMenuItem *hideAppItem = [[NSMenuItem alloc] initWithTitle:L(@"Hide in System Tray") action:@selector(menuHideApp:) keyEquivalent:@""];
    hideAppItem.target = self;
    hideAppItem.image = MakeSymbolBadgeMenuIcon(@"tray.and.arrow.down.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.58 green:0.35 blue:0.85 alpha:0.90], [NSColor whiteColor]);
    StyleMenuItem(hideAppItem, kFont, NO);
    [menu addItem:hideAppItem];

    [menu addItem:[NSMenuItem separatorItem]];

    // 6. Quit app
    NSString *appName = _windowModel.appName ?: L(@"app");
    NSString *quitTitle = [NSString stringWithFormat:L(@"Quit %@"), appName];
    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:quitTitle action:@selector(menuQuitApp:) keyEquivalent:@""];
    quitItem.target = self;
    quitItem.image = MakeSymbolBadgeMenuIcon(@"power", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.92 green:0.25 blue:0.25 alpha:0.95], [NSColor whiteColor]);
    StyleMenuItem(quitItem, kFont, NO);
    [menu addItem:quitItem];

    [NSMenu popUpContextMenu:menu withEvent:event forView:self];
}

- (void)menuOpenPinnedTag:(id)sender {
    if ([self.delegate respondsToSelector:@selector(taskbarButtonClicked:)]) {
        [self.delegate taskbarButtonClicked:self];
    }
}

- (void)menuUnpinTag:(id)sender {
    if (_windowModel.pinnedTagName) {
        [TasklinePrefs unpinTag:_windowModel.pinnedTagName];
    }
}

- (void)menuOpenPinnedApp:(id)sender {
    if (_windowModel.appBundleId) {
        NSURL *appURL = [[NSWorkspace sharedWorkspace] URLForApplicationWithBundleIdentifier:_windowModel.appBundleId];
        if (appURL) {
            NSWorkspaceOpenConfiguration *cfg = [NSWorkspaceOpenConfiguration configuration];
            [[NSWorkspace sharedWorkspace] openApplicationAtURL:appURL configuration:cfg completionHandler:nil];
        }
    }
}

- (void)menuPinApp:(id)sender {
    if (_windowModel.appBundleId) {
        [[WindowManager sharedManager] pinAppWithBundleId:_windowModel.appBundleId];
    }
}

- (void)menuUnpinApp:(id)sender {
    if (_windowModel.appBundleId) {
        [[WindowManager sharedManager] unpinAppWithBundleId:_windowModel.appBundleId];
    }
}

- (void)onCloseClicked:(id)sender {
    if ([self.delegate respondsToSelector:@selector(taskbarButtonCloseClicked:)]) {
        [self.delegate taskbarButtonCloseClicked:self];
    }
}

- (void)menuFocus:(id)sender {
    [[WindowManager sharedManager] focusWindow:_windowModel];
}

- (void)menuFocusMember:(NSMenuItem *)sender {
    [[WindowManager sharedManager] focusWindow:sender.representedObject];
}

- (void)menuMinimize:(id)sender {
    [[WindowManager sharedManager] minimizeWindow:_windowModel];
}

- (void)menuClose:(id)sender {
    [[WindowManager sharedManager] closeWindow:_windowModel];
}

- (void)menuHideApp:(id)sender {
    [[WindowManager sharedManager] hideAppWithBundleId:_windowModel.appBundleId];
}

- (void)menuQuitApp:(id)sender {
    if (_windowModel.app && !_windowModel.app.isTerminated) {
        [_windowModel.app terminate];
    }
}

@end
