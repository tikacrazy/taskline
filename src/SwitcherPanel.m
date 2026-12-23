#import "SwitcherPanel.h"
#import "Localization.h"

static const CGFloat kPadding = 16;
static const CGFloat kSearchHeight = 40;
static const CGFloat kButtonSize = 18;

/// The appearance settings, read once each time the switcher opens.
typedef struct {
    SwitcherMetrics metrics;
    BOOL contrast, status, badges, buttons, spaces;
    NSLineBreakMode truncation;
    NSInteger alignment; // 0 automatic, 1 left, 2 center
} SwitcherLook;

@interface SwitcherView : NSView
@property (nonatomic, weak) SwitcherPanel *panel;
@property (nonatomic, assign) SwitcherLayout layoutInfo;
- (void)resetPointer;
@end

@interface SwitcherPanel () <NSSearchFieldDelegate>
- (void)pointerSelectIndex:(NSInteger)index;
@property (nonatomic, readonly) SwitcherLook look;
@end

#pragma mark - Tiles

@interface SwitcherTileElement : NSAccessibilityElement
@property (nonatomic, copy) dispatch_block_t onPress;
@end
@implementation SwitcherTileElement
- (BOOL)accessibilityPerformPress {
    if (self.onPress) self.onPress();
    return self.onPress != nil;
}
@end

@implementation SwitcherView {
    NSPoint _pointerAtOpen;
    BOOL _pointerMoved;
    NSInteger _hovered;
}

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) _hovered = -1;
    return self;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *a in self.trackingAreas) [self removeTrackingArea:a];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                       options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
                                                         owner:self userInfo:nil]];
}

/// The pointer must really move before it can change the selection.
- (void)resetPointer {
    _pointerAtOpen = NSEvent.mouseLocation;
    _pointerMoved = NO;
    _hovered = -1;
}

- (NSInteger)indexAtPoint:(NSPoint)p {
    for (NSInteger i = 0; i < (NSInteger)self.panel.model.visible.count; i++) {
        if (NSPointInRect(p, SwitcherTileRect(_layoutInfo, i))) return i;
    }
    return -1;
}

- (void)mouseMoved:(NSEvent *)event {
    NSPoint now = NSEvent.mouseLocation;
    if (!_pointerMoved && hypot(now.x - _pointerAtOpen.x, now.y - _pointerAtOpen.y) < 3) return;
    _pointerMoved = YES;
    NSInteger i = [self indexAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    if (i != _hovered) {
        _hovered = i;
        self.needsDisplay = YES;
        if (i >= 0) [self.panel pointerSelectIndex:i];
    }
}

- (void)mouseExited:(NSEvent *)event {
    _hovered = -1;
    self.needsDisplay = YES;
}

/// Close, minimize and full screen buttons of a tile.
- (NSRect)rectForButton:(NSInteger)button inTile:(NSRect)t {
    if (self.panel.style == SwitcherStyleTitles) {
        return NSMakeRect(NSMaxX(t) - (3 - button) * (kButtonSize + 4) - 6, NSMidY(t) - kButtonSize / 2, kButtonSize, kButtonSize);
    }
    return NSMakeRect(NSMinX(t) + 8 + button * (kButtonSize + 4), NSMinY(t) + 8, kButtonSize, kButtonSize);
}

- (BOOL)showsButtonsOn:(NSInteger)i {
    return _hovered == i && self.panel.look.buttons && !self.panel.model.visible[i].isWindowless && !self.panel.model.visible[i].isUnvisited;
}

- (void)clickAt:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    NSInteger i = [self indexAtPoint:p];
    if (i < 0) return;
    [self.panel pointerSelectIndex:i];
    if ([self showsButtonsOn:i]) {
        for (NSInteger b = 0; b < 3; b++) {
            if (NSPointInRect(p, [self rectForButton:b inTile:SwitcherTileRect(_layoutInfo, i)])) {
                [self.panel.switcherDelegate switcherPanel:self.panel performAction:(SwitcherAction)b];
                return;
            }
        }
    }
    [self.panel.switcherDelegate switcherPanelDidChoose:self.panel];
}

- (void)mouseDown:(NSEvent *)event {}
- (void)mouseUp:(NSEvent *)event { [self clickAt:event]; }
- (void)rightMouseDown:(NSEvent *)event {}
// Holding ⌃ (one of the possible shortcuts) turns a click into a right click.
- (void)rightMouseUp:(NSEvent *)event {
    if (event.modifierFlags & NSEventModifierFlagControl) [self clickAt:event];
}
- (void)otherMouseUp:(NSEvent *)event {
    if (event.buttonNumber != 2) return;
    NSInteger i = [self indexAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    if (i < 0) return;
    [self.panel pointerSelectIndex:i];
    [self.panel.switcherDelegate switcherPanel:self.panel performAction:SwitcherActionClose];
}

- (void)drawSymbol:(NSString *)name inRect:(NSRect)r color:(NSColor *)color {
    NSImageSymbolConfiguration *cfg = [NSImageSymbolConfiguration configurationWithPointSize:r.size.height * 0.72 weight:NSFontWeightSemibold];
    NSImage *img = [[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] imageWithSymbolConfiguration:cfg];
    if (!img) return;
    NSSize s = img.size;
    NSImage *tinted = [NSImage imageWithSize:s flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [img drawInRect:rect];
        [color set];
        NSRectFillUsingOperation(rect, NSCompositingOperationSourceAtop);
        return YES;
    }];
    [tinted drawInRect:NSMakeRect(NSMidX(r) - s.width / 2, NSMidY(r) - s.height / 2, s.width, s.height)
              fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
}

- (NSString *)statusSymbolFor:(WindowModel *)w {
    if (!self.panel.look.status) return nil;
    if (w.isMinimized) return @"minus.circle.fill";
    if (w.app.isHidden) return @"eye.slash.fill";
    if (w.isFullScreen) return @"arrow.up.left.and.arrow.down.right.circle.fill";
    if (w.isOnOtherSpace) return @"rectangle.on.rectangle";
    if (w.tabElement) return @"square.stack.fill";
    return nil;
}

- (void)drawText:(NSString *)text inRect:(NSRect)r size:(CGFloat)size color:(NSColor *)color align:(NSTextAlignment)align {
    NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
    NSInteger chosen = self.panel.look.alignment;
    p.lineBreakMode = self.panel.look.truncation;
    p.alignment = chosen == 0 ? align : chosen == 1 ? NSTextAlignmentLeft : NSTextAlignmentCenter;
    NSDictionary *attrs = @{ NSFontAttributeName: [NSFont systemFontOfSize:size], NSForegroundColorAttributeName: color, NSParagraphStyleAttributeName: p };
    CGFloat h = ceil([text sizeWithAttributes:attrs].height);
    [text drawInRect:NSMakeRect(r.origin.x, round(NSMidY(r) - h / 2), r.size.width, h) withAttributes:attrs];
}

/// A red capsule like the one in the Dock, centered on a point.
- (void)drawBadge:(NSString *)text at:(NSPoint)center {
    if (text.length > 4) text = [[text substringToIndex:3] stringByAppendingString:@"…"];
    NSDictionary *attrs = @{ NSFontAttributeName: [NSFont boldSystemFontOfSize:11], NSForegroundColorAttributeName: NSColor.whiteColor };
    NSSize s = [text sizeWithAttributes:attrs];
    CGFloat w = MAX(18, ceil(s.width) + 10);
    NSRect r = NSMakeRect(round(center.x - w / 2), round(center.y - 9), w, 18);
    [NSColor.systemRedColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:9 yRadius:9] fill];
    [text drawAtPoint:NSMakePoint(NSMidX(r) - s.width / 2, NSMidY(r) - s.height / 2) withAttributes:attrs];
}

/// The number of a window's Space in a small rounded square.
- (void)drawSpace:(NSInteger)number inRect:(NSRect)r {
    [[NSColor colorWithWhite:0 alpha:0.6] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:6 yRadius:6] fill];
    NSString *text = [NSString stringWithFormat:@"%ld", (long)number];
    NSDictionary *attrs = @{ NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightBold], NSForegroundColorAttributeName: NSColor.whiteColor };
    NSSize s = [text sizeWithAttributes:attrs];
    [text drawAtPoint:NSMakePoint(NSMidX(r) - s.width / 2, NSMidY(r) - s.height / 2) withAttributes:attrs];
}

- (void)drawRect:(NSRect)dirty {
    SwitcherLook look = self.panel.look;
    CGFloat fontSize = look.metrics.fontSize;
    NSArray<WindowModel *> *windows = self.panel.model.visible;
    if (windows.count == 0) {
        [self drawText:L(@"No windows found") inRect:self.bounds size:14 color:NSColor.secondaryLabelColor align:NSTextAlignmentCenter];
        return;
    }
    for (NSInteger i = 0; i < (NSInteger)windows.count; i++) {
        NSRect t = SwitcherTileRect(_layoutInfo, i);
        if (!NSIntersectsRect(t, dirty)) continue;
        WindowModel *w = windows[i];
        BOOL selected = i == self.panel.model.selectedIndex;
        if (selected) {
            [NSColor.controlAccentColor setFill];
            [[NSBezierPath bezierPathWithRoundedRect:t xRadius:10 yRadius:10] fill];
            if (look.contrast) {
                NSBezierPath *edge = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(t, 1.5, 1.5) xRadius:9 yRadius:9];
                edge.lineWidth = 3;
                [NSColor.labelColor setStroke];
                [edge stroke];
            }
        }
        NSColor *text = selected ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor;
        NSString *status = [self statusSymbolFor:w];
        NSString *badge = look.badges ? w.badgeValue : nil;
        CGFloat dim = (w.isMinimized || w.app.isHidden || w.isWindowless) && !look.contrast ? 0.6 : 1.0;
        NSDictionary *hints = @{ NSImageHintInterpolation: @(NSImageInterpolationHigh) };

        if (self.panel.style == SwitcherStyleTitles) {
            [w.appIcon drawInRect:NSMakeRect(t.origin.x + 8, NSMidY(t) - 11, 22, 22) fromRect:NSZeroRect
                        operation:NSCompositingOperationSourceOver fraction:dim respectFlipped:YES hints:hints];
            CGFloat right = NSMaxX(t) - ([self showsButtonsOn:i] ? 3 * (kButtonSize + 4) + 12 : (status ? 34 : 10));
            if (badge.length && ![self showsButtonsOn:i]) {
                [self drawBadge:badge at:NSMakePoint(right - 16, NSMidY(t))];
                right -= 40;
            }
            if (look.spaces && w.spaceNumber > 0 && ![self showsButtonsOn:i]) {
                [self drawSpace:w.spaceNumber inRect:NSMakeRect(right - 24, NSMidY(t) - 10, 20, 20)];
                right -= 30;
            }
            CGFloat x = t.origin.x + 38;
            CGFloat nameWidth = round(130 * look.metrics.scale);
            [self drawText:w.appName ?: @"" inRect:NSMakeRect(x, t.origin.y, nameWidth, t.size.height) size:fontSize + 1
                     color:look.contrast ? text : [text colorWithAlphaComponent:0.7] align:NSTextAlignmentLeft];
            [self drawText:w.windowTitle ?: @"" inRect:NSMakeRect(x + nameWidth + 8, t.origin.y, MAX(20, right - x - nameWidth - 8), t.size.height)
                      size:fontSize + 1 color:text align:NSTextAlignmentLeft];
            if (status && ![self showsButtonsOn:i]) [self drawSymbol:status inRect:NSMakeRect(NSMaxX(t) - 28, NSMidY(t) - 9, 18, 18) color:text];
        } else {
            CGSize picture = [self.panel thumbnailSize];
            NSRect area = NSMakeRect(t.origin.x + 8, t.origin.y + 8, picture.width, picture.height);
            NSPoint corner = NSMakePoint(NSMaxX(area) - 14, NSMaxY(area) - 12); // for the badge
            NSImage *thumb = self.panel.style == SwitcherStyleThumbnails ? self.panel.thumbnails[@(w.windowId)] : nil;
            if (thumb && thumb.size.width > 0 && thumb.size.height > 0) {
                CGFloat k = MIN(area.size.width / thumb.size.width, area.size.height / thumb.size.height);
                NSSize s = NSMakeSize(round(thumb.size.width * k), round(thumb.size.height * k));
                NSRect r = NSMakeRect(round(NSMidX(area) - s.width / 2), round(NSMidY(area) - s.height / 2), s.width, s.height);
                [NSGraphicsContext saveGraphicsState];
                [[NSBezierPath bezierPathWithRoundedRect:r xRadius:5 yRadius:5] addClip];
                [thumb drawInRect:r fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:dim respectFlipped:YES hints:hints];
                [NSGraphicsContext restoreGraphicsState];
            } else {
                CGFloat side = MIN(MIN(area.size.width, area.size.height), (self.panel.style == SwitcherStyleIcons ? 96 : 72) * MAX(1, look.metrics.scale));
                corner = NSMakePoint(NSMidX(area) + side / 2 - 10, NSMidY(area) + side / 2 - 12);
                [w.appIcon drawInRect:NSMakeRect(NSMidX(area) - side / 2, NSMidY(area) - side / 2, side, side) fromRect:NSZeroRect
                            operation:NSCompositingOperationSourceOver fraction:dim respectFlipped:YES hints:hints];
            }
            NSRect label = NSMakeRect(t.origin.x + 8, NSMaxY(area) + 2, t.size.width - 16, NSMaxY(t) - NSMaxY(area) - 4);
            if (!look.metrics.titles) {
                if (thumb) [w.appIcon drawInRect:NSMakeRect(NSMidX(area) - 14, NSMaxY(area) - 32, 28, 28) fromRect:NSZeroRect
                                       operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:hints];
            } else if (self.panel.style == SwitcherStyleThumbnails) {
                [w.appIcon drawInRect:NSMakeRect(label.origin.x, NSMidY(label) - 8, 16, 16) fromRect:NSZeroRect
                            operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:hints];
                label.origin.x += 21;
                label.size.width -= 21;
                [self drawText:w.windowTitle ?: @"" inRect:label size:fontSize color:text align:NSTextAlignmentLeft];
            } else {
                [self drawText:w.windowTitle ?: @"" inRect:label size:fontSize - 1 color:text align:NSTextAlignmentCenter];
            }
            if (badge.length) [self drawBadge:badge at:corner];
            if (look.spaces && w.spaceNumber > 0) {
                [self drawSpace:w.spaceNumber inRect:NSMakeRect(NSMaxX(area) - (status ? 49 : 24), NSMinY(area) + 2, 22, 22)];
            }
            if (status) {
                NSRect circle = NSMakeRect(NSMaxX(area) - 24, NSMinY(area) + 2, 22, 22);
                [[NSColor colorWithWhite:0 alpha:0.6] setFill];
                [[NSBezierPath bezierPathWithOvalInRect:circle] fill];
                [self drawSymbol:status inRect:NSInsetRect(circle, 3, 3) color:NSColor.whiteColor];
            }
        }

        if ([self showsButtonsOn:i]) {
            NSArray *symbols = @[@"xmark", @"minus", @"arrow.up.left.and.arrow.down.right"];
            NSArray *colors = @[NSColor.systemRedColor, NSColor.systemOrangeColor, NSColor.systemGreenColor];
            for (NSInteger b = 0; b < 3; b++) {
                NSRect r = [self rectForButton:b inTile:t];
                [colors[b] setFill];
                [[NSBezierPath bezierPathWithOvalInRect:r] fill];
                [self drawSymbol:symbols[b] inRect:NSInsetRect(r, 3.5, 3.5) color:NSColor.whiteColor];
            }
        }
    }
}

#pragma mark Accessibility

- (BOOL)isAccessibilityElement { return YES; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityListRole; }
- (NSString *)accessibilityLabel { return L(@"Window Switcher"); }

- (NSString *)spokenNameFor:(WindowModel *)w {
    NSMutableArray *parts = [NSMutableArray arrayWithObject:w.appName ?: @""];
    if (w.windowTitle.length && ![w.windowTitle isEqualToString:w.appName]) [parts addObject:w.windowTitle];
    if (w.isMinimized) [parts addObject:L(@"Minimized")];
    else if (w.app.isHidden) [parts addObject:L(@"Hidden")];
    return [parts componentsJoinedByString:@", "];
}

- (NSArray *)accessibilityChildren {
    NSMutableArray *children = [NSMutableArray array];
    __weak SwitcherPanel *panel = self.panel;
    [self.panel.model.visible enumerateObjectsUsingBlock:^(WindowModel *w, NSUInteger i, BOOL *stop) {
        SwitcherTileElement *e = [SwitcherTileElement new];
        e.accessibilityRole = NSAccessibilityButtonRole;
        e.accessibilityLabel = [self spokenNameFor:w];
        e.accessibilityParent = self;
        NSRect inWindow = [self convertRect:SwitcherTileRect(self->_layoutInfo, i) toView:nil];
        e.accessibilityFrame = [self.window convertRectToScreen:inWindow];
        e.accessibilitySelected = (NSInteger)i == panel.model.selectedIndex;
        e.onPress = ^{
            [panel pointerSelectIndex:i];
            [panel.switcherDelegate switcherPanelDidChoose:panel];
        };
        [children addObject:e];
    }];
    return children;
}

- (void)announceSelection {
    WindowModel *w = self.panel.model.selected;
    if (!w || !NSWorkspace.sharedWorkspace.isVoiceOverEnabled) return;
    NSAccessibilityPostNotificationWithUserInfo(NSApp, NSAccessibilityAnnouncementRequestedNotification, @{
        NSAccessibilityAnnouncementKey: [self spokenNameFor:w],
        NSAccessibilityPriorityKey: @(NSAccessibilityPriorityHigh),
    });
}

@end

#pragma mark - Panel

@implementation SwitcherPanel {
    NSVisualEffectView *_background;
    NSBox *_solid; // covers the blur in high contrast
    CGFloat _maxWidth, _maxHeight; // parts of the display
    NSScrollView *_scroll;
    SwitcherView *_view;
    NSSearchField *_search;
    NSScreen *_screen;
}

- (instancetype)init {
    self = [super initWithContentRect:NSMakeRect(0, 0, 400, 200)
                            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                              backing:NSBackingStoreBuffered defer:YES];
    if (!self) return nil;
    self.level = NSPopUpMenuWindowLevel;
    self.opaque = NO;
    self.backgroundColor = NSColor.clearColor;
    self.hasShadow = YES;
    self.hidesOnDeactivate = NO;
    self.releasedWhenClosed = NO;
    self.animationBehavior = NSWindowAnimationBehaviorNone;
    self.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary |
                              NSWindowCollectionBehaviorIgnoresCycle | NSWindowCollectionBehaviorTransient;
    _model = [SwitcherModel new];
    _thumbnails = [NSMutableDictionary dictionary];

    _background = [[NSVisualEffectView alloc] initWithFrame:self.contentView.bounds];
    _background.material = NSVisualEffectMaterialHUDWindow;
    _background.state = NSVisualEffectStateActive;
    _background.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    // A mask (not a layer corner radius) so the blur and the shadow follow the rounded shape.
    NSImage *mask = [NSImage imageWithSize:NSMakeSize(41, 41) flipped:NO drawingHandler:^BOOL(NSRect r) {
        [NSColor.blackColor setFill];
        [[NSBezierPath bezierPathWithRoundedRect:r xRadius:20 yRadius:20] fill];
        return YES;
    }];
    mask.capInsets = NSEdgeInsetsMake(20, 20, 20, 20);
    mask.resizingMode = NSImageResizingModeStretch;
    _background.maskImage = mask;
    self.contentView = _background;
    _solid = [[NSBox alloc] initWithFrame:_background.bounds];
    _solid.boxType = NSBoxCustom;
    _solid.borderWidth = 2;
    _solid.cornerRadius = 20;
    _solid.fillColor = NSColor.windowBackgroundColor;
    _solid.borderColor = NSColor.labelColor;
    _solid.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [_background addSubview:_solid];
    [self readLook];

    _view = [[SwitcherView alloc] initWithFrame:NSZeroRect];
    _view.panel = self;
    _scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _scroll.drawsBackground = NO;
    _scroll.hasVerticalScroller = NO; // a mouse would bring wide scrollers that cover the last column
    _scroll.verticalScrollElasticity = NSScrollElasticityNone;
    _scroll.documentView = _view;
    [_background addSubview:_scroll];

    _search = [[NSSearchField alloc] initWithFrame:NSZeroRect];
    _search.placeholderString = L(@"Search windows");
    _search.font = [NSFont systemFontOfSize:14];
    _search.delegate = self;
    _search.hidden = YES;
    [_background addSubview:_search];
    return self;
}

- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }

- (NSInteger)columns { return MAX(1, _view.layoutInfo.columns); }

- (CGSize)thumbnailSize {
    CGSize t = _view.layoutInfo.tile;
    return CGSizeMake(MAX(1, t.width - 16), MAX(1, t.height - 16 - SwitcherLabelHeight(_style, _look.metrics)));
}

- (void)readLook {
    static const CGFloat scales[] = { 0.75, 1, 1.35 };
    static const NSLineBreakMode cuts[] = { NSLineBreakByTruncatingTail, NSLineBreakByTruncatingMiddle, NSLineBreakByTruncatingHead };
    _look.metrics.scale = scales[[SwitcherConfig option:SwitcherOptSize]];
    _look.metrics.fontSize = [SwitcherConfig option:SwitcherOptFontSize];
    _look.metrics.titles = [SwitcherConfig option:SwitcherOptTitles];
    _look.contrast = [SwitcherConfig option:SwitcherOptContrast] || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    _look.status = [SwitcherConfig option:SwitcherOptStatus];
    _look.badges = [SwitcherConfig option:SwitcherOptBadges];
    _look.spaces = [SwitcherConfig option:SwitcherOptSpaceNumbers];
    _look.buttons = [SwitcherConfig option:SwitcherOptButtons];
    _look.truncation = cuts[[SwitcherConfig option:SwitcherOptTruncation]];
    _look.alignment = [SwitcherConfig option:SwitcherOptAlignment];
    _maxWidth = [SwitcherConfig option:SwitcherOptMaxWidth] / 100.0;
    _maxHeight = [SwitcherConfig option:SwitcherOptMaxHeight] / 100.0;
    _solid.hidden = !_look.contrast;
    NSInteger theme = [SwitcherConfig option:SwitcherOptTheme];
    self.appearance = theme == 0 ? nil : [NSAppearance appearanceNamed:theme == 1 ? NSAppearanceNameAqua : NSAppearanceNameDarkAqua];
}

- (void)presentOnScreen:(NSScreen *)screen {
    _screen = screen;
    _searching = NO;
    _search.hidden = YES;
    _search.stringValue = @"";
    [_view resetPointer];
    [self readLook];
    [self relayout];
    BOOL fade = [SwitcherConfig option:SwitcherOptFade] && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    self.alphaValue = fade ? 0 : 1;
    [self makeKeyAndOrderFront:nil];
    if (fade) {
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) {
            c.duration = 0.15;
            self.animator.alphaValue = 1;
        }];
    }
    [self makeFirstResponder:_view];
    [_view announceSelection];
}

- (void)relayout {
    NSRect area = _screen ? _screen.visibleFrame : NSScreen.mainScreen.visibleFrame;
    CGFloat extra = _searching ? kSearchHeight : 0;
    CGSize max = CGSizeMake(area.size.width * _maxWidth - 2 * kPadding, area.size.height * _maxHeight - 2 * kPadding - extra);
    SwitcherLayout l = SwitcherLayoutMake(_style, _model.visible.count, max, _look.metrics);
    _view.layoutInfo = l;
    // While searching keep some width, so the field stays usable with a single match.
    CGFloat width = MAX(l.viewport.width, _searching ? 420 : 180);
    NSSize size = NSMakeSize(ceil(width) + 2 * kPadding, ceil(l.viewport.height) + 2 * kPadding + extra);
    NSRect frame = NSMakeRect(round(NSMidX(area) - size.width / 2), round(NSMidY(area) - size.height / 2), size.width, size.height);
    [self setFrame:frame display:NO];
    _scroll.frame = NSMakeRect(kPadding + floor((width - l.viewport.width) / 2), kPadding, ceil(l.viewport.width), ceil(l.viewport.height));
    _view.frame = NSMakeRect(0, 0, l.content.width, l.content.height);
    _search.frame = NSMakeRect(kPadding, size.height - kPadding - 28, size.width - 2 * kPadding, 28);
    [self selectionDidChange];
    [self invalidateShadow];
}

- (void)scrollToSelection {
    if (_model.selectedIndex >= 0) [_view scrollRectToVisible:SwitcherTileRect(_view.layoutInfo, _model.selectedIndex)];
}

- (void)selectionDidChange {
    [self scrollToSelection];
    [self redraw];
    if (self.isVisible) [_view announceSelection];
    [self.switcherDelegate switcherPanelSelectionDidChange:self];
}

- (void)redraw { _view.needsDisplay = YES; }

- (void)pointerSelectIndex:(NSInteger)index {
    if (index == _model.selectedIndex) return;
    [_model selectIndex:index];
    [self redraw];
    [_view announceSelection];
    [self.switcherDelegate switcherPanelSelectionDidChange:self];
}

- (void)startSearch {
    if (_searching) return;
    _searching = YES;
    _search.hidden = NO;
    [self relayout];
    [self makeFirstResponder:_search];
}

- (void)dismiss {
    [self orderOut:nil];
    [_thumbnails removeAllObjects];
    _searching = NO;
    [_model setWindows:@[]];
    _model.query = @"";
}

#pragma mark Keys

- (void)sendEvent:(NSEvent *)event {
    // Handled here so shortcuts work with any modifier held down, before the text field sees them.
    if (event.type == NSEventTypeKeyDown && [self.switcherDelegate switcherPanel:self handleKeyDown:event]) return;
    [super sendEvent:event];
}

// ⌘ combinations arrive here first.
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (event.type == NSEventTypeKeyDown && [self.switcherDelegate switcherPanel:self handleKeyDown:event]) return YES;
    return [super performKeyEquivalent:event];
}

- (void)resignKeyWindow {
    [super resignKeyWindow];
    if (self.isVisible) [self.switcherDelegate switcherPanelDidResignKey:self];
}

#pragma mark Search field

- (void)controlTextDidChange:(NSNotification *)note {
    [self.switcherDelegate switcherPanel:self didSearch:_search.stringValue];
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)command {
    id<SwitcherPanelDelegate> d = self.switcherDelegate;
    if (command == @selector(insertNewline:)) [d switcherPanelDidChoose:self];
    else if (command == @selector(cancelOperation:)) [d switcherPanelDidCancel:self];
    else if (command == @selector(moveUp:)) [d switcherPanel:self moveBy:-1 row:YES];
    else if (command == @selector(moveDown:)) [d switcherPanel:self moveBy:1 row:YES];
    else if (command == @selector(moveLeft:) || command == @selector(insertBacktab:)) [d switcherPanel:self moveBy:-1 row:NO];
    else if (command == @selector(moveRight:) || command == @selector(insertTab:)) [d switcherPanel:self moveBy:1 row:NO];
    else return NO;
    return YES;
}

@end
