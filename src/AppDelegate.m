#import "AppDelegate.h"
#import "AppLanguage.h"
#import "Localization.h"
#import "TaskbarPanel.h"
#import "WindowManager.h"
#import "TasklinePrefs.h"
#import "HotkeyManager.h"
#import "UpdateChecker.h"
#import "SettingsWindowController.h"
#import "SwitcherController.h"
#import <Carbon/Carbon.h>

// Remember the Dock as it was before Taskline changed it, and whether Taskline put it back on quit.
static NSString * const kOriginalDockAutohideKey = @"TasklineOriginalDockAutohide";
static NSString * const kDockRestoredOnQuitKey = @"TasklineDockRestoredOnQuit";
static NSString * const kDockStateBeforeRestoreKey = @"TasklineDockStateBeforeRestore";

@interface AppDelegate () <NSMenuDelegate> {
    NSStatusItem *_statusItem;
    NSTimer *_permissionTimer;
    NSMenu *_menu;
    NSMutableArray<TaskbarPanel *> *_taskbarPanels;
    BOOL _isTaskbarVisible;
    UpdateChecker *_updateChecker;
    BOOL _isPoweringOff;
    BOOL _taskbarSetting; // TasklinePrefs.showTaskbar as last applied
}
@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification {
    // Allow a single instance (older builds could be launched by both a LaunchAgent and a Login Item)
    pid_t myPid = getpid();
    for (NSRunningApplication *other in [NSRunningApplication runningApplicationsWithBundleIdentifier:[NSBundle mainBundle].bundleIdentifier]) {
        if (other.processIdentifier != myPid && !other.isTerminated) {
            NSLog(@"[Taskline] Another instance is already running (pid %d), exiting.", other.processIdentifier);
            [NSApp terminate:nil];
            return;
        }
    }

    // Run as an accessory app (no extra Dock icon)
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    [WindowManager migrateLaunchAtStartup];

    // On first launch only, hide the macOS Dock and keep it from appearing when the
    // pointer hits the bottom edge, so it doesn't sit on top of the taskbar.
    // After that, respect whatever the user chooses in the menu.
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    _taskbarSetting = TasklinePrefs.showTaskbar;
    if (_taskbarSetting) [self reapplyDockAfterRestoreIfNeeded];
    if (_taskbarSetting && ![defaults boolForKey:@"TasklineDidApplyInitialDockSettings"]) {
        [defaults setBool:[WindowManager isDockAutohideEnabled] forKey:kOriginalDockAutohideKey];
        if (![WindowManager isDockAutohideEnabled]) {
            [WindowManager setDockAutohideEnabled:YES];
        }
        if (![WindowManager isDockHoverDisabled]) {
            [WindowManager setDockHoverDisabled:YES];
        }
        [defaults setBool:YES forKey:@"TasklineDidApplyInitialDockSettings"];
    }

    _isTaskbarVisible = YES;
    _taskbarPanels = [NSMutableArray array];

    // Listen for displays being added, removed or changed
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(screenParametersChanged:)
                                                 name:NSApplicationDidChangeScreenParametersNotification
                                               object:nil];

    // Create a taskbar on every connected display
    [self setupTaskbars];

    // Set up the menu bar icon
    [self setupStatusItem];

    // Start tracking windows once the taskbar has drawn for the first time
    dispatch_async(dispatch_get_main_queue(), ^{
        [[WindowManager sharedManager] startMonitoring];
    });

    [self registerHotkeys];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(prefsChanged:)
                                                 name:TasklinePrefsDidChangeNotification object:nil];
    // AltTab uses the same shortcut: step aside while it runs.
    for (NSNotificationName name in @[NSWorkspaceDidLaunchApplicationNotification, NSWorkspaceDidTerminateApplicationNotification]) {
        [[[NSWorkspace sharedWorkspace] notificationCenter] addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
            NSRunningApplication *app = n.userInfo[NSWorkspaceApplicationKey];
            if ([app.bundleIdentifier isEqualToString:@"com.lwouis.alt-tab-macos"]) [self registerHotkeys];
        }];
    }
    // Don't touch the Dock while the Mac is logging out, restarting or shutting down.
    [[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self selector:@selector(willPowerOff:)
                                                               name:NSWorkspaceWillPowerOffNotification object:nil];

    _updateChecker = [[UpdateChecker alloc] initWithRepository:@"tikacrazy/taskline" defaultsPrefix:@"Taskline"];
    __weak typeof(self) weakSelf = self;
    [SettingsWindowController sharedController].onCheckForUpdates = ^{ [weakSelf checkForUpdates:nil]; };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        AppDelegate *s = weakSelf;
        if (s && TasklinePrefs.checkForUpdatesAutomatically) [s->_updateChecker checkInBackgroundIfDue];
    });

    // Check Accessibility permission
    if (![WindowManager isAccessibilityTrusted]) {
        [WindowManager requestAccessibilityPermissions];
        [self startPermissionPolling];
    }
}

#pragma mark - Dock restore

- (void)willPowerOff:(NSNotification *)note {
    _isPoweringOff = YES;
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    // Skip when the Mac is shutting down or Taskline restarts itself (for a new language).
    if (_isPoweringOff || AppLanguage.isRelaunching || !TasklinePrefs.restoreDockOnQuit || !TasklinePrefs.showTaskbar) return;
    [self restoreDock];
}

/// Puts the Dock back the way it was before Taskline changed it.
- (void)restoreDock {
    BOOL autohide = [WindowManager isDockAutohideEnabled];
    BOOL blocked = [WindowManager isDockHoverDisabled];
    if (!blocked) return; // nothing of Taskline's to undo
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setObject:@{@"autohide": @(autohide), @"blocked": @(blocked)} forKey:kDockStateBeforeRestoreKey];
    [d setBool:YES forKey:kDockRestoredOnQuitKey];
    [d synchronize];
    [WindowManager setDockAutohide:[d boolForKey:kOriginalDockAutohideKey] hoverBlocked:NO];
    NSLog(@"[Taskline] Restored the Dock.");
}

- (void)reapplyDockAfterRestoreIfNeeded {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if (![d boolForKey:kDockRestoredOnQuitKey]) return;
    NSDictionary *state = [d dictionaryForKey:kDockStateBeforeRestoreKey];
    [d removeObjectForKey:kDockRestoredOnQuitKey];
    [d removeObjectForKey:kDockStateBeforeRestoreKey];
    if (state) {
        [WindowManager setDockAutohide:[state[@"autohide"] boolValue] hoverBlocked:[state[@"blocked"] boolValue]];
    }
}

#pragma mark - Keyboard shortcuts

- (void)prefsChanged:(NSNotification *)note {
    if (_taskbarSetting != TasklinePrefs.showTaskbar) {
        _taskbarSetting = TasklinePrefs.showTaskbar;
        _isTaskbarVisible = YES;
        if (_taskbarSetting) [self reapplyDockAfterRestoreIfNeeded];
        else [self restoreDock];
        [self setupTaskbars];
    }
    [self registerHotkeys];
}

- (TaskbarPanel *)panelUnderPointer {
    NSPoint p = [NSEvent mouseLocation];
    NSArray<NSScreen *> *screens = [NSScreen screens];
    for (TaskbarPanel *panel in _taskbarPanels) {
        if (panel.screenIndex < (NSInteger)screens.count && NSPointInRect(p, screens[panel.screenIndex].frame)) return panel;
    }
    return _taskbarPanels.firstObject;
}

- (void)registerHotkeys {
    HotkeyManager *hk = [HotkeyManager shared];
    [hk unregisterAll];
    [[SwitcherController shared] registerShortcuts];
    if (!TasklinePrefs.keyboardShortcutsEnabled) return;

    NSEventModifierFlags mods = NSEventModifierFlagControl | NSEventModifierFlagOption;
    const UInt32 digitKeys[] = { kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                                 kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9 };
    __weak typeof(self) weakSelf = self;
    NSMutableArray<NSString *> *failed = [NSMutableArray array];
    for (NSUInteger i = 0; i < 9; i++) {
        if (![hk registerKeyCode:digitKeys[i] modifiers:mods handler:^{ [[weakSelf panelUnderPointer] activateButtonAtIndex:i]; }]) {
            [failed addObject:[HotkeyManager displayStringForKeyCode:digitKeys[i] modifiers:mods]];
        }
    }
    if (![hk registerKeyCode:kVK_ANSI_S modifiers:mods handler:^{ [[weakSelf panelUnderPointer] toggleStartMenu]; }]) [failed addObject:@"⌃⌥S"];
    if (![hk registerKeyCode:kVK_ANSI_D modifiers:mods handler:^{ [[WindowManager sharedManager] toggleShowDesktop]; }]) [failed addObject:@"⌃⌥D"];
    if (![hk registerKeyCode:kVK_ANSI_T modifiers:mods handler:^{ [weakSelf toggleTaskbars:nil]; }]) [failed addObject:@"⌃⌥T"];
    if (failed.count > 0) {
        NSLog(@"[Taskline] These shortcuts are used by another app: %@", [failed componentsJoinedByString:@" "]);
    } else {
        NSLog(@"[Taskline] Keyboard shortcuts registered.");
    }
}

#pragma mark - Displays

- (void)screenParametersChanged:(NSNotification *)note {
    [self setupTaskbars];
}

- (void)setupTaskbars {
    // Tear down existing taskbars
    for (TaskbarPanel *p in _taskbarPanels) {
        [p hideTaskbar];
        [p close];
    }
    [_taskbarPanels removeAllObjects];
    if (!TasklinePrefs.showTaskbar) return;

    NSArray<NSScreen *> *screens = [NSScreen screens];
    NSLog(@"[AppDelegate] Found %lu connected display(s).", (unsigned long)screens.count);
    for (NSUInteger i = 0; i < screens.count; i++) {
        NSScreen *scr = screens[i];
        NSLog(@"[AppDelegate] Display %lu: frame=%@", (unsigned long)i, NSStringFromRect(scr.frame));
        TaskbarPanel *panel = [[TaskbarPanel alloc] initWithScreen:scr screenIndex:(NSInteger)i];
        [_taskbarPanels addObject:panel];
        if (_isTaskbarVisible) {
            [panel showTaskbar];
        }
    }
}

- (void)setupStatusItem {
    _statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSSquareStatusItemLength];
    NSImage *icon = [NSImage imageWithSystemSymbolName:@"square.split.bottomhalf.filled" accessibilityDescription:@"Taskline"];
    if (!icon) {
        icon = [NSImage imageWithSystemSymbolName:@"dock.rectangle" accessibilityDescription:@"Taskline"];
    }
    if (icon) {
        [icon setTemplate:YES];
        _statusItem.button.image = icon;
    } else {
        _statusItem.button.title = @"🪟";
    }

    _menu = [[NSMenu alloc] init];
    _menu.delegate = self;
    [self rebuildMenu];
    _statusItem.menu = _menu;
}

static inline NSImage *MakeAppMenuBadgeIcon(NSString *symbolName, CGFloat canvasSize, CGFloat badgeSize, CGFloat pointSize, NSColor *bgColor, NSColor *tintColor) {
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

static inline void StyleAppMenuItem(NSMenuItem *item, CGFloat fontSize, BOOL isBold) {
    if (!item || !item.title) return;
    NSFont *font = isBold ? [NSFont boldSystemFontOfSize:fontSize] : [NSFont systemFontOfSize:fontSize weight:NSFontWeightMedium];
    item.attributedTitle = [[NSAttributedString alloc] initWithString:item.title attributes:@{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: [NSColor labelColor]
    }];
}

- (void)menuWillOpen:(NSMenu *)menu {
    [self rebuildMenu];
}

- (void)rebuildMenu {
    [_menu removeAllItems];

    const CGFloat kCanvas = 28.0;
    const CGFloat kBadge = 24.0;
    const CGFloat kFont = 13.5;

    NSMenuItem *titleItem = [[NSMenuItem alloc] initWithTitle:@"Taskline" action:nil keyEquivalent:@""];
    NSString *version = [NSBundle mainBundle].infoDictionary[@"CFBundleShortVersionString"] ?: @"";
    titleItem.attributedTitle = [[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"TASKLINE %@", version]
                                                                attributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:11.5 weight:NSFontWeightBold],
        NSForegroundColorAttributeName: [NSColor secondaryLabelColor]
    }];
    titleItem.enabled = NO;
    [_menu addItem:titleItem];

    [_menu addItem:[NSMenuItem separatorItem]];

    // Display info
    NSArray<NSScreen *> *screens = [NSScreen screens];
    NSString *screenCountStr = [NSString stringWithFormat:L(@"Showing on %lu display(s)"), (unsigned long)screens.count];
    NSMenuItem *scrInfoItem = [[NSMenuItem alloc] initWithTitle:screenCountStr action:nil keyEquivalent:@""];
    scrInfoItem.image = MakeAppMenuBadgeIcon(@"display.2", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.35 green:0.45 blue:0.95 alpha:0.90], [NSColor whiteColor]);
    scrInfoItem.enabled = NO;
    StyleAppMenuItem(scrInfoItem, kFont, NO);
    [_menu addItem:scrInfoItem];

    // Button style
    NSMenuItem *styleMenuParent = [[NSMenuItem alloc] initWithTitle:L(@"Button Style") action:nil keyEquivalent:@""];
    styleMenuParent.image = MakeAppMenuBadgeIcon(@"rectangle.split.3x1", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.30 green:0.65 blue:0.60 alpha:0.90], [NSColor whiteColor]);
    StyleAppMenuItem(styleMenuParent, kFont, NO);

    NSMenu *styleSubmenu = [[NSMenu alloc] init];
    TaskbarButtonStyle curStyle = (TaskbarButtonStyle)[[NSUserDefaults standardUserDefaults] integerForKey:@"TasklineButtonStyle"];

    NSMenuItem *iconOnlyItem = [[NSMenuItem alloc] initWithTitle:L(@"Large Icons Only") action:@selector(selectStyle:) keyEquivalent:@""];
    iconOnlyItem.target = self;
    iconOnlyItem.tag = TaskbarButtonStyleIconOnly;
    iconOnlyItem.state = (curStyle == TaskbarButtonStyleIconOnly) ? NSControlStateValueOn : NSControlStateValueOff;
    StyleAppMenuItem(iconOnlyItem, kFont, NO);
    [styleSubmenu addItem:iconOnlyItem];

    NSMenuItem *shortTitleItem = [[NSMenuItem alloc] initWithTitle:L(@"Icons with Short Titles") action:@selector(selectStyle:) keyEquivalent:@""];
    shortTitleItem.target = self;
    shortTitleItem.tag = TaskbarButtonStyleShortTitle;
    shortTitleItem.state = (curStyle == TaskbarButtonStyleShortTitle) ? NSControlStateValueOn : NSControlStateValueOff;
    StyleAppMenuItem(shortTitleItem, kFont, NO);
    [styleSubmenu addItem:shortTitleItem];

    styleMenuParent.submenu = styleSubmenu;
    [_menu addItem:styleMenuParent];

    [_menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *toggleItem = [[NSMenuItem alloc] initWithTitle:L(@"Show / Hide Taskbar") action:@selector(toggleTaskbars:) keyEquivalent:@"t"];
    toggleItem.target = self;
    toggleItem.image = MakeAppMenuBadgeIcon(@"eye.slash", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.55 green:0.40 blue:0.80 alpha:0.90], [NSColor whiteColor]);
    StyleAppMenuItem(toggleItem, kFont, NO);
    [_menu addItem:toggleItem];

    NSMenuItem *dockToggle = [[NSMenuItem alloc] initWithTitle:L(@"Automatically Hide the Dock") action:@selector(toggleDockAutohide:) keyEquivalent:@""];
    dockToggle.target = self;
    dockToggle.state = [WindowManager isDockAutohideEnabled] ? NSControlStateValueOn : NSControlStateValueOff;
    dockToggle.image = MakeAppMenuBadgeIcon(@"dock.rectangle", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.25 green:0.55 blue:0.90 alpha:0.90], [NSColor whiteColor]);
    StyleAppMenuItem(dockToggle, kFont, NO);
    [_menu addItem:dockToggle];

    BOOL hoverDisabled = [WindowManager isDockHoverDisabled];
    NSMenuItem *hoverToggle = [[NSMenuItem alloc] initWithTitle:L(@"Keep the Dock from Appearing on Hover") action:@selector(toggleDockHoverDisabled:) keyEquivalent:@""];
    hoverToggle.target = self;
    hoverToggle.state = hoverDisabled ? NSControlStateValueOn : NSControlStateValueOff;
    hoverToggle.image = MakeAppMenuBadgeIcon(@"hand.raised.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.95 green:0.60 blue:0.20 alpha:0.90], [NSColor whiteColor]);
    StyleAppMenuItem(hoverToggle, kFont, NO);
    [_menu addItem:hoverToggle];

    BOOL isStartup = [WindowManager isLaunchAtStartupEnabled];
    NSMenuItem *startupItem = [[NSMenuItem alloc] initWithTitle:L(@"Launch at Login") action:@selector(toggleLaunchAtStartup:) keyEquivalent:@""];
    startupItem.target = self;
    startupItem.state = isStartup ? NSControlStateValueOn : NSControlStateValueOff;
    startupItem.image = MakeAppMenuBadgeIcon(@"bolt.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.25 green:0.75 blue:0.45 alpha:0.90], [NSColor whiteColor]);
    StyleAppMenuItem(startupItem, kFont, NO);
    [_menu addItem:startupItem];

    [_menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *permItem = [[NSMenuItem alloc] initWithTitle:L(@"Grant Accessibility Permission…") action:@selector(openAccessibilityPerm:) keyEquivalent:@""];
    permItem.target = self;
    permItem.image = MakeAppMenuBadgeIcon(@"checkmark.shield.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.35 green:0.65 blue:0.85 alpha:0.90], [NSColor whiteColor]);
    StyleAppMenuItem(permItem, kFont, NO);
    [_menu addItem:permItem];

    NSMenuItem *settingsItem = [[NSMenuItem alloc] initWithTitle:L(@"Taskline Settings…") action:@selector(showSettings:) keyEquivalent:@","];
    settingsItem.target = self;
    settingsItem.image = MakeAppMenuBadgeIcon(@"gearshape.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.45 green:0.50 blue:0.58 alpha:0.90], [NSColor whiteColor]);
    StyleAppMenuItem(settingsItem, kFont, NO);
    [_menu addItem:settingsItem];

    NSMenuItem *updatesItem = [[NSMenuItem alloc] initWithTitle:L(@"Check for Updates…") action:@selector(checkForUpdates:) keyEquivalent:@""];
    updatesItem.target = self;
    updatesItem.image = MakeAppMenuBadgeIcon(@"arrow.down.circle.fill", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.25 green:0.75 blue:0.45 alpha:0.90], [NSColor whiteColor]);
    StyleAppMenuItem(updatesItem, kFont, NO);
    [_menu addItem:updatesItem];

    NSMenuItem *aboutItem = [[NSMenuItem alloc] initWithTitle:L(@"About Taskline") action:@selector(showAbout:) keyEquivalent:@""];
    aboutItem.target = self;
    aboutItem.image = MakeAppMenuBadgeIcon(@"info", kCanvas, kBadge, 12.0, [NSColor colorWithCalibratedRed:0.45 green:0.50 blue:0.60 alpha:0.90], [NSColor whiteColor]);
    StyleAppMenuItem(aboutItem, kFont, NO);
    [_menu addItem:aboutItem];

    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:L(@"Quit Taskline") action:@selector(quitApp:) keyEquivalent:@"q"];
    quitItem.target = self;
    quitItem.image = MakeAppMenuBadgeIcon(@"xmark", kCanvas, 22.0, 11.0, [NSColor colorWithCalibratedRed:0.75 green:0.25 blue:0.25 alpha:0.85], [NSColor whiteColor]);
    StyleAppMenuItem(quitItem, kFont, NO);
    [_menu addItem:quitItem];
}

- (void)selectStyle:(NSMenuItem *)sender {
    TaskbarButtonStyle style = (TaskbarButtonStyle)sender.tag;
    [[NSUserDefaults standardUserDefaults] setInteger:style forKey:@"TasklineButtonStyle"];
    for (TaskbarPanel *p in _taskbarPanels) {
        p.currentButtonStyle = style;
    }
}

- (void)toggleTaskbars:(id)sender {
    if (!TasklinePrefs.showTaskbar) {
        TasklinePrefs.showTaskbar = YES;
        return;
    }
    _isTaskbarVisible = !_isTaskbarVisible;
    for (TaskbarPanel *p in _taskbarPanels) {
        if (_isTaskbarVisible) {
            [p showTaskbar];
        } else {
            [p hideTaskbar];
        }
    }
}

- (void)toggleDockAutohide:(NSMenuItem *)sender {
    BOOL current = [WindowManager isDockAutohideEnabled];
    [WindowManager setDockAutohideEnabled:!current];
    sender.state = !current ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)toggleDockHoverDisabled:(NSMenuItem *)sender {
    BOOL current = [WindowManager isDockHoverDisabled];
    [WindowManager setDockHoverDisabled:!current];
    sender.state = !current ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)toggleLaunchAtStartup:(NSMenuItem *)sender {
    BOOL current = [WindowManager isLaunchAtStartupEnabled];
    [WindowManager setLaunchAtStartupEnabled:!current];
    sender.state = !current ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)startPermissionPolling {
    if (_permissionTimer) return;
    _permissionTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer * _Nonnull timer) {
        if ([WindowManager isAccessibilityTrusted]) {
            NSLog(@"[Taskline] Accessibility permission granted.");
            [[WindowManager sharedManager] startMonitoring];
            [[WindowManager sharedManager] updateWindows];
            [self registerHotkeys]; // ⌘⇥ needs the permission
            for (TaskbarPanel *p in self->_taskbarPanels) {
                [p rebuildButtons];
            }
            [timer invalidate];
            self->_permissionTimer = nil;
        }
    }];
}

- (void)openAccessibilityPerm:(id)sender {
    [WindowManager requestAccessibilityPermissions];
    NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"];
    [[NSWorkspace sharedWorkspace] openURL:url];
    [self startPermissionPolling];
}

- (void)showSettings:(id)sender {
    [[SettingsWindowController sharedController] showWindow:nil];
}

- (void)checkForUpdates:(id)sender {
    [_updateChecker checkNow];
}

- (void)showAbout:(id)sender {
    [NSApp activateIgnoringOtherApps:YES];
    [NSApp orderFrontStandardAboutPanelWithOptions:@{
        NSAboutPanelOptionCredits: [[NSAttributedString alloc] initWithString:L(@"A Windows-style taskbar for macOS.\nFree and open source (MIT).\ngithub.com/tikacrazy/taskline")
                                                                   attributes:@{
            NSFontAttributeName: [NSFont systemFontOfSize:11],
            NSForegroundColorAttributeName: [NSColor secondaryLabelColor]
        }]
    }];
}

- (void)quitApp:(id)sender {
    for (TaskbarPanel *p in _taskbarPanels) {
        [p hideTaskbar];
    }
    [NSApp terminate:nil];
}

@end
