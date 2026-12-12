#import "TaskbarPanel.h"
#import "Localization.h"
#import <ServiceManagement/ServiceManagement.h>
#import <Carbon/Carbon.h>
#import <dlfcn.h>

typedef CGImageRef (*CGWindowListCreateImageFunc)(CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption);

static inline CGImageRef CreateLiveWindowImage(CGWindowID wid) {
    static CGWindowListCreateImageFunc sFunc = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sFunc = (CGWindowListCreateImageFunc)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    });
    if (sFunc) {
        return sFunc(CGRectNull, kCGWindowListOptionIncludingWindow, wid, kCGWindowImageBoundsIgnoreFraming | kCGWindowImageNominalResolution);
    }
    return NULL;
}

NSString * const TaskbarButtonStyleDidChangeNotification = @"TaskbarButtonStyleDidChangeNotification";

static const CGFloat kTaskbarHeight = 48.0;
static const CGFloat kButtonSpacing = 4.0;

static inline CGFloat ButtonWidthForStyle(TaskbarButtonStyle style) {
    return (style == TaskbarButtonStyleIconOnly) ? 48.0 : 150.0;
}

@class TaskbarPanel;

@interface TaskbarPanel (ContextMenu)
- (void)showTaskbarContextMenuWithEvent:(NSEvent *)event fromView:(NSView *)view;
@end

@interface TaskbarEffectView : NSVisualEffectView
@property (nonatomic, weak) TaskbarPanel *panel;
@end

@interface TaskbarContainerView : NSView
@property (nonatomic, weak) TaskbarPanel *panel;
@end

// START BUTTON (TASKLINE LOGO MARK)
@interface TaskbarStartButton : NSButton
- (void)updateStartIcon;
@end

@implementation TaskbarStartButton {
    NSTrackingArea *_trackingArea;
    BOOL _isHovered;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.bordered = NO;
        self.wantsLayer = YES;
        self.layer.cornerRadius = 7.0;
        self.layer.backgroundColor = [NSColor clearColor].CGColor;
        [self updateStartIcon];
    }
    return self;
}

- (void)updateStartIcon {
    // Taskline logo mark: a rounded tile in the brand gradient with a window
    // and the taskbar "line" in white (same motif as the app icon).
    NSSize size = NSMakeSize(26, 26);
    NSImage *img = [NSImage imageWithSize:size flipped:NO drawingHandler:^BOOL(NSRect dstRect) {
        NSRect tile = NSInsetRect(dstRect, 1.0, 1.0);
        NSBezierPath *tilePath = [NSBezierPath bezierPathWithRoundedRect:tile xRadius:6.0 yRadius:6.0];
        NSGradient *gradient = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedRed:0.36 green:0.42 blue:0.98 alpha:1.0]
                                                             endingColor:[NSColor colorWithCalibratedRed:0.05 green:0.68 blue:0.93 alpha:1.0]];
        [gradient drawInBezierPath:tilePath angle:-45.0];

        CGFloat w = tile.size.width;
        // Window
        NSRect win = NSMakeRect(tile.origin.x + w * 0.22, tile.origin.y + w * 0.40, w * 0.56, w * 0.38);
        [[NSColor colorWithWhite:1.0 alpha:0.95] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:win xRadius:1.6 yRadius:1.6] fill];
        // Taskbar line
        NSRect bar = NSMakeRect(tile.origin.x + w * 0.18, tile.origin.y + w * 0.18, w * 0.64, w * 0.10);
        [[NSBezierPath bezierPathWithRoundedRect:bar xRadius:bar.size.height / 2 yRadius:bar.size.height / 2] fill];
        return YES;
    }];
    self.image = img;
    self.imagePosition = NSImageOnly;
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
        [[NSColor colorWithWhite:1.0 alpha:0.12] setFill];
        NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:7.0 yRadius:7.0];
        [path fill];
    }
    [super drawRect:dirtyRect];
}
@end

// SYSTEM TRAY BUTTON (CHEVRON UP) WITH HOVER
@interface TaskbarTrayButton : NSButton
@end

@implementation TaskbarTrayButton {
    BOOL _isHovered;
    NSTrackingArea *_trackingArea;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.bordered = NO;
        self.wantsLayer = YES;
        self.layer.cornerRadius = 6.0;
        self.layer.backgroundColor = [NSColor clearColor].CGColor;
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
        [[NSColor colorWithWhite:1.0 alpha:0.12] setFill];
        NSRect hoverRect = NSInsetRect(self.bounds, 2.0, 4.0);
        NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:hoverRect xRadius:6.0 yRadius:6.0];
        [path fill];
    }
    [super drawRect:dirtyRect];
}
@end

// OVERFLOW (...) BUTTON SHOWN WHEN THERE ARE TOO MANY WINDOWS
@interface TaskbarOverflowButton : NSButton
@property (nonatomic, assign) BOOL hasFocusedWindow;
@end

@implementation TaskbarOverflowButton {
    BOOL _isHovered;
    NSTrackingArea *_trackingArea;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.bordered = NO;
        self.wantsLayer = YES;
        self.layer.cornerRadius = 6.0;
        self.layer.backgroundColor = [NSColor clearColor].CGColor;
    }
    return self;
}

- (void)setHasFocusedWindow:(BOOL)hasFocusedWindow {
    if (_hasFocusedWindow != hasFocusedWindow) {
        _hasFocusedWindow = hasFocusedWindow;
        [self setNeedsDisplay:YES];
    }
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
    if (_isHovered || _hasFocusedWindow) {
        NSColor *bg = _hasFocusedWindow ? [NSColor colorWithWhite:1.0 alpha:0.14] : [NSColor colorWithWhite:1.0 alpha:0.12];
        [bg setFill];
        NSRect hoverRect = NSInsetRect(self.bounds, 2.0, 4.0);
        NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:hoverRect xRadius:6.0 yRadius:6.0];
        [path fill];
    }
    if (_hasFocusedWindow) {
        CGFloat indW = 16.0;
        CGFloat indX = (self.bounds.size.width - indW) / 2.0;
        NSRect indRect = NSMakeRect(indX, 0.0, indW, 3.0);
        [[NSColor colorWithCalibratedRed:0.25 green:0.75 blue:1.0 alpha:1.0] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:indRect xRadius:1.5 yRadius:1.5] fill];
    }
    [super drawRect:dirtyRect];
}
@end

// TRASH BUTTON (SWITCHES BETWEEN EMPTY / FULL ICON)
@interface TaskbarTrashButton : NSButton <NSDraggingDestination>
- (void)updateTrashIcon;
@end

@implementation TaskbarTrashButton {
    BOOL _isDragTarget;
    BOOL _isHovered;
    NSTrackingArea *_trackingArea;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.bordered = NO;
        self.wantsLayer = YES;
        self.layer.cornerRadius = 7.0;
        self.layer.backgroundColor = [NSColor clearColor].CGColor;
        [self registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
        [self updateTrashIcon];
    }
    return self;
}

- (void)updateTrashIcon {
    NSString *trashPath = [@"~/.Trash" stringByExpandingTildeInPath];
    NSArray *items = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:trashPath error:nil];
    BOOL empty = YES;
    for (NSString *item in items) {
        if (![item isEqualToString:@".DS_Store"]) {
            empty = NO;
            break;
        }
    }

    NSString *dockPath = empty ?
        @"/System/Library/CoreServices/Dock.app/Contents/Resources/trashempty@2x.png" :
        @"/System/Library/CoreServices/Dock.app/Contents/Resources/trashfull@2x.png";
    NSImage *img = [[NSImage alloc] initWithContentsOfFile:dockPath];
    if (!img) {
        NSString *corePath = empty ?
            @"/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/TrashIcon.icns" :
            @"/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/FullTrashIcon.icns";
        img = [[NSImage alloc] initWithContentsOfFile:corePath];
    }
    if (img) {
        [img setSize:NSMakeSize(38, 38)];
        self.image = img;
        self.imagePosition = NSImageOnly;
    }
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

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    NSPasteboard *pboard = [sender draggingPasteboard];
    if ([pboard canReadObjectForClasses:@[[NSURL class]] options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}]) {
        _isDragTarget = YES;
        [self updateVisualState];
        return NSDragOperationMove;
    }
    return NSDragOperationNone;
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)sender {
    return _isDragTarget ? NSDragOperationMove : NSDragOperationNone;
}

- (void)draggingExited:(id<NSDraggingInfo>)sender {
    _isDragTarget = NO;
    [self updateVisualState];
}

- (BOOL)prepareForDrop:(id<NSDraggingInfo>)sender {
    return YES;
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    _isDragTarget = NO;
    [self updateVisualState];

    NSPasteboard *pboard = [sender draggingPasteboard];
    NSArray<NSURL *> *fileURLs = [pboard readObjectsForClasses:@[[NSURL class]] options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}];
    if (fileURLs.count == 0) return NO;

    BOOL anySuccess = NO;
    for (NSURL *fileURL in fileURLs) {
        NSError *err = nil;
        NSURL *resultURL = nil;
        if ([[NSFileManager defaultManager] trashItemAtURL:fileURL resultingItemURL:&resultURL error:&err]) {
            anySuccess = YES;
        } else {
            NSLog(@"[Taskline Trash] Failed to move to Trash: %@ (%@)", fileURL.path, err.localizedDescription);
        }
    }

    if (anySuccess) {
        // Play the system move-to-Trash sound
        NSString *soundPath = @"/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/dock/drag to trash.aif";
        NSSound *sound = [[NSSound alloc] initWithContentsOfFile:soundPath byReference:YES];
        if (sound) {
            [sound play];
        }
        [self updateTrashIcon];
        return YES;
    }

    return NO;
}

- (void)updateVisualState {
    if (_isDragTarget) {
        self.layer.backgroundColor = [NSColor colorWithCalibratedRed:1.0 green:0.25 blue:0.25 alpha:0.35].CGColor;
        self.layer.borderWidth = 1.5;
        self.layer.borderColor = [NSColor colorWithCalibratedRed:1.0 green:0.3 blue:0.3 alpha:0.9].CGColor;
    } else {
        self.layer.backgroundColor = [NSColor clearColor].CGColor;
        self.layer.borderWidth = 0.0;
        self.layer.borderColor = nil;
    }
}

- (void)drawRect:(NSRect)dirtyRect {
    if (_isHovered && !_isDragTarget) {
        [[NSColor colorWithWhite:1.0 alpha:0.12] setFill];
        NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:7.0 yRadius:7.0];
        [path fill];
    }
    [super drawRect:dirtyRect];
}
@end

// ==========================================
// 6. SHOW DESKTOP BUTTON (FAR RIGHT EDGE)
// ==========================================
@interface TaskbarShowDesktopButton : NSView {
    NSTrackingArea *_trackingArea;
    BOOL _isHovered;
    BOOL _isPressed;
}
@property (nonatomic, weak) id target;
@property (nonatomic, assign) SEL action;
@end

@implementation TaskbarShowDesktopButton

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.wantsLayer = YES;
        self.toolTip = L(@"Show Desktop");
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
    _isPressed = NO;
    [self setNeedsDisplay:YES];
}

- (void)mouseDown:(NSEvent *)event {
    _isPressed = YES;
    [self setNeedsDisplay:YES];
}

- (void)mouseUp:(NSEvent *)event {
    if (_isPressed) {
        _isPressed = NO;
        [self setNeedsDisplay:YES];
        NSPoint loc = [self convertPoint:event.locationInWindow fromView:nil];
        if (NSPointInRect(loc, self.bounds)) {
            if (self.target && self.action && [self.target respondsToSelector:self.action]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
                [self.target performSelector:self.action withObject:self];
#pragma clang diagnostic pop
            }
        }
    }
}

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    NSRect bounds = self.bounds;

    // Subtle 1px vertical divider on the left
    [[NSColor colorWithWhite:1.0 alpha:0.18] setFill];
    NSRectFill(NSMakeRect(0, 2, 1, bounds.size.height - 4));

    if (_isPressed) {
        [[NSColor colorWithWhite:1.0 alpha:0.25] setFill];
        NSRectFill(NSMakeRect(1, 0, bounds.size.width - 1, bounds.size.height));
    } else if (_isHovered) {
        [[NSColor colorWithWhite:1.0 alpha:0.14] setFill];
        NSRectFill(NSMakeRect(1, 0, bounds.size.width - 1, bounds.size.height));
    }
}

@end

// ==========================================
// 7. LIVE THUMBNAIL PREVIEW WINDOW AND PARTS
// ==========================================
@interface TaskbarPreviewCloseButton : NSView {
    NSTrackingArea *_trackingArea;
    BOOL _isHovered;
}
@property (nonatomic, copy) dispatch_block_t onClick;
@end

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
    if (!window || window.isPinnedPlaceholder) return;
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

// ==============================================================================
// HIDDEN APPS (SYSTEM TRAY FLYOUT, FROSTED GLASS)
// ==============================================================================

@interface TrayItemData : NSObject
@property (nonatomic, copy) NSString *appName;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, strong) NSImage *appIcon;
@property (nonatomic, copy) NSString *bundleId;
@property (nonatomic, strong) WindowModel *windowModel;
@end

@implementation TrayItemData
@end

@interface TaskbarTrayRowView : NSView
@property (nonatomic, strong) TrayItemData *data;
@property (nonatomic, copy) void (^onClickHandler)(void);
@property (nonatomic, copy) void (^onUnhideHandler)(void);
- (instancetype)initWithFrame:(NSRect)frameRect data:(TrayItemData *)data;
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

@class TaskbarPanel;

@interface TaskbarTrayFlyoutPanel : NSPanel
@property (nonatomic, weak) TaskbarPanel *taskbarPanel;
- (instancetype)initWithTaskbarPanel:(TaskbarPanel *)panel;
- (void)showAboveButton:(NSButton *)trayButton inScreen:(NSScreen *)screen;
- (void)closeFlyout;
- (void)refreshContent;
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

// ROW IN THE OVERFLOW (...) FLYOUT
@interface TaskbarOverflowRowView : NSView
@property (nonatomic, strong) WindowModel *windowModel;
@property (nonatomic, copy) void (^onClickHandler)(void);
@end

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
@interface TaskbarOverflowFlyoutPanel : NSPanel
- (void)showAboveButton:(NSButton *)overflowButton inScreen:(NSScreen *)screen windows:(NSArray<WindowModel *> *)windows;
- (void)refreshWithWindows:(NSArray<WindowModel *> *)windows;
- (void)closeFlyout;
@end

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

@interface TaskbarPanel () <TaskbarButtonDelegate, NSMenuDelegate, TaskbarPreviewPanelDelegate> {
    TaskbarEffectView *_effectView;
    NSView *_topBorder;
    NSButton *_startButton;
    NSScrollView *_scrollView;
    TaskbarContainerView *_containerView;
    NSMutableArray<TaskbarButton *> *_buttonViews;

    TaskbarOverflowButton *_overflowButton;
    NSButton *_trayButton;
    TaskbarTrashButton *_trashButton;
    TaskbarShowDesktopButton *_showDesktopButton;
    NSButton *_permissionHintButton;

    TaskbarPreviewPanel *_previewPanel;
    TaskbarTrayFlyoutPanel *_trayFlyoutPanel;
    TaskbarOverflowFlyoutPanel *_overflowFlyoutPanel;
    NSArray<WindowModel *> *_overflowWindows;
    NSTimer *_previewDismissTimer;

    BOOL _isDraggingButton;
    TaskbarButton *_draggedButton;
    CGFloat _draggedButtonInitialX;
    CGFloat _draggedStartMouseXInContainer;
}
@end

@implementation TaskbarEffectView
- (void)rightMouseDown:(NSEvent *)event {
    [self.panel showTaskbarContextMenuWithEvent:event fromView:self];
}
@end

@implementation TaskbarContainerView
- (void)rightMouseDown:(NSEvent *)event {
    [self.panel showTaskbarContextMenuWithEvent:event fromView:self];
}
@end

static inline NSImage *RealMacTrashIcon(CGFloat size) {
    NSString *trashPath = [@"~/.Trash" stringByExpandingTildeInPath];
    NSArray *items = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:trashPath error:nil];
    BOOL empty = YES;
    for (NSString *item in items) {
        if (![item isEqualToString:@".DS_Store"]) {
            empty = NO;
            break;
        }
    }
    NSString *dockPath = empty ?
        @"/System/Library/CoreServices/Dock.app/Contents/Resources/trashempty@2x.png" :
        @"/System/Library/CoreServices/Dock.app/Contents/Resources/trashfull@2x.png";
    NSImage *img = [[NSImage alloc] initWithContentsOfFile:dockPath];
    if (!img) {
        NSString *corePath = empty ?
            @"/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/TrashIcon.icns" :
            @"/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/FullTrashIcon.icns";
        img = [[NSImage alloc] initWithContentsOfFile:corePath];
    }
    if (img) {
        NSImage *copy = [img copy];
        [copy setSize:NSMakeSize(size, size)];
        return copy;
    }
    return nil;
}

// ICON NORMALIZER (SAME CANVAS FOR EVERY ICON SO THEY LINE UP)
static inline NSImage *MakeAppMenuIcon(NSString *path, CGFloat canvasSize, CGFloat iconSize) {
    NSString *expanded = [path stringByExpandingTildeInPath];
    NSImage *appIcon = [[NSWorkspace sharedWorkspace] iconForFile:expanded];
    return [NSImage imageWithSize:NSMakeSize(canvasSize, canvasSize) flipped:NO drawingHandler:^BOOL(NSRect dstRect) {
        CGFloat offset = (canvasSize - iconSize) / 2.0;
        NSRect targetRect = NSMakeRect(offset, offset, iconSize, iconSize);
        if (appIcon) {
            [appIcon drawInRect:targetRect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
        }
        return YES;
    }];
}

static inline NSImage *MakeTrashMenuIcon(CGFloat canvasSize, CGFloat iconSize) {
    return [NSImage imageWithSize:NSMakeSize(canvasSize, canvasSize) flipped:NO drawingHandler:^BOOL(NSRect dstRect) {
        NSImage *trashImg = RealMacTrashIcon(iconSize);
        CGFloat offset = (canvasSize - iconSize) / 2.0;
        NSRect targetRect = NSMakeRect(offset, offset, iconSize, iconSize);
        if (trashImg) {
            [trashImg drawInRect:targetRect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
        }
        return YES;
    }];
}

static inline NSImage *MakeSymbolBadgeMenuIcon(NSString *symbolName, CGFloat canvasSize, CGFloat badgeSize, CGFloat pointSize, NSColor *bgColor, NSColor *tintColor) {
    return [NSImage imageWithSize:NSMakeSize(canvasSize, canvasSize) flipped:NO drawingHandler:^BOOL(NSRect dstRect) {
        CGFloat offset = (canvasSize - badgeSize) / 2.0;
        NSRect badgeRect = NSMakeRect(offset, offset, badgeSize, badgeSize);
        if (bgColor) {
            [bgColor setFill];
            NSBezierPath *bgPath = [NSBezierPath bezierPathWithRoundedRect:badgeRect xRadius:6.0 yRadius:6.0];
            [bgPath fill];
        }
        NSImageSymbolConfiguration *cfg = [NSImageSymbolConfiguration configurationWithPointSize:pointSize weight:NSFontWeightSemibold];
        if (tintColor) {
            cfg = [cfg configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithHierarchicalColor:tintColor]];
        }
        NSImage *sym = [[NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:nil] imageWithSymbolConfiguration:cfg];
        if (sym) {
            NSSize symSize = sym.size;
            NSRect symRect = NSMakeRect(offset + (badgeSize - symSize.width) / 2.0,
                                        offset + (badgeSize - symSize.height) / 2.0,
                                        symSize.width, symSize.height);
            [sym drawInRect:symRect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
        }
        return YES;
    }];
}

static inline void StyleMenuItem(NSMenuItem *item, CGFloat fontSize, BOOL isBold) {
    if (!item || !item.title) return;
    NSFont *font = isBold ? [NSFont boldSystemFontOfSize:fontSize] : [NSFont systemFontOfSize:fontSize weight:NSFontWeightMedium];
    item.attributedTitle = [[NSAttributedString alloc] initWithString:item.title attributes:@{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: [NSColor labelColor]
    }];
}

@implementation TaskbarPanel

- (instancetype)initWithScreen:(NSScreen *)screen screenIndex:(NSInteger)index {
    _screenIndex = index;

    NSRect frame = NSMakeRect(screen.frame.origin.x, screen.frame.origin.y, screen.frame.size.width, kTaskbarHeight);

    self = [super initWithContentRect:frame
                            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                              backing:NSBackingStoreBuffered
                                defer:NO];
    if (self) {
        // Keep the taskbar on every Space, above the Dock
        self.level = CGWindowLevelForKey(kCGMainMenuWindowLevelKey) + 2;
        self.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                                  NSWindowCollectionBehaviorStationary |
                                  NSWindowCollectionBehaviorIgnoresCycle;
        self.opaque = NO;
        self.backgroundColor = [NSColor clearColor];
        self.hasShadow = YES;
        self.hidesOnDeactivate = NO;

        _buttonViews = [NSMutableArray array];
        _currentButtonStyle = (TaskbarButtonStyle)[[NSUserDefaults standardUserDefaults] integerForKey:@"TasklineButtonStyle"];

        [self registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
        [self setupUI];

        // Listen for window updates from WindowManager
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onWindowsUpdated:)
                                                     name:WindowManagerDidUpdateWindowsNotification
                                                   object:nil];

        // Listen for button style changes (synced across displays)
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onButtonStyleChanged:)
                                                     name:TaskbarButtonStyleDidChangeNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)showTaskbar {
    [self orderFrontRegardless];
}

- (void)hideTaskbar {
    [self orderOut:nil];
}

- (void)setCurrentButtonStyle:(TaskbarButtonStyle)currentButtonStyle {
    if (_currentButtonStyle == currentButtonStyle) return;
    _currentButtonStyle = currentButtonStyle;
    [[NSUserDefaults standardUserDefaults] setInteger:currentButtonStyle forKey:@"TasklineButtonStyle"];
    [[NSNotificationCenter defaultCenter] postNotificationName:TaskbarButtonStyleDidChangeNotification object:self];

    // Remove all old buttons so they are rebuilt at the new size
    for (TaskbarButton *btn in _buttonViews) {
        [btn removeFromSuperview];
    }
    [_buttonViews removeAllObjects];
    [self rebuildButtons];
}

- (void)onButtonStyleChanged:(NSNotification *)note {
    if (note.object == self) return;
    _currentButtonStyle = (TaskbarButtonStyle)[[NSUserDefaults standardUserDefaults] integerForKey:@"TasklineButtonStyle"];

    // Remove all old buttons so they are rebuilt at the new size
    for (TaskbarButton *btn in _buttonViews) {
        [btn removeFromSuperview];
    }
    [_buttonViews removeAllObjects];
    [self rebuildButtons];
}

- (void)onWindowsUpdated:(NSNotification *)note {
    [self rebuildButtons];
}

- (void)updateLayoutWithScreen:(NSScreen *)screen {
    if (!screen) return;

    NSRect frame = NSMakeRect(screen.frame.origin.x, screen.frame.origin.y, screen.frame.size.width, kTaskbarHeight);
    [self setFrame:frame display:YES];

    _effectView.frame = self.contentView.bounds;
    _topBorder.frame = NSMakeRect(0, kTaskbarHeight - 1, frame.size.width, 1);

    // 0. Start button (46x48), full height
    _startButton.frame = NSMakeRect(2, 0, 46, kTaskbarHeight);

    // 1. Show Desktop button at the far right edge (12x48)
    _showDesktopButton.frame = NSMakeRect(frame.size.width - 12.0, 0, 12.0, kTaskbarHeight);

    // 2. Trash (46x48), left of Show Desktop, full height
    CGFloat rightX = frame.size.width - 12.0 - 2.0 - 46.0;
    _trashButton.frame = NSMakeRect(rightX, 0, 46, kTaskbarHeight);

    // 3. Hidden apps / System Tray (36x48), full height
    rightX -= (36.0 + 4.0);
    _trayButton.frame = NSMakeRect(rightX, 0, 36, kTaskbarHeight);

    // 4. Window button area (full height: y = 0, h = kTaskbarHeight, no top/bottom inset)
    CGFloat startX = 50.0;
    CGFloat scrollWidth = rightX - startX - 6.0;
    if (scrollWidth < 100) scrollWidth = 100;

    _scrollView.frame = NSMakeRect(startX, 0, scrollWidth, kTaskbarHeight);
    [self rebuildButtons];
}

- (CGFloat)effectiveButtonWidthForCount:(NSUInteger)count {
    CGFloat maxW = ButtonWidthForStyle(_currentButtonStyle);
    if (count == 0) return maxW;

    CGFloat availW = _scrollView.bounds.size.width;
    if (availW <= 0) return maxW;

    CGFloat totalSpacing = (count > 1) ? ((CGFloat)(count - 1) * kButtonSpacing) : 0.0;
    CGFloat totalNeeded = (CGFloat)count * maxW + totalSpacing;
    if (totalNeeded <= availW) {
        return maxW;
    }

    CGFloat shrunk = floor((availW - totalSpacing) / (CGFloat)count);
    CGFloat minW = (_currentButtonStyle == TaskbarButtonStyleIconOnly) ? 36.0 : 48.0;
    return MAX(minW, shrunk);
}

- (void)setupUI {
    NSView *content = self.contentView;

    // 1. Frosted glass background
    _effectView = [[TaskbarEffectView alloc] initWithFrame:content.bounds];
    _effectView.panel = self;
    _effectView.material = NSVisualEffectMaterialHUDWindow;
    _effectView.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    _effectView.state = NSVisualEffectStateActive;
    _effectView.wantsLayer = YES;
    [content addSubview:_effectView];

    // Subtle 1px highlight along the top
    _topBorder = [[NSView alloc] initWithFrame:NSMakeRect(0, kTaskbarHeight - 1, content.bounds.size.width, 1)];
    _topBorder.wantsLayer = YES;
    _topBorder.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.12].CGColor;
    [_effectView addSubview:_topBorder];

    // 2. Start button (46x48), full height
    _startButton = [[TaskbarStartButton alloc] initWithFrame:NSMakeRect(2, 0, 46, kTaskbarHeight)];
    _startButton.toolTip = L(@"Start — right-click for Taskbar Settings");
    _startButton.target = self;
    _startButton.action = @selector(onStartClicked:);

    // Right-click menu for the Start button
    NSMenu *startRightMenu = [self createTaskbarContextMenu];
    startRightMenu.delegate = self;
    _startButton.menu = startRightMenu;

    [_effectView addSubview:_startButton];

    // 3. Scroll view holding the window buttons, full height
    _scrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(50, 0, content.bounds.size.width - 150, kTaskbarHeight)];
    _scrollView.drawsBackground = NO;
    _scrollView.hasHorizontalScroller = NO;
    _scrollView.hasVerticalScroller = NO;
    _scrollView.autohidesScrollers = YES;
    _scrollView.horizontalScrollElasticity = NSScrollElasticityAllowed;
    _scrollView.wantsLayer = YES;

    _containerView = [[TaskbarContainerView alloc] initWithFrame:NSMakeRect(0, 0, 100, kTaskbarHeight)];
    _containerView.panel = self;
    _containerView.wantsLayer = YES;
    _scrollView.documentView = _containerView;
    [_effectView addSubview:_scrollView];

    // 3.5 Overflow (...) button for when there are too many windows
    _overflowButton = [[TaskbarOverflowButton alloc] initWithFrame:NSMakeRect(content.bounds.size.width - 136, 0, 36, kTaskbarHeight)];
    NSImageSymbolConfiguration *ovConfig = [NSImageSymbolConfiguration configurationWithPointSize:16 weight:NSFontWeightMedium];
    NSImage *ovIcon = [NSImage imageWithSystemSymbolName:@"ellipsis" accessibilityDescription:L(@"More Windows")];
    if (ovConfig && ovIcon) {
        ovIcon = [ovIcon imageWithSymbolConfiguration:ovConfig];
    }
    _overflowButton.image = ovIcon;
    _overflowButton.imagePosition = NSImageOnly;
    _overflowButton.contentTintColor = [NSColor colorWithWhite:0.88 alpha:1.0];
    _overflowButton.toolTip = L(@"More Windows");
    _overflowButton.target = self;
    _overflowButton.action = @selector(onOverflowClicked:);
    _overflowButton.hidden = YES;
    [_effectView addSubview:_overflowButton];

    // 4. Hidden apps (System Tray ^, 36x48), full height
    _trayButton = [[TaskbarTrayButton alloc] initWithFrame:NSMakeRect(content.bounds.size.width - 96, 0, 36, kTaskbarHeight)];
    NSImageSymbolConfiguration *trayConfig = [NSImageSymbolConfiguration configurationWithPointSize:18 weight:NSFontWeightMedium];
    NSImage *trayIcon = [NSImage imageWithSystemSymbolName:@"chevron.up" accessibilityDescription:L(@"System Tray")];
    if (trayConfig && trayIcon) {
        trayIcon = [trayIcon imageWithSymbolConfiguration:trayConfig];
    }
    _trayButton.image = trayIcon;
    _trayButton.imagePosition = NSImageOnly;
    _trayButton.contentTintColor = [NSColor colorWithWhite:0.85 alpha:1.0];
    _trayButton.toolTip = L(@"Hidden apps (System Tray)");
    _trayButton.target = self;
    _trayButton.action = @selector(onTrayClicked:);
    [_effectView addSubview:_trayButton];

    // 5. Trash button (46x48), full height
    _trashButton = [[TaskbarTrashButton alloc] initWithFrame:NSMakeRect(content.bounds.size.width - 58, 0, 46, kTaskbarHeight)];
    _trashButton.toolTip = L(@"Trash — drop files here to delete, click to open, right-click to empty");
    _trashButton.target = self;
    _trashButton.action = @selector(onTrashClicked:);

    // Right-click menu for the Trash (28x28 squircle badges)
    NSMenu *trashMenu = [[NSMenu alloc] initWithTitle:@"TrashMenu"];
    const CGFloat kTrashCanvas = 28.0;
    const CGFloat kTrashBadge = 24.0;
    const CGFloat kTrashFont = 13.5;

    NSMenuItem *openTrashItem = [[NSMenuItem alloc] initWithTitle:L(@"Open Trash") action:@selector(onTrashClicked:) keyEquivalent:@""];
    openTrashItem.target = self;
    openTrashItem.image = MakeSymbolBadgeMenuIcon(@"trash.fill", kTrashCanvas, kTrashBadge, 12.0, [NSColor colorWithCalibratedRed:0.20 green:0.55 blue:0.95 alpha:0.90], [NSColor whiteColor]);
    StyleMenuItem(openTrashItem, kTrashFont, NO);
    [trashMenu addItem:openTrashItem];

    NSMenuItem *emptyTrashItem = [[NSMenuItem alloc] initWithTitle:L(@"Empty Trash") action:@selector(emptyTrash:) keyEquivalent:@""];
    emptyTrashItem.target = self;
    emptyTrashItem.image = MakeSymbolBadgeMenuIcon(@"trash.slash.fill", kTrashCanvas, kTrashBadge, 12.0, [NSColor colorWithCalibratedRed:0.92 green:0.32 blue:0.32 alpha:0.90], [NSColor whiteColor]);
    StyleMenuItem(emptyTrashItem, kTrashFont, NO);
    [trashMenu addItem:emptyTrashItem];
    _trashButton.menu = trashMenu;

    [_effectView addSubview:_trashButton];

    // 6. Show Desktop button (12x48) at the far right, full height
    _showDesktopButton = [[TaskbarShowDesktopButton alloc] initWithFrame:NSMakeRect(content.bounds.size.width - 12, 0, 12, kTaskbarHeight)];
    _showDesktopButton.target = self;
    _showDesktopButton.action = @selector(onShowDesktopClicked:);
    [_effectView addSubview:_showDesktopButton];

    // 7. Accessibility permission warning button, full height
    _permissionHintButton = [[NSButton alloc] initWithFrame:NSMakeRect(50, 0, content.bounds.size.width - 150, kTaskbarHeight)];
    _permissionHintButton.bordered = NO;
    _permissionHintButton.wantsLayer = YES;
    _permissionHintButton.layer.cornerRadius = 7.0;
    _permissionHintButton.layer.backgroundColor = [NSColor colorWithCalibratedRed:0.9 green:0.5 blue:0.1 alpha:0.25].CGColor;
    _permissionHintButton.title = L(@"⚠️ Accessibility permission required: click here to open Settings and turn on Taskline");
    _permissionHintButton.contentTintColor = [NSColor colorWithCalibratedRed:1.0 green:0.8 blue:0.4 alpha:1.0];
    _permissionHintButton.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium];
    _permissionHintButton.target = self;
    _permissionHintButton.action = @selector(openAccessibilityPerm:);
    _permissionHintButton.hidden = YES;
    [_effectView addSubview:_permissionHintButton];

    NSArray<NSScreen *> *screens = [NSScreen screens];
    NSScreen *scr = (_screenIndex < screens.count) ? screens[_screenIndex] : screens.firstObject;
    [self updateLayoutWithScreen:scr];
}

- (void)onShowDesktopClicked:(id)sender {
    if (_previewPanel) {
        [_previewPanel hidePreview];
    }
    [[WindowManager sharedManager] toggleShowDesktop];
}

#pragma mark - Right Click Context Menu (Taskbar Background & Start Button)

- (void)rightMouseDown:(NSEvent *)event {
    [self showTaskbarContextMenuWithEvent:event fromView:self.contentView];
}

static void SendSystemAppleEvent(OSType eventID) {
    static const ProcessSerialNumber kPSNOfSystemProcess = { 0, kSystemProcess };
    AEAddressDesc targetDesc;
    OSErr err = AECreateDesc(typeProcessSerialNumber, &kPSNOfSystemProcess, sizeof(kPSNOfSystemProcess), &targetDesc);
    if (err == noErr) {
        AppleEvent event = {typeNull, NULL};
        err = AECreateAppleEvent(kCoreEventClass, eventID, &targetDesc, kAutoGenerateReturnID, kAnyTransactionID, &event);
        if (err == noErr) {
            AESendMessage(&event, NULL, kAENoReply, kAEDefaultTimeout);
            AEDisposeDesc(&event);
        }
        AEDisposeDesc(&targetDesc);
    }
}

- (void)menuWillOpen:(NSMenu *)menu {
    if ([menu.title isEqualToString:@"TaskbarContextMenu"]) {
        [self refreshTaskbarContextMenu:menu];
    }
}

- (void)refreshTaskbarContextMenu:(NSMenu *)contextMenu {
    [contextMenu removeAllItems];

    const CGFloat kCanvas = 28.0;
    const CGFloat kBadge = 24.0;
    const CGFloat kIcon = 24.0;
    const CGFloat kFont = 13.5;

    NSMenuItem *header = [[NSMenuItem alloc] initWithTitle:L(@"Taskbar Settings") action:nil keyEquivalent:@""];
    header.enabled = NO;
    header.attributedTitle = [[NSAttributedString alloc] initWithString:L(@"TASKBAR SETTINGS") attributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:11.5 weight:NSFontWeightBold],
        NSForegroundColorAttributeName: [NSColor secondaryLabelColor]
    }];
    [contextMenu addItem:header];
    [contextMenu addItem:[NSMenuItem separatorItem]];

    // 1. BUTTON STYLE (submenu)
    NSMenuItem *styleMenuParent = [[NSMenuItem alloc] initWithTitle:L(@"Button Style") action:nil keyEquivalent:@""];
    styleMenuParent.image = MakeSymbolBadgeMenuIcon(@"rectangle.split.3x1", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.30 green:0.65 blue:0.60 alpha:0.90], [NSColor whiteColor]);
    StyleMenuItem(styleMenuParent, kFont, NO);

    NSMenu *styleSubmenu = [[NSMenu alloc] init];
    NSMenuItem *iconOnlyItem = [[NSMenuItem alloc] initWithTitle:L(@"Large Icons Only") action:@selector(selectStyleAction:) keyEquivalent:@""];
    iconOnlyItem.target = self;
    iconOnlyItem.tag = TaskbarButtonStyleIconOnly;
    iconOnlyItem.state = (_currentButtonStyle == TaskbarButtonStyleIconOnly) ? NSControlStateValueOn : NSControlStateValueOff;
    StyleMenuItem(iconOnlyItem, kFont, NO);
    [styleSubmenu addItem:iconOnlyItem];

    NSMenuItem *shortTitleItem = [[NSMenuItem alloc] initWithTitle:L(@"Icons with Short Titles") action:@selector(selectStyleAction:) keyEquivalent:@""];
    shortTitleItem.target = self;
    shortTitleItem.tag = TaskbarButtonStyleShortTitle;
    shortTitleItem.state = (_currentButtonStyle == TaskbarButtonStyleShortTitle) ? NSControlStateValueOn : NSControlStateValueOff;
    StyleMenuItem(shortTitleItem, kFont, NO);
    [styleSubmenu addItem:shortTitleItem];
    styleMenuParent.submenu = styleSubmenu;
    [contextMenu addItem:styleMenuParent];

    // 2. AUTOMATICALLY HIDE THE DOCK
    BOOL autohide = [WindowManager isDockAutohideEnabled];
    NSMenuItem *dockToggle = [[NSMenuItem alloc] initWithTitle:L(@"Automatically Hide the Dock") action:@selector(toggleDockAutohide:) keyEquivalent:@""];
    dockToggle.target = self;
    dockToggle.state = autohide ? NSControlStateValueOn : NSControlStateValueOff;
    dockToggle.image = MakeSymbolBadgeMenuIcon(@"dock.rectangle", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.25 green:0.55 blue:0.90 alpha:0.90], [NSColor whiteColor]);
    StyleMenuItem(dockToggle, kFont, NO);
    [contextMenu addItem:dockToggle];

    // 3. KEEP THE DOCK FROM APPEARING ON HOVER
    BOOL hoverDisabled = [WindowManager isDockHoverDisabled];
    NSMenuItem *hoverToggle = [[NSMenuItem alloc] initWithTitle:L(@"Keep the Dock from Appearing on Hover") action:@selector(toggleDockHoverDisabled:) keyEquivalent:@""];
    hoverToggle.target = self;
    hoverToggle.state = hoverDisabled ? NSControlStateValueOn : NSControlStateValueOff;
    hoverToggle.image = MakeSymbolBadgeMenuIcon(@"hand.raised.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.95 green:0.60 blue:0.20 alpha:0.90], [NSColor whiteColor]);
    StyleMenuItem(hoverToggle, kFont, NO);
    [contextMenu addItem:hoverToggle];

    // 4. LAUNCH AT LOGIN
    BOOL isStartup = [WindowManager isLaunchAtStartupEnabled];
    NSMenuItem *startupItem = [[NSMenuItem alloc] initWithTitle:L(@"Launch at Login") action:@selector(toggleLaunchAtStartup:) keyEquivalent:@""];
    startupItem.target = self;
    startupItem.state = isStartup ? NSControlStateValueOn : NSControlStateValueOff;
    startupItem.image = MakeSymbolBadgeMenuIcon(@"bolt.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.25 green:0.75 blue:0.45 alpha:0.90], [NSColor whiteColor]);
    StyleMenuItem(startupItem, kFont, NO);
    [contextMenu addItem:startupItem];

    [contextMenu addItem:[NSMenuItem separatorItem]];

    // 5. SYSTEM SETTINGS & APPLICATIONS FOLDER
    NSMenuItem *settingsItem = [[NSMenuItem alloc] initWithTitle:L(@"System Settings") action:@selector(openSystemSettings:) keyEquivalent:@""];
    settingsItem.target = self;
    settingsItem.image = MakeAppMenuIcon(@"/System/Applications/System Settings.app", kCanvas, kIcon);
    StyleMenuItem(settingsItem, kFont, NO);
    [contextMenu addItem:settingsItem];

    NSMenuItem *appsItem = [[NSMenuItem alloc] initWithTitle:L(@"Applications Folder") action:@selector(openApplicationsFolder:) keyEquivalent:@""];
    appsItem.target = self;
    appsItem.image = MakeAppMenuIcon(@"/Applications", kCanvas, kIcon);
    StyleMenuItem(appsItem, kFont, NO);
    [contextMenu addItem:appsItem];

    // 6. PINNED APPS (submenu when any are pinned)
    NSArray<NSString *> *pinned = [[WindowManager sharedManager] pinnedBundleIds];
    if (pinned.count > 0) {
        NSMenuItem *pinParent = [[NSMenuItem alloc] initWithTitle:L(@"Pinned Apps") action:nil keyEquivalent:@""];
        pinParent.image = MakeSymbolBadgeMenuIcon(@"pin.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.35 green:0.45 blue:0.95 alpha:0.90], [NSColor whiteColor]);
        StyleMenuItem(pinParent, kFont, NO);

        NSMenu *pinSubmenu = [[NSMenu alloc] init];
        for (NSString *bid in pinned) {
            NSURL *u = [[NSWorkspace sharedWorkspace] URLForApplicationWithBundleIdentifier:bid];
            NSString *name = u.path ? [[NSFileManager defaultManager] displayNameAtPath:u.path] : bid;
            NSMenuItem *pItem = [[NSMenuItem alloc] initWithTitle:[NSString stringWithFormat:L(@"Unpin: %@"), name] action:@selector(togglePinAppAction:) keyEquivalent:@""];
            pItem.representedObject = bid;
            pItem.target = self;
            pItem.image = MakeAppMenuIcon(u.path, kCanvas, kIcon);
            StyleMenuItem(pItem, kFont, NO);
            [pinSubmenu addItem:pItem];
        }
        pinParent.submenu = pinSubmenu;
        [contextMenu addItem:pinParent];
    }

    [contextMenu addItem:[NSMenuItem separatorItem]];

    // 7. POWER (submenu)
    NSMenuItem *powerParent = [[NSMenuItem alloc] initWithTitle:L(@"Power") action:nil keyEquivalent:@""];
    powerParent.image = MakeSymbolBadgeMenuIcon(@"powersleep", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.95 green:0.60 blue:0.20 alpha:0.90], [NSColor whiteColor]);
    StyleMenuItem(powerParent, kFont, NO);

    NSMenu *powerSub = [[NSMenu alloc] init];
    NSMenuItem *subLock = [[NSMenuItem alloc] initWithTitle:L(@"Lock Screen") action:@selector(actionLockScreen:) keyEquivalent:@""];
    subLock.target = self;
    subLock.image = MakeSymbolBadgeMenuIcon(@"lock.fill", kCanvas, 22.0, 11.0, [NSColor colorWithCalibratedRed:0.50 green:0.50 blue:0.55 alpha:0.85], [NSColor whiteColor]);
    StyleMenuItem(subLock, kFont, NO);
    [powerSub addItem:subLock];

    NSMenuItem *subSleep = [[NSMenuItem alloc] initWithTitle:L(@"Sleep") action:@selector(actionSleep:) keyEquivalent:@""];
    subSleep.target = self;
    subSleep.image = MakeSymbolBadgeMenuIcon(@"moon.fill", kCanvas, 22.0, 11.0, [NSColor colorWithCalibratedRed:0.40 green:0.35 blue:0.75 alpha:0.85], [NSColor whiteColor]);
    StyleMenuItem(subSleep, kFont, NO);
    [powerSub addItem:subSleep];

    NSMenuItem *subRestart = [[NSMenuItem alloc] initWithTitle:L(@"Restart") action:@selector(actionRestart:) keyEquivalent:@""];
    subRestart.target = self;
    subRestart.image = MakeSymbolBadgeMenuIcon(@"arrow.clockwise", kCanvas, 22.0, 11.0, [NSColor colorWithCalibratedRed:0.20 green:0.65 blue:0.85 alpha:0.85], [NSColor whiteColor]);
    StyleMenuItem(subRestart, kFont, NO);
    [powerSub addItem:subRestart];

    NSMenuItem *subShutdownDialog = [[NSMenuItem alloc] initWithTitle:L(@"Shut Down (60-second countdown)") action:@selector(actionShutDownWithDialog:) keyEquivalent:@""];
    subShutdownDialog.target = self;
    subShutdownDialog.image = MakeSymbolBadgeMenuIcon(@"timer", kCanvas, 22.0, 11.0, [NSColor colorWithCalibratedRed:0.92 green:0.25 blue:0.25 alpha:0.85], [NSColor whiteColor]);
    StyleMenuItem(subShutdownDialog, kFont, NO);
    [powerSub addItem:subShutdownDialog];

    powerParent.submenu = powerSub;
    [contextMenu addItem:powerParent];

    // 8. SHUT DOWN (one click: shuts down immediately, no 60s countdown)
    NSMenuItem *shutdownItem = [[NSMenuItem alloc] initWithTitle:L(@"Shut Down") action:@selector(actionShutDown:) keyEquivalent:@""];
    shutdownItem.target = self;
    shutdownItem.image = MakeSymbolBadgeMenuIcon(@"power", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.92 green:0.25 blue:0.25 alpha:0.95], [NSColor whiteColor]);
    StyleMenuItem(shutdownItem, kFont, NO);
    [contextMenu addItem:shutdownItem];

    [contextMenu addItem:[NSMenuItem separatorItem]];

    // 9. QUIT TASKLINE
    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:L(@"Quit Taskline") action:@selector(quitApp:) keyEquivalent:@"q"];
    quitItem.target = self;
    quitItem.image = MakeSymbolBadgeMenuIcon(@"xmark", kCanvas, 22.0, 11.0, [NSColor colorWithCalibratedRed:0.75 green:0.25 blue:0.25 alpha:0.85], [NSColor whiteColor]);
    StyleMenuItem(quitItem, kFont, NO);
    [contextMenu addItem:quitItem];
}

- (void)togglePinAppAction:(NSMenuItem *)sender {
    NSString *bundleId = sender.representedObject;
    if (bundleId) {
        [[WindowManager sharedManager] unpinAppWithBundleId:bundleId];
    }
}

- (NSMenu *)createTaskbarContextMenu {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"TaskbarContextMenu"];
    menu.delegate = self;
    [self refreshTaskbarContextMenu:menu];
    return menu;
}

- (void)showTaskbarContextMenuWithEvent:(NSEvent *)event fromView:(NSView *)view {
    NSMenu *menu = [self createTaskbarContextMenu];
    [NSMenu popUpContextMenu:menu withEvent:event forView:view];
}

- (void)toggleLaunchAtStartup:(NSMenuItem *)sender {
    BOOL current = [WindowManager isLaunchAtStartupEnabled];
    [WindowManager setLaunchAtStartupEnabled:!current];
    sender.state = !current ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)toggleDockHoverDisabled:(NSMenuItem *)sender {
    BOOL current = [WindowManager isDockHoverDisabled];
    [WindowManager setDockHoverDisabled:!current];
    sender.state = !current ? NSControlStateValueOn : NSControlStateValueOff;
}

#pragma mark - Window Management

- (void)rebuildButtons {
    if (_isDraggingButton) return;

    NSArray<WindowModel *> *allWindows = [WindowManager sharedManager].currentWindows;

    // Each display's taskbar only shows the windows on that display (pinned apps show on every display)
    NSMutableArray<WindowModel *> *myWindows = [NSMutableArray array];
    for (WindowModel *w in allWindows) {
        if (w.screenIndex == self.screenIndex || w.isPinnedPlaceholder || w.screenIndex == -1) {
            [myWindows addObject:w];
        }
    }

    NSLog(@"[TaskbarPanel Screen %ld] Rebuild buttons: %lu windows visible on this display.", (long)self.screenIndex, (unsigned long)myWindows.count);

    // If no windows were found at all AND Accessibility permission is missing
    if (allWindows.count == 0 && ![WindowManager isAccessibilityTrusted]) {
        _permissionHintButton.hidden = NO;
        _permissionHintButton.frame = NSMakeRect(50, 0, _scrollView.frame.size.width, kTaskbarHeight);
        _scrollView.hidden = YES;
        _overflowButton.hidden = YES;
        return;
    } else {
        _permissionHintButton.hidden = YES;
        _scrollView.hidden = NO;
    }

    // Layout: shrink buttons evenly down to minW; if they still overflow, show the overflow (...) button
    CGFloat startX = 50.0;
    CGFloat fullAvailW = _trayButton.frame.origin.x - 6.0 - startX;
    if (fullAvailW < 100.0) fullAvailW = 100.0;

    CGFloat minW = (_currentButtonStyle == TaskbarButtonStyleIconOnly) ? 44.0 : 104.0;
    NSUInteger totalCount = myWindows.count;
    CGFloat minNeededW = (totalCount > 0) ? ((CGFloat)totalCount * minW + (CGFloat)(totalCount - 1) * kButtonSpacing) : 0.0;

    NSArray<WindowModel *> *visibleWindows = myWindows;
    if (totalCount > 0 && minNeededW > fullAvailW) {
        CGFloat overflowW = 36.0;
        CGFloat overflowX = _trayButton.frame.origin.x - 4.0 - overflowW;
        CGFloat visibleAreaW = MAX(60.0, overflowX - 4.0 - startX);

        _overflowButton.frame = NSMakeRect(overflowX, 0, overflowW, kTaskbarHeight);
        _overflowButton.hidden = NO;
        _scrollView.frame = NSMakeRect(startX, 0, visibleAreaW, kTaskbarHeight);

        NSUInteger maxVisible = (NSUInteger)floor((visibleAreaW + kButtonSpacing) / (minW + kButtonSpacing));
        if (maxVisible < 1) maxVisible = 1;
        if (maxVisible > totalCount) maxVisible = totalCount;

        visibleWindows = [myWindows subarrayWithRange:NSMakeRange(0, maxVisible)];
        _overflowWindows = [myWindows subarrayWithRange:NSMakeRange(maxVisible, totalCount - maxVisible)];

        BOOL hasFocused = NO;
        for (WindowModel *ow in _overflowWindows) {
            if (ow.isFocused) {
                hasFocused = YES;
                break;
            }
        }
        _overflowButton.hasFocusedWindow = hasFocused;
        _overflowButton.toolTip = [NSString stringWithFormat:L(@"%lu more windows"), (unsigned long)_overflowWindows.count];

        if (_overflowFlyoutPanel && _overflowFlyoutPanel.isVisible) {
            [_overflowFlyoutPanel refreshWithWindows:_overflowWindows];
        }
    } else {
        _overflowButton.hidden = YES;
        _overflowButton.hasFocusedWindow = NO;
        _overflowWindows = @[];
        _scrollView.frame = NSMakeRect(startX, 0, fullAvailW, kTaskbarHeight);
        if (_overflowFlyoutPanel && _overflowFlyoutPanel.isVisible) {
            [_overflowFlyoutPanel closeFlyout];
        }
    }

    // Check whether the visible window list kept the same count and IDs (avoids rebuilding views and jumping)
    BOOL sameIds = (_buttonViews.count == visibleWindows.count);
    if (sameIds) {
        for (NSUInteger i = 0; i < visibleWindows.count; i++) {
            if (_buttonViews[i].windowModel.windowId != visibleWindows[i].windowId) {
                sameIds = NO;
                break;
            }
        }
    }

    // Remove any leftover "ghost" buttons in the container (no longer in _buttonViews)
    for (NSView *sub in [_containerView.subviews copy]) {
        if ([sub isKindOfClass:[TaskbarButton class]] && ![_buttonViews containsObject:(TaskbarButton *)sub]) {
            [sub removeFromSuperview];
        }
    }

    if (sameIds) {
        // Update state and recompute x for every button (shrinking evenly when crowded)
        CGFloat curX = 0;
        CGFloat buttonW = [self effectiveButtonWidthForCount:visibleWindows.count];
        // duration = 0 cancels any running snap/drag animation so it can't overwrite the new frame
        [NSAnimationContext beginGrouping];
        [NSAnimationContext currentContext].duration = 0;
        for (NSUInteger i = 0; i < visibleWindows.count; i++) {
            _buttonViews[i].animator.frame = NSMakeRect(curX, 0, buttonW, kTaskbarHeight);
            _buttonViews[i].layer.zPosition = 0;
            [_buttonViews[i] updateWithWindowModel:visibleWindows[i] style:_currentButtonStyle];
            curX += buttonW + kButtonSpacing;
        }
        [NSAnimationContext endGrouping];
        [_trashButton updateTrashIcon];
        _containerView.frame = NSMakeRect(0, 0, curX, kTaskbarHeight);
        return;
    }

    for (TaskbarButton *btn in _buttonViews) {
        [btn removeFromSuperview];
    }
    [_buttonViews removeAllObjects];

    CGFloat currentX = 0;
    CGFloat buttonW = [self effectiveButtonWidthForCount:visibleWindows.count];

    for (WindowModel *win in visibleWindows) {
        TaskbarButton *btn = [[TaskbarButton alloc] initWithWindowModel:win style:_currentButtonStyle];
        btn.frame = NSMakeRect(currentX, 0, buttonW, kTaskbarHeight);
        btn.delegate = self;
        [_containerView addSubview:btn];
        [_buttonViews addObject:btn];

        currentX += buttonW + kButtonSpacing;
    }

    _containerView.frame = NSMakeRect(0, 0, currentX, kTaskbarHeight);

    // Update the tray button (transparent, arrow only)
    _trayButton.layer.backgroundColor = [NSColor clearColor].CGColor;

    // Update the Trash icon state
    [_trashButton updateTrashIcon];
}

#pragma mark - TaskbarButtonDelegate (Click & Drag Reorder)

- (void)taskbarButtonClicked:(TaskbarButton *)button {
    if (_previewPanel) {
        [_previewPanel hidePreview];
    }
    if (button.windowModel.isPinnedPlaceholder) {
        NSString *bundleId = button.windowModel.appBundleId;
        if (bundleId) {
            NSURL *appURL = [[NSWorkspace sharedWorkspace] URLForApplicationWithBundleIdentifier:bundleId];
            if (appURL) {
                NSWorkspaceOpenConfiguration *cfg = [NSWorkspaceOpenConfiguration configuration];
                [[NSWorkspace sharedWorkspace] openApplicationAtURL:appURL configuration:cfg completionHandler:nil];
            }
        }
        return;
    }
    // A click focuses exactly that window (no hide/show toggle)
    [[WindowManager sharedManager] focusWindow:button.windowModel];
}

- (void)taskbarButtonCloseClicked:(TaskbarButton *)button {
    if (_previewPanel) {
        [_previewPanel hidePreview];
    }
    [[WindowManager sharedManager] closeWindow:button.windowModel];
}

- (void)taskbarButtonDidBeginDrag:(TaskbarButton *)button withLocation:(NSPoint)location {
    if (_previewPanel) {
        [_previewPanel hidePreview];
    }
    // rebuildButtons may have replaced this button while the mouse was down (a "ghost" button).
    // Never add it back to the container, or it would cover other buttons forever.
    if (button.superview != _containerView || ![_buttonViews containsObject:button]) {
        [button removeFromSuperview];
        return;
    }
    _isDraggingButton = YES;
    _draggedButton = button;
    _draggedButtonInitialX = button.frame.origin.x;

    NSPoint ptInContainer = [_containerView convertPoint:location fromView:nil];
    _draggedStartMouseXInContainer = ptInContainer.x;

    // Bring the dragged button to the front so other buttons don't cover it
    [_containerView addSubview:button positioned:NSWindowAbove relativeTo:nil];
    button.layer.zPosition = 100;
    button.alphaValue = 0.85;
}

- (void)taskbarButtonDidDrag:(TaskbarButton *)button withDeltaX:(CGFloat)deltaX location:(NSPoint)location {
    if (!_isDraggingButton || button != _draggedButton) return;

    NSPoint ptInContainer = [_containerView convertPoint:location fromView:nil];
    CGFloat delta = ptInContainer.x - _draggedStartMouseXInContainer;
    CGFloat newX = _draggedButtonInitialX + delta;

    CGFloat buttonW = [self effectiveButtonWidthForCount:_buttonViews.count];
    CGFloat step = buttonW + kButtonSpacing;
    CGFloat maxX = _containerView.bounds.size.width - buttonW;
    if (maxX < 0) maxX = 0;
    if (newX < 0) newX = 0;
    if (newX > maxX) newX = maxX;

    button.frame = NSMakeRect(newX, 0, buttonW, kTaskbarHeight);

    // Compute the target slot from the dragged button's center
    CGFloat center = newX + buttonW / 2.0;
    NSInteger targetIdx = (NSInteger)(center / step);
    if (targetIdx < 0) targetIdx = 0;
    if (targetIdx >= _buttonViews.count) targetIdx = _buttonViews.count - 1;

    NSInteger currentIdx = [_buttonViews indexOfObject:button];
    if (currentIdx != NSNotFound && currentIdx != targetIdx) {
        [_buttonViews removeObjectAtIndex:currentIdx];
        [_buttonViews insertObject:button atIndex:targetIdx];

        // Animate the other buttons sliding into place
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
            ctx.duration = 0.15;
            ctx.allowsImplicitAnimation = YES;
            CGFloat curX = 0;
            for (TaskbarButton *b in self->_buttonViews) {
                if (b != button) {
                    b.animator.frame = NSMakeRect(curX, 0, buttonW, kTaskbarHeight);
                }
                curX += step;
            }
        }];
    }
}

- (void)taskbarButtonDidEndDrag:(TaskbarButton *)button {
    if (!_isDraggingButton || button != _draggedButton) return;
    _isDraggingButton = NO;
    _draggedButton = nil;
    button.layer.zPosition = 0;
    button.alphaValue = button.windowModel.isMinimized ? 0.6 : 1.0;

    CGFloat buttonW = [self effectiveButtonWidthForCount:_buttonViews.count];
    CGFloat step = buttonW + kButtonSpacing;

    // Snap the button into its slot
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
        ctx.duration = 0.15;
        ctx.allowsImplicitAnimation = YES;
        CGFloat curX = 0;
        for (TaskbarButton *b in self->_buttonViews) {
            b.animator.frame = NSMakeRect(curX, 0, buttonW, kTaskbarHeight);
            curX += step;
        }
    }];

    // Sync the new order to WindowManager so it persists
    NSMutableArray<NSNumber *> *orderedIds = [NSMutableArray array];
    for (TaskbarButton *b in _buttonViews) {
        [orderedIds addObject:@(b.windowModel.windowId)];
    }
    [[WindowManager sharedManager] reorderWindowsWithIds:orderedIds onScreen:self.screenIndex];
}

#pragma mark - Live Thumbnail Preview (Peek) Delegate

- (void)taskbarButton:(TaskbarButton *)button requestPreviewForWindow:(WindowModel *)window {
    if (_previewDismissTimer) {
        [_previewDismissTimer invalidate];
        _previewDismissTimer = nil;
    }
    if (!window || window.isPinnedPlaceholder) {
        if (_previewPanel) [_previewPanel hidePreview];
        return;
    }

    NSRect btnScreenRect = [self convertRectToScreen:button.frame];
    if (!_previewPanel) {
        _previewPanel = [[TaskbarPreviewPanel alloc] init];
        _previewPanel.previewDelegate = self;
    }
    NSArray<NSScreen *> *screens = [NSScreen screens];
    NSScreen *scr = (_screenIndex < screens.count) ? screens[_screenIndex] : screens.firstObject;
    [_previewPanel showForWindow:window aboveButtonScreenRect:btnScreenRect onScreen:scr];
}

- (void)taskbarButtonDidEndHover:(TaskbarButton *)button {
    if (_previewDismissTimer) {
        [_previewDismissTimer invalidate];
    }
    __weak typeof(self) weakSelf = self;
    _previewDismissTimer = [NSTimer scheduledTimerWithTimeInterval:0.20 repeats:NO block:^(NSTimer * _Nonnull timer) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf && strongSelf->_previewPanel) {
            [strongSelf->_previewPanel hidePreview];
        }
    }];
}

- (BOOL)taskbarButtonShouldShowPreviewImmediately:(TaskbarButton *)button {
    return (_previewPanel && _previewPanel.isVisible);
}

- (void)previewPanelMouseDidEnter {
    if (_previewDismissTimer) {
        [_previewDismissTimer invalidate];
        _previewDismissTimer = nil;
    }
}

- (void)previewPanelMouseDidExit {
    if (_previewDismissTimer) {
        [_previewDismissTimer invalidate];
    }
    __weak typeof(self) weakSelf = self;
    _previewDismissTimer = [NSTimer scheduledTimerWithTimeInterval:0.15 repeats:NO block:^(NSTimer * _Nonnull timer) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf && strongSelf->_previewPanel) {
            [strongSelf->_previewPanel hidePreview];
        }
    }];
}

- (void)previewPanelDidRequestCloseWindow:(WindowModel *)window {
    [[WindowManager sharedManager] closeWindow:window];
}

- (void)previewPanelDidRequestFocusWindow:(WindowModel *)window {
    [[WindowManager sharedManager] focusWindow:window];
}

#pragma mark - Actions

// TRASH
- (void)onTrashClicked:(id)sender {
    NSString *trashPath = [@"~/.Trash" stringByExpandingTildeInPath];
    [self openFolderAtPath:trashPath];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self->_trashButton updateTrashIcon];
    });
}

- (void)emptyTrash:(id)sender {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        const char *finderBundleID = "com.apple.finder";
        AEAddressDesc targetDesc;
        OSErr descErr = AECreateDesc(typeApplicationBundleID, finderBundleID, strlen(finderBundleID), &targetDesc);
        OSStatus permStatus = noErr;
        if (descErr == noErr) {
            permStatus = AEDeterminePermissionToAutomateTarget(&targetDesc, typeWildCard, typeWildCard, true);
            AEDisposeDesc(&targetDesc);
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            if (permStatus == noErr) {
                NSDictionary *errorInfo = nil;
                NSAppleScript *script = [[NSAppleScript alloc] initWithSource:@"tell application \"Finder\" to empty trash"];
                [script executeAndReturnError:&errorInfo];
                if (!errorInfo) {
                    [self->_trashButton updateTrashIcon];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        [self->_trashButton updateTrashIcon];
                    });
                    return;
                }
                NSLog(@"[TaskbarPanel] Finder empty trash failed: %@", errorInfo);
            } else {
                NSLog(@"[TaskbarPanel] Finder automation permission denied/unavailable (status=%d)", (int)permStatus);
            }

            // Fallback: delete directly with NSFileManager if the app has Full Disk Access
            NSString *trashPath = [@"~/.Trash" stringByExpandingTildeInPath];
            NSFileManager *fm = [NSFileManager defaultManager];
            NSError *listErr = nil;
            NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:trashPath error:&listErr];
            if (items) {
                for (NSString *item in items) {
                    if ([item isEqualToString:@".DS_Store"]) continue;
                    NSString *fullPath = [trashPath stringByAppendingPathComponent:item];
                    NSError *rmErr = nil;
                    if (![fm removeItemAtPath:fullPath error:&rmErr]) {
                        NSLog(@"[TaskbarPanel] Failed to remove %@: %@", fullPath, rmErr.localizedDescription);
                    }
                }
                [self->_trashButton updateTrashIcon];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [self->_trashButton updateTrashIcon];
                });
                return;
            }

            NSLog(@"[TaskbarPanel] Fallback list ~/.Trash failed: %@", listErr.localizedDescription);

            // If macOS blocks both Automation and reading ~/.Trash -> tell the user how to grant access
            [NSApp activateIgnoringOtherApps:YES];
            NSAlert *alert = [[NSAlert alloc] init];
            alert.alertStyle = NSAlertStyleInformational;
            alert.messageText = L(@"Permission Needed to Empty the Trash");
            alert.informativeText = L(@"macOS is blocking Taskline from controlling Finder.\n\nOpen System Settings → Privacy & Security → Automation, then turn on Finder for Taskline.");
            [alert addButtonWithTitle:L(@"Open Privacy Settings")];
            [alert addButtonWithTitle:L(@"Close")];
            if ([alert runModal] == NSAlertFirstButtonReturn) {
                NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"];
                [[NSWorkspace sharedWorkspace] openURL:url];
            }
        });
    });
}

// OVERFLOW WINDOWS FLYOUT (...)
- (void)onOverflowClicked:(id)sender {
    if (_overflowFlyoutPanel && _overflowFlyoutPanel.isVisible) {
        [_overflowFlyoutPanel closeFlyout];
        return;
    }
    if (!_overflowFlyoutPanel) {
        _overflowFlyoutPanel = [[TaskbarOverflowFlyoutPanel alloc] init];
    }
    NSArray<NSScreen *> *screens = [NSScreen screens];
    NSScreen *scr = (_screenIndex < screens.count) ? screens[_screenIndex] : screens.firstObject;
    [_overflowFlyoutPanel showAboveButton:_overflowButton inScreen:scr windows:_overflowWindows];
}

// HIDDEN APPS (SYSTEM TRAY FLYOUT, FROSTED GLASS)
- (void)onTrayClicked:(id)sender {
    if (_trayFlyoutPanel && _trayFlyoutPanel.isVisible) {
        [_trayFlyoutPanel closeFlyout];
        return;
    }
    if (!_trayFlyoutPanel) {
        _trayFlyoutPanel = [[TaskbarTrayFlyoutPanel alloc] initWithTaskbarPanel:self];
    }
    NSArray<NSScreen *> *screens = [NSScreen screens];
    NSScreen *scr = (_screenIndex < screens.count) ? screens[_screenIndex] : screens.firstObject;
    [_trayFlyoutPanel showAboveButton:_trayButton inScreen:scr];
}

// START MENU (28px icon canvas for every item so everything lines up)
- (void)onStartClicked:(id)sender {
    NSMenu *startMenu = [[NSMenu alloc] initWithTitle:@"StartMenu"];
    const CGFloat kCanvas = 28.0;
    const CGFloat kBadge = 24.0;
    const CGFloat kIcon = 24.0;
    const CGFloat kFont = 13.5;

    // 1. MAIN SHORTCUTS (24px icon centered in a 28px canvas)
    NSMenuItem *finderItem = [[NSMenuItem alloc] initWithTitle:@"Finder" action:@selector(openAppFinder:) keyEquivalent:@""];
    finderItem.target = self;
    finderItem.image = MakeAppMenuIcon(@"/System/Library/CoreServices/Finder.app", kCanvas, kIcon);
    [startMenu addItem:finderItem];

    NSMenuItem *appsFolderItem = [[NSMenuItem alloc] initWithTitle:L(@"Applications") action:@selector(openApplicationsFolder:) keyEquivalent:@""];
    appsFolderItem.target = self;
    appsFolderItem.image = MakeAppMenuIcon(@"/Applications", kCanvas, kIcon);
    [startMenu addItem:appsFolderItem];

    NSMenuItem *downloadsItem = [[NSMenuItem alloc] initWithTitle:L(@"Downloads") action:@selector(openDownloadsFolder:) keyEquivalent:@""];
    downloadsItem.target = self;
    downloadsItem.image = MakeAppMenuIcon(@"~/Downloads", kCanvas, kIcon);
    [startMenu addItem:downloadsItem];

    NSMenuItem *settingsItem = [[NSMenuItem alloc] initWithTitle:L(@"System Settings") action:@selector(openSystemSettings:) keyEquivalent:@""];
    settingsItem.target = self;
    settingsItem.image = MakeAppMenuIcon(@"/System/Applications/System Settings.app", kCanvas, kIcon);
    [startMenu addItem:settingsItem];

    NSMenuItem *trashItem = [[NSMenuItem alloc] initWithTitle:L(@"Trash") action:@selector(onTrashClicked:) keyEquivalent:@""];
    trashItem.target = self;
    trashItem.image = MakeTrashMenuIcon(kCanvas, kIcon);
    [startMenu addItem:trashItem];

    // 2. OTHER APPS (submenu)
    NSMenuItem *moreAppsItem = [[NSMenuItem alloc] initWithTitle:L(@"Other Apps") action:nil keyEquivalent:@""];
    moreAppsItem.image = MakeSymbolBadgeMenuIcon(@"square.grid.2x2.fill", kCanvas, kBadge, 13.0, [NSColor colorWithCalibratedRed:0.35 green:0.45 blue:0.95 alpha:0.90], [NSColor whiteColor]);
    NSMenu *moreAppsSub = [[NSMenu alloc] init];

    NSMenuItem *chromeItem = [[NSMenuItem alloc] initWithTitle:@"Google Chrome" action:@selector(openAppChrome:) keyEquivalent:@""];
    chromeItem.target = self;
    chromeItem.image = MakeAppMenuIcon(@"/Applications/Google Chrome.app", kCanvas, kIcon);
    StyleMenuItem(chromeItem, kFont, NO);
    [moreAppsSub addItem:chromeItem];

    NSMenuItem *safariItem = [[NSMenuItem alloc] initWithTitle:@"Safari" action:@selector(openAppSafari:) keyEquivalent:@""];
    safariItem.target = self;
    safariItem.image = MakeAppMenuIcon(@"/Applications/Safari.app", kCanvas, kIcon);
    StyleMenuItem(safariItem, kFont, NO);
    [moreAppsSub addItem:safariItem];

    NSMenuItem *termItem = [[NSMenuItem alloc] initWithTitle:@"Terminal" action:@selector(openAppTerminal:) keyEquivalent:@""];
    termItem.target = self;
    termItem.image = MakeAppMenuIcon(@"/System/Applications/Utilities/Terminal.app", kCanvas, kIcon);
    StyleMenuItem(termItem, kFont, NO);
    [moreAppsSub addItem:termItem];

    NSMenuItem *notesItem = [[NSMenuItem alloc] initWithTitle:L(@"Notes") action:@selector(openAppNotes:) keyEquivalent:@""];
    notesItem.target = self;
    notesItem.image = MakeAppMenuIcon(@"/System/Applications/Notes.app", kCanvas, kIcon);
    StyleMenuItem(notesItem, kFont, NO);
    [moreAppsSub addItem:notesItem];

    NSMenuItem *activityItem = [[NSMenuItem alloc] initWithTitle:L(@"Activity Monitor") action:@selector(openActivityMonitor:) keyEquivalent:@""];
    activityItem.target = self;
    activityItem.image = MakeAppMenuIcon(@"/System/Applications/Utilities/Activity Monitor.app", kCanvas, kIcon);
    StyleMenuItem(activityItem, kFont, NO);
    [moreAppsSub addItem:activityItem];

    moreAppsItem.submenu = moreAppsSub;
    [startMenu addItem:moreAppsItem];

    [startMenu addItem:[NSMenuItem separatorItem]];

    // 3. TASKBAR SETTINGS (submenu)
    NSMenuItem *taskbarSettingsItem = [[NSMenuItem alloc] initWithTitle:L(@"Taskbar Settings") action:nil keyEquivalent:@""];
    taskbarSettingsItem.image = MakeSymbolBadgeMenuIcon(@"gearshape.fill", kCanvas, kBadge, 13.0, [NSColor colorWithCalibratedRed:0.45 green:0.50 blue:0.58 alpha:0.90], [NSColor whiteColor]);
    NSMenu *taskbarSub = [[NSMenu alloc] init];

    // Button style
    NSMenuItem *styleParent = [[NSMenuItem alloc] initWithTitle:L(@"Button Style") action:nil keyEquivalent:@""];
    styleParent.image = MakeSymbolBadgeMenuIcon(@"rectangle.split.3x1", kCanvas, 22.0, 11.0, [NSColor colorWithCalibratedRed:0.30 green:0.65 blue:0.60 alpha:0.90], [NSColor whiteColor]);
    NSMenu *styleSub = [[NSMenu alloc] init];
    NSMenuItem *iconOnlyItem = [[NSMenuItem alloc] initWithTitle:L(@"Large Icons Only") action:@selector(selectStyleAction:) keyEquivalent:@""];
    iconOnlyItem.target = self;
    iconOnlyItem.tag = TaskbarButtonStyleIconOnly;
    iconOnlyItem.state = (_currentButtonStyle == TaskbarButtonStyleIconOnly) ? NSControlStateValueOn : NSControlStateValueOff;
    StyleMenuItem(iconOnlyItem, kFont, NO);
    [styleSub addItem:iconOnlyItem];

    NSMenuItem *shortTitleItem = [[NSMenuItem alloc] initWithTitle:L(@"Icons with Short Titles") action:@selector(selectStyleAction:) keyEquivalent:@""];
    shortTitleItem.target = self;
    shortTitleItem.tag = TaskbarButtonStyleShortTitle;
    shortTitleItem.state = (_currentButtonStyle == TaskbarButtonStyleShortTitle) ? NSControlStateValueOn : NSControlStateValueOff;
    StyleMenuItem(shortTitleItem, kFont, NO);
    [styleSub addItem:shortTitleItem];
    styleParent.submenu = styleSub;
    StyleMenuItem(styleParent, kFont, NO);
    [taskbarSub addItem:styleParent];

    // Automatically hide the Dock
    BOOL autohide = [WindowManager isDockAutohideEnabled];
    NSMenuItem *dockToggle = [[NSMenuItem alloc] initWithTitle:L(@"Automatically Hide the Dock") action:@selector(toggleDockAutohide:) keyEquivalent:@""];
    dockToggle.target = self;
    dockToggle.state = autohide ? NSControlStateValueOn : NSControlStateValueOff;
    StyleMenuItem(dockToggle, kFont, NO);
    [taskbarSub addItem:dockToggle];

    // Keep the Dock from appearing
    BOOL hoverDisabled = [WindowManager isDockHoverDisabled];
    NSMenuItem *hoverToggle = [[NSMenuItem alloc] initWithTitle:L(@"Keep the Dock from Appearing on Hover") action:@selector(toggleDockHoverDisabled:) keyEquivalent:@""];
    hoverToggle.target = self;
    hoverToggle.state = hoverDisabled ? NSControlStateValueOn : NSControlStateValueOff;
    StyleMenuItem(hoverToggle, kFont, NO);
    [taskbarSub addItem:hoverToggle];

    // Launch at login
    BOOL isStartup = [WindowManager isLaunchAtStartupEnabled];
    NSMenuItem *startupToggle = [[NSMenuItem alloc] initWithTitle:L(@"Launch at Login") action:@selector(toggleLaunchAtStartup:) keyEquivalent:@""];
    startupToggle.target = self;
    startupToggle.state = isStartup ? NSControlStateValueOn : NSControlStateValueOff;
    StyleMenuItem(startupToggle, kFont, NO);
    [taskbarSub addItem:startupToggle];

    [taskbarSub addItem:[NSMenuItem separatorItem]];

    // Quit Taskline
    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:L(@"Quit Taskline") action:@selector(quitApp:) keyEquivalent:@"q"];
    quitItem.target = self;
    quitItem.image = MakeSymbolBadgeMenuIcon(@"xmark", kCanvas, 22.0, 11.0, [NSColor colorWithCalibratedRed:0.75 green:0.25 blue:0.25 alpha:0.85], [NSColor whiteColor]);
    StyleMenuItem(quitItem, kFont, NO);
    [taskbarSub addItem:quitItem];

    taskbarSettingsItem.submenu = taskbarSub;
    [startMenu addItem:taskbarSettingsItem];

    [startMenu addItem:[NSMenuItem separatorItem]];

    // 4. POWER (submenu)
    NSMenuItem *powerOptionsItem = [[NSMenuItem alloc] initWithTitle:L(@"Power") action:nil keyEquivalent:@""];
    powerOptionsItem.image = MakeSymbolBadgeMenuIcon(@"powersleep", kCanvas, kBadge, 13.0, [NSColor colorWithCalibratedRed:0.95 green:0.60 blue:0.20 alpha:0.90], [NSColor whiteColor]);
    NSMenu *powerSub = [[NSMenu alloc] init];

    NSMenuItem *lockItem = [[NSMenuItem alloc] initWithTitle:L(@"Lock Screen") action:@selector(actionLockScreen:) keyEquivalent:@""];
    lockItem.target = self;
    lockItem.image = MakeSymbolBadgeMenuIcon(@"lock.fill", kCanvas, 22.0, 11.0, [NSColor colorWithCalibratedRed:0.50 green:0.50 blue:0.55 alpha:0.85], [NSColor whiteColor]);
    StyleMenuItem(lockItem, kFont, NO);
    [powerSub addItem:lockItem];

    NSMenuItem *sleepItem = [[NSMenuItem alloc] initWithTitle:L(@"Sleep") action:@selector(actionSleep:) keyEquivalent:@""];
    sleepItem.target = self;
    sleepItem.image = MakeSymbolBadgeMenuIcon(@"moon.fill", kCanvas, 22.0, 11.0, [NSColor colorWithCalibratedRed:0.40 green:0.35 blue:0.75 alpha:0.85], [NSColor whiteColor]);
    StyleMenuItem(sleepItem, kFont, NO);
    [powerSub addItem:sleepItem];

    NSMenuItem *restartItem = [[NSMenuItem alloc] initWithTitle:L(@"Restart") action:@selector(actionRestart:) keyEquivalent:@""];
    restartItem.target = self;
    restartItem.image = MakeSymbolBadgeMenuIcon(@"arrow.clockwise", kCanvas, 22.0, 11.0, [NSColor colorWithCalibratedRed:0.20 green:0.65 blue:0.85 alpha:0.85], [NSColor whiteColor]);
    StyleMenuItem(restartItem, kFont, NO);
    [powerSub addItem:restartItem];

    NSMenuItem *shutdownDialogItem = [[NSMenuItem alloc] initWithTitle:L(@"Shut Down (60-second countdown)") action:@selector(actionShutDownWithDialog:) keyEquivalent:@""];
    shutdownDialogItem.target = self;
    shutdownDialogItem.image = MakeSymbolBadgeMenuIcon(@"timer", kCanvas, 22.0, 11.0, [NSColor colorWithCalibratedRed:0.92 green:0.25 blue:0.25 alpha:0.85], [NSColor whiteColor]);
    StyleMenuItem(shutdownDialogItem, kFont, NO);
    [powerSub addItem:shutdownDialogItem];

    powerOptionsItem.submenu = powerSub;
    [startMenu addItem:powerOptionsItem];

    // 5. SHUT DOWN (one click: shuts down immediately, no 60s countdown)
    NSMenuItem *shutdownItem = [[NSMenuItem alloc] initWithTitle:L(@"Shut Down") action:@selector(actionShutDown:) keyEquivalent:@""];
    shutdownItem.target = self;
    shutdownItem.image = MakeSymbolBadgeMenuIcon(@"power", kCanvas, kBadge, 13.0, [NSColor colorWithCalibratedRed:0.92 green:0.25 blue:0.25 alpha:0.95], [NSColor whiteColor]);
    [startMenu addItem:shutdownItem];

    // Apply one font to all top-level items so they line up
    for (NSMenuItem *it in startMenu.itemArray) {
        if (!it.isSeparatorItem) {
            StyleMenuItem(it, kFont, NO);
        }
    }

    NSRect startBtnFrame = _startButton.bounds;
    NSPoint menuPoint = NSMakePoint(0, startBtnFrame.size.height + 6);
    [startMenu popUpMenuPositioningItem:nil atLocation:menuPoint inView:_startButton];
}

- (void)selectStyleAction:(NSMenuItem *)sender {
    self.currentButtonStyle = (TaskbarButtonStyle)sender.tag;
}

- (void)openFolderAtPath:(NSString *)path {
    if (!path) return;
    NSURL *url = [NSURL fileURLWithPath:path];
    NSWorkspaceOpenConfiguration *cfg = [NSWorkspaceOpenConfiguration configuration];
    [[NSWorkspace sharedWorkspace] openURL:url configuration:cfg completionHandler:nil];
}

- (void)launchAppWithBundleIdentifier:(NSString *)bundleId fallbackPath:(NSString *)path {
    NSWorkspace *ws = [NSWorkspace sharedWorkspace];
    NSURL *url = [ws URLForApplicationWithBundleIdentifier:bundleId];
    if (!url && path) {
        url = [NSURL fileURLWithPath:path];
    }
    if (url) {
        NSWorkspaceOpenConfiguration *cfg = [NSWorkspaceOpenConfiguration configuration];
        [ws openApplicationAtURL:url configuration:cfg completionHandler:nil];
    }
}

- (void)openApplicationsFolder:(id)sender {
    [self openFolderAtPath:@"/Applications"];
}

- (void)openAppFinder:(id)sender {
    [self openFolderAtPath:NSHomeDirectory()];
}

- (void)openDownloadsFolder:(id)sender {
    [self openFolderAtPath:[@"~/Downloads" stringByExpandingTildeInPath]];
}

- (void)openSystemSettings:(id)sender {
    [self launchAppWithBundleIdentifier:@"com.apple.systempreferences" fallbackPath:@"/System/Applications/System Settings.app"];
}

- (void)openAppTerminal:(id)sender {
    [self launchAppWithBundleIdentifier:@"com.apple.Terminal" fallbackPath:@"/System/Applications/Utilities/Terminal.app"];
}

- (void)openAppChrome:(id)sender {
    [self launchAppWithBundleIdentifier:@"com.google.Chrome" fallbackPath:@"/Applications/Google Chrome.app"];
}

- (void)openAppSafari:(id)sender {
    [self launchAppWithBundleIdentifier:@"com.apple.Safari" fallbackPath:@"/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"];
}

- (void)openAppNotes:(id)sender {
    [self launchAppWithBundleIdentifier:@"com.apple.Notes" fallbackPath:@"/System/Applications/Notes.app"];
}

- (void)openActivityMonitor:(id)sender {
    [self launchAppWithBundleIdentifier:@"com.apple.ActivityMonitor" fallbackPath:@"/System/Applications/Utilities/Activity Monitor.app"];
}

- (void)toggleDockAutohide:(NSMenuItem *)sender {
    BOOL current = [WindowManager isDockAutohideEnabled];
    [WindowManager setDockAutohideEnabled:!current];
    sender.state = !current ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)openAccessibilityPerm:(id)sender {
    [WindowManager requestAccessibilityPermissions];
    NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"];
    [[NSWorkspace sharedWorkspace] openURL:url];
}

- (void)quitApp:(id)sender {
    [NSApp terminate:nil];
}

#pragma mark - System Power Actions (Windows Style)

- (void)actionLockScreen:(id)sender {
    typedef int (*SACLockScreenImmediateFunc)(void);
    SACLockScreenImmediateFunc func = (SACLockScreenImmediateFunc)dlsym(RTLD_DEFAULT, "SACLockScreenImmediate");
    if (!func) {
        void *handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY);
        if (handle) {
            func = (SACLockScreenImmediateFunc)dlsym(handle, "SACLockScreenImmediate");
        }
    }
    if (func) {
        func();
    }
}

- (void)actionSleep:(id)sender {
    SendSystemAppleEvent(kAESleep);
}

- (void)actionRestart:(id)sender {
    SendSystemAppleEvent(kAERestart);
}

- (void)actionShutDown:(id)sender {
    SendSystemAppleEvent(kAEShutDown);
}

- (void)actionShutDownWithDialog:(id)sender {
    SendSystemAppleEvent(kAEShowShutdownDialog);
}

@end
