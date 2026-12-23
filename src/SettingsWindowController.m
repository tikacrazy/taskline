#import "SettingsWindowController.h"
#import "TasklinePrefs.h"
#import "TasklineUI.h"
#import "WindowManager.h"
#import "Localization.h"
#import "SettingsKit.h"
#import "AppLanguage.h"
#import "SwitcherController.h"
#import "HotkeyManager.h"
#import <Carbon/Carbon.h>

@interface SettingsWindowController () <NSWindowDelegate, NSMenuDelegate>
@end

@implementation SettingsWindowController {
    NSSwitch *_launchAtLogin;
    NSSwitch *_checkUpdates;
    NSPopUpButton *_buttonStyle;
    NSSwitch *_groupWindows;
    NSSwitch *_autoHideTaskbar;
    NSSwitch *_hideOnClick;
    NSSwitch *_shortcuts;
    NSSwitch *_dockAutohide;
    NSSwitch *_dockHover;
    NSSwitch *_restoreDock;
    NSSwitch *_forceQuitOnShutdown;
    NSSwitch *_showTaskbar;
    NSSwitch *_switcher;
    NSPopUpButton *_switcherShortcut;
    NSPopUpButton *_switcherStyle;
    NSSwitch *_switcherScreen;
    NSSwitch *_switcherMinimized;
    NSPopUpButton *_switcherIgnored;
    NSButton *_switcherPictures;
}

+ (instancetype)sharedController {
    static SettingsWindowController *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[SettingsWindowController alloc] init]; });
    return instance;
}

- (instancetype)init {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 560, 600)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskFullSizeContentView
                                                     backing:NSBackingStoreBuffered
                                                       defer:YES];
    window.title = L(@"Taskline Settings");
    window.titlebarAppearsTransparent = YES;
    window.titleVisibility = NSWindowTitleHidden;
    window.movableByWindowBackground = YES;
    window.releasedWhenClosed = NO;
    self = [super initWithWindow:window];
    if (self) {
        window.delegate = self;
        [self buildUI];
    }
    return self;
}

- (NSSwitch *)switchFor:(SEL)action {
    return [SettingsKit switchWithTarget:self action:action];
}

- (NSView *)shortcutRow:(NSString *)title keys:(NSArray<NSString *> *)keys {
    return [SettingsKit rowWithTitle:title subtitle:nil control:[SettingsKit keycaps:keys]];
}

- (void)buildUI {
    NSString *version = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"";

    _launchAtLogin = [self switchFor:@selector(toggleLaunchAtLogin:)];
    _checkUpdates = [self switchFor:@selector(toggleUpdates:)];
    NSButton *checkNow = [NSButton buttonWithTitle:L(@"Check Now") target:self action:@selector(checkNow:)];

    _buttonStyle = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [_buttonStyle addItemsWithTitles:@[L(@"Large Icons Only"), L(@"Icons with Short Titles")]];
    _buttonStyle.target = self;
    _buttonStyle.action = @selector(changeButtonStyle:);
    _groupWindows = [self switchFor:@selector(toggleGroup:)];
    _autoHideTaskbar = [self switchFor:@selector(toggleAutoHide:)];
    _hideOnClick = [self switchFor:@selector(toggleHideOnClick:)];

    _showTaskbar = [self switchFor:@selector(toggleShowTaskbar:)];

    _switcher = [self switchFor:@selector(toggleSwitcher:)];
    _switcherShortcut = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [_switcherShortcut addItemsWithTitles:[SwitcherController shortcutNames]];
    _switcherShortcut.target = self;
    _switcherShortcut.action = @selector(changeSwitcherShortcut:);
    _switcherStyle = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [_switcherStyle addItemsWithTitles:@[L(@"Thumbnails"), L(@"App Icons"), L(@"Titles")]];
    _switcherStyle.target = self;
    _switcherStyle.action = @selector(changeSwitcherStyle:);
    _switcherScreen = [self switchFor:@selector(toggleSwitcherScreen:)];
    _switcherMinimized = [self switchFor:@selector(toggleSwitcherMinimized:)];
    _switcherIgnored = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    _switcherIgnored.menu.delegate = self;
    [_switcherIgnored addItemWithTitle:L(@"Choose…")];
    _switcherPictures = [NSButton buttonWithTitle:L(@"Turn On…") target:self action:@selector(allowPictures:)];

    _shortcuts = [self switchFor:@selector(toggleShortcuts:)];

    _dockAutohide = [self switchFor:@selector(toggleDockAutohide:)];
    _dockHover = [self switchFor:@selector(toggleDockHover:)];
    _restoreDock = [self switchFor:@selector(toggleRestoreDock:)];
    _forceQuitOnShutdown = [self switchFor:@selector(toggleForceQuitOnShutdown:)];

    NSButton *resetStart = [NSButton buttonWithTitle:L(@"Reset Start Menu") target:self action:@selector(resetStartMenu:)];

    NSArray<NSView *> *views = @[
        [SettingsKit headerWithTitle:@"Taskline" subtitle:L(@"A Windows-style taskbar for macOS")],

        [SettingsKit sectionTitle:L(@"General") symbol:@"gearshape.fill" color:[NSColor systemGrayColor]],
        [SettingsKit cardWithRows:@[
            [SettingsKit rowWithTitle:L(@"Language") subtitle:nil control:[AppLanguage popUpButton]],
            [SettingsKit rowWithTitle:L(@"Launch at login") subtitle:nil control:_launchAtLogin],
            [SettingsKit rowWithTitle:L(@"Force-quit blocking apps on Shut Down")
                             subtitle:L(@"Closes background apps so macOS won't pause to ask")
                              control:_forceQuitOnShutdown],
            [SettingsKit rowWithTitle:L(@"Check for updates automatically") subtitle:nil control:_checkUpdates],
            [SettingsKit rowWithTitle:[NSString stringWithFormat:L(@"Version %@"), version] subtitle:nil control:checkNow],
        ]],

        [SettingsKit sectionTitle:L(@"Taskbar") symbol:@"menubar.dock.rectangle" color:[NSColor systemBlueColor]],
        [SettingsKit cardWithRows:@[
            [SettingsKit rowWithTitle:L(@"Show the taskbar")
                             subtitle:L(@"Turn off to use only the window switcher; the Dock comes back")
                              control:_showTaskbar],
            [SettingsKit rowWithTitle:L(@"Button Style") subtitle:nil control:_buttonStyle],
            [SettingsKit rowWithTitle:L(@"Group windows of the same app into one button") subtitle:nil control:_groupWindows],
            [SettingsKit rowWithTitle:L(@"Automatically hide the taskbar") subtitle:nil control:_autoHideTaskbar],
            [SettingsKit rowWithTitle:L(@"Hide app instead of minimizing on click")
                             subtitle:L(@"Instant hide/unhide with no animation; off minimizes each window")
                              control:_hideOnClick],
        ]],

        [SettingsKit sectionTitle:L(@"Window Switcher") symbol:@"rectangle.on.rectangle" color:[NSColor systemGreenColor]],
        [SettingsKit cardWithRows:@[
            [SettingsKit rowWithTitle:L(@"Switch windows with the keyboard")
                             subtitle:L(@"Hold ⌥, press ⇥ to move, let go to switch. If AltTab is running, Taskline leaves ⌥⇥ to it.")
                              control:_switcher],
            [SettingsKit rowWithTitle:L(@"Shortcut") subtitle:nil control:_switcherShortcut],
            [SettingsKit rowWithTitle:L(@"Style") subtitle:nil control:_switcherStyle],
            [SettingsKit rowWithTitle:L(@"Window thumbnails")
                             subtitle:L(@"Needs Screen Recording access; without it the switcher shows app icons. Pictures stay in memory and are never saved.")
                              control:_switcherPictures],
            [SettingsKit rowWithTitle:L(@"Only windows on the display with the pointer") subtitle:nil control:_switcherScreen],
            [SettingsKit rowWithTitle:L(@"Include minimized windows and hidden apps") subtitle:nil control:_switcherMinimized],
            [SettingsKit rowWithTitle:L(@"Apps to skip") subtitle:nil control:_switcherIgnored],
            [self shortcutRow:L(@"Windows of the current app") keys:@[@"⌥", [HotkeyManager displayStringForKeyCode:kVK_ANSI_Grave modifiers:0]]],
            [self shortcutRow:L(@"Search windows") keys:@[@"S"]],
            [self shortcutRow:L(@"Close, minimize, full screen") keys:@[@"W", @"M", @"F"]],
            [self shortcutRow:L(@"Hide or quit the app") keys:@[@"H", @"Q"]],
        ]],

        [SettingsKit sectionTitle:L(@"Keyboard Shortcuts") symbol:@"keyboard.fill" color:[NSColor systemPurpleColor]],
        [SettingsKit cardWithRows:@[
            [SettingsKit rowWithTitle:L(@"Enable keyboard shortcuts") subtitle:nil control:_shortcuts],
            [self shortcutRow:L(@"Switch to taskbar button 1 to 9") keys:@[@"⌃", @"⌥", @"1 … 9"]],
            [self shortcutRow:L(@"Open the Start menu") keys:@[@"⌃", @"⌥", @"S"]],
            [self shortcutRow:L(@"Show the desktop") keys:@[@"⌃", @"⌥", @"D"]],
            [self shortcutRow:L(@"Show or hide the taskbar") keys:@[@"⌃", @"⌥", @"T"]],
        ]],

        [SettingsKit sectionTitle:L(@"Dock") symbol:@"dock.rectangle" color:[NSColor systemTealColor]],
        [SettingsKit cardWithRows:@[
            [SettingsKit rowWithTitle:L(@"Automatically hide the Dock") subtitle:nil control:_dockAutohide],
            [SettingsKit rowWithTitle:L(@"Keep the Dock from appearing on hover") subtitle:nil control:_dockHover],
            [SettingsKit rowWithTitle:L(@"Restore the Dock when Taskline quits")
                             subtitle:L(@"When you quit Taskline, the Dock goes back to how it was before Taskline changed it. It is hidden again the next time Taskline starts.")
                              control:_restoreDock],
        ]],

        [SettingsKit sectionTitle:L(@"Start Menu") symbol:@"square.grid.2x2.fill" color:[NSColor systemOrangeColor]],
        [SettingsKit cardWithRows:@[
            [SettingsKit rowWithTitle:L(@"Right-click items in the Start menu to add, remove or move them.")
                             subtitle:nil
                              control:resetStart],
        ]],
    ];
    [SettingsKit installForm:[SettingsKit formWithViews:views width:560] inWindow:self.window];
}

- (void)refresh {
    _launchAtLogin.state = [WindowManager isLaunchAtStartupEnabled];
    _checkUpdates.state = TasklinePrefs.checkForUpdatesAutomatically;
    [_buttonStyle selectItemAtIndex:([[NSUserDefaults standardUserDefaults] integerForKey:@"TasklineButtonStyle"] == TaskbarButtonStyleIconOnly ? 0 : 1)];
    _groupWindows.state = TasklinePrefs.groupWindowsByApp;
    _autoHideTaskbar.state = TasklinePrefs.autoHideTaskbar;
    _hideOnClick.state = TasklinePrefs.hideOnTaskbarClick;
    _showTaskbar.state = TasklinePrefs.showTaskbar;
    _switcher.state = TasklinePrefs.switcherEnabled;
    [_switcherShortcut selectItemAtIndex:TasklinePrefs.switcherShortcut];
    [_switcherStyle selectItemAtIndex:TasklinePrefs.switcherStyle];
    _switcherScreen.state = TasklinePrefs.switcherCurrentScreenOnly;
    _switcherMinimized.state = TasklinePrefs.switcherShowsMinimizedAndHidden;
    BOOL pictures = CGPreflightScreenCaptureAccess();
    _switcherPictures.title = pictures ? L(@"On") : L(@"Turn On…");
    _switcherPictures.enabled = !pictures;
    _shortcuts.state = TasklinePrefs.keyboardShortcutsEnabled;
    _dockAutohide.state = [WindowManager isDockAutohideEnabled];
    _dockHover.state = [WindowManager isDockHoverDisabled];
    _restoreDock.state = TasklinePrefs.restoreDockOnQuit;
    _forceQuitOnShutdown.state = TasklinePrefs.forceQuitOnShutdown;
}

- (void)showWindow:(id)sender {
    [self refresh];
    if (!self.window.isVisible) [self.window center];
    [NSApp activateIgnoringOtherApps:YES];
    [super showWindow:sender];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)windowDidBecomeKey:(NSNotification *)notification {
    [self refresh];
}

#pragma mark Actions

- (void)toggleLaunchAtLogin:(NSSwitch *)sender { [WindowManager setLaunchAtStartupEnabled:sender.state == NSControlStateValueOn]; [self refresh]; }
- (void)toggleUpdates:(NSSwitch *)sender { TasklinePrefs.checkForUpdatesAutomatically = sender.state == NSControlStateValueOn; }
- (void)checkNow:(id)sender { if (self.onCheckForUpdates) self.onCheckForUpdates(); }
- (void)toggleGroup:(NSSwitch *)sender { TasklinePrefs.groupWindowsByApp = sender.state == NSControlStateValueOn; }
- (void)toggleAutoHide:(NSSwitch *)sender { TasklinePrefs.autoHideTaskbar = sender.state == NSControlStateValueOn; }
- (void)toggleHideOnClick:(NSSwitch *)sender { TasklinePrefs.hideOnTaskbarClick = sender.state == NSControlStateValueOn; }
- (void)toggleShortcuts:(NSSwitch *)sender { TasklinePrefs.keyboardShortcutsEnabled = sender.state == NSControlStateValueOn; }
- (void)toggleRestoreDock:(NSSwitch *)sender { TasklinePrefs.restoreDockOnQuit = sender.state == NSControlStateValueOn; }
- (void)toggleForceQuitOnShutdown:(NSSwitch *)sender { TasklinePrefs.forceQuitOnShutdown = sender.state == NSControlStateValueOn; }
- (void)toggleDockAutohide:(NSSwitch *)sender { [WindowManager setDockAutohideEnabled:sender.state == NSControlStateValueOn]; }
- (void)toggleDockHover:(NSSwitch *)sender { [WindowManager setDockHoverDisabled:sender.state == NSControlStateValueOn]; [self refresh]; }

- (void)toggleShowTaskbar:(NSSwitch *)sender { TasklinePrefs.showTaskbar = sender.state == NSControlStateValueOn; }
- (void)toggleSwitcher:(NSSwitch *)sender { TasklinePrefs.switcherEnabled = sender.state == NSControlStateValueOn; }
- (void)toggleSwitcherScreen:(NSSwitch *)sender { TasklinePrefs.switcherCurrentScreenOnly = sender.state == NSControlStateValueOn; }
- (void)toggleSwitcherMinimized:(NSSwitch *)sender { TasklinePrefs.switcherShowsMinimizedAndHidden = sender.state == NSControlStateValueOn; }
- (void)changeSwitcherShortcut:(NSPopUpButton *)sender { TasklinePrefs.switcherShortcut = sender.indexOfSelectedItem; }
- (void)changeSwitcherStyle:(NSPopUpButton *)sender { TasklinePrefs.switcherStyle = sender.indexOfSelectedItem; }

- (void)allowPictures:(id)sender {
    // Shows the system prompt the first time; after that only System Settings can change it.
    if (!CGRequestScreenCaptureAccess()) {
        [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"]];
    }
    [self refresh];
}

/// The apps that can be skipped: running ones and those already skipped.
- (void)menuNeedsUpdate:(NSMenu *)menu {
    while (menu.numberOfItems > 1) [menu removeItemAtIndex:1]; // the first item is the button's title
    NSArray<NSString *> *ignored = TasklinePrefs.switcherIgnoredBundleIds;
    NSMutableDictionary<NSString *, NSString *> *names = [NSMutableDictionary dictionary];
    for (NSRunningApplication *app in [NSWorkspace sharedWorkspace].runningApplications) {
        if (app.activationPolicy == NSApplicationActivationPolicyRegular && app.bundleIdentifier) {
            names[app.bundleIdentifier] = app.localizedName ?: app.bundleIdentifier;
        }
    }
    for (NSString *bid in ignored) {
        if (names[bid]) continue;
        NSURL *url = [[NSWorkspace sharedWorkspace] URLForApplicationWithBundleIdentifier:bid];
        names[bid] = url ? [[NSFileManager defaultManager] displayNameAtPath:url.path] : bid;
    }
    for (NSString *bid in [names keysSortedByValueUsingSelector:@selector(localizedCaseInsensitiveCompare:)]) {
        NSMenuItem *item = [menu addItemWithTitle:names[bid] action:@selector(toggleIgnoredApp:) keyEquivalent:@""];
        item.target = self;
        item.representedObject = bid;
        item.state = [ignored containsObject:bid] ? NSControlStateValueOn : NSControlStateValueOff;
    }
}

- (void)toggleIgnoredApp:(NSMenuItem *)item {
    NSMutableArray<NSString *> *ids = [TasklinePrefs.switcherIgnoredBundleIds mutableCopy];
    if ([ids containsObject:item.representedObject]) [ids removeObject:item.representedObject];
    else [ids addObject:item.representedObject];
    TasklinePrefs.switcherIgnoredBundleIds = ids;
}

- (void)changeButtonStyle:(NSPopUpButton *)sender {
    TaskbarButtonStyle style = sender.indexOfSelectedItem == 0 ? TaskbarButtonStyleIconOnly : TaskbarButtonStyleShortTitle;
    [[NSUserDefaults standardUserDefaults] setInteger:style forKey:@"TasklineButtonStyle"];
    [[NSNotificationCenter defaultCenter] postNotificationName:TaskbarButtonStyleDidChangeNotification object:nil];
}

- (void)resetStartMenu:(id)sender {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = L(@"Reset the Start menu?");
    alert.informativeText = L(@"Your Start menu items will be replaced with the default ones.");
    [alert addButtonWithTitle:L(@"Reset")];
    [alert addButtonWithTitle:L(@"Cancel")];
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
        if (r == NSAlertFirstButtonReturn) TasklinePrefs.startItems = nil;
    }];
}

@end
