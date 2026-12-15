#import "SettingsKit.h"

static const CGFloat kRowInset = 14;
static const CGFloat kRowMinHeight = 40;

static NSColor *CardColor(void) {
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
        BOOL dark = [[appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]] isEqualToString:NSAppearanceNameDarkAqua];
        return dark ? [NSColor colorWithWhite:1 alpha:0.055] : [NSColor colorWithWhite:1 alpha:0.85];
    }];
}

static NSColor *CardBorderColor(void) {
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
        BOOL dark = [[appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]] isEqualToString:NSAppearanceNameDarkAqua];
        return dark ? [NSColor colorWithWhite:1 alpha:0.07] : [NSColor colorWithWhite:0 alpha:0.08];
    }];
}

/// Rounded card background that follows light and dark mode.
@interface SKCardView : NSView
@end

@implementation SKCardView
- (BOOL)wantsUpdateLayer { return YES; }
- (void)updateLayer {
    self.layer.cornerRadius = 10;
    self.layer.borderWidth = 1;
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        self.layer.backgroundColor = CardColor().CGColor;
        self.layer.borderColor = CardBorderColor().CGColor;
    }];
}
@end

/// Thin line between rows.
@interface SKSeparator : NSView
@end

@implementation SKSeparator
- (BOOL)wantsUpdateLayer { return YES; }
- (void)updateLayer {
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        self.layer.backgroundColor = [NSColor separatorColor].CGColor;
    }];
}
@end

/// Rounded rectangle behind a key symbol.
@interface SKKeycap : NSView
@end

@implementation SKKeycap
- (BOOL)wantsUpdateLayer { return YES; }
- (void)updateLayer {
    self.layer.cornerRadius = 5;
    self.layer.borderWidth = 1;
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        self.layer.backgroundColor = [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *a) {
            BOOL dark = [[a bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]] isEqualToString:NSAppearanceNameDarkAqua];
            return dark ? [NSColor colorWithWhite:1 alpha:0.10] : [NSColor colorWithWhite:0 alpha:0.05];
        }].CGColor;
        self.layer.borderColor = CardBorderColor().CGColor;
    }];
}
@end

/// A view whose content starts at the top, for scroll views.
@interface SettingsKitFlippedView : NSView
@end

@implementation SettingsKitFlippedView
- (BOOL)isFlipped { return YES; }
@end

@implementation SettingsKit

+ (NSView *)headerWithTitle:(NSString *)title subtitle:(NSString *)subtitle {
    NSImageView *icon = [NSImageView imageViewWithImage:[NSApp applicationIconImage] ?: [NSImage imageNamed:NSImageNameApplicationIcon]];
    icon.imageScaling = NSImageScaleProportionallyUpOrDown;
    [icon.widthAnchor constraintEqualToConstant:56].active = YES;
    [icon.heightAnchor constraintEqualToConstant:56].active = YES;

    NSTextField *name = [NSTextField labelWithString:title];
    name.font = [NSFont systemFontOfSize:20 weight:NSFontWeightBold];
    NSTextField *sub = [NSTextField labelWithString:subtitle];
    sub.font = [NSFont systemFontOfSize:12];
    sub.textColor = [NSColor secondaryLabelColor];

    NSStackView *text = [NSStackView stackViewWithViews:@[name, sub]];
    text.orientation = NSUserInterfaceLayoutOrientationVertical;
    text.alignment = NSLayoutAttributeLeading;
    text.spacing = 1;

    NSStackView *row = [NSStackView stackViewWithViews:@[icon, text]];
    row.spacing = 12;
    row.alignment = NSLayoutAttributeCenterY;
    return row;
}

+ (NSView *)sectionTitle:(NSString *)title symbol:(NSString *)symbol color:(NSColor *)color {
    NSView *badge = [[NSView alloc] init];
    badge.wantsLayer = YES;
    badge.layer.cornerRadius = 5;
    badge.layer.backgroundColor = color.CGColor;
    [badge.widthAnchor constraintEqualToConstant:20].active = YES;
    [badge.heightAnchor constraintEqualToConstant:20].active = YES;

    NSImage *img = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    img = [img imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:11 weight:NSFontWeightSemibold]];
    NSImageView *iv = [NSImageView imageViewWithImage:img ?: [NSImage new]];
    iv.contentTintColor = [NSColor whiteColor];
    iv.translatesAutoresizingMaskIntoConstraints = NO;
    [badge addSubview:iv];
    [NSLayoutConstraint activateConstraints:@[
        [iv.centerXAnchor constraintEqualToAnchor:badge.centerXAnchor],
        [iv.centerYAnchor constraintEqualToAnchor:badge.centerYAnchor],
    ]];

    NSTextField *label = [NSTextField labelWithString:title];
    label.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];

    NSStackView *row = [NSStackView stackViewWithViews:@[badge, label]];
    row.spacing = 8;
    row.alignment = NSLayoutAttributeCenterY;
    row.edgeInsets = NSEdgeInsetsMake(0, 2, 0, 0);
    return row;
}

+ (NSView *)cardWithRows:(NSArray<NSView *> *)rows {
    SKCardView *card = [[SKCardView alloc] init];
    card.wantsLayer = YES;

    NSMutableArray<NSView *> *items = [NSMutableArray array];
    for (NSUInteger i = 0; i < rows.count; i++) {
        if (i > 0) {
            SKSeparator *line = [[SKSeparator alloc] init];
            line.wantsLayer = YES;
            [line.heightAnchor constraintEqualToConstant:1].active = YES;
            [items addObject:line];
        }
        [items addObject:rows[i]];
    }
    NSStackView *stack = [NSStackView stackViewWithViews:items];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
    ]];
    for (NSView *v in items) {
        if ([v isKindOfClass:[SKSeparator class]]) {
            [v.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:kRowInset].active = YES;
            [v.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-kRowInset].active = YES;
        } else {
            [v.widthAnchor constraintEqualToAnchor:card.widthAnchor].active = YES;
        }
    }
    return card;
}

+ (NSView *)rowWithTitle:(NSString *)title subtitle:(NSString *)subtitle control:(NSView *)control {
    NSTextField *label = [NSTextField wrappingLabelWithString:title];
    label.font = [NSFont systemFontOfSize:13];
    label.selectable = NO;

    NSView *text = label;
    if (subtitle.length) {
        NSTextField *sub = [NSTextField wrappingLabelWithString:subtitle];
        sub.font = [NSFont systemFontOfSize:11];
        sub.textColor = [NSColor secondaryLabelColor];
        sub.selectable = NO;
        NSStackView *stack = [NSStackView stackViewWithViews:@[label, sub]];
        stack.orientation = NSUserInterfaceLayoutOrientationVertical;
        stack.alignment = NSLayoutAttributeLeading;
        stack.spacing = 2;
        text = stack;
    }
    [text setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [label setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];

    NSMutableArray<NSView *> *views = [NSMutableArray arrayWithObject:text];
    if (control) {
        [control setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
        [control setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
        [views addObject:control];
    }
    NSStackView *row = [NSStackView stackViewWithViews:views];
    row.alignment = NSLayoutAttributeCenterY;
    row.distribution = NSStackViewDistributionFill;
    row.spacing = 16;
    row.edgeInsets = NSEdgeInsetsMake(9, kRowInset, 9, kRowInset);
    [row.heightAnchor constraintGreaterThanOrEqualToConstant:kRowMinHeight].active = YES;
    return row;
}

+ (NSView *)noteRow:(NSString *)text {
    NSTextField *note = [NSTextField wrappingLabelWithString:text];
    note.font = [NSFont systemFontOfSize:11];
    note.textColor = [NSColor secondaryLabelColor];
    note.selectable = NO;
    NSStackView *row = [NSStackView stackViewWithViews:@[note]];
    row.edgeInsets = NSEdgeInsetsMake(8, kRowInset, 10, kRowInset);
    return row;
}

+ (NSSwitch *)switchWithTarget:(id)target action:(SEL)action {
    NSSwitch *s = [[NSSwitch alloc] init];
    s.controlSize = NSControlSizeSmall;
    s.target = target;
    s.action = action;
    return s;
}

+ (NSView *)keycaps:(NSArray<NSString *> *)keys {
    NSMutableArray<NSView *> *caps = [NSMutableArray array];
    for (NSString *key in keys) {
        SKKeycap *cap = [[SKKeycap alloc] init];
        cap.wantsLayer = YES;
        NSTextField *l = [NSTextField labelWithString:key];
        l.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
        l.alignment = NSTextAlignmentCenter;
        l.translatesAutoresizingMaskIntoConstraints = NO;
        [cap addSubview:l];
        [NSLayoutConstraint activateConstraints:@[
            [l.centerXAnchor constraintEqualToAnchor:cap.centerXAnchor],
            [l.centerYAnchor constraintEqualToAnchor:cap.centerYAnchor],
            [cap.heightAnchor constraintEqualToConstant:22],
            [cap.widthAnchor constraintGreaterThanOrEqualToConstant:22],
            [cap.widthAnchor constraintGreaterThanOrEqualToAnchor:l.widthAnchor constant:12],
        ]];
        NSLayoutConstraint *snug = [cap.widthAnchor constraintEqualToAnchor:l.widthAnchor constant:12];
        snug.priority = NSLayoutPriorityDefaultHigh + 1;
        snug.active = YES;
        [caps addObject:cap];
    }
    NSStackView *row = [NSStackView stackViewWithViews:caps];
    row.spacing = 4;
    row.distribution = NSStackViewDistributionGravityAreas;
    [row setHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    return row;
}

+ (NSStackView *)formWithViews:(NSArray<NSView *> *)views width:(CGFloat)width {
    NSStackView *stack = [NSStackView stackViewWithViews:views];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 8;
    stack.edgeInsets = NSEdgeInsetsMake(22, 22, 24, 22);
    for (NSUInteger i = 0; i < views.count; i++) {
        NSView *v = views[i];
        if ([v isKindOfClass:[SKCardView class]]) {
            [v.widthAnchor constraintEqualToConstant:width - 44].active = YES;
            if (i + 1 < views.count) [stack setCustomSpacing:22 afterView:v];
        }
        if (i == 0) [stack setCustomSpacing:22 afterView:v];
    }
    return stack;
}

+ (void)installForm:(NSStackView *)form inWindow:(NSWindow *)window {
    form.translatesAutoresizingMaskIntoConstraints = NO;

    // The window draws its content under a transparent title bar. The form scrolls below the
    // title bar, so scrolled rows never slide under the close and minimize buttons. The title
    // bar already gives space at the top, so the form's own top margin is made smaller.
    CGFloat titleBar = MAX(0, NSHeight(window.frame) - NSHeight(window.contentLayoutRect));
    NSEdgeInsets insets = form.edgeInsets;
    insets.top = MAX(4, insets.top - titleBar + 6);
    form.edgeInsets = insets;
    NSSize fit = form.fittingSize;

    // The form scrolls, so a long one still fits on small screens. The document view is flipped
    // so the form starts at the top.
    NSScrollView *scroll = [NSScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.drawsBackground = NO;
    scroll.automaticallyAdjustsContentInsets = NO;
    SettingsKitFlippedView *doc = [SettingsKitFlippedView new];
    doc.translatesAutoresizingMaskIntoConstraints = NO;
    [doc addSubview:form];
    scroll.documentView = doc;
    NSView *content = window.contentView;
    [content addSubview:scroll];
    NSClipView *clip = scroll.contentView;
    NSLayoutGuide *below = (NSLayoutGuide *)window.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [scroll.topAnchor constraintEqualToAnchor:below.topAnchor],
        [doc.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
        [doc.trailingAnchor constraintEqualToAnchor:clip.trailingAnchor],
        [doc.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [form.leadingAnchor constraintEqualToAnchor:doc.leadingAnchor],
        [form.trailingAnchor constraintEqualToAnchor:doc.trailingAnchor],
        [form.topAnchor constraintEqualToAnchor:doc.topAnchor],
        [form.bottomAnchor constraintEqualToAnchor:doc.bottomAnchor],
    ]];

    // As tall as the form, but no taller than the screen. The window can be made taller or
    // shorter; its width stays the form's.
    NSScreen *screen = window.screen ?: NSScreen.mainScreen;
    CGFloat maxHeight = screen ? NSHeight(screen.visibleFrame) - 80 : 700;
    CGFloat full = fit.height + titleBar;
    CGFloat height = MIN(full, MIN(maxHeight, 680));
    window.styleMask |= NSWindowStyleMaskResizable;
    // A settings window only needs the close button: minimize and zoom would do nothing useful.
    [window standardWindowButton:NSWindowMiniaturizeButton].hidden = YES;
    [window standardWindowButton:NSWindowZoomButton].hidden = YES;
    window.collectionBehavior |= NSWindowCollectionBehaviorFullScreenNone;
    window.contentMinSize = NSMakeSize(fit.width, MIN(300, full));
    window.contentMaxSize = NSMakeSize(fit.width, full);
    [window setContentSize:NSMakeSize(fit.width, height)];

    // Start at the top of the form.
    [content layoutSubtreeIfNeeded];
    [clip scrollToPoint:NSZeroPoint];
    [scroll reflectScrolledClipView:clip];
}

@end
