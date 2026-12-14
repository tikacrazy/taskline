#import "TaskbarControls.h"
#import "TaskbarPanel.h"
#import "Localization.h"



// START BUTTON (TASKLINE LOGO MARK)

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
