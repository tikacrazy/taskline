#import "StartMenuPanel.h"
#import "TasklinePrefs.h"
#import "WindowManager.h"
#import "PowerActions.h"
#import "SettingsWindowController.h"
#import "TasklineUI.h"
#import "FinderTagStore.h"
#import "Localization.h"

static const CGFloat kStartWidth = 420.0;
static const CGFloat kStartHeight = 520.0;
static const CGFloat kSearchAreaH = 60.0;
static const CGFloat kBottomBarH = 52.0;
static const CGFloat kTileW = 96.0;
static const CGFloat kTileH = 88.0;
static const CGFloat kRowH = 44.0;
static const NSUInteger kTileColumns = 4;

#pragma mark - Model

@interface StartEntry : NSObject
@property (nonatomic, copy) NSString *path;       // expanded path
@property (nonatomic, copy) NSString *tagName;    // Finder tag name if this entry is a tag
@property (nonatomic, copy) NSString *name;       // display name
@property (nonatomic, copy) NSString *searchKey;  // folded name + file name, for matching
@property (nonatomic, readonly) NSImage *icon;
@property (nonatomic, readonly) BOOL isApp;
@property (nonatomic, readonly) BOOL isTag;
@property (nonatomic, readonly) BOOL isFolder;
@end

@implementation StartEntry {
    NSImage *_icon;
}

+ (instancetype)entryWithPath:(NSString *)path {
    NSString *expanded = [path stringByExpandingTildeInPath];
    StartEntry *e = [StartEntry new];
    e.path = expanded;
    NSString *display = [[NSFileManager defaultManager] displayNameAtPath:expanded];
    if ([display.pathExtension isEqualToString:@"app"]) display = display.stringByDeletingPathExtension;
    e.name = display.length > 0 ? display : expanded.lastPathComponent;
    NSString *fileName = expanded.lastPathComponent.stringByDeletingPathExtension;
    e.searchKey = [[NSString stringWithFormat:@"%@ %@", e.name, fileName]
                   stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil];
    return e;
}

+ (instancetype)entryWithTagName:(NSString *)tagName {
    StartEntry *e = [StartEntry new];
    e.tagName = tagName;
    e.name = tagName;
    e.searchKey = [tagName stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil];
    return e;
}

- (BOOL)isTag {
    return _tagName.length > 0;
}

- (NSImage *)icon {
    if (!_icon) {
        if (self.isTag) {
            _icon = [FinderTagStore tagIconForTag:_tagName size:64.0];
        } else {
            _icon = [[NSWorkspace sharedWorkspace] iconForFile:_path];
            _icon.size = NSMakeSize(64, 64);
        }
    }
    return _icon;
}

- (BOOL)isApp {
    return !self.isTag && [_path.pathExtension isEqualToString:@"app"];
}

- (BOOL)isFolder {
    if (self.isTag || self.isApp || !_path) return NO;
    BOOL isDir = NO;
    return [[NSFileManager defaultManager] fileExistsAtPath:_path isDirectory:&isDir] && isDir;
}

- (NSString *)bundleId {
    return self.isApp ? [NSBundle bundleWithPath:_path].bundleIdentifier : nil;
}

@end

#pragma mark - Item view (grid tile or list row)

@interface StartItemView : NSView
@property (nonatomic, strong) StartEntry *entry;
@property (nonatomic, assign) BOOL isRow;
@property (nonatomic, assign) BOOL selected;
@property (nonatomic, assign) BOOL draggable;
@property (nonatomic, copy) void (^onOpen)(StartEntry *entry);
@property (nonatomic, copy) NSMenu *(^menuProvider)(StartEntry *entry);
@property (nonatomic, copy) void (^onDragBegan)(StartItemView *view, NSPoint windowLoc);
@property (nonatomic, copy) void (^onDragMoved)(StartItemView *view, NSPoint windowLoc);
@property (nonatomic, copy) void (^onDragEnded)(StartItemView *view);
@end

@implementation StartItemView {
    BOOL _hovered;
    NSTrackingArea *_tracking;
}

- (instancetype)initWithFrame:(NSRect)frame entry:(StartEntry *)entry row:(BOOL)row {
    self = [super initWithFrame:frame];
    if (self) {
        _entry = entry;
        _isRow = row;
        self.toolTip = entry.isTag
            ? [NSString stringWithFormat:L(@"%@ (Tag)"), entry.tagName]
            : entry.path.stringByAbbreviatingWithTildeInPath;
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
                                               owner:self userInfo:nil];
    [self addTrackingArea:_tracking];
}

- (void)mouseEntered:(NSEvent *)event { _hovered = YES; [self setNeedsDisplay:YES]; }
- (void)mouseExited:(NSEvent *)event { _hovered = NO; [self setNeedsDisplay:YES]; }
- (void)setSelected:(BOOL)selected { _selected = selected; [self setNeedsDisplay:YES]; }

- (void)mouseDown:(NSEvent *)event {
    if (!_draggable) {
        [super mouseDown:event];
        return;
    }
    NSPoint startWinPt = event.locationInWindow;
    BOOL isDragging = NO;

    while (YES) {
        NSEvent *nextEvent = [self.window nextEventMatchingMask:(NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp)];
        if (!nextEvent) continue;
        if (nextEvent.type == NSEventTypeLeftMouseDragged) {
            NSPoint curWinPt = nextEvent.locationInWindow;
            if (!isDragging && hypot(curWinPt.x - startWinPt.x, curWinPt.y - startWinPt.y) > 5.0) {
                isDragging = YES;
                if (self.onDragBegan) self.onDragBegan(self, curWinPt);
            }
            if (isDragging && self.onDragMoved) {
                self.onDragMoved(self, curWinPt);
            }
        } else if (nextEvent.type == NSEventTypeLeftMouseUp) {
            if (isDragging) {
                if (self.onDragEnded) self.onDragEnded(self);
            } else {
                NSPoint p = [self convertPoint:nextEvent.locationInWindow fromView:nil];
                if (NSPointInRect(p, self.bounds) && self.onOpen) self.onOpen(self.entry);
            }
            break;
        }
    }
}

- (void)mouseUp:(NSEvent *)event {
    if (_draggable) return;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    if (NSPointInRect(p, self.bounds) && self.onOpen) self.onOpen(self.entry);
}

- (NSMenu *)menuForEvent:(NSEvent *)event {
    return self.menuProvider ? self.menuProvider(self.entry) : nil;
}

- (void)drawRect:(NSRect)dirtyRect {
    NSRect b = self.bounds;
    if (_selected || _hovered) {
        [[NSColor colorWithWhite:1.0 alpha:(_selected ? 0.16 : 0.09)] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 2, 2) xRadius:7 yRadius:7] fill];
    }
    NSDictionary *nameAttrs;
    if (_isRow) {
        [self.entry.icon drawInRect:NSMakeRect(12, (b.size.height - 28) / 2, 28, 28)
                           fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0
                     respectFlipped:YES hints:nil];
        NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
        ps.lineBreakMode = NSLineBreakByTruncatingTail;
        nameAttrs = @{NSFontAttributeName: [NSFont systemFontOfSize:13 weight:NSFontWeightMedium],
                      NSForegroundColorAttributeName: [NSColor colorWithWhite:0.96 alpha:1],
                      NSParagraphStyleAttributeName: ps};
        [self.entry.name drawInRect:NSMakeRect(50, 6, b.size.width - 62, 18) withAttributes:nameAttrs];
        NSDictionary *subAttrs = @{NSFontAttributeName: [NSFont systemFontOfSize:10.5],
                                   NSForegroundColorAttributeName: [NSColor colorWithWhite:0.75 alpha:1],
                                   NSParagraphStyleAttributeName: ps};
        NSString *sub = self.entry.isTag
            ? L(@"Finder Tag")
            : self.entry.path.stringByDeletingLastPathComponent.stringByAbbreviatingWithTildeInPath;
        [sub drawInRect:NSMakeRect(50, 24, b.size.width - 62, 14) withAttributes:subAttrs];
    } else {
        CGFloat iconSize = 40;
        [self.entry.icon drawInRect:NSMakeRect((b.size.width - iconSize) / 2, 10, iconSize, iconSize)
                           fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0
                     respectFlipped:YES hints:nil];
        NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
        ps.alignment = NSTextAlignmentCenter;
        ps.lineBreakMode = NSLineBreakByTruncatingTail;
        nameAttrs = @{NSFontAttributeName: [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium],
                      NSForegroundColorAttributeName: [NSColor colorWithWhite:0.95 alpha:1],
                      NSParagraphStyleAttributeName: ps};
        [self.entry.name drawInRect:NSMakeRect(4, 56, b.size.width - 8, 28) withAttributes:nameAttrs];
    }
}

@end

#pragma mark - Panel

@interface StartFlippedView : NSView
@end
@implementation StartFlippedView
- (BOOL)isFlipped { return YES; }
@end

@interface StartMenuPanel () <NSSearchFieldDelegate, NSWindowDelegate>
@end

@implementation StartMenuPanel {
    NSVisualEffectView *_effectView;
    NSSearchField *_searchField;
    NSScrollView *_scrollView;
    StartFlippedView *_listView;
    NSTextField *_emptyLabel;
    NSArray<StartEntry *> *_appIndex;
    NSArray<StartEntry *> *_results;
    NSMutableArray<StartItemView *> *_resultViews;
    NSInteger _selectedIndex;
    id _globalMonitor;
    id _activationObserver;
    NSRect _anchorScreenRect;
    NSRunningApplication *_previousApp;
    id _resignObserver;
    NSString *_activeTag;
    NSMutableArray<NSString *> *_folderStack;
    NSMutableArray<StartItemView *> *_startGridViews;
    NSMutableArray<StartItemView *> *_tagGridViews;
    CGFloat _startGridOriginY;
    CGFloat _tagGridOriginY;
    NSMutableArray<StartItemView *> *_activeDragGrid;
    CGFloat _activeDragOriginY;
    NSPoint _dragStartPtInList;
    NSPoint _dragInitialOrigin;
    BOOL _suppressPrefsRefresh;
}

- (instancetype)init {
    self = [super initWithContentRect:NSMakeRect(0, 0, kStartWidth, kStartHeight)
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
        self.delegate = self;
        self.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        _resultViews = [NSMutableArray array];
        [self setupUI];

        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(prefsChanged:)
                                                     name:TasklinePrefsDidChangeNotification object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (BOOL)canBecomeKeyWindow { return YES; }

- (void)setupUI {
    _effectView = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0, 0, kStartWidth, kStartHeight)];
    _effectView.material = NSVisualEffectMaterialHUDWindow;
    _effectView.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    _effectView.state = NSVisualEffectStateActive;
    _effectView.wantsLayer = YES;
    _effectView.layer.cornerRadius = 12.0;
    _effectView.layer.masksToBounds = YES;
    _effectView.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.18].CGColor;
    _effectView.layer.borderWidth = 1.0;
    self.contentView = _effectView;

    // A dark tint keeps text readable over bright windows.
    NSView *tint = [[NSView alloc] initWithFrame:_effectView.bounds];
    tint.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    tint.wantsLayer = YES;
    tint.layer.backgroundColor = [NSColor colorWithWhite:0.10 alpha:0.62].CGColor;
    [_effectView addSubview:tint];

    _searchField = [[NSSearchField alloc] initWithFrame:NSMakeRect(16, kStartHeight - 46, kStartWidth - 32, 30)];
    _searchField.placeholderString = L(@"Search apps");
    _searchField.font = [NSFont systemFontOfSize:14];
    _searchField.delegate = self;
    _searchField.focusRingType = NSFocusRingTypeNone;
    _searchField.sendsSearchStringImmediately = YES;
    [_effectView addSubview:_searchField];

    CGFloat listH = kStartHeight - kSearchAreaH - kBottomBarH;
    _scrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, kBottomBarH, kStartWidth, listH)];
    _scrollView.drawsBackground = NO;
    _scrollView.hasVerticalScroller = YES;
    _scrollView.autohidesScrollers = YES;
    _scrollView.scrollerStyle = NSScrollerStyleOverlay;
    _listView = [[StartFlippedView alloc] initWithFrame:NSMakeRect(0, 0, kStartWidth, listH)];
    _scrollView.documentView = _listView;
    [_effectView addSubview:_scrollView];

    // Bottom bar: Settings on the left, Power on the right.
    NSView *divider = [[NSView alloc] initWithFrame:NSMakeRect(0, kBottomBarH, kStartWidth, 1)];
    divider.wantsLayer = YES;
    divider.layer.backgroundColor = [NSColor colorWithWhite:1 alpha:0.10].CGColor;
    [_effectView addSubview:divider];

    NSButton *settings = [NSButton buttonWithTitle:L(@"Taskline Settings")
                                             image:[NSImage imageWithSystemSymbolName:@"gearshape" accessibilityDescription:nil]
                                            target:self action:@selector(openSettings:)];
    settings.bordered = NO;
    settings.imagePosition = NSImageLeading;
    settings.imageHugsTitle = YES;
    settings.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium];
    settings.contentTintColor = [NSColor colorWithWhite:0.92 alpha:1];
    settings.frame = NSMakeRect(14, 12, 180, 28);
    settings.alignment = NSTextAlignmentLeft;
    [_effectView addSubview:settings];

    NSButton *power = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"power" accessibilityDescription:L(@"Power")]
                                         target:self action:@selector(showPowerMenu:)];
    power.bordered = NO;
    power.contentTintColor = [NSColor colorWithWhite:0.92 alpha:1];
    power.frame = NSMakeRect(kStartWidth - 48, 12, 32, 28);
    power.toolTip = L(@"Power");
    [_effectView addSubview:power];
}

#pragma mark Showing and hiding

- (void)toggleAboveView:(NSView *)anchor onScreen:(NSScreen *)screen {
    if (self.isVisible) {
        [self closeMenu];
    } else {
        [self showAboveView:anchor onScreen:screen];
    }
}

- (void)showAboveView:(NSView *)anchor onScreen:(NSScreen *)screen {
    _anchorScreenRect = [anchor.window convertRectToScreen:[anchor convertRect:anchor.bounds toView:nil]];
    NSRect sf = screen.frame;
    CGFloat x = MAX(sf.origin.x + 6, MIN(NSMinX(_anchorScreenRect), NSMaxX(sf) - kStartWidth - 6));
    CGFloat y = NSMaxY(_anchorScreenRect) + 6;
    [self setFrame:NSMakeRect(x, y, kStartWidth, kStartHeight) display:NO];

    _searchField.stringValue = @"";
    _activeTag = nil;
    [_folderStack removeAllObjects];
    [self reloadIndexIfNeeded];
    [self refreshResults];

    // Typing must reach the search field, so Taskline becomes the active app while Start is open
    // and hands focus back to the previous app when Start closes.
    NSRunningApplication *front = [NSWorkspace sharedWorkspace].frontmostApplication;
    if (front.processIdentifier != getpid()) _previousApp = front;
    [NSApp activateIgnoringOtherApps:YES];
    [self makeKeyAndOrderFront:nil];
    [self makeFirstResponder:_searchField];

    __weak typeof(self) weakSelf = self;
    if (_globalMonitor) [NSEvent removeMonitor:_globalMonitor];
    _globalMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:(NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown)
                                                            handler:^(NSEvent *event) {
        StartMenuPanel *s = weakSelf;
        NSPoint pt = [NSEvent mouseLocation];
        if (s && s.isVisible && !NSPointInRect(pt, s.frame) && !NSPointInRect(pt, s->_anchorScreenRect)) {
            [s closeMenu];
        }
    }];
    if (!_activationObserver) {
        _activationObserver = [[[NSWorkspace sharedWorkspace] notificationCenter]
            addObserverForName:NSWorkspaceDidActivateApplicationNotification object:nil queue:nil
                    usingBlock:^(NSNotification *note) {
            NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
            if (app.processIdentifier != getpid()) {
                [weakSelf closeMenuWithoutRestoringFocus];
            }
        }];
    }
    if (!_resignObserver) {
        _resignObserver = [[NSNotificationCenter defaultCenter] addObserverForName:NSApplicationDidResignActiveNotification
                                                                            object:nil queue:nil
                                                                        usingBlock:^(NSNotification *note) {
            [weakSelf closeMenuWithoutRestoringFocus];
        }];
    }
}

- (void)closeMenu {
    BOOL wasVisible = self.isVisible;
    [self closeMenuWithoutRestoringFocus];
    if (wasVisible && NSApp.isActive && _previousApp && !_previousApp.isTerminated) {
        [_previousApp activateWithOptions:0];
    }
    _previousApp = nil;
}

- (void)closeMenuWithoutRestoringFocus {
    if (_resignObserver) {
        [[NSNotificationCenter defaultCenter] removeObserver:_resignObserver];
        _resignObserver = nil;
    }
    if (_globalMonitor) {
        [NSEvent removeMonitor:_globalMonitor];
        _globalMonitor = nil;
    }
    if (_activationObserver) {
        [[[NSWorkspace sharedWorkspace] notificationCenter] removeObserver:_activationObserver];
        _activationObserver = nil;
    }
    [self orderOut:nil];
}

- (void)cancelOperation:(id)sender {
    if (_activeTag.length > 0) {
        _activeTag = nil;
        [self refreshResults];
        return;
    }
    if (_folderStack.count > 0) {
        [_folderStack removeLastObject];
        [self refreshResults];
        return;
    }
    [self closeMenu];
}

- (void)prefsChanged:(NSNotification *)note {
    if (_suppressPrefsRefresh) return;
    if (self.isVisible) [self refreshResults];
}

#pragma mark App index

+ (NSArray<NSString *> *)searchRoots {
    return @[@"/Applications", @"/System/Applications", @"/System/Library/CoreServices/Applications",
             [@"~/Applications" stringByExpandingTildeInPath]];
}

- (void)reloadIndexIfNeeded {
    // Scanning takes a few milliseconds; refresh in the background every time the menu opens.
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray<StartEntry *> *index = [StartMenuPanel scanApps];
        dispatch_async(dispatch_get_main_queue(), ^{
            StartMenuPanel *s = weakSelf;
            if (!s) return;
            BOOL hadIndex = s->_appIndex != nil;
            s->_appIndex = index;
            if (!hadIndex && s.isVisible && s->_searchField.stringValue.length > 0) [s refreshResults];
        });
    });
}

+ (NSArray<StartEntry *> *)scanApps {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableDictionary<NSString *, StartEntry *> *byPath = [NSMutableDictionary dictionary];
    void (^add)(NSString *) = ^(NSString *path) {
        if (!byPath[path]) byPath[path] = [StartEntry entryWithPath:path];
    };
    add(@"/System/Library/CoreServices/Finder.app");
    for (NSString *root in [self searchRoots]) {
        for (NSString *name in [fm contentsOfDirectoryAtPath:root error:nil]) {
            NSString *path = [root stringByAppendingPathComponent:name];
            if ([name.pathExtension isEqualToString:@"app"]) {
                add(path);
                continue;
            }
            BOOL isDir = NO;
            if (![name hasPrefix:@"."] && [fm fileExistsAtPath:path isDirectory:&isDir] && isDir) {
                // One level down: Utilities and app folders such as "Microsoft Office".
                for (NSString *sub in [fm contentsOfDirectoryAtPath:path error:nil]) {
                    if ([sub.pathExtension isEqualToString:@"app"]) add([path stringByAppendingPathComponent:sub]);
                }
            }
        }
    }
    // The same app can live in two places (e.g. Safari): keep one entry per name, preferring /Applications.
    NSMutableDictionary<NSString *, StartEntry *> *byName = [NSMutableDictionary dictionary];
    for (StartEntry *e in byPath.allValues) {
        StartEntry *existing = byName[e.name.lowercaseString];
        if (!existing || ([e.path hasPrefix:@"/Applications"] && ![existing.path hasPrefix:@"/Applications"])) {
            byName[e.name.lowercaseString] = e;
        }
    }
    return [byName.allValues sortedArrayUsingComparator:^NSComparisonResult(StartEntry *a, StartEntry *b) {
        return [a.name localizedCaseInsensitiveCompare:b.name];
    }];
}

- (NSArray<StartEntry *> *)matchesForQuery:(NSString *)query {
    NSString *q = [query stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil];
    q = [q stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (q.length == 0) return @[];

    NSMutableArray<StartEntry *> *pool = [NSMutableArray arrayWithArray:_appIndex ?: @[]];
    NSMutableSet *seen = [NSMutableSet setWithArray:[pool valueForKey:@"path"]];
    for (NSString *p in [TasklinePrefs startItems]) {
        NSString *expanded = [p stringByExpandingTildeInPath];
        if (![seen containsObject:expanded]) [pool addObject:[StartEntry entryWithPath:expanded]];
    }
    for (NSString *tagName in [TasklinePrefs pinnedTags]) {
        [pool addObject:[StartEntry entryWithTagName:tagName]];
    }

    NSMutableArray<NSArray *> *scored = [NSMutableArray array];
    for (StartEntry *e in pool) {
        NSInteger score = -1;
        if ([e.searchKey hasPrefix:q]) {
            score = 0;
        } else if ([e.searchKey rangeOfString:[@" " stringByAppendingString:q]].location != NSNotFound) {
            score = 1;
        } else if ([e.searchKey rangeOfString:q].location != NSNotFound) {
            score = 2;
        } else if ([self initialsOf:e.searchKey match:q]) {
            score = 3;
        }
        if (score >= 0) [scored addObject:@[@(score), e]];
    }
    [scored sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) {
        NSComparisonResult r = [a[0] compare:b[0]];
        return r != NSOrderedSame ? r : [((StartEntry *)a[1]).name localizedCaseInsensitiveCompare:((StartEntry *)b[1]).name];
    }];
    NSMutableArray *out = [NSMutableArray array];
    for (NSArray *pair in scored) {
        [out addObject:pair[1]];
        if (out.count >= 40) break;
    }
    return out;
}

// "vsc" matches "Visual Studio Code".
- (BOOL)initialsOf:(NSString *)key match:(NSString *)q {
    if (q.length < 2) return NO;
    NSMutableString *initials = [NSMutableString string];
    for (NSString *word in [key componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]) {
        if (word.length > 0) [initials appendString:[word substringToIndex:1]];
    }
    return [initials hasPrefix:q];
}

#pragma mark Content

- (void)refreshResults {
    for (NSView *v in [_listView.subviews copy]) [v removeFromSuperview];
    [_resultViews removeAllObjects];
    _startGridViews = [NSMutableArray array];
    _tagGridViews = [NSMutableArray array];
    _activeDragGrid = nil;
    _selectedIndex = -1;

    NSString *query = _searchField.stringValue;
    CGFloat listW = kStartWidth;
    CGFloat y = 8;

    if (query.length == 0 && _folderStack.count > 0) {
        NSString *folderPath = _folderStack.lastObject;
        NSButton *backBtn = [NSButton buttonWithTitle:L(@"Back")
                                                image:[NSImage imageWithSystemSymbolName:@"chevron.left" accessibilityDescription:L(@"Back")]
                                               target:self action:@selector(closeActiveFolder:)];
        backBtn.bordered = NO;
        backBtn.imagePosition = NSImageLeading;
        backBtn.imageHugsTitle = YES;
        backBtn.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
        backBtn.contentTintColor = [NSColor colorWithWhite:0.88 alpha:1];
        backBtn.frame = NSMakeRect(16, y, 74, 24);
        [_listView addSubview:backBtn];

        NSImageView *folderIcon = [[NSImageView alloc] initWithFrame:NSMakeRect(96, y + 2, 20, 20)];
        folderIcon.image = [[NSWorkspace sharedWorkspace] iconForFile:folderPath];
        [_listView addSubview:folderIcon];

        NSFileManager *fm = [NSFileManager defaultManager];
        NSArray<NSString *> *rawNames = [fm contentsOfDirectoryAtPath:folderPath error:nil];
        NSMutableArray<StartEntry *> *entries = [NSMutableArray array];
        for (NSString *name in rawNames) {
            if ([name hasPrefix:@"."]) continue;
            [entries addObject:[StartEntry entryWithPath:[folderPath stringByAppendingPathComponent:name]]];
        }
        [entries sortUsingComparator:^NSComparisonResult(StartEntry *a, StartEntry *b) {
            return [a.name localizedCaseInsensitiveCompare:b.name];
        }];
        _results = entries;

        NSString *folderName = [fm displayNameAtPath:folderPath];
        NSString *countStr = (entries.count == 1)
            ? L(@"1 item")
            : [NSString stringWithFormat:L(@"%lu items"), (unsigned long)entries.count];
        NSTextField *title = [NSTextField labelWithString:[NSString stringWithFormat:@"%@ · %@", folderName, countStr]];
        title.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightSemibold];
        title.textColor = [NSColor colorWithWhite:0.95 alpha:1];
        title.lineBreakMode = NSLineBreakByTruncatingTail;
        title.frame = NSMakeRect(122, y + 3, listW - 220, 18);
        [_listView addSubview:title];

        NSButton *openFinderBtn = [NSButton buttonWithTitle:L(@"Open in Finder") target:self action:@selector(openActiveFolderInFinder:)];
        openFinderBtn.bordered = NO;
        openFinderBtn.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium];
        openFinderBtn.contentTintColor = [NSColor colorWithCalibratedRed:0.45 green:0.72 blue:1.0 alpha:1.0];
        openFinderBtn.frame = NSMakeRect(listW - 110, y, 94, 24);
        openFinderBtn.alignment = NSTextAlignmentRight;
        [_listView addSubview:openFinderBtn];
        y += 32;

        if (entries.count == 0) {
            NSTextField *none = [NSTextField wrappingLabelWithString:L(@"This folder is empty")];
            none.font = [NSFont systemFontOfSize:12.5];
            none.textColor = [NSColor colorWithWhite:0.72 alpha:1];
            none.alignment = NSTextAlignmentCenter;
            none.frame = NSMakeRect(20, y + 32, listW - 40, 40);
            [_listView addSubview:none];
            y += 90;
        } else {
            CGFloat gridX = (listW - kTileColumns * kTileW) / 2.0;
            for (NSUInteger i = 0; i < entries.count; i++) {
                NSRect f = NSMakeRect(gridX + (i % kTileColumns) * kTileW, y + (i / kTileColumns) * kTileH, kTileW, kTileH);
                StartItemView *v = [[StartItemView alloc] initWithFrame:f entry:entries[i] row:NO];
                __weak typeof(self) weakSelf = self;
                v.onOpen = ^(StartEntry *e) {
                    if (e.isFolder) {
                        [weakSelf browseFolderPath:e.path];
                    } else {
                        [weakSelf openEntry:e];
                    }
                };
                v.menuProvider = ^NSMenu *(StartEntry *e) { return [weakSelf menuForEntry:e]; };
                [_listView addSubview:v];
                [_resultViews addObject:v];
            }
            NSUInteger rows = (entries.count + kTileColumns - 1) / kTileColumns;
            y += rows * kTileH + 8;
        }
    } else if (query.length == 0 && _activeTag.length > 0) {
        NSButton *backBtn = [NSButton buttonWithTitle:L(@"Back")
                                                image:[NSImage imageWithSystemSymbolName:@"chevron.left" accessibilityDescription:L(@"Back")]
                                               target:self action:@selector(closeActiveTag:)];
        backBtn.bordered = NO;
        backBtn.imagePosition = NSImageLeading;
        backBtn.imageHugsTitle = YES;
        backBtn.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
        backBtn.contentTintColor = [NSColor colorWithWhite:0.88 alpha:1];
        backBtn.frame = NSMakeRect(16, y, 74, 24);
        [_listView addSubview:backBtn];

        NSImageView *tagIcon = [[NSImageView alloc] initWithFrame:NSMakeRect(96, y + 2, 20, 20)];
        tagIcon.image = [FinderTagStore tagIconForTag:_activeTag size:20.0];
        [_listView addSubview:tagIcon];

        NSArray<FinderTagAppEntry *> *tagApps = [FinderTagStore appsWithTag:_activeTag];
        NSString *countStr = (tagApps.count == 1)
            ? L(@"1 app")
            : [NSString stringWithFormat:L(@"%lu apps"), (unsigned long)tagApps.count];
        NSTextField *tagTitle = [NSTextField labelWithString:[NSString stringWithFormat:@"%@ · %@", _activeTag, countStr]];
        tagTitle.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightSemibold];
        tagTitle.textColor = [NSColor colorWithWhite:0.95 alpha:1];
        tagTitle.lineBreakMode = NSLineBreakByTruncatingTail;
        tagTitle.frame = NSMakeRect(122, y + 3, listW - 140, 18);
        [_listView addSubview:tagTitle];
        y += 32;

        NSMutableArray<StartEntry *> *entries = [NSMutableArray array];
        for (FinderTagAppEntry *a in tagApps) {
            [entries addObject:[StartEntry entryWithPath:a.path]];
        }
        _results = entries;

        if (entries.count == 0) {
            NSTextField *none = [NSTextField wrappingLabelWithString:L(@"No apps with this tag")];
            none.font = [NSFont systemFontOfSize:12.5];
            none.textColor = [NSColor colorWithWhite:0.72 alpha:1];
            none.alignment = NSTextAlignmentCenter;
            none.frame = NSMakeRect(20, y + 32, listW - 40, 40);
            [_listView addSubview:none];
            y += 90;
        } else {
            CGFloat gridX = (listW - kTileColumns * kTileW) / 2.0;
            for (NSUInteger i = 0; i < entries.count; i++) {
                NSRect f = NSMakeRect(gridX + (i % kTileColumns) * kTileW, y + (i / kTileColumns) * kTileH, kTileW, kTileH);
                [self addItemViewWithFrame:f entry:entries[i] row:NO];
            }
            NSUInteger rows = (entries.count + kTileColumns - 1) / kTileColumns;
            y += rows * kTileH + 8;
        }
    } else if (query.length == 0) {
        NSTextField *header = [NSTextField labelWithString:L(@"Start")];
        header.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightBold];
        header.textColor = [NSColor colorWithWhite:0.75 alpha:1];
        header.frame = NSMakeRect(20, y + 2, 160, 16);
        [_listView addSubview:header];

        NSButton *pinFolderBtn = [NSButton buttonWithTitle:L(@"+ Pin Folder") target:self action:@selector(pinFolderAction:)];
        pinFolderBtn.bordered = NO;
        pinFolderBtn.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium];
        pinFolderBtn.contentTintColor = [NSColor colorWithCalibratedRed:0.45 green:0.72 blue:1.0 alpha:1.0];
        pinFolderBtn.frame = NSMakeRect(listW - 140, y - 1, 122, 22);
        pinFolderBtn.alignment = NSTextAlignmentRight;
        [_listView addSubview:pinFolderBtn];
        y += 24;

        NSMutableArray<StartEntry *> *entries = [NSMutableArray array];
        for (NSString *p in [TasklinePrefs startItems]) {
            NSString *expanded = [p stringByExpandingTildeInPath];
            if ([[NSFileManager defaultManager] fileExistsAtPath:expanded]) {
                [entries addObject:[StartEntry entryWithPath:expanded]];
            }
        }
        CGFloat gridX = (listW - kTileColumns * kTileW) / 2.0;
        _startGridOriginY = y;
        for (NSUInteger i = 0; i < entries.count; i++) {
            NSRect f = NSMakeRect(gridX + (i % kTileColumns) * kTileW, y + (i / kTileColumns) * kTileH, kTileW, kTileH);
            StartItemView *v = [self addItemViewWithFrame:f entry:entries[i] row:NO];
            [self configureDragForView:v];
            [_startGridViews addObject:v];
        }
        NSUInteger rows = (entries.count + kTileColumns - 1) / kTileColumns;
        y += rows * kTileH + 8;

        NSTextField *hint = [NSTextField wrappingLabelWithString:
            (entries.count == 0 ? L(@"Search for an app and right-click it to add it here.")
                                : L(@"Right-click an item to remove or move it. Search for an app and right-click it to add it."))];
        hint.font = [NSFont systemFontOfSize:11];
        hint.textColor = [NSColor colorWithWhite:0.72 alpha:1];
        hint.frame = NSMakeRect(20, y, listW - 40, 30);
        [_listView addSubview:hint];
        y += 38;

        // Pinned Finder Tags section
        NSView *sep = [[NSView alloc] initWithFrame:NSMakeRect(20, y, listW - 40, 1)];
        sep.wantsLayer = YES;
        sep.layer.backgroundColor = [NSColor colorWithWhite:1 alpha:0.10].CGColor;
        [_listView addSubview:sep];
        y += 12;

        NSTextField *tagHeader = [NSTextField labelWithString:L(@"Tags")];
        tagHeader.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightBold];
        tagHeader.textColor = [NSColor colorWithWhite:0.75 alpha:1];
        tagHeader.frame = NSMakeRect(20, y + 2, 160, 16);
        [_listView addSubview:tagHeader];

        NSButton *pinTagBtn = [NSButton buttonWithTitle:L(@"+ Pin Tag") target:self action:@selector(showPinTagMenu:)];
        pinTagBtn.bordered = NO;
        pinTagBtn.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium];
        pinTagBtn.contentTintColor = [NSColor colorWithCalibratedRed:0.45 green:0.72 blue:1.0 alpha:1.0];
        pinTagBtn.frame = NSMakeRect(listW - 120, y - 1, 102, 22);
        pinTagBtn.alignment = NSTextAlignmentRight;
        [_listView addSubview:pinTagBtn];
        y += 26;

        NSMutableArray<StartEntry *> *tagEntries = [NSMutableArray array];
        for (NSString *tagName in [TasklinePrefs pinnedTags]) {
            if (tagName.length > 0) [tagEntries addObject:[StartEntry entryWithTagName:tagName]];
        }
        if (tagEntries.count > 0) {
            _tagGridOriginY = y;
            for (NSUInteger i = 0; i < tagEntries.count; i++) {
                NSRect f = NSMakeRect(gridX + (i % kTileColumns) * kTileW, y + (i / kTileColumns) * kTileH, kTileW, kTileH);
                StartItemView *v = [self addItemViewWithFrame:f entry:tagEntries[i] row:NO];
                [self configureDragForView:v];
                [_tagGridViews addObject:v];
            }
            NSUInteger tagRows = (tagEntries.count + kTileColumns - 1) / kTileColumns;
            y += tagRows * kTileH + 8;
        } else {
            NSTextField *tagHint = [NSTextField wrappingLabelWithString:L(@"Click + Pin Tag to pin Finder tags here.")];
            tagHint.font = [NSFont systemFontOfSize:11];
            tagHint.textColor = [NSColor colorWithWhite:0.65 alpha:1];
            tagHint.frame = NSMakeRect(20, y, listW - 40, 22);
            [_listView addSubview:tagHint];
            y += 26;
        }

        [entries addObjectsFromArray:tagEntries];
        _results = entries;
    } else {
        _results = [self matchesForQuery:query];
        for (NSUInteger i = 0; i < _results.count; i++) {
            [self addItemViewWithFrame:NSMakeRect(8, y, listW - 16, kRowH) entry:_results[i] row:YES];
            y += kRowH;
        }
        if (_results.count == 0) {
            NSTextField *none = [NSTextField labelWithString:L(@"No matching apps")];
            none.font = [NSFont systemFontOfSize:13];
            none.textColor = [NSColor colorWithWhite:0.7 alpha:1];
            none.alignment = NSTextAlignmentCenter;
            none.frame = NSMakeRect(0, y + 40, listW, 20);
            [_listView addSubview:none];
            y += 80;
        } else {
            [self selectIndex:0];
        }
    }

    CGFloat visibleH = _scrollView.contentSize.height;
    _listView.frame = NSMakeRect(0, 0, listW, MAX(visibleH, y));
    [_listView scrollPoint:NSZeroPoint];
}

- (StartItemView *)addItemViewWithFrame:(NSRect)frame entry:(StartEntry *)entry row:(BOOL)row {
    StartItemView *v = [[StartItemView alloc] initWithFrame:frame entry:entry row:row];
    __weak typeof(self) weakSelf = self;
    v.onOpen = ^(StartEntry *e) { [weakSelf openEntry:e]; };
    v.menuProvider = ^NSMenu *(StartEntry *e) { return [weakSelf menuForEntry:e]; };
    [_listView addSubview:v];
    [_resultViews addObject:v];
    return v;
}

- (void)configureDragForView:(StartItemView *)v {
    v.draggable = YES;
    __weak typeof(self) weakSelf = self;
    v.onDragBegan = ^(StartItemView *view, NSPoint windowLoc) { [weakSelf itemDidBeginDrag:view windowLoc:windowLoc]; };
    v.onDragMoved = ^(StartItemView *view, NSPoint windowLoc) { [weakSelf itemDidMoveDrag:view windowLoc:windowLoc]; };
    v.onDragEnded = ^(StartItemView *view) { [weakSelf itemDidEndDrag:view]; };
}

- (NSRect)slotFrameForIndex:(NSUInteger)idx originY:(CGFloat)originY {
    CGFloat gridX = (kStartWidth - kTileColumns * kTileW) / 2.0;
    return NSMakeRect(gridX + (idx % kTileColumns) * kTileW, originY + (idx / kTileColumns) * kTileH, kTileW, kTileH);
}

- (void)itemDidBeginDrag:(StartItemView *)view windowLoc:(NSPoint)windowLoc {
    if ([_startGridViews containsObject:view]) {
        _activeDragGrid = _startGridViews;
        _activeDragOriginY = _startGridOriginY;
    } else if ([_tagGridViews containsObject:view]) {
        _activeDragGrid = _tagGridViews;
        _activeDragOriginY = _tagGridOriginY;
    } else {
        return;
    }
    _dragStartPtInList = [_listView convertPoint:windowLoc fromView:nil];
    _dragInitialOrigin = view.frame.origin;
    [_listView addSubview:view positioned:NSWindowAbove relativeTo:nil];
    view.alphaValue = 0.85;
}

- (void)itemDidMoveDrag:(StartItemView *)view windowLoc:(NSPoint)windowLoc {
    if (!_activeDragGrid) return;
    NSPoint pt = [_listView convertPoint:windowLoc fromView:nil];
    CGFloat dx = pt.x - _dragStartPtInList.x;
    CGFloat dy = pt.y - _dragStartPtInList.y;
    view.frame = NSMakeRect(_dragInitialOrigin.x + dx, _dragInitialOrigin.y + dy, kTileW, kTileH);

    CGFloat gridX = (kStartWidth - kTileColumns * kTileW) / 2.0;
    CGFloat centerX = NSMidX(view.frame);
    CGFloat centerY = NSMidY(view.frame);
    NSInteger col = MAX(0, MIN((NSInteger)kTileColumns - 1, (NSInteger)floor((centerX - gridX) / kTileW)));
    NSInteger maxRow = ((NSInteger)_activeDragGrid.count - 1) / (NSInteger)kTileColumns;
    NSInteger row = MAX(0, MIN(maxRow, (NSInteger)floor((centerY - _activeDragOriginY) / kTileH)));
    NSInteger targetIdx = MAX(0, MIN((NSInteger)_activeDragGrid.count - 1, row * (NSInteger)kTileColumns + col));

    NSInteger currentIdx = [_activeDragGrid indexOfObject:view];
    if (currentIdx != NSNotFound && currentIdx != targetIdx) {
        [_activeDragGrid removeObjectAtIndex:currentIdx];
        [_activeDragGrid insertObject:view atIndex:targetIdx];
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
            ctx.duration = 0.15;
            ctx.allowsImplicitAnimation = YES;
            for (NSUInteger i = 0; i < self->_activeDragGrid.count; i++) {
                StartItemView *item = self->_activeDragGrid[i];
                if (item != view) {
                    item.animator.frame = [self slotFrameForIndex:i originY:self->_activeDragOriginY];
                }
            }
        }];
    }
}

- (void)itemDidEndDrag:(StartItemView *)view {
    if (!_activeDragGrid) return;
    NSMutableArray<StartItemView *> *grid = _activeDragGrid;
    CGFloat originY = _activeDragOriginY;
    _activeDragGrid = nil;

    NSUInteger idx = [grid indexOfObject:view];
    if (idx != NSNotFound) {
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
            ctx.duration = 0.15;
            ctx.allowsImplicitAnimation = YES;
            view.animator.frame = [self slotFrameForIndex:idx originY:originY];
            view.animator.alphaValue = 1.0;
        }];
    } else {
        view.alphaValue = 1.0;
    }

    _suppressPrefsRefresh = YES;
    if (grid == _startGridViews) {
        NSMutableArray<NSString *> *paths = [NSMutableArray arrayWithCapacity:grid.count];
        for (StartItemView *item in grid) {
            if (item.entry.path.length > 0) [paths addObject:[item.entry.path stringByAbbreviatingWithTildeInPath]];
        }
        TasklinePrefs.startItems = paths;
    } else if (grid == _tagGridViews) {
        NSMutableArray<NSString *> *tags = [NSMutableArray arrayWithCapacity:grid.count];
        for (StartItemView *item in grid) {
            if (item.entry.tagName.length > 0) [tags addObject:item.entry.tagName];
        }
        TasklinePrefs.pinnedTags = tags;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_suppressPrefsRefresh = NO;
    });
}

- (void)selectIndex:(NSInteger)idx {
    if (_resultViews.count == 0) return;
    idx = MAX(0, MIN(idx, (NSInteger)_resultViews.count - 1));
    if (_selectedIndex >= 0 && _selectedIndex < (NSInteger)_resultViews.count) {
        _resultViews[_selectedIndex].selected = NO;
    }
    _selectedIndex = idx;
    _resultViews[idx].selected = YES;
    [_listView scrollRectToVisible:NSInsetRect(_resultViews[idx].frame, 0, -6)];
}

#pragma mark Actions

- (void)openEntry:(StartEntry *)entry {
    if (entry.isTag) {
        _searchField.stringValue = @"";
        _activeTag = [entry.tagName copy];
        [self refreshResults];
        return;
    }
    _previousApp = nil;
    [self closeMenu];
    NSURL *url = [NSURL fileURLWithPath:entry.path];
    if (entry.isApp) {
        [[NSWorkspace sharedWorkspace] openApplicationAtURL:url
                                              configuration:[NSWorkspaceOpenConfiguration configuration]
                                          completionHandler:nil];
    } else {
        [[NSWorkspace sharedWorkspace] openURL:url];
    }
}

- (NSMenu *)menuForEntry:(StartEntry *)entry {
    NSMenu *menu = [[NSMenu alloc] init];
    if (entry.isTag) {
        [self addItemTo:menu title:[NSString stringWithFormat:L(@"Open \"%@\""), entry.tagName] action:@selector(menuOpen:) entry:entry];
        [menu addItem:[NSMenuItem separatorItem]];
        NSArray<NSString *> *tags = [TasklinePrefs pinnedTags];
        NSInteger pos = [tags indexOfObject:entry.tagName];
        if (pos != NSNotFound && _searchField.stringValue.length == 0) {
            NSMenuItem *left = [self addItemTo:menu title:L(@"Move Left") action:@selector(menuMoveTagLeft:) entry:entry];
            left.enabled = pos > 0;
            NSMenuItem *right = [self addItemTo:menu title:L(@"Move Right") action:@selector(menuMoveTagRight:) entry:entry];
            right.enabled = pos < (NSInteger)tags.count - 1;
        }
        [self addItemTo:menu title:L(@"Unpin Tag") action:@selector(menuUnpinTag:) entry:entry];
        menu.autoenablesItems = NO;
        return menu;
    }
    [self addItemTo:menu title:L(@"Open") action:@selector(menuOpen:) entry:entry];
    if (entry.isFolder) {
        [self addItemTo:menu title:L(@"Browse in Start") action:@selector(menuBrowseFolder:) entry:entry];
    }
    [self addItemTo:menu title:L(@"Show in Finder") action:@selector(menuReveal:) entry:entry];
    [menu addItem:[NSMenuItem separatorItem]];

    NSArray<NSString *> *items = [TasklinePrefs startItems];
    NSInteger pos = [self indexOfPath:entry.path in:items];
    if (pos == NSNotFound) {
        [self addItemTo:menu title:L(@"Add to Start") action:@selector(menuAddToStart:) entry:entry];
    } else {
        [self addItemTo:menu title:L(@"Remove from Start") action:@selector(menuRemoveFromStart:) entry:entry];
        if (_searchField.stringValue.length == 0) {
            NSMenuItem *left = [self addItemTo:menu title:L(@"Move Left") action:@selector(menuMoveLeft:) entry:entry];
            left.enabled = pos > 0;
            NSMenuItem *right = [self addItemTo:menu title:L(@"Move Right") action:@selector(menuMoveRight:) entry:entry];
            right.enabled = pos < (NSInteger)items.count - 1;
        }
    }
    NSString *bid = [entry bundleId];
    if (bid) {
        BOOL pinned = [[WindowManager sharedManager] isAppPinnedWithBundleId:bid];
        [self addItemTo:menu title:(pinned ? L(@"Unpin from Taskbar") : L(@"Pin to Taskbar"))
                 action:(pinned ? @selector(menuUnpin:) : @selector(menuPin:)) entry:entry];
    }
    menu.autoenablesItems = NO;
    return menu;
}

- (NSMenuItem *)addItemTo:(NSMenu *)menu title:(NSString *)title action:(SEL)action entry:(StartEntry *)entry {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""];
    item.target = self;
    item.representedObject = entry;
    [menu addItem:item];
    return item;
}

- (NSInteger)indexOfPath:(NSString *)path in:(NSArray<NSString *> *)items {
    for (NSUInteger i = 0; i < items.count; i++) {
        if ([[items[i] stringByExpandingTildeInPath] isEqualToString:path]) return (NSInteger)i;
    }
    return NSNotFound;
}

- (void)menuOpen:(NSMenuItem *)sender { [self openEntry:sender.representedObject]; }

- (void)menuReveal:(NSMenuItem *)sender {
    StartEntry *e = sender.representedObject;
    _previousApp = nil;
    [self closeMenu];
    [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:e.path]]];
}

- (void)menuAddToStart:(NSMenuItem *)sender {
    [TasklinePrefs addStartItem:((StartEntry *)sender.representedObject).path];
}

- (void)menuRemoveFromStart:(NSMenuItem *)sender {
    [TasklinePrefs removeStartItem:((StartEntry *)sender.representedObject).path];
}

- (void)moveEntry:(StartEntry *)entry by:(NSInteger)delta {
    NSMutableArray<NSString *> *items = [[TasklinePrefs startItems] mutableCopy];
    NSInteger i = [self indexOfPath:entry.path in:items];
    NSInteger j = i + delta;
    if (i == NSNotFound || j < 0 || j >= (NSInteger)items.count) return;
    [items exchangeObjectAtIndex:i withObjectAtIndex:j];
    TasklinePrefs.startItems = items;
}

- (void)menuMoveLeft:(NSMenuItem *)sender { [self moveEntry:sender.representedObject by:-1]; }
- (void)menuMoveRight:(NSMenuItem *)sender { [self moveEntry:sender.representedObject by:1]; }
- (void)menuPin:(NSMenuItem *)sender { [[WindowManager sharedManager] pinAppWithBundleId:[(StartEntry *)sender.representedObject bundleId]]; }
- (void)menuUnpin:(NSMenuItem *)sender { [[WindowManager sharedManager] unpinAppWithBundleId:[(StartEntry *)sender.representedObject bundleId]]; }

- (void)closeActiveTag:(id)sender {
    _activeTag = nil;
    [self refreshResults];
}

- (void)browseFolderPath:(NSString *)path {
    if (path.length == 0) return;
    if (!_folderStack) _folderStack = [NSMutableArray array];
    _activeTag = nil;
    [_folderStack addObject:path];
    [self refreshResults];
}

- (void)closeActiveFolder:(id)sender {
    if (_folderStack.count > 0) [_folderStack removeLastObject];
    [self refreshResults];
}

- (void)openActiveFolderInFinder:(id)sender {
    NSString *path = _folderStack.lastObject;
    _previousApp = nil;
    [self closeMenu];
    if (path) [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:path]];
}

- (void)menuBrowseFolder:(NSMenuItem *)sender {
    [self browseFolderPath:((StartEntry *)sender.representedObject).path];
}

- (void)pinFolderAction:(id)sender {
    [self closeMenu];
    [NSApp activateIgnoringOtherApps:YES];
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseDirectories = YES;
    panel.canChooseFiles = NO;
    panel.allowsMultipleSelection = YES;
    panel.resolvesAliases = NO;
    panel.prompt = L(@"Pin");
    if ([panel runModal] == NSModalResponseOK) {
        for (NSURL *url in panel.URLs) {
            if (url.path.length > 0) [TasklinePrefs addStartItem:url.path];
        }
    }
}

- (void)moveTag:(NSString *)tagName by:(NSInteger)delta {
    NSMutableArray<NSString *> *tags = [[TasklinePrefs pinnedTags] mutableCopy];
    NSInteger i = [tags indexOfObject:tagName];
    NSInteger j = i + delta;
    if (i == NSNotFound || j < 0 || j >= (NSInteger)tags.count) return;
    [tags exchangeObjectAtIndex:i withObjectAtIndex:j];
    TasklinePrefs.pinnedTags = tags;
}

- (void)menuMoveTagLeft:(NSMenuItem *)sender { [self moveTag:((StartEntry *)sender.representedObject).tagName by:-1]; }
- (void)menuMoveTagRight:(NSMenuItem *)sender { [self moveTag:((StartEntry *)sender.representedObject).tagName by:1]; }
- (void)menuUnpinTag:(NSMenuItem *)sender { [TasklinePrefs unpinTag:((StartEntry *)sender.representedObject).tagName]; }

- (void)showPinTagMenu:(NSButton *)sender {
    NSMenu *menu = [[NSMenu alloc] init];
    NSMutableSet<NSString *> *allTagsSet = [NSMutableSet setWithArray:[FinderTagStore allDiscoveredTags]];
    [allTagsSet addObjectsFromArray:[TasklinePrefs pinnedTags]];
    NSArray<NSString *> *allTags = [[allTagsSet allObjects] sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [a localizedCaseInsensitiveCompare:b];
    }];

    if (allTags.count > 0) {
        for (NSString *tagName in allTags) {
            NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:tagName action:@selector(togglePinTagFromMenu:) keyEquivalent:@""];
            item.target = self;
            item.representedObject = tagName;
            item.state = [TasklinePrefs isTagPinned:tagName] ? NSControlStateValueOn : NSControlStateValueOff;
            item.image = [FinderTagStore tagIconForTag:tagName size:18.0];
            [menu addItem:item];
        }
    } else {
        NSMenuItem *emptyItem = [[NSMenuItem alloc] initWithTitle:L(@"No Finder tags found on apps") action:nil keyEquivalent:@""];
        emptyItem.enabled = NO;
        [menu addItem:emptyItem];
    }

    [menu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *customItem = [[NSMenuItem alloc] initWithTitle:L(@"Pin Custom Tag…") action:@selector(pinCustomTagFromMenu:) keyEquivalent:@""];
    customItem.target = self;
    customItem.image = [NSImage imageWithSystemSymbolName:@"plus" accessibilityDescription:nil];
    [menu addItem:customItem];

    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSHeight(sender.bounds) + 2) inView:sender];
}

- (void)togglePinTagFromMenu:(NSMenuItem *)sender {
    NSString *tagName = sender.representedObject;
    if (tagName.length == 0) return;
    if ([TasklinePrefs isTagPinned:tagName]) {
        [TasklinePrefs unpinTag:tagName];
    } else {
        [TasklinePrefs pinTag:tagName];
    }
}

- (void)pinCustomTagFromMenu:(id)sender {
    [self closeMenu];
    [NSApp activateIgnoringOtherApps:YES];
    NSAlert *alert = [[NSAlert alloc] init];
    alert.alertStyle = NSAlertStyleInformational;
    alert.messageText = L(@"Pin Finder Tag");
    alert.informativeText = L(@"Enter the exact Finder tag name you use on your apps:");
    [alert addButtonWithTitle:L(@"Pin")];
    [alert addButtonWithTitle:L(@"Cancel")];

    NSTextField *input = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 260, 24)];
    input.placeholderString = L(@"e.g. Design, Work, Red");
    alert.accessoryView = input;
    alert.window.initialFirstResponder = input;

    if ([alert runModal] == NSAlertFirstButtonReturn) {
        NSString *tag = [input.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (tag.length > 0) [TasklinePrefs pinTag:tag];
    }
}

- (void)openSettings:(id)sender {
    _previousApp = nil;
    [self closeMenu];
    [[SettingsWindowController sharedController] showWindow:nil];
}

- (void)showPowerMenu:(NSButton *)sender {
    NSMenu *menu = [[NSMenu alloc] init];
    struct { NSString *title; NSString *symbol; SEL action; } items[] = {
        { L(@"Lock Screen"), @"lock.fill", @selector(powerLock:) },
        { L(@"Sleep"), @"moon.fill", @selector(powerSleep:) },
        { L(@"Restart…"), @"arrow.clockwise", @selector(powerRestart:) },
        { L(@"Shut Down…"), @"power", @selector(powerShutDown:) },
    };
    for (size_t i = 0; i < sizeof(items) / sizeof(items[0]); i++) {
        NSMenuItem *it = [[NSMenuItem alloc] initWithTitle:items[i].title action:items[i].action keyEquivalent:@""];
        it.target = self;
        it.image = [NSImage imageWithSystemSymbolName:items[i].symbol accessibilityDescription:nil];
        [menu addItem:it];
    }
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSHeight(sender.bounds) + 4) inView:sender];
}

- (void)powerLock:(id)sender { [self closeMenu]; TLLockScreen(); }
- (void)powerSleep:(id)sender { [self closeMenu]; TLSleep(); }
- (void)powerRestart:(id)sender { _previousApp = nil; [self closeMenu]; TLRestartAfterConfirming(); }
- (void)powerShutDown:(id)sender { _previousApp = nil; [self closeMenu]; TLShutDownAfterConfirming(); }

#pragma mark Search field

- (void)controlTextDidChange:(NSNotification *)note {
    _activeTag = nil;
    [_folderStack removeAllObjects];
    [self refreshResults];
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)command {
    BOOL grid = _searchField.stringValue.length == 0;
    if (grid && (command == @selector(moveLeft:) || command == @selector(moveRight:))) {
        [self selectIndex:(_selectedIndex < 0 ? 0 : _selectedIndex + (command == @selector(moveRight:) ? 1 : -1))];
        return YES;
    }
    if (_selectedIndex < 0 && (command == @selector(moveDown:) || command == @selector(moveUp:))) {
        [self selectIndex:0];
        return YES;
    }
    if (command == @selector(moveDown:)) {
        [self selectIndex:_selectedIndex + (_searchField.stringValue.length == 0 ? (NSInteger)kTileColumns : 1)];
        return YES;
    }
    if (command == @selector(moveUp:)) {
        [self selectIndex:_selectedIndex - (_searchField.stringValue.length == 0 ? (NSInteger)kTileColumns : 1)];
        return YES;
    }
    if (command == @selector(insertNewline:)) {
        if (_selectedIndex >= 0 && _selectedIndex < (NSInteger)_results.count) {
            [self openEntry:_results[_selectedIndex]];
        }
        return YES;
    }
    if (command == @selector(cancelOperation:)) {
        if (_searchField.stringValue.length > 0) {
            _searchField.stringValue = @"";
            [self refreshResults];
        } else if (_activeTag.length > 0) {
            _activeTag = nil;
            [self refreshResults];
        } else if (_folderStack.count > 0) {
            [_folderStack removeLastObject];
            [self refreshResults];
        } else {
            [self closeMenu];
        }
        return YES;
    }
    return NO;
}

@end
