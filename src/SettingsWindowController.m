#import "SettingsWindowController.h"
#import "TasklinePrefs.h"
#import "TasklineUI.h"
#import "WindowManager.h"
#import "Localization.h"

@interface SettingsWindowController () <NSWindowDelegate>
@end

@implementation SettingsWindowController {
    NSButton *_launchAtLogin;
    NSButton *_checkUpdates;
    NSPopUpButton *_buttonStyle;
    NSButton *_groupWindows;
    NSButton *_autoHideTaskbar;
    NSButton *_shortcuts;
    NSButton *_dockAutohide;
    NSButton *_dockHover;
    NSButton *_restoreDock;
}

+ (instancetype)sharedController {
    static SettingsWindowController *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[SettingsWindowController alloc] init]; });
    return instance;
}

- (instancetype)init {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 500, 600)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                     backing:NSBackingStoreBuffered
                                                       defer:YES];
    window.title = L(@"Taskline Settings");
    window.releasedWhenClosed = NO;
    self = [super initWithWindow:window];
    if (self) {
        window.delegate = self;
        [self buildUI];
    }
    return self;
}

- (NSButton *)checkbox:(NSString *)title action:(SEL)action {
    NSButton *b = [NSButton checkboxWithTitle:title target:self action:action];
    return b;
}

- (NSTextField *)sectionLabel:(NSString *)title {
    NSTextField *l = [NSTextField labelWithString:title];
    l.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    return l;
}

- (NSTextField *)noteLabel:(NSString *)text {
    NSTextField *l = [NSTextField wrappingLabelWithString:text];
    l.font = [NSFont systemFontOfSize:11];
    l.textColor = [NSColor secondaryLabelColor];
    [l.widthAnchor constraintEqualToConstant:420].active = YES;
    return l;
}

- (NSView *)indented:(NSView *)view {
    NSStackView *row = [NSStackView stackViewWithViews:@[view]];
    row.edgeInsets = NSEdgeInsetsMake(0, 20, 0, 0);
    return row;
}

- (void)buildUI {
    _launchAtLogin = [self checkbox:L(@"Launch at login") action:@selector(toggleLaunchAtLogin:)];
    _checkUpdates = [self checkbox:L(@"Check for updates automatically") action:@selector(toggleUpdates:)];
    NSButton *checkNow = [NSButton buttonWithTitle:L(@"Check Now") target:self action:@selector(checkNow:)];
    checkNow.controlSize = NSControlSizeSmall;
    NSStackView *updatesRow = [NSStackView stackViewWithViews:@[_checkUpdates, checkNow]];

    _buttonStyle = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [_buttonStyle addItemsWithTitles:@[L(@"Large Icons Only"), L(@"Icons with Short Titles")]];
    _buttonStyle.target = self;
    _buttonStyle.action = @selector(changeButtonStyle:);
    NSStackView *styleRow = [NSStackView stackViewWithViews:@[[NSTextField labelWithString:L(@"Button style:")], _buttonStyle]];

    _groupWindows = [self checkbox:L(@"Group windows of the same app into one button") action:@selector(toggleGroup:)];
    _autoHideTaskbar = [self checkbox:L(@"Automatically hide the taskbar") action:@selector(toggleAutoHide:)];

    _shortcuts = [self checkbox:L(@"Enable keyboard shortcuts") action:@selector(toggleShortcuts:)];
    NSTextField *shortcutList = [self noteLabel:
        L(@"⌃⌥1 … ⌃⌥9   Switch to taskbar button 1 to 9\n⌃⌥S   Open the Start menu\n⌃⌥D   Show the desktop\n⌃⌥T   Show or hide the taskbar")];
    shortcutList.font = [NSFont monospacedDigitSystemFontOfSize:11.5 weight:NSFontWeightRegular];

    _dockAutohide = [self checkbox:L(@"Automatically hide the Dock") action:@selector(toggleDockAutohide:)];
    _dockHover = [self checkbox:L(@"Keep the Dock from appearing on hover") action:@selector(toggleDockHover:)];
    _restoreDock = [self checkbox:L(@"Restore the Dock when Taskline quits") action:@selector(toggleRestoreDock:)];
    NSTextField *dockNote = [self noteLabel:L(@"When you quit Taskline, the Dock goes back to how it was before Taskline changed it. It is hidden again the next time Taskline starts.")];

    NSButton *resetStart = [NSButton buttonWithTitle:L(@"Reset Start Menu") target:self action:@selector(resetStartMenu:)];
    NSTextField *startNote = [self noteLabel:L(@"Right-click items in the Start menu to add, remove or move them.")];

    NSArray<NSView *> *views = @[
        [self sectionLabel:L(@"General")], [self indented:_launchAtLogin], [self indented:updatesRow],
        [self sectionLabel:L(@"Taskbar")], [self indented:styleRow], [self indented:_groupWindows], [self indented:_autoHideTaskbar],
        [self sectionLabel:L(@"Keyboard Shortcuts")], [self indented:_shortcuts], [self indented:shortcutList],
        [self sectionLabel:L(@"Dock")], [self indented:_dockAutohide], [self indented:_dockHover], [self indented:_restoreDock], [self indented:dockNote],
        [self sectionLabel:L(@"Start Menu")], [self indented:resetStart], [self indented:startNote],
    ];
    NSStackView *stack = [NSStackView stackViewWithViews:views];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 8;
    stack.edgeInsets = NSEdgeInsetsMake(20, 24, 24, 24);
    for (NSView *v in views) {
        if ([v isKindOfClass:[NSTextField class]]) [stack setCustomSpacing:6 afterView:v];
    }
    for (NSUInteger i = 1; i < views.count; i++) {
        if ([views[i] isKindOfClass:[NSTextField class]]) [stack setCustomSpacing:18 afterView:views[i - 1]];
    }
    stack.translatesAutoresizingMaskIntoConstraints = NO;

    NSView *content = self.window.contentView;
    [content addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:content.topAnchor],
    ]];
    [self.window setContentSize:stack.fittingSize];
}

- (void)refresh {
    _launchAtLogin.state = [WindowManager isLaunchAtStartupEnabled];
    _checkUpdates.state = TasklinePrefs.checkForUpdatesAutomatically;
    [_buttonStyle selectItemAtIndex:([[NSUserDefaults standardUserDefaults] integerForKey:@"TasklineButtonStyle"] == TaskbarButtonStyleIconOnly ? 0 : 1)];
    _groupWindows.state = TasklinePrefs.groupWindowsByApp;
    _autoHideTaskbar.state = TasklinePrefs.autoHideTaskbar;
    _shortcuts.state = TasklinePrefs.keyboardShortcutsEnabled;
    _dockAutohide.state = [WindowManager isDockAutohideEnabled];
    _dockHover.state = [WindowManager isDockHoverDisabled];
    _restoreDock.state = TasklinePrefs.restoreDockOnQuit;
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

- (void)toggleLaunchAtLogin:(NSButton *)sender { [WindowManager setLaunchAtStartupEnabled:sender.state == NSControlStateValueOn]; [self refresh]; }
- (void)toggleUpdates:(NSButton *)sender { TasklinePrefs.checkForUpdatesAutomatically = sender.state == NSControlStateValueOn; }
- (void)checkNow:(id)sender { if (self.onCheckForUpdates) self.onCheckForUpdates(); }
- (void)toggleGroup:(NSButton *)sender { TasklinePrefs.groupWindowsByApp = sender.state == NSControlStateValueOn; }
- (void)toggleAutoHide:(NSButton *)sender { TasklinePrefs.autoHideTaskbar = sender.state == NSControlStateValueOn; }
- (void)toggleShortcuts:(NSButton *)sender { TasklinePrefs.keyboardShortcutsEnabled = sender.state == NSControlStateValueOn; }
- (void)toggleRestoreDock:(NSButton *)sender { TasklinePrefs.restoreDockOnQuit = sender.state == NSControlStateValueOn; }
- (void)toggleDockAutohide:(NSButton *)sender { [WindowManager setDockAutohideEnabled:sender.state == NSControlStateValueOn]; }
- (void)toggleDockHover:(NSButton *)sender { [WindowManager setDockHoverDisabled:sender.state == NSControlStateValueOn]; [self refresh]; }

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
