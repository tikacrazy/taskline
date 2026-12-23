#import "SwitcherController.h"
#import "SwitcherPanel.h"
#import "WindowManager.h"
#import "TasklinePrefs.h"
#import "TasklineUI.h"
#import "HotkeyManager.h"
#import "Localization.h"
#import <Carbon/Carbon.h>
#import <stdatomic.h>

static NSString * const kAltTabBundleId = @"com.lwouis.alt-tab-macos";
static const NSTimeInterval kShowDelay = 0.1; // a quick press switches without showing the panel
static const NSTimeInterval kPollInterval = 1.0 / 60.0;

@interface SwitcherController () <SwitcherPanelDelegate>
- (void)trigger:(BOOL)sameApp backwards:(BOOL)backwards;
@end

#pragma mark - ⌘⇥ event tap

// macOS keeps ⌘⇥ for its own switcher, so it can't be registered like other shortcuts. This tap
// swallows only ⌘⇥ and ⌘` and passes every other key on untouched; nothing is logged or stored.
// If Taskline quits or crashes the tap is gone and the macOS switcher works again.
static CFMachPortRef sTap;
static CFRunLoopRef sTapRunLoop;

static CGEventRef TapCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *info) {
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        if (sTap) CGEventTapEnable(sTap, true);
        return event;
    }
    if (type != kCGEventKeyDown) return event;
    CGEventFlags flags = CGEventGetFlags(event);
    if (!(flags & kCGEventFlagMaskCommand) || (flags & (kCGEventFlagMaskControl | kCGEventFlagMaskAlternate))) return event;
    int64_t key = CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
    if (key != kVK_Tab && key != kVK_ANSI_Grave) return event;
    BOOL backwards = (flags & kCGEventFlagMaskShift) != 0;
    if (!CGEventGetIntegerValueField(event, kCGKeyboardEventAutorepeat)) { // the controller repeats by itself
        dispatch_async(dispatch_get_main_queue(), ^{
            [[SwitcherController shared] trigger:(key == kVK_ANSI_Grave) backwards:backwards];
        });
    }
    return NULL;
}

@implementation SwitcherController {
    SwitcherPanel *_panel;
    NSTimer *_poll;
    CFAbsoluteTime _openedAt;
    BOOL _active;
    BOOL _shown;
    BOOL _sticky; // searching: stays open after the modifier is released
    BOOL _sameApp;
    NSUInteger _upCount; // polls in a row that found the modifier up
    pid_t _appPid;
    NSInteger _screenIndex;
    SwitcherModel *_model;
    CGEventFlags _modifier;
    CFAbsoluteTime _nextRepeat;
    UInt16 _repeatKey;
    NSUInteger _generation;
    NSOperationQueue *_captureQueue;
    id _clickMonitor;
    NSMutableSet<NSNumber *> *_quitRequested;
    CFAbsoluteTime _lastAction;
}

+ (instancetype)shared {
    static SwitcherController *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [SwitcherController new]; });
    return instance;
}

+ (NSArray<NSString *> *)shortcutNames { return @[@"⌥⇥", @"⌘⇥", @"⌃⇥"]; }

- (instancetype)init {
    self = [super init];
    if (self) {
        _captureQueue = [NSOperationQueue new];
        _captureQueue.maxConcurrentOperationCount = 4;
        _captureQueue.qualityOfService = NSQualityOfServiceUserInitiated;
        _quitRequested = [NSMutableSet set];
        _panel = [SwitcherPanel new];
        _panel.switcherDelegate = self;
        _model = _panel.model;
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(windowsChanged:)
                                                     name:WindowManagerDidUpdateWindowsNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(cancelAll:)
                                                     name:NSApplicationDidChangeScreenParametersNotification object:nil];
        [[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self selector:@selector(cancelAll:)
                                                                   name:NSWorkspaceWillSleepNotification object:nil];
    }
    return self;
}

#pragma mark - Shortcuts

- (BOOL)blockedByAltTab {
    return TasklinePrefs.switcherEnabled && TasklinePrefs.switcherShortcut == 0 &&
           [NSRunningApplication runningApplicationsWithBundleIdentifier:kAltTabBundleId].count > 0;
}

- (void)registerShortcuts {
    [self cancelAll:nil];
    NSInteger choice = TasklinePrefs.switcherShortcut;
    BOOL on = TasklinePrefs.switcherEnabled && !self.blockedByAltTab;
    [self setTapEnabled:on && choice == 1];
    if (!on) return;
    static const CGEventFlags flags[] = { kCGEventFlagMaskAlternate, kCGEventFlagMaskCommand, kCGEventFlagMaskControl };
    _modifier = flags[choice];
    if (choice == 1) return;

    NSEventModifierFlags mods = choice == 0 ? NSEventModifierFlagOption : NSEventModifierFlagControl;
    HotkeyManager *hk = [HotkeyManager shared];
    __weak typeof(self) weakSelf = self;
    BOOL ok = [hk registerKeyCode:kVK_Tab modifiers:mods handler:^{ [weakSelf trigger:NO backwards:NO]; }];
    ok &= [hk registerKeyCode:kVK_Tab modifiers:mods | NSEventModifierFlagShift handler:^{ [weakSelf trigger:NO backwards:YES]; }];
    ok &= [hk registerKeyCode:kVK_ANSI_Grave modifiers:mods handler:^{ [weakSelf trigger:YES backwards:NO]; }];
    ok &= [hk registerKeyCode:kVK_ANSI_Grave modifiers:mods | NSEventModifierFlagShift handler:^{ [weakSelf trigger:YES backwards:YES]; }];
    if (!ok) NSLog(@"[Switcher] Some shortcuts are used by another app.");
}

- (void)setTapEnabled:(BOOL)enabled {
    if (enabled && !sTap) {
        sTap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault,
                                CGEventMaskBit(kCGEventKeyDown), TapCallback, NULL);
        if (!sTap) {
            NSLog(@"[Switcher] Could not take over ⌘⇥ (Accessibility access is needed).");
            return;
        }
        // Its own thread, so typing never waits for Taskline's main thread.
        CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(NULL, sTap, 0);
        dispatch_semaphore_t ready = dispatch_semaphore_create(0);
        NSThread *thread = [[NSThread alloc] initWithBlock:^{
            sTapRunLoop = CFRunLoopGetCurrent();
            CFRunLoopAddSource(sTapRunLoop, source, kCFRunLoopCommonModes);
            CFRelease(source);
            dispatch_semaphore_signal(ready);
            CFRunLoopRun();
        }];
        thread.name = @"io.github.tikacrazy.taskline.cmdtab";
        thread.qualityOfService = NSQualityOfServiceUserInteractive;
        [thread start];
        dispatch_semaphore_wait(ready, DISPATCH_TIME_FOREVER);
    } else if (!enabled && sTap) {
        CGEventTapEnable(sTap, false);
        CFMachPortInvalidate(sTap);
        CFRunLoopStop(sTapRunLoop);
        CFRelease(sTap);
        sTap = NULL;
    }
}

#pragma mark - Opening and moving

- (BOOL)modifierDown {
    return (CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState) & _modifier) != 0;
}

- (NSArray<WindowModel *> *)currentWindows {
    SwitcherFilter *f = [SwitcherFilter new];
    f.onlyPid = _sameApp ? _appPid : 0;
    f.onlyScreen = TasklinePrefs.switcherCurrentScreenOnly ? _screenIndex : -1;
    f.skipMinimizedAndHidden = !TasklinePrefs.switcherShowsMinimizedAndHidden;
    f.ignoredBundleIds = [NSSet setWithArray:TasklinePrefs.switcherIgnoredBundleIds];
    return [f apply:[[WindowManager sharedManager] windowsByRecentUse]];
}

- (void)trigger:(BOOL)sameApp backwards:(BOOL)backwards {
    _repeatKey = sameApp ? kVK_ANSI_Grave : kVK_Tab;
    _nextRepeat = CFAbsoluteTimeGetCurrent() + MAX(0.2, NSEvent.keyRepeatDelay);
    if (_active) {
        [_model moveBy:backwards ? -1 : 1];
        if (_shown) [_panel selectionDidChange];
        return;
    }

    pid_t front = [NSWorkspace sharedWorkspace].frontmostApplication.processIdentifier;
    _sameApp = sameApp;
    _appPid = front;
    _screenIndex = [NSScreen.screens indexOfObject:[self pointerScreen]];
    NSArray<WindowModel *> *windows = [self currentWindows];
    if (windows.count == 0) {
        [[WindowManager sharedManager] updateWindows];
        return;
    }
    _active = YES;
    _shown = NO;
    _sticky = NO;
    _generation++;
    [_quitRequested removeAllObjects];
    _model.query = @"";
    [_model setWindows:windows];
    // Start on the previous window, or on the first one if the app in front has no window in the list.
    BOOL frontIsFirst = windows.firstObject.pid == front && !windows.firstObject.isMinimized && !windows.firstObject.app.isHidden;
    [_model selectIndex:frontIsFirst ? 0 : (backwards ? 0 : -1)];
    if (frontIsFirst) [_model moveBy:backwards ? -1 : 1];
    else if (backwards) [_model moveBy:-1];

    _upCount = 0;
    _openedAt = CFAbsoluteTimeGetCurrent();
    __weak typeof(self) weakSelf = self;
    _poll = [NSTimer timerWithTimeInterval:kPollInterval repeats:YES block:^(NSTimer *t) { [weakSelf tick]; }];
    [[NSRunLoop mainRunLoop] addTimer:_poll forMode:NSRunLoopCommonModes];
}

- (void)tick {
    if (!_active) return;
    if (!_sticky && ![self modifierDown]) {
        // ⇥ can arrive a moment before macOS reports the modifier as down, so one reading isn't enough.
        if (++_upCount >= 2) [self commit];
        return;
    }
    _upCount = 0;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (!_shown && now - _openedAt >= kShowDelay) [self show];
    if (!_sticky && now >= _nextRepeat) {
        if (CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState, _repeatKey)) {
            BOOL back = (CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState) & kCGEventFlagMaskShift) != 0;
            _nextRepeat = now + MAX(0.05, NSEvent.keyRepeatInterval);
            // Holding the key stops at the end of the list instead of going around forever.
            NSInteger next = _model.selectedIndex + (back ? -1 : 1);
            if (next >= 0 && next < (NSInteger)_model.visible.count) {
                [_model selectIndex:next];
                if (_shown) [_panel selectionDidChange];
            }
        } else {
            _nextRepeat = DBL_MAX;
        }
    }
}

- (NSScreen *)pointerScreen {
    NSPoint p = NSEvent.mouseLocation;
    for (NSScreen *s in NSScreen.screens) {
        if (NSMouseInRect(p, s.frame, NO)) return s;
    }
    return NSScreen.mainScreen ?: NSScreen.screens.firstObject;
}

- (void)show {
    _shown = YES;
    SwitcherStyle style = TasklinePrefs.switcherStyle;
    if (style == SwitcherStyleThumbnails && !CGPreflightScreenCaptureAccess()) style = SwitcherStyleIcons;
    _panel.style = style;
    [_panel presentOnScreen:[self pointerScreen]];
    [self loadDetails];
    [[WindowManager sharedManager] updateWindows]; // catch anything the last scan missed

    __weak typeof(self) weakSelf = self;
    _clickMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown handler:^(NSEvent *e) {
        [weakSelf cancel];
    }];
}

/// Pictures and full-screen state arrive after the panel is up.
- (void)loadDetails {
    NSUInteger generation = _generation;
    CGSize points = [_panel thumbnailSize];
    CGFloat scale = _panel.screen.backingScaleFactor ?: 2;
    BOOL pictures = _panel.style == SwitcherStyleThumbnails;
    NSMutableArray<WindowModel *> *order = [_model.visible mutableCopy];
    WindowModel *selected = _model.selected;
    if (selected) { // the selected window first
        [order removeObject:selected];
        [order insertObject:selected atIndex:0];
    }
    __weak typeof(self) weakSelf = self;
    for (WindowModel *w in order) {
        CGWindowID wid = w.windowId;
        if (_panel.thumbnails[@(wid)]) continue;
        BOOL capture = pictures && !w.isMinimized && !w.app.isHidden;
        [_captureQueue addOperationWithBlock:^{
            NSImage *image = capture ? [SwitcherController pictureOfWindow:wid fitting:points scale:scale] : nil;
            BOOL full = [WindowManager isFullScreen:w];
            if (!image && !full) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                SwitcherController *s = weakSelf;
                if (!s || s->_generation != generation || !s->_active) return;
                if (image) s->_panel.thumbnails[@(wid)] = image;
                if (full) [s->_panel.fullScreenIds addObject:@(wid)];
                [s->_panel redraw];
            });
        }];
    }
}

/// A small copy, so full-size snapshots don't pile up in memory.
+ (NSImage *)pictureOfWindow:(CGWindowID)wid fitting:(CGSize)points scale:(CGFloat)scale {
    CGImageRef full = CreateLiveWindowImage(wid);
    if (!full) return nil;
    size_t w = CGImageGetWidth(full), h = CGImageGetHeight(full);
    NSImage *result = nil;
    if (w > 20 && h > 20) { // windows macOS can't draw come back as an empty dot
        CGFloat k = MIN(1.0, MIN(points.width * scale / w, points.height * scale / h));
        size_t pw = MAX(1, round(w * k)), ph = MAX(1, round(h * k));
        CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef ctx = CGBitmapContextCreate(NULL, pw, ph, 8, 0, cs, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
        CGColorSpaceRelease(cs);
        if (ctx) {
            CGContextSetInterpolationQuality(ctx, kCGInterpolationMedium);
            CGContextDrawImage(ctx, CGRectMake(0, 0, pw, ph), full);
            CGImageRef small = CGBitmapContextCreateImage(ctx);
            CGContextRelease(ctx);
            if (small) {
                result = [[NSImage alloc] initWithCGImage:small size:NSMakeSize(pw / scale, ph / scale)];
                CGImageRelease(small);
            }
        }
    }
    CGImageRelease(full);
    return result;
}

#pragma mark - Closing

- (void)close {
    if (!_active) return;
    _active = NO;
    _sticky = NO;
    _generation++;
    [_poll invalidate];
    _poll = nil;
    [_captureQueue cancelAllOperations];
    if (_clickMonitor) [NSEvent removeMonitor:_clickMonitor];
    _clickMonitor = nil;
    _shown = NO;
    [_panel dismiss];
}

- (void)cancel { [self close]; }
- (void)cancelAll:(NSNotification *)note { [self close]; }

- (void)commit {
    WindowModel *target = _model.selected;
    [self close];
    if (target && !target.app.isTerminated) [[WindowManager sharedManager] focusWindow:target];
}

#pragma mark - Updates while open

- (void)windowsChanged:(NSNotification *)note {
    if (!_active || !_shown) return;
    [self refresh];
}

- (void)refresh {
    NSArray<WindowModel *> *windows = [self currentWindows];
    NSArray<NSNumber *> *before = [_model.visible valueForKey:@"windowId"];
    // Keep the order the panel opened with; new windows go last.
    NSMutableArray<WindowModel *> *ordered = [NSMutableArray array];
    for (NSNumber *wid in before) {
        for (WindowModel *w in windows) if (w.windowId == wid.unsignedIntValue) { [ordered addObject:w]; break; }
    }
    for (WindowModel *w in windows) if (![before containsObject:@(w.windowId)]) [ordered addObject:w];
    [_model setWindows:ordered];
    if (windows.count == 0) {
        [self cancel];
        return;
    }
    if ([before isEqual:[_model.visible valueForKey:@"windowId"]]) [_panel redraw];
    else [_panel relayout];
    [self loadDetails];
}

- (void)refreshSoon {
    __weak typeof(self) weakSelf = self;
    for (NSNumber *delay in @[@0.15, @0.6]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            SwitcherController *s = weakSelf;
            [[WindowManager sharedManager] updateWindows];
            if (s && s->_active && s->_shown) [s refresh];
        });
    }
}

- (void)performAction:(SwitcherAction)action {
    WindowModel *w = _model.selected;
    if (!w) return;
    _lastAction = CFAbsoluteTimeGetCurrent();
    WindowManager *wm = [WindowManager sharedManager];
    switch (action) {
        case SwitcherActionClose:
            [wm closeWindow:w];
            break;
        case SwitcherActionMinimize:
            if (w.isMinimized) [wm unminimizeWindow:w];
            else [wm minimizeWindow:w];
            break;
        case SwitcherActionFullScreen:
            [_panel.fullScreenIds removeObject:@(w.windowId)];
            [wm toggleFullScreen:w];
            break;
        case SwitcherActionHideApp:
            if (w.app.isHidden) [w.app unhide];
            else [w.app hide];
            break;
        case SwitcherActionQuitApp:
            [self quitAppOf:w];
            return;
    }
    if (_active) {
        [_panel redraw];
        [self refreshSoon];
    }
}

- (void)quitAppOf:(WindowModel *)w {
    if (!w.app || w.pid == getpid() || [w.appBundleId isEqualToString:@"com.apple.finder"]) {
        NSBeep();
        return;
    }
    if (![_quitRequested containsObject:@(w.pid)]) {
        // A normal quit: the app can still ask to save.
        [_quitRequested addObject:@(w.pid)];
        [w.app terminate];
        [self refreshSoon];
        return;
    }
    NSRunningApplication *app = w.app;
    [self cancel];
    if (app.isTerminated) return;
    NSAlert *alert = [NSAlert new];
    alert.alertStyle = NSAlertStyleWarning;
    alert.messageText = [NSString stringWithFormat:L(@"Force %@ to quit?"), w.appName ?: @""];
    alert.informativeText = L(@"The app has not quit yet. Unsaved changes will be lost.");
    [alert addButtonWithTitle:L(@"Cancel")];
    [alert addButtonWithTitle:L(@"Force Quit")];
    [NSApp activateIgnoringOtherApps:YES];
    if ([alert runModal] == NSAlertSecondButtonReturn) [app forceTerminate];
}

#pragma mark - SwitcherPanelDelegate

/// The letter on the key in the current keyboard layout, whatever modifiers are held.
static NSString *PlainCharacter(NSEvent *event) {
    return [event charactersByApplyingModifiers:0].lowercaseString ?: @"";
}

- (BOOL)switcherPanel:(SwitcherPanel *)panel handleKeyDown:(NSEvent *)event {
    if (!_active) return NO;
    if (event.keyCode == kVK_Escape && !_sticky) {
        [self cancel];
        return YES;
    }
    // While searching, everything goes to the text field, except keys pressed with the modifier still held.
    if (_sticky) return NO;

    switch (event.keyCode) {
        case kVK_LeftArrow: [self switcherPanel:panel moveBy:-1 row:NO]; return YES;
        case kVK_RightArrow: [self switcherPanel:panel moveBy:1 row:NO]; return YES;
        case kVK_UpArrow: [self switcherPanel:panel moveBy:-1 row:YES]; return YES;
        case kVK_DownArrow: [self switcherPanel:panel moveBy:1 row:YES]; return YES;
        case kVK_Return: case kVK_ANSI_KeypadEnter: case kVK_Space: [self commit]; return YES;
        default: break;
    }
    NSString *key = PlainCharacter(event);
    if (event.isARepeat) return YES; // holding W must not close window after window
    if ([key isEqualToString:@"w"]) [self performAction:SwitcherActionClose];
    else if ([key isEqualToString:@"m"]) [self performAction:SwitcherActionMinimize];
    else if ([key isEqualToString:@"f"]) [self performAction:SwitcherActionFullScreen];
    else if ([key isEqualToString:@"h"]) [self performAction:SwitcherActionHideApp];
    else if ([key isEqualToString:@"q"]) [self performAction:SwitcherActionQuitApp];
    else if ([key isEqualToString:@"s"] || [key isEqualToString:@"/"]) {
        _sticky = YES;
        [_panel startSearch];
    }
    return YES;
}

- (void)switcherPanelDidChoose:(SwitcherPanel *)panel { if (_model.selected) [self commit]; }
- (void)switcherPanelDidCancel:(SwitcherPanel *)panel { [self cancel]; }
- (void)switcherPanel:(SwitcherPanel *)panel performAction:(SwitcherAction)action { [self performAction:action]; }

- (void)switcherPanel:(SwitcherPanel *)panel didSearch:(NSString *)text {
    _model.query = text;
    [_panel relayout];
    [self loadDetails];
}

- (void)switcherPanel:(SwitcherPanel *)panel moveBy:(NSInteger)delta row:(BOOL)row {
    if (row) [_model moveRow:delta columns:_panel.columns];
    else [_model moveBy:delta];
    [_panel selectionDidChange];
}

- (void)switcherPanelDidResignKey:(SwitcherPanel *)panel {
    if (!_active || !_shown) return;
    if (CFAbsoluteTimeGetCurrent() - _lastAction < 1.0 || !_sticky) {
        // Closing or hiding a window can hand the keyboard to another app: take it back.
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_active && self->_shown) [self->_panel makeKeyWindow];
        });
    } else {
        [self cancel];
    }
}

@end
