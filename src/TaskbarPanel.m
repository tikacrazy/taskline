#import "TaskbarPanel.h"
#import "TaskbarControls.h"
#import "TaskbarPreviewPanel.h"
#import "TaskbarTrayFlyout.h"
#import "TaskbarOverflowFlyout.h"
#import "TagAppsFlyoutPanel.h"
#import "FinderTagStore.h"
#import "TasklineUI.h"
#import "TasklinePrefs.h"
#import "StartMenuPanel.h"
#import "PowerActions.h"
#import "SettingsWindowController.h"
#import "Localization.h"
#import <Carbon/Carbon.h>
#import <dlfcn.h>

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
    StartMenuPanel *_startPanel;
    TagAppsFlyoutPanel *_tagAppsFlyoutPanel;

    // Auto-hide
    BOOL _autoHidden;
    NSTimer *_autoHideTimer;
    NSTrackingArea *_autoHideTracking;

    BOOL _isDraggingButton;
    TaskbarButton *_draggedButton;
    CGFloat _draggedButtonInitialX;
    CGFloat _draggedStartMouseXInContainer;

    CFAbsoluteTime _lastClickToggleTime;
    CGWindowID _lastClickToggleWindowId;
}
@end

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

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onPrefsChanged:)
                                                     name:TasklinePrefsDidChangeNotification
                                                   object:nil];

        [self applyAutoHideAnimated:NO];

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

- (void)onPrefsChanged:(NSNotification *)note {
    [self rebuildButtons];
    [self applyAutoHideAnimated:YES];
}

- (void)onWindowsUpdated:(NSNotification *)note {
    [self rebuildButtons];
}

- (void)updateLayoutWithScreen:(NSScreen *)screen {
    if (!screen) return;

    NSRect frame = NSMakeRect(screen.frame.origin.x, screen.frame.origin.y, screen.frame.size.width, kTaskbarHeight);
    if (_autoHidden) frame.origin.y -= (kTaskbarHeight - 2.0);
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

    NSMenuItem *prefsItem = [[NSMenuItem alloc] initWithTitle:L(@"Taskline Settings…") action:@selector(openSettings:) keyEquivalent:@","];
    prefsItem.target = self;
    prefsItem.image = MakeSymbolBadgeMenuIcon(@"gearshape.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.45 green:0.50 blue:0.58 alpha:0.90], [NSColor whiteColor]);
    StyleMenuItem(prefsItem, kFont, NO);
    [contextMenu addItem:prefsItem];

    NSMenuItem *groupItem = [[NSMenuItem alloc] initWithTitle:L(@"Group Windows by App") action:@selector(toggleGroupWindows:) keyEquivalent:@""];
    groupItem.target = self;
    groupItem.state = TasklinePrefs.groupWindowsByApp ? NSControlStateValueOn : NSControlStateValueOff;
    groupItem.image = MakeSymbolBadgeMenuIcon(@"square.stack.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.20 green:0.60 blue:0.80 alpha:0.90], [NSColor whiteColor]);
    StyleMenuItem(groupItem, kFont, NO);
    [contextMenu addItem:groupItem];

    NSMenuItem *autoHideItem = [[NSMenuItem alloc] initWithTitle:L(@"Automatically Hide the Taskbar") action:@selector(toggleAutoHideTaskbar:) keyEquivalent:@""];
    autoHideItem.target = self;
    autoHideItem.state = TasklinePrefs.autoHideTaskbar ? NSControlStateValueOn : NSControlStateValueOff;
    autoHideItem.image = MakeSymbolBadgeMenuIcon(@"arrow.down.to.line", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.55 green:0.40 blue:0.80 alpha:0.90], [NSColor whiteColor]);
    StyleMenuItem(autoHideItem, kFont, NO);
    [contextMenu addItem:autoHideItem];

    NSMenuItem *hideOnClickItem = [[NSMenuItem alloc] initWithTitle:L(@"Hide App Instead of Minimize") action:@selector(toggleHideOnTaskbarClick:) keyEquivalent:@""];
    hideOnClickItem.target = self;
    hideOnClickItem.state = TasklinePrefs.hideOnTaskbarClick ? NSControlStateValueOn : NSControlStateValueOff;
    hideOnClickItem.image = MakeSymbolBadgeMenuIcon(@"eye.slash.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.40 green:0.55 blue:0.85 alpha:0.90], [NSColor whiteColor]);
    StyleMenuItem(hideOnClickItem, kFont, NO);
    [contextMenu addItem:hideOnClickItem];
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

    // 6.5 PINNED TAGS (Finder tags submenu)
    NSMenuItem *tagParent = [[NSMenuItem alloc] initWithTitle:L(@"Pinned Tags") action:nil keyEquivalent:@""];
    tagParent.image = MakeSymbolBadgeMenuIcon(@"tag.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.25 green:0.58 blue:0.98 alpha:0.90], [NSColor whiteColor]);
    StyleMenuItem(tagParent, kFont, NO);

    NSMenu *tagSubmenu = [[NSMenu alloc] init];
    NSMutableSet<NSString *> *allTagsSet = [NSMutableSet setWithArray:[FinderTagStore allDiscoveredTags]];
    [allTagsSet addObjectsFromArray:[TasklinePrefs pinnedTags]];
    NSArray<NSString *> *allTags = [[allTagsSet allObjects] sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [a localizedCaseInsensitiveCompare:b];
    }];

    if (allTags.count > 0) {
        for (NSString *tagName in allTags) {
            BOOL isTagPinned = [TasklinePrefs isTagPinned:tagName];
            NSMenuItem *tItem = [[NSMenuItem alloc] initWithTitle:tagName action:@selector(togglePinTagAction:) keyEquivalent:@""];
            tItem.representedObject = tagName;
            tItem.target = self;
            tItem.state = isTagPinned ? NSControlStateValueOn : NSControlStateValueOff;
            tItem.image = [FinderTagStore tagIconForTag:tagName size:20.0];
            StyleMenuItem(tItem, kFont, NO);
            [tagSubmenu addItem:tItem];
        }
    } else {
        NSMenuItem *emptyItem = [[NSMenuItem alloc] initWithTitle:L(@"No Finder tags found on apps") action:nil keyEquivalent:@""];
        emptyItem.enabled = NO;
        StyleMenuItem(emptyItem, kFont, NO);
        [tagSubmenu addItem:emptyItem];
    }

    [tagSubmenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *customTagItem = [[NSMenuItem alloc] initWithTitle:L(@"Pin Custom Tag…") action:@selector(pinCustomTagAction:) keyEquivalent:@""];
    customTagItem.target = self;
    customTagItem.image = MakeSymbolBadgeMenuIcon(@"plus", kCanvas, 20.0, 11.0, [NSColor colorWithCalibratedRed:0.35 green:0.65 blue:0.95 alpha:0.90], [NSColor whiteColor]);
    StyleMenuItem(customTagItem, kFont, NO);
    [tagSubmenu addItem:customTagItem];

    tagParent.submenu = tagSubmenu;
    [contextMenu addItem:tagParent];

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

    NSMenuItem *subRestart = [[NSMenuItem alloc] initWithTitle:L(@"Restart…") action:@selector(actionRestart:) keyEquivalent:@""];
    subRestart.target = self;
    subRestart.image = MakeSymbolBadgeMenuIcon(@"arrow.clockwise", kCanvas, 22.0, 11.0, [NSColor colorWithCalibratedRed:0.20 green:0.65 blue:0.85 alpha:0.85], [NSColor whiteColor]);
    StyleMenuItem(subRestart, kFont, NO);
    [powerSub addItem:subRestart];

    NSMenuItem *subShutdownDialog = [[NSMenuItem alloc] initWithTitle:L(@"Shut Down (60-second countdown)") action:@selector(actionShutDownWithDialog:) keyEquivalent:@""];
    subShutdownDialog.target = self;
    subShutdownDialog.image = MakeSymbolBadgeMenuIcon(@"timer", kCanvas, 22.0, 11.0, [NSColor colorWithCalibratedRed:0.92 green:0.25 blue:0.25 alpha:0.85], [NSColor whiteColor]);
    StyleMenuItem(subShutdownDialog, kFont, NO);
    [powerSub addItem:subShutdownDialog];

    [powerSub addItem:[NSMenuItem separatorItem]];
    NSMenuItem *forceQuitItem = [[NSMenuItem alloc] initWithTitle:L(@"Force-quit blocking apps on Shut Down") action:@selector(toggleForceQuitOnShutdown:) keyEquivalent:@""];
    forceQuitItem.target = self;
    forceQuitItem.state = TasklinePrefs.forceQuitOnShutdown ? NSControlStateValueOn : NSControlStateValueOff;
    StyleMenuItem(forceQuitItem, kFont, NO);
    [powerSub addItem:forceQuitItem];

    powerParent.submenu = powerSub;
    [contextMenu addItem:powerParent];

    // 8. SHUT DOWN (asks for confirmation first)
    NSMenuItem *shutdownItem = [[NSMenuItem alloc] initWithTitle:L(@"Shut Down…") action:@selector(actionShutDown:) keyEquivalent:@""];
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

- (void)toggleGroupWindows:(NSMenuItem *)sender {
    TasklinePrefs.groupWindowsByApp = !TasklinePrefs.groupWindowsByApp;
}

- (void)toggleAutoHideTaskbar:(NSMenuItem *)sender {
    TasklinePrefs.autoHideTaskbar = !TasklinePrefs.autoHideTaskbar;
}

- (void)toggleHideOnTaskbarClick:(NSMenuItem *)sender {
    TasklinePrefs.hideOnTaskbarClick = !TasklinePrefs.hideOnTaskbarClick;
}

- (void)toggleForceQuitOnShutdown:(NSMenuItem *)sender {
    TasklinePrefs.forceQuitOnShutdown = !TasklinePrefs.forceQuitOnShutdown;
}

- (void)togglePinAppAction:(NSMenuItem *)sender {
    NSString *bundleId = sender.representedObject;
    if (bundleId) {
        [[WindowManager sharedManager] unpinAppWithBundleId:bundleId];
    }
}

- (void)togglePinTagAction:(NSMenuItem *)sender {
    NSString *tagName = sender.representedObject;
    if (tagName.length == 0) return;
    if ([TasklinePrefs isTagPinned:tagName]) {
        [TasklinePrefs unpinTag:tagName];
    } else {
        [TasklinePrefs pinTag:tagName];
    }
}

- (void)pinCustomTagAction:(id)sender {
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
        if (tag.length > 0) {
            [TasklinePrefs pinTag:tag];
        }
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

    if (TasklinePrefs.groupWindowsByApp) {
        myWindows = [[self groupWindowsByApp:myWindows] mutableCopy];
    }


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

// One button per app, in the order of each app's first window. Pinned placeholders stay as they are.
- (NSArray<WindowModel *> *)groupWindowsByApp:(NSArray<WindowModel *> *)windows {
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSMutableArray<WindowModel *> *> *groups = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, WindowModel *> *placeholders = [NSMutableDictionary dictionary];
    for (WindowModel *w in windows) {
        NSString *key = w.isPinnedTag ? [@"tag:" stringByAppendingString:w.pinnedTagName ?: @""]
                      : (w.isPinnedPlaceholder ? [@"pin:" stringByAppendingString:w.appBundleId ?: @""]
                                               : (w.appBundleId ?: [NSString stringWithFormat:@"pid:%d", w.pid]));
        if (w.isPinnedPlaceholder || w.isPinnedTag) {
            placeholders[key] = w;
            [order addObject:key];
            continue;
        }
        if (!groups[key]) {
            groups[key] = [NSMutableArray array];
            [order addObject:key];
        }
        [groups[key] addObject:w];
    }
    NSMutableArray<WindowModel *> *out = [NSMutableArray array];
    for (NSString *key in order) {
        if (placeholders[key]) {
            [out addObject:placeholders[key]];
        } else {
            [out addObject:[WindowModel groupModelForWindows:groups[key]]];
        }
    }
    return out;
}

/// The window a click should bring forward. For a group: the next window after the
/// focused one (so repeated clicks cycle through them), else the group's front window.
- (WindowModel *)targetWindowForModel:(WindowModel *)model {
    NSArray<WindowModel *> *members = model.groupedWindows;
    if (members.count == 0) return model;
    for (NSUInteger i = 0; i < members.count; i++) {
        if (members[i].isFocused) {
            return members.count > 1 ? members[(i + 1) % members.count] : members[i];
        }
    }
    for (WindowModel *m in members) {
        if (m.windowRef && model.windowRef && CFEqual(m.windowRef, model.windowRef)) return m;
    }
    return members.firstObject;
}

#pragma mark - Keyboard shortcuts

- (void)activateButtonAtIndex:(NSUInteger)index {
    if (index < _buttonViews.count) {
        [self taskbarButtonClicked:_buttonViews[index]];
    }
}

#pragma mark - Auto-hide

- (NSRect)shownFrame {
    NSScreen *scr = [self currentScreen];
    return NSMakeRect(scr.frame.origin.x, scr.frame.origin.y, scr.frame.size.width, kTaskbarHeight);
}

- (NSRect)hiddenFrame {
    NSRect f = [self shownFrame];
    f.origin.y -= (kTaskbarHeight - 2.0); // leave a 2pt strip to catch the pointer
    return f;
}

- (void)applyAutoHideAnimated:(BOOL)animated {
    if (!_autoHideTracking) {
        _autoHideTracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                         options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
                                                           owner:self userInfo:nil];
        [self.contentView addTrackingArea:_autoHideTracking];
    }
    if (TasklinePrefs.autoHideTaskbar) {
        if (!NSPointInRect([NSEvent mouseLocation], [self shownFrame])) {
            [self setAutoHidden:YES animated:animated];
        }
    } else {
        [_autoHideTimer invalidate];
        [self setAutoHidden:NO animated:animated];
    }
}

- (void)setAutoHidden:(BOOL)hidden animated:(BOOL)animated {
    _autoHidden = hidden;
    NSRect target = hidden ? [self hiddenFrame] : [self shownFrame];
    if (NSEqualRects(self.frame, target)) return;
    if (animated) {
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
            ctx.duration = 0.18;
            [[self animator] setFrame:target display:YES];
        }];
    } else {
        [self setFrame:target display:YES];
    }
}

/// Shows the taskbar now (e.g. for a keyboard shortcut); it hides again once the pointer is away.
- (void)revealTemporarily {
    if (!TasklinePrefs.autoHideTaskbar) return;
    [self setAutoHidden:NO animated:YES];
    [self scheduleAutoHideCheck];
}

- (void)mouseEntered:(NSEvent *)event {
    if (TasklinePrefs.autoHideTaskbar) {
        [_autoHideTimer invalidate];
        [self setAutoHidden:NO animated:YES];
    }
}

- (void)mouseExited:(NSEvent *)event {
    if (TasklinePrefs.autoHideTaskbar) [self scheduleAutoHideCheck];
}

- (void)scheduleAutoHideCheck {
    [_autoHideTimer invalidate];
    __weak typeof(self) weakSelf = self;
    _autoHideTimer = [NSTimer scheduledTimerWithTimeInterval:0.6 repeats:NO block:^(NSTimer *t) {
        [weakSelf autoHideCheck];
    }];
}

- (void)autoHideCheck {
    if (!TasklinePrefs.autoHideTaskbar || _autoHidden) return;
    BOOL busy = NSPointInRect([NSEvent mouseLocation], self.frame) || _isDraggingButton ||
                _startPanel.isVisible || _trayFlyoutPanel.isVisible || _overflowFlyoutPanel.isVisible || _previewPanel.isVisible || _tagAppsFlyoutPanel.isVisible;
    if (busy) {
        [self scheduleAutoHideCheck];
    } else {
        [self setAutoHidden:YES animated:YES];
    }
}

#pragma mark - TaskbarButtonDelegate (Click & Drag Reorder)

- (void)taskbarButtonClicked:(TaskbarButton *)button {
    if (_previewPanel) {
        [_previewPanel hidePreview];
    }
    if (button.windowModel.isPinnedTag) {
        if (!_tagAppsFlyoutPanel) {
            _tagAppsFlyoutPanel = [[TagAppsFlyoutPanel alloc] init];
        }
        [self revealTemporarily];
        [_tagAppsFlyoutPanel toggleAboveView:button onScreen:[self currentScreen] forTag:button.windowModel.pinnedTagName];
        return;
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
    WindowModel *model = button.windowModel;
    WindowModel *target = [self targetWindowForModel:model];
    if (TasklinePrefs.hideOnTaskbarClick) {
        // Instant Hide / Unhide (no Genie/Scale animation)
        if (model.groupedWindows.count <= 1 && target.isFocused && !target.app.isHidden) {
            [target.app hide];
            target.isFocused = NO;
            [[NSNotificationCenter defaultCenter] postNotificationName:WindowManagerDidUpdateWindowsNotification object:nil];
            return;
        }
        [[WindowManager sharedManager] focusWindow:target];
        return;
    }

    // Minimize / Restore with 350ms cooldown so macOS animation doesn't glitch on rapid clicks
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (target.windowId == _lastClickToggleWindowId && (now - _lastClickToggleTime) < 0.35) {
        return;
    }
    if (model.groupedWindows.count <= 1 && target.isFocused && !target.isMinimized) {
        _lastClickToggleWindowId = target.windowId;
        _lastClickToggleTime = now;
        [[WindowManager sharedManager] minimizeWindow:target];
        return;
    }
    _lastClickToggleWindowId = target.windowId;
    _lastClickToggleTime = now;
    [[WindowManager sharedManager] focusWindow:target];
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
        if (b.windowModel.groupedWindows.count > 0) {
            for (WindowModel *m in b.windowModel.groupedWindows) [orderedIds addObject:@(m.windowId)];
        } else {
            [orderedIds addObject:@(b.windowModel.windowId)];
        }
    }
    [[WindowManager sharedManager] reorderWindowsWithIds:orderedIds onScreen:self.screenIndex];
}

#pragma mark - Live Thumbnail Preview (Peek) Delegate

- (void)taskbarButton:(TaskbarButton *)button requestPreviewForWindow:(WindowModel *)window {
    if (_previewDismissTimer) {
        [_previewDismissTimer invalidate];
        _previewDismissTimer = nil;
    }
    if (!window || window.isPinnedPlaceholder || window.isPinnedTag) {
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

// START MENU
- (void)onStartClicked:(id)sender {
    [self toggleStartMenu];
}

- (void)toggleStartMenu {
    if (!_startPanel) {
        _startPanel = [[StartMenuPanel alloc] init];
    }
    [self revealTemporarily];
    [_startPanel toggleAboveView:_startButton onScreen:[self currentScreen]];
}

- (NSScreen *)currentScreen {
    NSArray<NSScreen *> *screens = [NSScreen screens];
    return (_screenIndex < (NSInteger)screens.count) ? screens[_screenIndex] : screens.firstObject;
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

- (void)openSystemSettings:(id)sender {
    [self launchAppWithBundleIdentifier:@"com.apple.systempreferences" fallbackPath:@"/System/Applications/System Settings.app"];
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

#pragma mark - System Power Actions

- (void)actionLockScreen:(id)sender { TLLockScreen(); }
- (void)actionSleep:(id)sender { TLSleep(); }
- (void)actionRestart:(id)sender { TLRestartAfterConfirming(); }
- (void)actionShutDown:(id)sender { TLShutDownAfterConfirming(); }
- (void)actionShutDownWithDialog:(id)sender { SendSystemAppleEvent(kAEShowShutdownDialog); }

- (void)openSettings:(id)sender {
    [[SettingsWindowController sharedController] showWindow:nil];
}

@end
