#import "SwitcherController.h"
#import "SwitcherPanel.h"
#import "SwitcherPreview.h"
#import "SwitcherTabs.h"
#import "SpaceInfo.h"
#import <stdatomic.h>
#import "WindowManager.h"
#import "TasklinePrefs.h"
#import "TasklineUI.h"
#import "HotkeyManager.h"
#import "Localization.h"
#import <Carbon/Carbon.h>

static NSString * const kAltTabBundleId = @"com.lwouis.alt-tab-macos";
static const NSTimeInterval kPollInterval = 1.0 / 60.0;

@interface SwitcherController () <SwitcherPanelDelegate>
- (void)trigger:(NSInteger)index backwards:(BOOL)backwards;
- (void)recordedKey:(NSInteger)keyCode;
@end

#pragma mark - ⌘⇥ event tap

// macOS keeps ⌘⇥ for its own switcher, so it can't be registered like other shortcuts. This tap
// swallows only ⌘⇥ and ⌘` and passes every other key on untouched; nothing is logged or stored.
// If Taskline quits or crashes the tap is gone and the macOS switcher works again.
static CFMachPortRef sTap;
static CFRunLoopRef sTapRunLoop;
static atomic_int sTabProfile = -1;   // shortcut to run for ⌘⇥, -1 = leave the key alone
static atomic_int sGraveProfile = -1; // the same for ⌘`
static atomic_bool sRecording;        // Settings is recording a shortcut and wants to see ⌘⇥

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
    if (atomic_load(&sRecording)) {
        dispatch_async(dispatch_get_main_queue(), ^{ [[SwitcherController shared] recordedKey:(NSInteger)key]; });
        return NULL;
    }
    int profile = atomic_load(key == kVK_Tab ? &sTabProfile : &sGraveProfile);
    if (profile < 0) return event;
    if (!CGEventGetIntegerValueField(event, kCGKeyboardEventAutorepeat)) { // the controller repeats by itself
        dispatch_async(dispatch_get_main_queue(), ^{ [[SwitcherController shared] trigger:profile backwards:backwards]; });
    }
    return NULL;
}

/// The modifiers held right now. Input methods such as EVKey send ⇥ again without its modifiers, and the session
/// then reports them as released. The keyboard's own state isn't changed by that, so either one counts.
static CGEventFlags HeldModifiers(void) {
    return CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState) | CGEventSourceFlagsState(kCGEventSourceStateHIDSystemState);
}

@implementation SwitcherController {
    SwitcherPanel *_panel;
    NSTimer *_poll;
    CFAbsoluteTime _openedAt;
    BOOL _active;
    BOOL _shown;
    BOOL _sticky; // searching: stays open after the modifier is released
    NSUInteger _upCount; // polls in a row that found the modifier up
    NSArray<SwitcherProfile *> *_profiles;
    NSInteger _profileIndex;
    pid_t _appPid; // the app in front when the switcher opened
    SwitcherFilter *_filter; // for the shortcut that is open
    NSScreen *_screen;
    NSDictionary<NSNumber *, NSArray<WindowModel *> *> *_tabs; // window id → its background tabs
    SwitcherPreview *_preview;
    NSMutableIndexSet *_taken; // shortcuts another app already uses
    BOOL _yielding; // the app in front gets the shortcuts itself
    void (^_recordHandler)(NSInteger keyCode);
    SwitcherModel *_model;
    CGEventFlags _modifier;
    CFAbsoluteTime _nextRepeat;
    UInt16 _repeatKey;
    NSUInteger _generation;
    NSOperationQueue *_captureQueue;
    dispatch_queue_t _tabQueue;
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

- (instancetype)init {
    self = [super init];
    if (self) {
        _captureQueue = [NSOperationQueue new];
        _captureQueue.maxConcurrentOperationCount = 4;
        _captureQueue.qualityOfService = NSQualityOfServiceUserInitiated;
        _quitRequested = [NSMutableSet set];
        _tabQueue = dispatch_queue_create("io.github.tikacrazy.taskline.tabs", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
        _panel = [SwitcherPanel new];
        _panel.switcherDelegate = self;
        _model = _panel.model;
        _preview = [SwitcherPreview new];
        _taken = [NSMutableIndexSet indexSet];
        _tabs = @{};
        for (NSNotificationName name in @[NSWorkspaceDidActivateApplicationNotification, NSWorkspaceActiveSpaceDidChangeNotification]) {
            [[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self selector:@selector(updateYielding) name:name object:nil];
        }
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

static NSString * const kHotkeyGroup = @"switcher";

/// ⌥⇥ and ⌥` belong to AltTab while it runs.
- (BOOL)leavesToAltTab:(SwitcherProfile *)p {
    return (p.modifiers & ~(NSUInteger)NSEventModifierFlagShift) == NSEventModifierFlagOption && (p.keyCode == kVK_Tab || p.keyCode == kVK_ANSI_Grave) &&
           [NSRunningApplication runningApplicationsWithBundleIdentifier:kAltTabBundleId].count > 0;
}

- (void)registerShortcuts {
    [self cancelAll:nil];
    _profiles = [SwitcherConfig profiles];
    _yielding = [self shouldYield];
    [self applyShortcuts];
}

- (void)applyShortcuts {
    HotkeyManager *hk = [HotkeyManager shared];
    [hk unregisterGroup:kHotkeyGroup];
    [_taken removeAllIndexes];
    int tab = -1, grave = -1;
    BOOL on = TasklinePrefs.switcherEnabled && !_yielding && !_recordHandler;
    __weak typeof(self) weakSelf = self;
    for (NSInteger i = 0; on && i < (NSInteger)_profiles.count; i++) {
        SwitcherProfile *p = _profiles[i];
        if (p.keyCode < 0 || [self leavesToAltTab:p]) continue;
        if ([self indexOfClashWith:i] < i) continue; // the first one with the same keys wins
        if (p.modifiers == NSEventModifierFlagCommand && (p.keyCode == kVK_Tab || p.keyCode == kVK_ANSI_Grave)) {
            if (p.keyCode == kVK_Tab) tab = (int)i;
            else grave = (int)i;
            continue;
        }
        if (![hk registerKeyCode:(UInt32)p.keyCode modifiers:p.modifiers group:kHotkeyGroup handler:^{ [weakSelf trigger:i backwards:NO]; }]) {
            [_taken addIndex:i];
            NSLog(@"[Switcher] Shortcut %ld is used by another app.", (long)i + 1);
            continue;
        }
        if (!(p.modifiers & NSEventModifierFlagShift)) {
            [hk registerKeyCode:(UInt32)p.keyCode modifiers:p.modifiers | NSEventModifierFlagShift group:kHotkeyGroup
                        handler:^{ [weakSelf trigger:i backwards:YES]; }];
        }
    }
    atomic_store(&sTabProfile, tab);
    atomic_store(&sGraveProfile, grave);
    atomic_store(&sRecording, _recordHandler != nil);
    [self setTapEnabled:tab >= 0 || grave >= 0 || _recordHandler];
}

/// The first other shortcut with the same keys, or NSNotFound.
- (NSInteger)indexOfClashWith:(NSInteger)index {
    for (NSInteger i = 0; i < (NSInteger)_profiles.count; i++) {
        if (i != index && [_profiles[i] clashesWith:_profiles[index]]) return i;
    }
    return NSNotFound;
}

- (NSString *)problemWithShortcut:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)_profiles.count) return nil;
    SwitcherProfile *p = _profiles[index];
    if (p.keyCode < 0) return nil;
    if ([self indexOfClashWith:index] != NSNotFound) return L(@"Another shortcut here uses the same keys.");
    if (TasklinePrefs.keyboardShortcutsEnabled && p.modifiers == (NSEventModifierFlagControl | NSEventModifierFlagOption)) {
        static const NSInteger used[] = { kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7,
                                          kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_S, kVK_ANSI_D, kVK_ANSI_T };
        for (size_t i = 0; i < sizeof(used) / sizeof(*used); i++) if (used[i] == p.keyCode) return L(@"Taskline's taskbar uses these keys.");
    }
    if ([self leavesToAltTab:p]) return L(@"AltTab is running and uses these keys.");
    if ([_taken containsIndex:index]) return L(@"Another app uses these keys.");
    return nil;
}

- (void)recordKeys:(void (^)(NSInteger))handler {
    _recordHandler = [handler copy];
    [self cancelAll:nil];
    [self applyShortcuts];
}

- (void)recordedKey:(NSInteger)keyCode { if (_recordHandler) _recordHandler(keyCode); }

#pragma mark - Leaving the shortcuts to an app

- (BOOL)shouldYield {
    NSRunningApplication *front = [NSWorkspace sharedWorkspace].frontmostApplication;
    if (!front || front.processIdentifier == getpid()) return NO;
    WindowModel *window = nil;
    BOOL looked = NO;
    for (SwitcherRule *r in [SwitcherConfig rules]) {
        if (r.yields == SwitcherYieldNever) continue;
        if (r.match != SwitcherMatchTitle && ![r matchesBundleId:front.bundleIdentifier title:nil]) continue;
        if (r.match != SwitcherMatchTitle && r.yields == SwitcherYieldAlways) return YES;
        if (!looked) window = [[WindowManager sharedManager] focusedWindowOfPid:front.processIdentifier];
        looked = YES;
        if (r.match == SwitcherMatchTitle && ![r matchesBundleId:nil title:window.windowTitle]) continue;
        if (r.yields == SwitcherYieldAlways || window.isFullScreen) return YES;
    }
    return NO;
}

- (void)updateYielding {
    if (_active || !TasklinePrefs.switcherEnabled) return;
    BOOL yield = [self shouldYield];
    if (yield == _yielding) return;
    _yielding = yield;
    [self applyShortcuts];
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

/// NO as soon as one of the shortcut's modifiers is up (⇧ only goes backwards).
- (BOOL)modifierDown {
    if (_modifier == 0) return NO;
    return (HeldModifiers() & _modifier) == _modifier;
}

/// Letting go of the keys doesn't switch: searching, a shortcut that keeps the switcher open, or one without modifiers.
- (BOOL)staysOpen { return _sticky || _filter.profile.staysOpen || _modifier == 0; }

/// Made-up windows for running apps that have none.
- (NSArray<WindowModel *> *)windowlessAppsExcept:(NSArray<WindowModel *> *)windows {
    NSMutableSet<NSNumber *> *pids = [NSMutableSet setWithArray:[windows valueForKey:@"pid"]];
    [pids addObject:@(getpid())];
    NSMutableArray<WindowModel *> *result = [NSMutableArray array];
    for (NSRunningApplication *app in [NSWorkspace sharedWorkspace].runningApplications) {
        if (app.activationPolicy != NSApplicationActivationPolicyRegular || app.isTerminated || [pids containsObject:@(app.processIdentifier)]) continue;
        WindowModel *w = [[WindowModel alloc] initWithPID:app.processIdentifier appBundleId:app.bundleIdentifier appName:app.localizedName appIcon:app.icon
                                              windowTitle:app.localizedName windowRef:NULL isMinimized:NO isFocused:NO screenIndex:-1 app:app];
        w.windowId = 0x80000000u | (CGWindowID)app.processIdentifier;
        w.isWindowless = YES;
        [result addObject:w];
    }
    return result;
}

/// Windows on Spaces not visited since Taskline started. macOS gives no control over them until their Space is
/// visible, but activating their app goes there. So only apps with all their windows on one such Space are listed.
- (NSArray<WindowModel *> *)unvisitedWindowsExcept:(NSArray<WindowModel *> *)windows spaces:(SpaceInfo *)spaces {
    NSMutableSet<NSNumber *> *known = [NSMutableSet setWithArray:[windows valueForKey:@"pid"]];
    [known addObject:@(getpid())];
    NSMutableDictionary<NSNumber *, NSMutableArray<WindowModel *> *> *byApp = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSNumber *> *spaceOfApp = [NSMutableDictionary dictionary];
    NSArray *list = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionAll | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    for (NSDictionary *d in list) {
        NSNumber *pid = d[(id)kCGWindowOwnerPID];
        if ([d[(id)kCGWindowLayer] intValue] != 0 || [known containsObject:pid] || [d[(id)kCGWindowAlpha] doubleValue] <= 0) continue;
        CGRect r;
        if (!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)d[(id)kCGWindowBounds], &r) || r.size.width < 200 || r.size.height < 150) continue;
        CGWindowID wid = [d[(id)kCGWindowNumber] unsignedIntValue];
        uint64_t space = [spaces spaceOfWindow:wid];
        if (space == 0) continue; // a background tab or a window kept off screen
        if ([spaces isVisible:space] || (spaceOfApp[pid] && spaceOfApp[pid].unsignedLongLongValue != space)) {
            [known addObject:pid];
            [byApp removeObjectForKey:pid];
            continue;
        }
        spaceOfApp[pid] = @(space);
        NSRunningApplication *app = [NSRunningApplication runningApplicationWithProcessIdentifier:pid.intValue];
        if (!app || app.activationPolicy != NSApplicationActivationPolicyRegular || app.isHidden) {
            [known addObject:pid];
            continue;
        }
        NSString *title = d[(id)kCGWindowName]; // only with Screen Recording access
        NSInteger screen = [NSScreen.screens indexOfObjectPassingTest:^BOOL(NSScreen *s, NSUInteger i, BOOL *stop) {
            return NSPointInRect(NSMakePoint(CGRectGetMidX(r), NSMaxY(NSScreen.screens.firstObject.frame) - CGRectGetMidY(r)), s.frame);
        }];
        WindowModel *w = [[WindowModel alloc] initWithPID:pid.intValue appBundleId:app.bundleIdentifier appName:app.localizedName appIcon:app.icon
                                              windowTitle:title.length ? title : app.localizedName windowRef:NULL isMinimized:NO isFocused:NO
                                              screenIndex:screen == NSNotFound ? 0 : screen app:app];
        w.windowId = wid;
        w.isOnOtherSpace = YES;
        w.isUnvisited = YES;
        w.isFullScreen = [spaces numberOfSpace:space] == 0;
        if (!byApp[pid]) byApp[pid] = [NSMutableArray array];
        [byApp[pid] addObject:w];
    }
    NSMutableArray<WindowModel *> *result = [NSMutableArray array];
    for (NSArray *found in byApp.allValues) [result addObjectsFromArray:found];
    return result;
}

/// Goes to the window's Space, then to the window itself once macOS shows it to Taskline.
- (void)visit:(WindowModel *)target tries:(NSInteger)tries {
    WindowManager *wm = [WindowManager sharedManager];
    for (WindowModel *w in [wm windowsByRecentUse]) {
        if (w.windowId != target.windowId) continue;
        [wm focusWindow:w];
        return;
    }
    if (tries <= 0 || _active) return;
    [wm updateWindows];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        // Don't pull the user back if they went somewhere else meanwhile.
        if ([NSWorkspace sharedWorkspace].frontmostApplication.processIdentifier == target.pid) [self visit:target tries:tries - 1];
    });
}

/// Most recently used first.
- (NSArray<WindowModel *> *)filteredWindows {
    NSArray<WindowModel *> *windows = [[WindowManager sharedManager] windowsByRecentUse];
    SpaceInfo *spaces = [SpaceInfo current];
    if (spaces) windows = [windows arrayByAddingObjectsFromArray:[self unvisitedWindowsExcept:windows spaces:spaces]];
    for (WindowModel *w in windows) {
        uint64_t space = [spaces spaceOfWindow:w.windowId];
        w.spaceNumber = [spaces numberOfSpace:space];
        w.spacePosition = [spaces positionOfSpace:space];
    }
    if (_filter.profile.windowless != SwitcherShowNever) {
        windows = [windows arrayByAddingObjectsFromArray:[self windowlessAppsExcept:windows]];
    }
    return [_filter apply:windows];
}

/// Puts the known background tabs behind their window.
- (NSArray<WindowModel *> *)withTabs:(NSArray<WindowModel *> *)windows {
    if (![SwitcherConfig option:SwitcherOptTabs]) return windows;
    NSMutableArray<WindowModel *> *result = [NSMutableArray array];
    for (WindowModel *w in windows) {
        [result addObject:w];
        for (WindowModel *tab in _tabs[@(w.windowId)]) {
            tab.tabParent = w;
            [result addObject:tab];
        }
    }
    return result;
}

+ (pid_t)pidUnderPointer {
    NSPoint p = NSEvent.mouseLocation;
    p.y = NSMaxY(NSScreen.screens.firstObject.frame) - p.y;
    NSArray *list = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    for (NSDictionary *d in list) {
        CGRect r;
        if ([d[(id)kCGWindowLayer] intValue] != 0 || [d[(id)kCGWindowAlpha] doubleValue] <= 0) continue;
        if (CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)d[(id)kCGWindowBounds], &r) && CGRectContainsPoint(r, NSPointToCGPoint(p))) {
            return [d[(id)kCGWindowOwnerPID] intValue];
        }
    }
    return 0;
}

- (NSScreen *)screenForPanel {
    NSArray<NSScreen *> *screens = NSScreen.screens;
    switch ([SwitcherConfig option:SwitcherOptPosition]) {
        case 1: {
            WindowModel *w = [[WindowManager sharedManager] focusedWindowOfPid:[NSWorkspace sharedWorkspace].frontmostApplication.processIdentifier];
            if (w && w.screenIndex >= 0 && w.screenIndex < (NSInteger)screens.count) return screens[w.screenIndex];
            return [self pointerScreen];
        }
        case 2: return screens.firstObject;
        default: return [self pointerScreen];
    }
}

/// Fills the list for a shortcut and selects the window to go to. NO when there is nothing to show.
- (BOOL)loadProfile:(NSInteger)index backwards:(BOOL)backwards {
    SwitcherFilter *f = [SwitcherFilter new];
    f.profile = _profiles[index];
    f.rules = [SwitcherConfig rules];
    f.activePid = _appPid;
    f.screen = [NSScreen.screens indexOfObject:_screen];
    if (f.profile.apps == SwitcherAppsUnderPointer) f.pointerPid = [SwitcherController pidUnderPointer];
    SwitcherFilter *before = _filter;
    _filter = f;
    NSArray<WindowModel *> *recent = [self filteredWindows];
    if (recent.count == 0) {
        _filter = before;
        return NO;
    }
    _profileIndex = index;
    _repeatKey = (UInt16)f.profile.keyCode;
    _modifier = (CGEventFlags)(f.profile.modifiers & (NSEventModifierFlagCommand | NSEventModifierFlagOption | NSEventModifierFlagControl));
    _model.query = @"";
    NSArray<WindowModel *> *shown = [self withTabs:[f sort:recent]];
    [_model setWindows:shown];
    // The window used just before, whatever the order: the second one, or the first if the app in front has none here.
    WindowModel *first = recent.firstObject;
    BOOL frontIsFirst = first.pid == _appPid && !first.isMinimized && !first.isWindowless && !first.app.isHidden;
    WindowModel *target = frontIsFirst && recent.count > 1 ? recent[1] : first;
    [_model selectIndex:backwards ? (NSInteger)shown.count - 1 : (NSInteger)[shown indexOfObject:target]];
    return YES;
}

- (void)trigger:(NSInteger)index backwards:(BOOL)backwards {
    if (index < 0 || index >= (NSInteger)_profiles.count) return;
    _nextRepeat = CFAbsoluteTimeGetCurrent() + MAX(0.2, NSEvent.keyRepeatDelay);
    if (_active) {
        if (index != _profileIndex) { // another shortcut while open: show its list instead
            if (_sticky || ![self loadProfile:index backwards:backwards]) return;
            _generation++;
            if (_shown) {
                [self usePanelStyle];
                [_panel relayout];
                [self loadDetails];
            }
            return;
        }
        [_model moveBy:backwards ? -1 : 1];
        if (_shown) [_panel selectionDidChange];
        return;
    }

    _appPid = [NSWorkspace sharedWorkspace].frontmostApplication.processIdentifier;
    _screen = [self screenForPanel];
    if (![self loadProfile:index backwards:backwards]) {
        [[WindowManager sharedManager] updateWindows];
        return;
    }
    _active = YES;
    _shown = NO;
    _sticky = NO;
    _generation++;
    [_quitRequested removeAllObjects];
    _upCount = 0;
    _openedAt = CFAbsoluteTimeGetCurrent();
    __weak typeof(self) weakSelf = self;
    _poll = [NSTimer timerWithTimeInterval:kPollInterval repeats:YES block:^(NSTimer *t) { [weakSelf tick]; }];
    [[NSRunLoop mainRunLoop] addTimer:_poll forMode:NSRunLoopCommonModes];
}

- (void)tick {
    if (!_active) return;
    BOOL stays = self.staysOpen;
    if (!stays && ![self modifierDown]) {
        // ⇥ can arrive a moment before macOS reports the modifier as down, so one reading isn't enough.
        if (++_upCount >= 2) [self commit];
        return;
    }
    _upCount = 0;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (!_shown && now - _openedAt >= (stays ? 0 : [SwitcherConfig option:SwitcherOptDelay] / 1000.0)) [self show];
    if (!stays && now >= _nextRepeat) {
        if (CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState, _repeatKey)) {
            BOOL back = (HeldModifiers() & kCGEventFlagMaskShift) != 0;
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

- (void)usePanelStyle {
    SwitcherStyle style = _filter.profile.style;
    if (style == SwitcherStyleThumbnails && !CGPreflightScreenCaptureAccess()) style = SwitcherStyleIcons;
    if (style != _panel.style) [_panel.thumbnails removeAllObjects];
    _panel.style = style;
}

- (void)show {
    _shown = YES;
    [self usePanelStyle];
    [_panel presentOnScreen:_screen];
    [self loadDetails];
    [self loadTabs];
    [[WindowManager sharedManager] updateWindows]; // catch anything the last scan missed

    __weak typeof(self) weakSelf = self;
    _clickMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown handler:^(NSEvent *e) {
        [weakSelf cancel];
    }];
}

/// Pictures arrive after the panel is up.
- (void)loadDetails {
    if (_panel.style != SwitcherStyleThumbnails) return;
    NSUInteger generation = _generation;
    CGSize points = [_panel thumbnailSize];
    CGFloat scale = _panel.screen.backingScaleFactor ?: 2;
    NSMutableArray<WindowModel *> *order = [_model.visible mutableCopy];
    WindowModel *selected = _model.selected;
    if (selected) { // the selected window first
        [order removeObject:selected];
        [order insertObject:selected atIndex:0];
    }
    __weak typeof(self) weakSelf = self;
    for (WindowModel *w in order) {
        CGWindowID wid = w.windowId;
        if (_panel.thumbnails[@(wid)] || w.isMinimized || w.app.isHidden || w.isWindowless || w.tabElement) continue;
        [_captureQueue addOperationWithBlock:^{
            NSImage *image = [SwitcherController pictureOfWindow:wid fitting:points scale:scale];
            if (!image) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                SwitcherController *s = weakSelf;
                if (!s || s->_generation != generation || !s->_active) return;
                s->_panel.thumbnails[@(wid)] = image;
                [s->_panel redraw];
            });
        }];
    }
}

/// Reads the tabs of the listed windows. They are remembered, so next time they are there at once.
- (void)loadTabs {
    if (![SwitcherConfig option:SwitcherOptTabs]) return;
    NSUInteger generation = _generation;
    NSMutableArray<WindowModel *> *windows = [NSMutableArray array];
    for (WindowModel *w in _model.visible) if (w.windowRef && !w.tabElement) [windows addObject:w];
    __weak typeof(self) weakSelf = self;
    dispatch_async(_tabQueue, ^{
        NSMutableDictionary<NSNumber *, NSArray<WindowModel *> *> *found = [NSMutableDictionary dictionary];
        for (WindowModel *w in windows) {
            NSArray<WindowModel *> *tabs = [SwitcherTabs backgroundTabsOf:w];
            if (tabs.count) found[@(w.windowId)] = tabs;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            SwitcherController *s = weakSelf;
            if (!s) return;
            s->_tabs = found;
            if (s->_generation == generation && s->_active && s->_shown) [s refresh];
        });
    });
}

- (void)updatePreview {
    WindowModel *w = _model.selected;
    BOOL can = _shown && [SwitcherConfig option:SwitcherOptPreview] && CGPreflightScreenCaptureAccess() && w && !w.isMinimized &&
               !w.isWindowless && !w.isOnOtherSpace && !w.tabElement && !w.app.isHidden;
    [_preview showWindow:can ? w.windowId : 0 below:_panel];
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
    [_preview hide];
    [_panel dismiss];
}

- (void)cancel { [self close]; }
- (void)cancelAll:(NSNotification *)note { [self close]; }

- (void)commit {
    WindowModel *target = _model.selected;
    [self close];
    if (!target || target.app.isTerminated) return;
    if (target.isUnvisited) {
        [target.app activateWithOptions:0];
        [self visit:target tries:8];
        return;
    }
    if (target.isWindowless) {
        // Like a click in the Dock: most apps open a window.
        [target.app unhide];
        if (target.app.bundleURL) {
            [[NSWorkspace sharedWorkspace] openApplicationAtURL:target.app.bundleURL configuration:[NSWorkspaceOpenConfiguration configuration] completionHandler:nil];
        } else {
            [target.app activateWithOptions:0];
        }
        return;
    }
    WindowModel *window = target.tabParent ?: target;
    [[WindowManager sharedManager] focusWindow:window];
    // Afterwards: every tab is a window of its own, so raising the old one would bring its tab back.
    if (target.tabElement) [SwitcherTabs select:target];
    if (![SwitcherConfig option:SwitcherOptMovePointer]) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSRect r = [SwitcherPreview frameOfWindow:window.windowId];
        if (NSIsEmptyRect(r) || NSPointInRect(NSEvent.mouseLocation, r)) return;
        CGWarpMouseCursorPosition(CGPointMake(NSMidX(r), NSMaxY(NSScreen.screens.firstObject.frame) - NSMidY(r)));
    });
}

#pragma mark - Updates while open

- (void)windowsChanged:(NSNotification *)note {
    if (!_active) [self updateYielding];
    if (!_active || !_shown) return;
    [self refresh];
}

- (void)refresh {
    NSArray<WindowModel *> *windows = [_filter sort:[self filteredWindows]];
    NSArray<NSNumber *> *before = [_model.visible valueForKey:@"windowId"];
    // Keep the order the panel opened with; new windows go last.
    NSMutableArray<WindowModel *> *ordered = [NSMutableArray array];
    for (NSNumber *wid in before) {
        for (WindowModel *w in windows) if (w.windowId == wid.unsignedIntValue) { [ordered addObject:w]; break; }
    }
    for (WindowModel *w in windows) if (![before containsObject:@(w.windowId)]) [ordered addObject:w];
    [_model setWindows:[self withTabs:ordered]];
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
    if ((w.isWindowless || w.isUnvisited) && action != SwitcherActionHideApp && action != SwitcherActionQuitApp) return;
    if (w.tabElement && action == SwitcherActionClose) {
        [SwitcherTabs close:w];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (self->_active && self->_shown) [self loadTabs];
        });
        return;
    }
    if (w.tabElement) w = w.tabParent;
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
    if (event.keyCode == kVK_Tab && self.staysOpen) { // plain ⇥; with the modifier it arrives as a shortcut
        [self switcherPanel:panel moveBy:(event.modifierFlags & NSEventModifierFlagShift) ? -1 : 1 row:NO];
        return YES;
    }

    switch (event.keyCode) {
        case kVK_LeftArrow: [self switcherPanel:panel moveBy:-1 row:NO]; return YES;
        case kVK_RightArrow: [self switcherPanel:panel moveBy:1 row:NO]; return YES;
        case kVK_UpArrow: [self switcherPanel:panel moveBy:-1 row:YES]; return YES;
        case kVK_DownArrow: [self switcherPanel:panel moveBy:1 row:YES]; return YES;
        case kVK_Return: case kVK_ANSI_KeypadEnter: case kVK_Space: [self commit]; return YES;
        default: break;
    }
    NSString *key = PlainCharacter(event);
    BOOL shift = (event.modifierFlags & NSEventModifierFlagShift) != 0;
    if ([SwitcherConfig option:SwitcherOptVim] && !shift) { // ⇧H still hides the app
        NSUInteger way = key.length == 1 ? [@"hlkj" rangeOfString:key].location : NSNotFound;
        if (way != NSNotFound) {
            [self switcherPanel:panel moveBy:way % 2 ? 1 : -1 row:way >= 2];
            return YES;
        }
    }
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

- (void)switcherPanelSelectionDidChange:(SwitcherPanel *)panel { [self updatePreview]; }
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
    if (CFAbsoluteTimeGetCurrent() - _lastAction < 1.0 || !self.staysOpen) {
        // Closing or hiding a window can hand the keyboard to another app: take it back.
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_active && self->_shown) [self->_panel makeKeyWindow];
        });
    } else {
        [self cancel];
    }
}

@end
