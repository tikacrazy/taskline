#import "TagAppsFlyoutPanel.h"
#import "FinderTagStore.h"
#import "WindowManager.h"
#import "Localization.h"

static const CGFloat kPanelWidth = 408.0;
static const CGFloat kHeaderH = 44.0;
static const CGFloat kFooterPad = 10.0;
static const CGFloat kTileW = 94.0;
static const CGFloat kTileH = 88.0;
static const NSUInteger kColumns = 4;
static const CGFloat kMaxBodyH = 360.0;

@interface TagAppTileView : NSView
@property (nonatomic, strong) FinderTagAppEntry *entry;
@property (nonatomic, copy) void (^onOpen)(FinderTagAppEntry *entry);
@property (nonatomic, copy) NSMenu *(^menuProvider)(FinderTagAppEntry *entry);
@end

@implementation TagAppTileView {
    BOOL _hovered;
    NSTrackingArea *_tracking;
}

- (instancetype)initWithFrame:(NSRect)frame entry:(FinderTagAppEntry *)entry {
    self = [super initWithFrame:frame];
    if (self) {
        _entry = entry;
        self.toolTip = entry.path.stringByAbbreviatingWithTildeInPath;
        [self setAccessibilityRole:NSAccessibilityButtonRole];
        [self setAccessibilityLabel:entry.name];
    }
    return self;
}

- (BOOL)isFlipped { return YES; }

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking = [[NSTrackingArea alloc] initWithRect:self.bounds
                                             options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
                                               owner:self
                                            userInfo:nil];
    [self addTrackingArea:_tracking];
}

- (void)mouseEntered:(NSEvent *)event { _hovered = YES; [self setNeedsDisplay:YES]; }
- (void)mouseExited:(NSEvent *)event { _hovered = NO; [self setNeedsDisplay:YES]; }

- (void)mouseUp:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    if (NSPointInRect(p, self.bounds) && self.onOpen) {
        self.onOpen(self.entry);
    }
}

- (NSMenu *)menuForEvent:(NSEvent *)event {
    return self.menuProvider ? self.menuProvider(self.entry) : nil;
}

- (void)drawRect:(NSRect)dirtyRect {
    NSRect b = self.bounds;
    if (_hovered) {
        [[NSColor colorWithWhite:1.0 alpha:0.12] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 2, 2) xRadius:8 yRadius:8] fill];
    }

    CGFloat iconSize = 42.0;
    [self.entry.icon drawInRect:NSMakeRect((b.size.width - iconSize) / 2.0, 9.0, iconSize, iconSize)
                       fromRect:NSZeroRect
                      operation:NSCompositingOperationSourceOver
                       fraction:1.0
                 respectFlipped:YES
                          hints:nil];

    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.alignment = NSTextAlignmentCenter;
    ps.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *attrs = @{
        NSFontAttributeName: [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName: [NSColor colorWithWhite:0.95 alpha:1.0],
        NSParagraphStyleAttributeName: ps
    };
    [self.entry.name drawInRect:NSMakeRect(4, 55, b.size.width - 8, 28) withAttributes:attrs];
}

@end

@interface TagFlippedView : NSView
@end
@implementation TagFlippedView
- (BOOL)isFlipped { return YES; }
@end

@implementation TagAppsFlyoutPanel {
    NSVisualEffectView *_effectView;
    NSImageView *_tagIconView;
    NSTextField *_titleLabel;
    NSTextField *_countLabel;
    NSView *_divider;
    NSScrollView *_scrollView;
    TagFlippedView *_gridView;
    NSButton *_refreshButton;

    id _globalMonitor;
    id _localMonitor;
    NSRect _anchorScreenRect;
}

- (instancetype)init {
    self = [super initWithContentRect:NSMakeRect(0, 0, kPanelWidth, 200)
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
        self.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        [self setupUI];
    }
    return self;
}

- (BOOL)canBecomeKeyWindow { return YES; }

- (void)keyDown:(NSEvent *)event {
    if (event.keyCode == 53) { // Escape
        [self closeFlyout];
        return;
    }
    [super keyDown:event];
}

- (void)setupUI {
    _effectView = [[NSVisualEffectView alloc] initWithFrame:self.contentView.bounds];
    _effectView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _effectView.material = NSVisualEffectMaterialHUDWindow;
    _effectView.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    _effectView.state = NSVisualEffectStateActive;
    _effectView.wantsLayer = YES;
    _effectView.layer.cornerRadius = 12.0;
    _effectView.layer.masksToBounds = YES;
    _effectView.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.18].CGColor;
    _effectView.layer.borderWidth = 1.0;
    self.contentView = _effectView;

    NSView *tint = [[NSView alloc] initWithFrame:_effectView.bounds];
    tint.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    tint.wantsLayer = YES;
    tint.layer.backgroundColor = [NSColor colorWithWhite:0.10 alpha:0.62].CGColor;
    [_effectView addSubview:tint];

    _tagIconView = [[NSImageView alloc] initWithFrame:NSMakeRect(14, 0, 22, 22)];
    [_effectView addSubview:_tagIconView];

    _titleLabel = [NSTextField labelWithString:@""];
    _titleLabel.font = [NSFont systemFontOfSize:14 weight:NSFontWeightSemibold];
    _titleLabel.textColor = [NSColor colorWithWhite:0.97 alpha:1.0];
    _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_effectView addSubview:_titleLabel];

    _countLabel = [NSTextField labelWithString:@""];
    _countLabel.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightRegular];
    _countLabel.textColor = [NSColor colorWithWhite:0.70 alpha:1.0];
    [_effectView addSubview:_countLabel];

    _refreshButton = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"arrow.clockwise" accessibilityDescription:L(@"Refresh")]
                                        target:self action:@selector(onRefreshClicked:)];
    _refreshButton.bordered = NO;
    _refreshButton.contentTintColor = [NSColor colorWithWhite:0.80 alpha:1.0];
    _refreshButton.toolTip = L(@"Refresh");
    [_effectView addSubview:_refreshButton];

    _divider = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kPanelWidth, 1)];
    _divider.wantsLayer = YES;
    _divider.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.10].CGColor;
    [_effectView addSubview:_divider];

    _scrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, kFooterPad, kPanelWidth, 120)];
    _scrollView.drawsBackground = NO;
    _scrollView.hasVerticalScroller = YES;
    _scrollView.autohidesScrollers = YES;
    _scrollView.scrollerStyle = NSScrollerStyleOverlay;
    _gridView = [[TagFlippedView alloc] initWithFrame:NSMakeRect(0, 0, kPanelWidth, 120)];
    _scrollView.documentView = _gridView;
    [_effectView addSubview:_scrollView];
}

- (void)toggleAboveView:(NSView *)anchor onScreen:(NSScreen *)screen forTag:(NSString *)tagName {
    if (self.isVisible && [_currentTagName isEqualToString:tagName]) {
        [self closeFlyout];
        return;
    }
    [self showAboveView:anchor onScreen:screen forTag:tagName];
}

- (void)showAboveView:(NSView *)anchor onScreen:(NSScreen *)screen forTag:(NSString *)tagName {
    _currentTagName = [tagName copy];
    _anchorScreenRect = [anchor.window convertRectToScreen:[anchor convertRect:anchor.bounds toView:nil]];

    NSArray<FinderTagAppEntry *> *apps = [FinderTagStore appsWithTag:tagName];
    [self populateWithTag:tagName apps:apps screen:screen];

    [self orderFront:nil];

    __weak typeof(self) weakSelf = self;
    if (_globalMonitor) [NSEvent removeMonitor:_globalMonitor];
    _globalMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:(NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown)
                                                            handler:^(NSEvent *event) {
        TagAppsFlyoutPanel *s = weakSelf;
        if (!s || !s.isVisible) return;
        NSPoint pt = [NSEvent mouseLocation];
        if (!NSPointInRect(pt, s.frame) && !NSPointInRect(pt, s->_anchorScreenRect)) {
            [s closeFlyout];
        }
    }];

    if (_localMonitor) [NSEvent removeMonitor:_localMonitor];
    _localMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:(NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown)
                                                           handler:^NSEvent *(NSEvent *event) {
        TagAppsFlyoutPanel *s = weakSelf;
        if (s && s.isVisible && event.window != s) {
            NSPoint pt = [NSEvent mouseLocation];
            if (!NSPointInRect(pt, s.frame) && !NSPointInRect(pt, s->_anchorScreenRect)) {
                [s closeFlyout];
            }
        }
        return event;
    }];
}

- (void)populateWithTag:(NSString *)tagName apps:(NSArray<FinderTagAppEntry *> *)apps screen:(NSScreen *)screen {
    for (NSView *v in [_gridView.subviews copy]) [v removeFromSuperview];

    _tagIconView.image = [FinderTagStore tagIconForTag:tagName size:22.0];
    _titleLabel.stringValue = tagName ?: @"";
    _countLabel.stringValue = (apps.count == 1)
        ? L(@"1 app")
        : [NSString stringWithFormat:L(@"%lu apps"), (unsigned long)apps.count];

    CGFloat contentH = 0;
    if (apps.count == 0) {
        contentH = 110.0;
        NSTextField *emptyTitle = [NSTextField labelWithString:L(@"No apps with this tag")];
        emptyTitle.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
        emptyTitle.textColor = [NSColor colorWithWhite:0.82 alpha:1.0];
        emptyTitle.alignment = NSTextAlignmentCenter;
        emptyTitle.frame = NSMakeRect(20, 26, kPanelWidth - 40, 20);
        [_gridView addSubview:emptyTitle];

        NSTextField *emptyHint = [NSTextField wrappingLabelWithString:L(@"Assign this Finder tag to apps in /Applications, then click Refresh.")];
        emptyHint.font = [NSFont systemFontOfSize:11.5];
        emptyHint.textColor = [NSColor colorWithWhite:0.65 alpha:1.0];
        emptyHint.alignment = NSTextAlignmentCenter;
        emptyHint.frame = NSMakeRect(24, 52, kPanelWidth - 48, 36);
        [_gridView addSubview:emptyHint];
    } else {
        NSUInteger rows = (apps.count + kColumns - 1) / kColumns;
        CGFloat gridX = (kPanelWidth - kColumns * kTileW) / 2.0;
        CGFloat y = 8.0;
        __weak typeof(self) weakSelf = self;
        for (NSUInteger i = 0; i < apps.count; i++) {
            NSRect f = NSMakeRect(gridX + (i % kColumns) * kTileW, y + (i / kColumns) * kTileH, kTileW, kTileH);
            TagAppTileView *tile = [[TagAppTileView alloc] initWithFrame:f entry:apps[i]];
            tile.onOpen = ^(FinderTagAppEntry *e) { [weakSelf openEntry:e]; };
            tile.menuProvider = ^NSMenu *(FinderTagAppEntry *e) { return [weakSelf menuForEntry:e]; };
            [_gridView addSubview:tile];
        }
        contentH = y + rows * kTileH + 6.0;
    }

    CGFloat bodyH = MIN(kMaxBodyH, contentH);
    CGFloat panelH = kHeaderH + 1 + bodyH + kFooterPad;

    NSScreen *scr = screen ?: [NSScreen mainScreen];
    NSRect sf = scr.frame;
    CGFloat centerX = NSMidX(_anchorScreenRect) - (kPanelWidth / 2.0);
    CGFloat x = MAX(sf.origin.x + 6.0, MIN(centerX, NSMaxX(sf) - kPanelWidth - 6.0));
    CGFloat y = NSMaxY(_anchorScreenRect) + 6.0;
    [self setFrame:NSMakeRect(x, y, kPanelWidth, panelH) display:YES];

    // Layout header (Cocoa bottom-up coordinates)
    CGFloat headerY = panelH - kHeaderH;
    _tagIconView.frame = NSMakeRect(14, headerY + (kHeaderH - 22.0) / 2.0, 22, 22);
    _refreshButton.frame = NSMakeRect(kPanelWidth - 38, headerY + (kHeaderH - 26.0) / 2.0, 26, 26);

    [_countLabel sizeToFit];
    CGFloat countW = NSWidth(_countLabel.frame);
    CGFloat countX = NSMinX(_refreshButton.frame) - countW - 10.0;
    _countLabel.frame = NSMakeRect(countX, headerY + (kHeaderH - 16.0) / 2.0, countW, 16);

    CGFloat titleX = 44.0;
    _titleLabel.frame = NSMakeRect(titleX, headerY + (kHeaderH - 18.0) / 2.0, MAX(40.0, countX - titleX - 8.0), 18);

    _divider.frame = NSMakeRect(0, headerY - 1, kPanelWidth, 1);
    _scrollView.frame = NSMakeRect(0, kFooterPad, kPanelWidth, bodyH);
    _gridView.frame = NSMakeRect(0, 0, kPanelWidth, MAX(bodyH, contentH));
    [_gridView scrollPoint:NSZeroPoint];
}

- (void)onRefreshClicked:(id)sender {
    if (_currentTagName.length == 0) return;
    NSArray<FinderTagAppEntry *> *apps = [FinderTagStore appsWithTag:_currentTagName];
    [self populateWithTag:_currentTagName apps:apps screen:self.screen ?: [NSScreen mainScreen]];
}

- (void)openEntry:(FinderTagAppEntry *)entry {
    [self closeFlyout];
    if (!entry.path) return;
    NSURL *url = [NSURL fileURLWithPath:entry.path];
    [[NSWorkspace sharedWorkspace] openApplicationAtURL:url
                                          configuration:[NSWorkspaceOpenConfiguration configuration]
                                      completionHandler:nil];
}

- (NSMenu *)menuForEntry:(FinderTagAppEntry *)entry {
    NSMenu *menu = [[NSMenu alloc] init];
    NSMenuItem *openItem = [[NSMenuItem alloc] initWithTitle:L(@"Open") action:@selector(menuOpen:) keyEquivalent:@""];
    openItem.target = self;
    openItem.representedObject = entry;
    [menu addItem:openItem];

    NSMenuItem *revealItem = [[NSMenuItem alloc] initWithTitle:L(@"Show in Finder") action:@selector(menuReveal:) keyEquivalent:@""];
    revealItem.target = self;
    revealItem.representedObject = entry;
    [menu addItem:revealItem];

    if (entry.bundleId.length > 0) {
        [menu addItem:[NSMenuItem separatorItem]];
        BOOL pinned = [[WindowManager sharedManager] isAppPinnedWithBundleId:entry.bundleId];
        NSMenuItem *pinItem = [[NSMenuItem alloc] initWithTitle:(pinned ? L(@"Unpin from Taskbar") : L(@"Pin to Taskbar"))
                                                         action:(pinned ? @selector(menuUnpinApp:) : @selector(menuPinApp:))
                                                  keyEquivalent:@""];
        pinItem.target = self;
        pinItem.representedObject = entry;
        [menu addItem:pinItem];
    }
    return menu;
}

- (void)menuOpen:(NSMenuItem *)sender { [self openEntry:sender.representedObject]; }

- (void)menuReveal:(NSMenuItem *)sender {
    FinderTagAppEntry *e = sender.representedObject;
    [self closeFlyout];
    if (e.path) {
        [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:e.path]]];
    }
}

- (void)menuPinApp:(NSMenuItem *)sender {
    FinderTagAppEntry *e = sender.representedObject;
    if (e.bundleId) [[WindowManager sharedManager] pinAppWithBundleId:e.bundleId];
}

- (void)menuUnpinApp:(NSMenuItem *)sender {
    FinderTagAppEntry *e = sender.representedObject;
    if (e.bundleId) [[WindowManager sharedManager] unpinAppWithBundleId:e.bundleId];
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

@end
