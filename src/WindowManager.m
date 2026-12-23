#import "WindowManager.h"
#import <ApplicationServices/ApplicationServices.h>
#import <ServiceManagement/ServiceManagement.h>
#import "AXEventObserver.h"
#import "TasklinePrefs.h"
#import "FinderTagStore.h"
#import "WindowRecency.h"
#import "OffSpaceTracker.h"

NSString * const WindowManagerDidUpdateWindowsNotification = @"WindowManagerDidUpdateWindowsNotification";

// Maximum time to wait for an app to answer over Accessibility. The macOS default is 6s:
// right after login many apps are still starting up and don't answer, which stalls the taskbar.
static const float kAXScanTimeout = 0.5f;

@interface WindowManager () {
    NSTimer *_signatureTimer;
    NSTimer *_safetyTimer;
    NSTimer *_debounceTimer;
    NSUInteger _lastWindowListSignature;
    AXEventObserver *_axObservers;
    NSUInteger _scanCount;
    double _scanMs;
    NSUInteger _eventCount;
    NSCache<NSString *, NSImage *> *_iconCache;
    NSMutableSet<NSString *> *_hiddenBundleIds;
    NSMutableArray<NSString *> *_pinnedBundleIds;
    NSMutableArray<NSNumber *> *_orderedWindowIds;
    NSMutableArray<NSRunningApplication *> *_desktopHiddenApps;
    BOOL _isDesktopShown;
    BOOL _hasScannedOnce;
    dispatch_queue_t _scanQueue;
    BOOL _scanInFlight;
    BOOL _needsRescan;
    WindowRecency *_recency;
    CFAbsoluteTime _lastFocusNote;
    CFAbsoluteTime _lastSpaceChange;
    NSArray<WindowModel *> *_offSpaceWindows;
    // Scan queue only:
    OffSpaceTracker *_offSpaceTracker;
    NSMutableDictionary<NSNumber *, WindowModel *> *_knownWindows;
}
@property (nonatomic, strong, readwrite) NSArray<WindowModel *> *currentWindows;
@property (nonatomic, strong, readwrite) NSArray<WindowModel *> *hiddenWindows;
@property (nonatomic, assign, readwrite) BOOL isDesktopShown;
@end

@implementation WindowManager

+ (instancetype)sharedManager {
    static WindowManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[WindowManager alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _currentWindows = @[];
        _hiddenWindows = @[];
        _iconCache = [[NSCache alloc] init];
        _orderedWindowIds = [NSMutableArray array];
        _recency = [WindowRecency new];
        _offSpaceWindows = @[];
        _offSpaceTracker = [OffSpaceTracker new];
        _knownWindows = [NSMutableDictionary dictionary];
        _scanQueue = dispatch_queue_create("io.github.tikacrazy.taskline.windowscan", DISPATCH_QUEUE_SERIAL);

        // Load the list of hidden apps from UserDefaults
        NSArray *savedHidden = [[NSUserDefaults standardUserDefaults] objectForKey:@"TasklineHiddenBundleIDs"];
        if (savedHidden && [savedHidden isKindOfClass:[NSArray class]]) {
            _hiddenBundleIds = [NSMutableSet setWithArray:savedHidden];
        } else {
            // Hide Docker Desktop by default
            _hiddenBundleIds = [NSMutableSet setWithArray:@[ @"com.docker.docker" ]];
            [[NSUserDefaults standardUserDefaults] setObject:[_hiddenBundleIds allObjects] forKey:@"TasklineHiddenBundleIDs"];
        }

        _desktopHiddenApps = [NSMutableArray array];
        _isDesktopShown = NO;

        // Load the list of pinned apps from UserDefaults
        NSArray *savedPinned = [[NSUserDefaults standardUserDefaults] objectForKey:@"TasklinePinnedBundleIDs"];
        if (savedPinned && [savedPinned isKindOfClass:[NSArray class]]) {
            _pinnedBundleIds = [NSMutableArray arrayWithArray:savedPinned];
        } else {
            // Pin a few core apps by default
            _pinnedBundleIds = [NSMutableArray arrayWithObjects:
                @"com.apple.finder",
                @"com.apple.Safari",
                @"com.apple.Terminal",
                @"com.apple.systempreferences",
                nil];
            [[NSUserDefaults standardUserDefaults] setObject:_pinnedBundleIds forKey:@"TasklinePinnedBundleIDs"];
        }

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onPrefsChanged:)
                                                     name:TasklinePrefsDidChangeNotification
                                                   object:nil];
    }
    return self;
}

- (void)onPrefsChanged:(NSNotification *)note {
    [self updateWindows];
}

+ (BOOL)isAccessibilityTrusted {
    return AXIsProcessTrusted();
}

+ (void)requestAccessibilityPermissions {
    NSDictionary *options = @{(__bridge id)kAXTrustedCheckOptionPrompt: @YES};
    AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
}

+ (BOOL)isDockAutohideEnabled {
    CFPropertyListRef val = CFPreferencesCopyValue(CFSTR("autohide"), CFSTR("com.apple.dock"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (val) {
        BOOL res = [(__bridge id)val boolValue];
        CFRelease(val);
        return res;
    }
    return NO;
}

+ (void)setDockAutohideEnabled:(BOOL)enabled {
    CFPreferencesSetValue(CFSTR("autohide"), enabled ? kCFBooleanTrue : kCFBooleanFalse, CFSTR("com.apple.dock"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesSynchronize(CFSTR("com.apple.dock"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    system("killall Dock 2>/dev/null");
}

+ (BOOL)isDockHoverDisabled {
    CFPropertyListRef val = CFPreferencesCopyValue(CFSTR("autohide-delay"), CFSTR("com.apple.dock"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (val) {
        double d = [(__bridge id)val doubleValue];
        CFRelease(val);
        return (d >= 500.0);
    }
    return NO;
}

+ (void)setDockHoverDisabled:(BOOL)disabled {
    if (disabled) {
        CFPreferencesSetValue(CFSTR("autohide-delay"), (CFNumberRef)@(1000.0), CFSTR("com.apple.dock"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFPreferencesSetValue(CFSTR("autohide"), kCFBooleanTrue, CFSTR("com.apple.dock"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    } else {
        CFPreferencesSetValue(CFSTR("autohide-delay"), NULL, CFSTR("com.apple.dock"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    }
    CFPreferencesSynchronize(CFSTR("com.apple.dock"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    system("killall Dock 2>/dev/null");
}

+ (void)setDockAutohide:(BOOL)autohide hoverBlocked:(BOOL)blocked {
    CFPreferencesSetValue(CFSTR("autohide"), autohide ? kCFBooleanTrue : kCFBooleanFalse, CFSTR("com.apple.dock"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesSetValue(CFSTR("autohide-delay"), blocked ? (CFNumberRef)@(1000.0) : NULL, CFSTR("com.apple.dock"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesSynchronize(CFSTR("com.apple.dock"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    system("killall Dock 2>/dev/null");
}

+ (NSString *)launchAgentPath {
    NSString *folder = [@"~/Library/LaunchAgents" stringByExpandingTildeInPath];
    return [folder stringByAppendingPathComponent:@"io.github.tikacrazy.taskline.plist"];
}

+ (BOOL)isLaunchAtStartupEnabled {
    if (@available(macOS 13.0, *)) {
        SMAppService *service = [SMAppService mainAppService];
        if (service.status == SMAppServiceStatusEnabled) {
            return YES;
        }
    }
    NSString *plist = [self launchAgentPath];
    return [[NSFileManager defaultManager] fileExistsAtPath:plist];
}

+ (void)setLaunchAtStartupEnabled:(BOOL)enabled {
    NSString *plist = [self launchAgentPath];
    NSFileManager *fm = [NSFileManager defaultManager];

    if (@available(macOS 13.0, *)) {
        // Use a single mechanism (Login Item). Also using a LaunchAgent would launch the app twice at login.
        SMAppService *service = [SMAppService mainAppService];
        NSError *err = nil;
        BOOL loginItemOK = YES;
        if (enabled) {
            if (service.status != SMAppServiceStatusEnabled && ![service registerAndReturnError:&err]) {
                // Login Item registration failed: keep the LaunchAgent as a fallback
                NSLog(@"[Taskline] Login Item registration failed, falling back to LaunchAgent: %@", err);
                loginItemOK = NO;
            }
        } else {
            [service unregisterAndReturnError:nil];
        }
        if (loginItemOK) {
            [fm removeItemAtPath:plist error:nil];
            return;
        }
    }

    if (enabled) {
        NSString *folder = [@"~/Library/LaunchAgents" stringByExpandingTildeInPath];
        [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
        NSDictionary *dict = @{
            @"Label": @"io.github.tikacrazy.taskline",
            @"ProgramArguments": @[ [NSBundle mainBundle].executablePath ?: @"/Applications/Taskline.app/Contents/MacOS/Taskline" ],
            @"RunAtLoad": @YES,
            @"KeepAlive": @NO,
            @"ProcessType": @"Interactive"
        };
        [dict writeToFile:plist atomically:YES];
    } else {
        [fm removeItemAtPath:plist error:nil];
    }
}

// Older builds registered both a LaunchAgent and a Login Item: migrate to the Login Item only.
+ (void)migrateLaunchAtStartup {
    if (@available(macOS 13.0, *)) {
        NSString *plist = [self launchAgentPath];
        if ([[NSFileManager defaultManager] fileExistsAtPath:plist]) {
            [self setLaunchAtStartupEnabled:YES];
        }
    }
}

- (void)hideAppWithBundleId:(NSString *)bundleId {
    if (!bundleId) return;
    [_hiddenBundleIds addObject:bundleId];
    [[NSUserDefaults standardUserDefaults] setObject:[_hiddenBundleIds allObjects] forKey:@"TasklineHiddenBundleIDs"];
    [self updateWindows];
}

- (void)unhideAppWithBundleId:(NSString *)bundleId {
    if (!bundleId) return;
    [_hiddenBundleIds removeObject:bundleId];
    [[NSUserDefaults standardUserDefaults] setObject:[_hiddenBundleIds allObjects] forKey:@"TasklineHiddenBundleIDs"];
    [self updateWindows];
}

- (BOOL)isAppHiddenWithBundleId:(NSString *)bundleId {
    if (!bundleId) return NO;
    return [_hiddenBundleIds containsObject:bundleId];
}

- (NSSet<NSString *> *)allHiddenBundleIds {
    return [_hiddenBundleIds copy];
}

- (void)pinAppWithBundleId:(NSString *)bundleId {
    if (!bundleId || [_pinnedBundleIds containsObject:bundleId]) return;
    [_pinnedBundleIds addObject:bundleId];
    [[NSUserDefaults standardUserDefaults] setObject:_pinnedBundleIds forKey:@"TasklinePinnedBundleIDs"];
    [self updateWindows];
}

- (void)unpinAppWithBundleId:(NSString *)bundleId {
    if (!bundleId || ![_pinnedBundleIds containsObject:bundleId]) return;
    [_pinnedBundleIds removeObject:bundleId];
    [[NSUserDefaults standardUserDefaults] setObject:_pinnedBundleIds forKey:@"TasklinePinnedBundleIDs"];
    [self updateWindows];
}

- (BOOL)isAppPinnedWithBundleId:(NSString *)bundleId {
    if (!bundleId) return NO;
    return [_pinnedBundleIds containsObject:bundleId];
}

- (NSArray<NSString *> *)pinnedBundleIds {
    return [_pinnedBundleIds copy];
}

// Window tracking is event driven:
//  - NSWorkspace notifications (apps launched, quit, activated, hidden),
//  - an AXObserver per app (windows created, focus and title changes, moves) on a background thread,
//  - a cheap CoreGraphics check of the on-screen window list once a second (closed/minimized windows, z-order),
//  - a full rescan every few seconds as a safety net (also refreshes Dock badges).
// The old build rescanned every window over Accessibility 2.5 times a second.
static const NSTimeInterval kSignatureCheckInterval = 1.0;
static const NSTimeInterval kSafetyRescanInterval = 5.0;

- (void)startMonitoring {
    if (_signatureTimer) return;

    NSNotificationCenter *nc = [[NSWorkspace sharedWorkspace] notificationCenter];
    for (NSNotificationName name in @[NSWorkspaceDidActivateApplicationNotification,
                                      NSWorkspaceDidHideApplicationNotification,
                                      NSWorkspaceDidUnhideApplicationNotification,
                                      NSWorkspaceActiveSpaceDidChangeNotification]) {
        [nc addObserver:self selector:@selector(onWorkspaceChange:) name:name object:nil];
    }
    [nc addObserver:self selector:@selector(onAppLaunched:) name:NSWorkspaceDidLaunchApplicationNotification object:nil];
    [nc addObserver:self selector:@selector(onAppTerminated:) name:NSWorkspaceDidTerminateApplicationNotification object:nil];

    _axObservers = [AXEventObserver new];
    __weak typeof(self) weakSelf = self;
    _axObservers.onEvent = ^(BOOL geometryOnly) {
        WindowManager *s = weakSelf;
        if (s) s->_eventCount++;
        [weakSelf scheduleUpdateAfterDelay:(geometryOnly ? 0.30 : 0.06) trailing:geometryOnly];
    };
    _axObservers.onFocus = ^(pid_t pid, uint32_t windowId) {
        dispatch_async(dispatch_get_main_queue(), ^{
            // Background apps change their focused window too; only the app in front counts.
            if ([NSWorkspace sharedWorkspace].frontmostApplication.processIdentifier == pid) [weakSelf noteFocusedWindow:windowId];
        });
    };
    [_recency seedWithOrder:[WindowManager onScreenWindowIdsOfPid:0]];
    for (NSRunningApplication *app in [[NSWorkspace sharedWorkspace] runningApplications]) {
        if (app.activationPolicy == NSApplicationActivationPolicyRegular) {
            [_axObservers observePid:app.processIdentifier];
        }
    }

    [self updateWindows];

    _signatureTimer = [NSTimer scheduledTimerWithTimeInterval:kSignatureCheckInterval repeats:YES block:^(NSTimer * _Nonnull timer) {
        [weakSelf checkWindowListSignature];
    }];
    _signatureTimer.tolerance = 0.3;
    _safetyTimer = [NSTimer scheduledTimerWithTimeInterval:kSafetyRescanInterval repeats:YES block:^(NSTimer * _Nonnull timer) {
        [weakSelf updateWindows];
    }];
    _safetyTimer.tolerance = 1.0;

    // Optional: `defaults write io.github.tikacrazy.taskline TasklineLogScanStats -bool YES`
    // logs how many scans ran each minute (useful when reporting high CPU use).
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"TasklineLogScanStats"]) {
        [NSTimer scheduledTimerWithTimeInterval:60 repeats:YES block:^(NSTimer *t) {
            WindowManager *s = weakSelf;
            if (!s) return;
            NSLog(@"[WindowManager] Last minute: %lu scans, %.0f ms scanning, %lu AX events",
                  (unsigned long)s->_scanCount, s->_scanMs, (unsigned long)s->_eventCount);
            s->_scanCount = 0; s->_scanMs = 0; s->_eventCount = 0;
        }];
    }
}

- (void)stopMonitoring {
    [[[NSWorkspace sharedWorkspace] notificationCenter] removeObserver:self];
    [_signatureTimer invalidate];
    _signatureTimer = nil;
    [_safetyTimer invalidate];
    _safetyTimer = nil;
    [_axObservers stopAll];
    _axObservers = nil;
}

- (void)noteFocusedWindow:(CGWindowID)windowId {
    [_recency noteWindow:windowId];
    _lastFocusNote = CFAbsoluteTimeGetCurrent();
}

/// Ordinary windows on screen, front to back. pid 0 = every app.
+ (NSArray<NSNumber *> *)onScreenWindowIdsOfPid:(pid_t)pid {
    NSMutableArray<NSNumber *> *ids = [NSMutableArray array];
    NSArray *list = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    for (NSDictionary *d in list) {
        if ([d[(id)kCGWindowLayer] intValue] != 0) continue;
        if (pid != 0 && [d[(id)kCGWindowOwnerPID] intValue] != pid) continue;
        [ids addObject:d[(id)kCGWindowNumber]];
    }
    return ids;
}

- (NSArray<WindowModel *> *)windowsByRecentUse {
    NSMutableDictionary<NSNumber *, WindowModel *> *byId = [NSMutableDictionary dictionary];
    NSMutableArray<NSNumber *> *ids = [NSMutableArray array];
    for (NSArray<WindowModel *> *list in @[_currentWindows, _hiddenWindows, _offSpaceWindows]) {
        for (WindowModel *w in list) {
            if (!w.windowRef || w.windowId == 0 || w.isPinnedPlaceholder || w.isPinnedTag || w.app.isTerminated || byId[@(w.windowId)]) continue;
            byId[@(w.windowId)] = w;
            [ids addObject:@(w.windowId)];
        }
    }
    // The front app's front window is the one in use, even if its focus event hasn't arrived yet.
    pid_t front = [NSWorkspace sharedWorkspace].frontmostApplication.processIdentifier;
    for (NSNumber *wid in [WindowManager onScreenWindowIdsOfPid:front]) {
        if (byId[wid]) {
            [self noteFocusedWindow:wid.unsignedIntValue];
            break;
        }
    }
    NSMutableArray<WindowModel *> *result = [NSMutableArray array];
    for (NSNumber *wid in [_recency sortedIds:ids]) [result addObject:byId[wid]];
    return result;
}

- (void)onWorkspaceChange:(NSNotification *)note {
    if ([note.name isEqualToString:NSWorkspaceActiveSpaceDidChangeNotification]) _lastSpaceChange = CFAbsoluteTimeGetCurrent();
    [self updateWindows];
}

- (void)onAppLaunched:(NSNotification *)note {
    NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
    if (app.activationPolicy == NSApplicationActivationPolicyRegular) {
        [_axObservers observePid:app.processIdentifier];
    }
    [self updateWindows];
    // Apps often open their first window a moment after launching.
    [self scheduleUpdateAfterDelay:1.0 trailing:YES];
}

- (void)onAppTerminated:(NSNotification *)note {
    NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
    [_axObservers stopObservingPid:app.processIdentifier];
    [self updateWindows];
}

// Coalesces bursts of events into one scan. Leading mode fires at the first deadline;
// trailing mode keeps pushing the deadline back while events keep coming (e.g. dragging a window).
- (void)scheduleUpdateAfterDelay:(NSTimeInterval)delay trailing:(BOOL)trailing {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self scheduleUpdateAfterDelay:delay trailing:trailing]; });
        return;
    }
    NSDate *fireDate = [NSDate dateWithTimeIntervalSinceNow:delay];
    if (_debounceTimer.valid) {
        if (trailing || [fireDate compare:_debounceTimer.fireDate] == NSOrderedAscending) {
            _debounceTimer.fireDate = fireDate;
        }
        return;
    }
    __weak typeof(self) weakSelf = self;
    _debounceTimer = [NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer * _Nonnull timer) {
        [weakSelf updateWindows];
    }];
}

// A cheap fingerprint of the on-screen window list (ids in front-to-back order). Closing,
// minimizing or reordering windows changes it without any Accessibility round trips.
- (void)checkWindowListSignature {
    CFArrayRef list = CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID);
    if (!list) return;
    NSUInteger hash = 0;
    for (NSDictionary *dict in (__bridge NSArray *)list) {
        if ([dict[(id)kCGWindowLayer] intValue] != 0) continue;
        hash = hash * 31 + [dict[(id)kCGWindowNumber] unsignedIntegerValue];
    }
    CFRelease(list);
    if (hash != _lastWindowListSignature) {
        _lastWindowListSignature = hash;
        [self updateWindows];
    }
}

- (NSImage *)iconForApp:(NSRunningApplication *)app {
    if (!app || !app.bundleIdentifier) {
        return [NSImage imageWithSystemSymbolName:@"macwindow" accessibilityDescription:nil];
    }
    // Key by bundle path: an app that updates itself into a new folder (e.g. Discord
    // app-0.0.x) gets its icon reloaded instead of reusing the cached one.
    NSString *cacheKey = app.bundleURL.path ?: app.bundleIdentifier;
    NSImage *cached = [_iconCache objectForKey:cacheKey];
    if (cached) return cached;

    // Prefer the running process's icon, then fall back to the file icon.
    NSImage *icon = [app.icon copy];
    if (!icon && app.bundleURL) {
        icon = [[[NSWorkspace sharedWorkspace] iconForFile:app.bundleURL.path] copy];
    }
    BOOL isFallback = NO;
    if (!icon) {
        icon = [NSImage imageWithSystemSymbolName:@"macwindow" accessibilityDescription:nil];
        isFallback = YES;
    }
    if (icon) {
        // Keep icons crisp on Retina displays
        [icon setSize:NSMakeSize(128, 128)];
        // Right after an app launches (especially at login), LaunchServices may
        // not have registered the bundle yet and returns a blank icon. Don't cache during
        // that window so a later refresh picks up the real icon.
        NSDate *launched = app.launchDate;
        BOOL justLaunched = launched && [[NSDate date] timeIntervalSinceDate:launched] < 30.0;
        if (!isFallback && !justLaunched) {
            [_iconCache setObject:icon forKey:cacheKey];
        }
    }
    return icon;
}

// Work out which display a window is on (Screen 0, Screen 1, ...)
- (WindowModel *)focusedWindowOfPid:(pid_t)pid {
    for (NSArray<WindowModel *> *list in @[_currentWindows, _hiddenWindows]) {
        for (WindowModel *w in list) if (w.pid == pid && w.isFocused) return w;
    }
    return nil;
}

+ (NSInteger)screenIndexForPoint:(CGPoint)pt size:(CGSize)sz screenFrames:(NSArray<NSValue *> *)screens {
    if (screens.count <= 1) return 0;

    CGFloat primaryH = screens.firstObject.rectValue.size.height;
    CGFloat centerAxX = pt.x + (sz.width > 0 ? sz.width / 2.0 : 0);
    CGFloat centerAxY = pt.y + (sz.height > 0 ? sz.height / 2.0 : 0);
    NSPoint cocoaCenter = NSMakePoint(centerAxX, primaryH - centerAxY);

    for (NSUInteger i = 0; i < screens.count; i++) {
        if (NSPointInRect(cocoaCenter, screens[i].rectValue)) {
            return (NSInteger)i;
        }
    }

    // Fall back to the X axis
    for (NSUInteger i = 0; i < screens.count; i++) {
        NSRect sf = screens[i].rectValue;
        if (centerAxX >= sf.origin.x && centerAxX < (sf.origin.x + sf.size.width)) {
            return (NSInteger)i;
        }
    }
    return 0;
}

- (void)ensureWindowDoesNotOverlapTaskbar:(AXUIElementRef)win
                              screenIndex:(NSInteger)screenIdx
                                      pos:(CGPoint)pos
                                     size:(CGSize)size
                             screenFrames:(NSArray<NSValue *> *)screens {
    if (!win || !TasklinePrefs.showTaskbar) return;
    if (screenIdx < 0 || screenIdx >= screens.count) return;

    NSRect scrFrame = screens[screenIdx].rectValue;
    CGFloat primaryH = screens.firstObject.rectValue.size.height;

    // Top and bottom of the display in AX coordinates (y=0 at the top of the primary display)
    CGFloat screenTop = primaryH - (scrFrame.origin.y + scrFrame.size.height);
    CGFloat screenBottom = screenTop + scrFrame.size.height;
    CGFloat taskbarTop = screenBottom - [TasklinePrefs reservedBottomHeight]; // top edge of the taskbar (0 when it auto-hides)

    CGFloat windowBottom = pos.y + size.height;

    // 1. If the window's bottom overlaps the taskbar -> shrink it to sit just above the taskbar
    if (windowBottom > (taskbarTop + 2.0) && pos.y < taskbarTop) {
        CGFloat newHeight = taskbarTop - pos.y;
        if (newHeight >= 200.0 && fabs(newHeight - size.height) > 3.0) {
            CGSize newSize = CGSizeMake(size.width, newHeight);
            AXValueRef sVal = AXValueCreate(kAXValueTypeCGSize, &newSize);
            if (sVal) {
                AXUIElementSetAttributeValue(win, kAXSizeAttribute, sVal);
                CFRelease(sVal);
            }
        }
    }
    // 2. If a maximized window leaves a gap above the taskbar -> stretch it down to the taskbar's top edge
    else if (size.width >= scrFrame.size.width - 25.0 &&
             pos.y <= screenTop + 35.0 &&
             windowBottom < taskbarTop &&
             windowBottom >= (taskbarTop - 45.0)) {
        CGFloat newHeight = taskbarTop - pos.y;
        if (newHeight >= 200.0 && fabs(newHeight - size.height) > 3.0) {
            CGSize newSize = CGSizeMake(size.width, newHeight);
            AXValueRef sVal = AXValueCreate(kAXValueTypeCGSize, &newSize);
            if (sVal) {
                AXUIElementSetAttributeValue(win, kAXSizeAttribute, sVal);
                CFRelease(sVal);
            }
        }
    }
}

- (NSDictionary<NSString *, NSString *> *)fetchDockBadges {
    NSMutableDictionary<NSString *, NSString *> *badges = [NSMutableDictionary dictionary];
    NSRunningApplication *dockApp = [[NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.dock"] firstObject];
    if (!dockApp) return badges;

    AXUIElementRef dockRef = AXUIElementCreateApplication(dockApp.processIdentifier);
    if (!dockRef) return badges;
    AXUIElementSetMessagingTimeout(dockRef, kAXScanTimeout);

    CFTypeRef childrenVal = NULL;
    if (AXUIElementCopyAttributeValue(dockRef, kAXChildrenAttribute, &childrenVal) == kAXErrorSuccess && childrenVal) {
        for (id child in (__bridge NSArray *)childrenVal) {
            CFTypeRef subChildren = NULL;
            if (AXUIElementCopyAttributeValue((__bridge AXUIElementRef)child, kAXChildrenAttribute, &subChildren) == kAXErrorSuccess && subChildren) {
                for (id item in (__bridge NSArray *)subChildren) {
                    CFTypeRef statusLabel = NULL;
                    if (AXUIElementCopyAttributeValue((__bridge AXUIElementRef)item, (CFStringRef)@"AXStatusLabel", &statusLabel) == kAXErrorSuccess && statusLabel) {
                        NSString *badgeStr = [NSString stringWithFormat:@"%@", (__bridge id)statusLabel];
                        if (badgeStr.length > 0) {
                            CFTypeRef urlVal = NULL;
                            if (AXUIElementCopyAttributeValue((__bridge AXUIElementRef)item, (CFStringRef)@"AXURL", &urlVal) == kAXErrorSuccess && urlVal) {
                                if ([(__bridge id)urlVal isKindOfClass:[NSURL class]]) {
                                    NSURL *url = (__bridge NSURL *)urlVal;
                                    NSBundle *b = [NSBundle bundleWithURL:url];
                                    if (b.bundleIdentifier) {
                                        badges[b.bundleIdentifier] = badgeStr;
                                    }
                                }
                                CFRelease(urlVal);
                            }
                            CFTypeRef title = NULL;
                            if (AXUIElementCopyAttributeValue((__bridge AXUIElementRef)item, kAXTitleAttribute, &title) == kAXErrorSuccess && title) {
                                badges[(__bridge NSString *)title] = badgeStr;
                                CFRelease(title);
                            }
                        }
                        CFRelease(statusLabel);
                    }
                }
                CFRelease(subChildren);
            }
        }
        CFRelease(childrenVal);
    }
    CFRelease(dockRef);
    return badges;
}

- (NSString *)extractBadgeFromTitle:(NSString *)title {
    if (!title || title.length == 0) return nil;
    static NSRegularExpression *regex = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        regex = [NSRegularExpression regularExpressionWithPattern:@"\\((\\d+)\\)" options:0 error:nil];
    });
    NSTextCheckingResult *match = [regex firstMatchInString:title options:0 range:NSMakeRange(0, title.length)];
    if (match && match.numberOfRanges > 1) {
        NSRange r = [match rangeAtIndex:1];
        if (r.location != NSNotFound) {
            return [title substringWithRange:r];
        }
    }
    return nil;
}

// Called on the main thread. The Accessibility scan (slow, can be stalled by other apps)
// runs on a background queue so the taskbar UI never freezes.
- (void)updateWindows {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self updateWindows]; });
        return;
    }
    if (_scanInFlight) {
        _needsRescan = YES;
        return;
    }
    _scanInFlight = YES;
    _needsRescan = NO;

    NSMutableArray<NSValue *> *screenFrames = [NSMutableArray array];
    for (NSScreen *scr in [NSScreen screens]) {
        [screenFrames addObject:[NSValue valueWithRect:scr.frame]];
    }
    NSSet<NSString *> *hiddenIds = [_hiddenBundleIds copy];
    NSArray<NSRunningApplication *> *apps = [[NSWorkspace sharedWorkspace] runningApplications];
    pid_t frontPid = [[NSWorkspace sharedWorkspace] frontmostApplication].processIdentifier;

    _scanCount++;
    CFAbsoluteTime spaceChange = _lastSpaceChange;
    dispatch_async(_scanQueue, ^{
        CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
        NSMutableArray<WindowModel *> *allVisible = [NSMutableArray array];
        NSMutableArray<WindowModel *> *allHidden = [NSMutableArray array];
        [self scanApps:apps frontPid:frontPid hiddenIds:hiddenIds screenFrames:screenFrames
               visible:allVisible hidden:allHidden];
        NSArray<WindowModel *> *offSpace = [self offSpaceWindowsAfterScan:[allVisible arrayByAddingObjectsFromArray:allHidden] spaceChange:spaceChange];
        double ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;

        dispatch_async(dispatch_get_main_queue(), ^{
            self->_scanMs += ms;
            if (ms > 300.0) {
                NSLog(@"[WindowManager] Slow window scan: %.0f ms", ms);
            }
            self->_offSpaceWindows = offSpace;
            // A focus event that came in during the scan is newer than what the scan saw.
            if (self->_lastFocusNote < t0) {
                for (WindowModel *w in allVisible) if (w.isFocused) [self->_recency noteWindow:w.windowId];
                for (WindowModel *w in allHidden) if (w.isFocused) [self->_recency noteWindow:w.windowId];
            }
            [self applyScannedVisible:allVisible hidden:allHidden];
            self->_scanInFlight = NO;
            if (self->_needsRescan) {
                [self updateWindows];
            }
        });
    });
}

// Scan queue. macOS only reports windows on the visible Spaces, so remember the ones that went away with a Space.
- (NSArray<WindowModel *> *)offSpaceWindowsAfterScan:(NSArray<WindowModel *> *)scanned spaceChange:(CFAbsoluteTime)spaceChange {
    NSMutableSet<NSNumber *> *present = [NSMutableSet set];
    for (WindowModel *w in scanned) {
        [present addObject:@(w.windowId)];
        _knownWindows[@(w.windowId)] = w;
    }
    __block NSSet<NSNumber *> *existing = nil; // looked up only when a window is missing
    NSSet<NSNumber *> *off = [_offSpaceTracker updateWithPresent:present spaceChange:spaceChange now:CFAbsoluteTimeGetCurrent() existing:^BOOL(NSNumber *wid) {
        if (!existing) {
            NSArray *all = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionAll | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
            existing = [NSSet setWithArray:[all valueForKey:(id)kCGWindowNumber] ?: @[]];
        }
        WindowModel *w = self->_knownWindows[wid];
        if (!w || w.app.isTerminated || ![existing containsObject:wid]) return NO;
        CFTypeRef role = NULL;
        AXUIElementSetMessagingTimeout(w.windowRef, 0.2f);
        AXError err = AXUIElementCopyAttributeValue(w.windowRef, kAXRoleAttribute, &role);
        if (role) CFRelease(role);
        return err != kAXErrorInvalidUIElement;
    }];
    NSMutableArray<WindowModel *> *result = [NSMutableArray array];
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    for (NSNumber *wid in _knownWindows.allKeys) {
        WindowModel *w = _knownWindows[wid];
        if ([present containsObject:wid]) continue;
        if ([off containsObject:wid]) {
            w.isOnOtherSpace = YES;
            [result addObject:w];
        } else if (![_offSpaceTracker isUndecided:wid now:now]) {
            [_knownWindows removeObjectForKey:wid];
        }
    }
    return result;
}

// Runs on the background queue: only reads its inputs, never touches main-thread state.
- (void)scanApps:(NSArray<NSRunningApplication *> *)apps
        frontPid:(pid_t)frontPid
       hiddenIds:(NSSet<NSString *> *)hiddenIds
    screenFrames:(NSArray<NSValue *> *)screenFrames
         visible:(NSMutableArray<WindowModel *> *)allVisible
          hidden:(NSMutableArray<WindowModel *> *)allHidden {
    NSDictionary<NSString *, NSString *> *dockBadges = [self fetchDockBadges];

    // Collect real position & size from CoreGraphics (avoids error -25205 from Electron/Chrome)
    CFArrayRef cgList = CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID);
    NSMutableDictionary<NSNumber *, NSMutableArray<NSDictionary *> *> *cgWindowsByPID = [NSMutableDictionary dictionary];
    if (cgList) {
        for (id obj in (__bridge NSArray *)cgList) {
            NSDictionary *dict = (NSDictionary *)obj;
            NSNumber *layer = dict[(id)kCGWindowLayer];
            if ([layer intValue] != 0) continue;
            NSDictionary *bounds = dict[(id)kCGWindowBounds];
            CGFloat w = [bounds[@"Width"] doubleValue];
            CGFloat h = [bounds[@"Height"] doubleValue];
            if (w < 100 || h < 100) continue; // skip junk windows
            NSNumber *pid = dict[(id)kCGWindowOwnerPID];
            if (!cgWindowsByPID[pid]) {
                cgWindowsByPID[pid] = [NSMutableArray array];
            }
            [cgWindowsByPID[pid] addObject:dict];
        }
        CFRelease(cgList);
    }

    pid_t myPid = getpid();

    for (NSRunningApplication *app in apps) {
        if (app.activationPolicy != NSApplicationActivationPolicyRegular) {
            continue;
        }
        if (app.processIdentifier == myPid || app.isTerminated) {
            continue;
        }

        AXUIElementRef appRef = AXUIElementCreateApplication(app.processIdentifier);
        if (!appRef) continue;
        AXUIElementSetMessagingTimeout(appRef, kAXScanTimeout);

        AXUIElementRef focusedWinRef = NULL;
        if (app.processIdentifier == frontPid) {
            AXUIElementCopyAttributeValue(appRef, kAXFocusedWindowAttribute, (CFTypeRef *)&focusedWinRef);
        }

        CFTypeRef windowsVal = NULL;
        AXError err = AXUIElementCopyAttributeValue(appRef, kAXWindowsAttribute, &windowsVal);

        if (err == kAXErrorSuccess && windowsVal) {
            NSArray *windows = (__bridge NSArray *)windowsVal;
            NSMutableArray *cgWins = cgWindowsByPID[@(app.processIdentifier)];

            for (NSUInteger i = 0; i < windows.count; i++) {
                AXUIElementRef win = (__bridge AXUIElementRef)windows[i];

                // Skip internal helper windows (e.g. hidden 1x1 browser windows, Chrome's search bubble)
                CFTypeRef subroleVal = NULL;
                AXUIElementCopyAttributeValue(win, kAXSubroleAttribute, &subroleVal);
                NSString *subrole = (__bridge NSString *)subroleVal;
                if ([subrole isEqualToString:@"AXUnknown"]) {
                    if (subroleVal) CFRelease(subroleVal);
                    continue;
                }
                if (subroleVal) CFRelease(subroleVal);

                // 1. Check the window size
                AXValueRef sizeVal = NULL;
                CGSize size = CGSizeZero;
                BOOL hasAxSize = NO;
                if (AXUIElementCopyAttributeValue(win, kAXSizeAttribute, (CFTypeRef *)&sizeVal) == kAXErrorSuccess && sizeVal) {
                    AXValueGetValue(sizeVal, kAXValueTypeCGSize, &size);
                    CFRelease(sizeVal);
                    hasAxSize = YES;
                }

                // 2. Window position across displays
                AXValueRef posVal = NULL;
                CGPoint pos = CGPointZero;
                BOOL hasAxPos = NO;
                if (AXUIElementCopyAttributeValue(win, kAXPositionAttribute, (CFTypeRef *)&posVal) == kAXErrorSuccess && posVal) {
                    AXValueGetValue(posVal, kAXValueTypeCGPoint, &pos);
                    CFRelease(posVal);
                    hasAxPos = YES;
                }

                // Fall back to CoreGraphics ONLY when AX returns no size/position at all
                if ((!hasAxSize || !hasAxPos) && cgWins && i < cgWins.count) {
                    NSDictionary *b = cgWins[i][(id)kCGWindowBounds];
                    size = CGSizeMake([b[@"Width"] doubleValue], [b[@"Height"] doubleValue]);
                    pos = CGPointMake([b[@"X"] doubleValue], [b[@"Y"] doubleValue]);
                }

                // Skip windows that are too small (a real app window is at least 200x150)
                if (size.width < 200 || size.height < 150) {
                    continue;
                }

                NSInteger screenIdx = [WindowManager screenIndexForPoint:pos size:size screenFrames:screenFrames];

                // Lift the window if the taskbar covers it
                [self ensureWindowDoesNotOverlapTaskbar:win screenIndex:screenIdx pos:pos size:size screenFrames:screenFrames];

                // 3. Window title
                NSString *winTitle = nil;
                CFTypeRef titleVal = NULL;
                if (AXUIElementCopyAttributeValue(win, kAXTitleAttribute, &titleVal) == kAXErrorSuccess && titleVal) {
                    winTitle = [(__bridge NSString *)titleVal copy];
                    CFRelease(titleVal);
                }
                if (!winTitle || winTitle.length == 0) {
                    winTitle = app.localizedName;
                }

                // A full-screen window reaches the bottom of its display and (almost) the top; only then ask the app.
                BOOL isFull = NO;
                if (screenIdx < (NSInteger)screenFrames.count) {
                    NSRect sf = screenFrames[screenIdx].rectValue;
                    CGFloat bottom = screenFrames.firstObject.rectValue.size.height - (pos.y + size.height);
                    if (fabs(bottom - sf.origin.y) < 2 && size.height >= sf.size.height - 45) {
                        CFTypeRef fullVal = NULL;
                        if (AXUIElementCopyAttributeValue(win, CFSTR("AXFullScreen"), &fullVal) == kAXErrorSuccess && fullVal) {
                            isFull = CFGetTypeID(fullVal) == CFBooleanGetTypeID() && CFBooleanGetValue(fullVal);
                            CFRelease(fullVal);
                        }
                    }
                }

                // 4. Minimized & focused state
                BOOL isMin = NO;
                CFTypeRef minVal = NULL;
                if (AXUIElementCopyAttributeValue(win, kAXMinimizedAttribute, &minVal) == kAXErrorSuccess && minVal) {
                    isMin = [(__bridge id)minVal boolValue];
                    CFRelease(minVal);
                }

                BOOL isFocus = NO;
                if (focusedWinRef && CFEqual(focusedWinRef, win)) {
                    isFocus = YES;
                }

                NSImage *icon = [self iconForApp:app];

                WindowModel *model = [[WindowModel alloc] initWithPID:app.processIdentifier
                                                         appBundleId:app.bundleIdentifier
                                                             appName:app.localizedName
                                                             appIcon:icon
                                                         windowTitle:winTitle
                                                           windowRef:win
                                                         isMinimized:isMin
                                                           isFocused:isFocus
                                                         screenIndex:screenIdx
                                                                 app:app];

                NSString *badge = dockBadges[app.bundleIdentifier] ?: dockBadges[app.localizedName];
                if (!badge) {
                    badge = [self extractBadgeFromTitle:winTitle];
                }
                model.badgeValue = badge;
                model.isFullScreen = isFull;

                // Hidden apps (like Docker) go to the hidden list; everything else shows on the taskbar
                if ([hiddenIds containsObject:app.bundleIdentifier]) {
                    [allHidden addObject:model];
                } else {
                    [allVisible addObject:model];
                }
            }
            CFRelease(windowsVal);
        }

        if (focusedWinRef) CFRelease(focusedWinRef);
        CFRelease(appRef);
    }
}

// Main thread: merge pinned apps, keep a stable order and notify the taskbar on changes.
- (void)applyScannedVisible:(NSMutableArray<WindowModel *> *)allVisible hidden:(NSMutableArray<WindowModel *> *)allHidden {
    BOOL hiddenChanged = (allHidden.count != _hiddenWindows.count);
    _hiddenWindows = allHidden;

    // Collect bundle IDs that have visible windows
    NSMutableSet<NSString *> *openBundleIds = [NSMutableSet set];
    for (WindowModel *wm in allVisible) {
        if (wm.appBundleId) {
            [openBundleIds addObject:wm.appBundleId];
        }
    }

    // Create a placeholder for each pinned app with no open window
    for (NSString *pinnedBid in _pinnedBundleIds) {
        if (![openBundleIds containsObject:pinnedBid] && ![_hiddenBundleIds containsObject:pinnedBid]) {
            NSURL *appURL = [[NSWorkspace sharedWorkspace] URLForApplicationWithBundleIdentifier:pinnedBid];
            NSString *appPath = appURL.path;
            NSString *appName = nil;
            NSImage *icon = nil;
            if (appPath) {
                appName = [[NSFileManager defaultManager] displayNameAtPath:appPath];
                icon = [[NSWorkspace sharedWorkspace] iconForFile:appPath];
            }
            if (!appName || appName.length == 0) {
                appName = [pinnedBid componentsSeparatedByString:@"."].lastObject;
            }
            if (!icon) {
                icon = [NSImage imageWithSystemSymbolName:@"app.dashed" accessibilityDescription:nil];
            }

            WindowModel *placeholder = [[WindowModel alloc] initWithPID:0
                                                            appBundleId:pinnedBid
                                                                appName:appName
                                                                appIcon:icon
                                                            windowTitle:appName
                                                              windowRef:NULL
                                                            isMinimized:NO
                                                              isFocused:NO
                                                            screenIndex:-1
                                                                    app:nil];
            placeholder.isPinnedPlaceholder = YES;
            // Stable pseudo window ID used to track position
            placeholder.windowId = (CGWindowID)(abs((int)[pinnedBid hash]) | 0x80000000);
            [allVisible addObject:placeholder];
        }
    }

    // Sort allVisible by the saved stable order (so focusing a window doesn't reshuffle buttons)
    NSMutableDictionary<NSNumber *, WindowModel *> *visibleById = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, WindowModel *> *visibleByBundleId = [NSMutableDictionary dictionary];
    for (WindowModel *wm in allVisible) {
        visibleById[@(wm.windowId)] = wm;
        if (wm.appBundleId && !visibleByBundleId[wm.appBundleId]) {
            visibleByBundleId[wm.appBundleId] = wm;
        }
    }

    NSMutableArray<WindowModel *> *sortedVisible = [NSMutableArray array];
    NSMutableArray<NSNumber *> *newOrderedIds = [NSMutableArray array];

    // 1. Keep the existing _orderedWindowIds order
    for (NSNumber *wid in _orderedWindowIds) {
        WindowModel *wm = visibleById[wid];
        if (wm) {
            [sortedVisible addObject:wm];
            [newOrderedIds addObject:wid];
            [visibleById removeObjectForKey:wid];
            if (wm.appBundleId) [visibleByBundleId removeObjectForKey:wm.appBundleId];
        } else {
            // Check whether the old wid belongs to a pinned app that just switched state (placeholder <-> real window)
            for (NSString *pBid in _pinnedBundleIds) {
                CGWindowID pWid = (CGWindowID)(abs((int)[pBid hash]) | 0x80000000);
                if ([wid unsignedIntValue] == pWid) {
                    WindowModel *candidate = visibleByBundleId[pBid];
                    if (candidate && visibleById[@(candidate.windowId)]) {
                        [sortedVisible addObject:candidate];
                        [newOrderedIds addObject:@(candidate.windowId)];
                        [visibleById removeObjectForKey:@(candidate.windowId)];
                        [visibleByBundleId removeObjectForKey:pBid];
                    }
                    break;
                }
            }
        }
    }

    // 2. On first run, or if pinned apps are missing from the list, put pinned apps first
    for (NSString *pBid in _pinnedBundleIds) {
        WindowModel *candidate = visibleByBundleId[pBid];
        if (candidate && visibleById[@(candidate.windowId)]) {
            [sortedVisible addObject:candidate];
            [newOrderedIds addObject:@(candidate.windowId)];
            [visibleById removeObjectForKey:@(candidate.windowId)];
            [visibleByBundleId removeObjectForKey:pBid];
        }
    }

    // 3. Append the remaining windows
    for (WindowModel *wm in allVisible) {
        if (visibleById[@(wm.windowId)]) {
            [sortedVisible addObject:wm];
            [newOrderedIds addObject:@(wm.windowId)];
            [visibleById removeObjectForKey:@(wm.windowId)];
        }
    }

    _orderedWindowIds = newOrderedIds;
    allVisible = sortedVisible;

    BOOL changed = !_hasScannedOnce || (allVisible.count != _currentWindows.count);
    _hasScannedOnce = YES;

    if (!changed) {
        for (NSUInteger i = 0; i < allVisible.count; i++) {
            if (![allVisible[i] isEqualToWindowModel:_currentWindows[i]]) {
                changed = YES;
                break;
            }
        }
    }

    if (changed || hiddenChanged) {
        _currentWindows = allVisible;
        NSLog(@"[WindowManager] Scanned %lu visible windows, %lu hidden windows.", (unsigned long)allVisible.count, (unsigned long)allHidden.count);
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:WindowManagerDidUpdateWindowsNotification object:self];
            if ([self.delegate respondsToSelector:@selector(windowManagerDidUpdateWindows:)]) {
                [self.delegate windowManagerDidUpdateWindows:self->_currentWindows];
            }
        });
    }
}

- (void)reorderWindowsWithIds:(NSArray<NSNumber *> *)newOrder onScreen:(NSInteger)screenIdx {
    if (newOrder.count == 0) return;

    NSInteger firstIndex = NSNotFound;
    for (NSInteger i = 0; i < _orderedWindowIds.count; i++) {
        if ([newOrder containsObject:_orderedWindowIds[i]]) {
            firstIndex = i;
            break;
        }
    }

    [_orderedWindowIds removeObjectsInArray:newOrder];

    if (firstIndex == NSNotFound || firstIndex > _orderedWindowIds.count) {
        [_orderedWindowIds addObjectsFromArray:newOrder];
    } else {
        NSIndexSet *indexes = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(firstIndex, newOrder.count)];
        [_orderedWindowIds insertObjects:newOrder atIndexes:indexes];
    }

    // Apply the new order to _currentWindows immediately
    NSMutableDictionary<NSNumber *, WindowModel *> *map = [NSMutableDictionary dictionary];
    for (WindowModel *w in _currentWindows) {
        map[@(w.windowId)] = w;
    }
    NSMutableArray<WindowModel *> *res = [NSMutableArray array];
    for (NSNumber *wid in _orderedWindowIds) {
        if (map[wid]) [res addObject:map[wid]];
    }
    _currentWindows = res;

    // Persist the order in UserDefaults so it survives restarts
    NSMutableArray<NSString *> *savedAppOrder = [NSMutableArray array];
    for (WindowModel *wm in _currentWindows) {
        if (wm.appBundleId && ![savedAppOrder containsObject:wm.appBundleId]) {
            [savedAppOrder addObject:wm.appBundleId];
        }
    }
    [[NSUserDefaults standardUserDefaults] setObject:savedAppOrder forKey:@"TasklineSavedAppOrder"];
}

- (void)focusWindow:(WindowModel *)win {
    [self resetDesktopShown];
    if (!win || !win.windowRef) return;
    [self noteFocusedWindow:win.windowId];
    AXUIElementSetMessagingTimeout(win.windowRef, 1.0f); // don't freeze when the app is hung

    if (win.app && win.app.isHidden) {
        [win.app unhide];
    }
    if (win.isMinimized) {
        AXUIElementSetAttributeValue(win.windowRef, kAXMinimizedAttribute, kCFBooleanFalse);
    }

    AXUIElementPerformAction(win.windowRef, kAXRaiseAction);
    AXUIElementSetAttributeValue(win.windowRef, (CFStringRef)@"AXMain", kCFBooleanTrue);

    AXUIElementRef appRef = AXUIElementCreateApplication(win.pid);
    if (appRef) {
        AXUIElementSetAttributeValue(appRef, kAXFocusedWindowAttribute, win.windowRef);
        CFRelease(appRef);
    }

    if (win.app && !win.app.isTerminated) {
        [win.app activateWithOptions:0];
    }

    // Optimistically update focus/minimized state so rapid clicks toggle without waiting for AX rescan.
    for (WindowModel *w in _currentWindows) {
        BOOL match = (w == win || (w.windowId != 0 && w.windowId == win.windowId));
        w.isFocused = match;
        if (match) w.isMinimized = NO;
    }
    win.isMinimized = NO;
    win.isFocused = YES;
    [[NSNotificationCenter defaultCenter] postNotificationName:WindowManagerDidUpdateWindowsNotification object:self];
}

- (void)minimizeWindow:(WindowModel *)win {
    if (!win || !win.windowRef) return;
    AXUIElementSetAttributeValue(win.windowRef, kAXMinimizedAttribute, kCFBooleanTrue);

    // Optimistically update state so rapid second clicks immediately un-minimize.
    for (WindowModel *w in _currentWindows) {
        if (w == win || (w.windowId != 0 && w.windowId == win.windowId)) {
            w.isMinimized = YES;
            w.isFocused = NO;
        }
    }
    win.isMinimized = YES;
    win.isFocused = NO;
    [[NSNotificationCenter defaultCenter] postNotificationName:WindowManagerDidUpdateWindowsNotification object:self];
}

- (void)unminimizeWindow:(WindowModel *)win {
    if (!win || !win.windowRef) return;
    AXUIElementSetAttributeValue(win.windowRef, kAXMinimizedAttribute, kCFBooleanFalse);
    win.isMinimized = NO;
}

+ (BOOL)isFullScreen:(WindowModel *)win {
    if (!win.windowRef) return NO;
    CFTypeRef value = NULL;
    BOOL full = NO;
    AXUIElementSetMessagingTimeout(win.windowRef, 0.5f);
    if (AXUIElementCopyAttributeValue(win.windowRef, CFSTR("AXFullScreen"), &value) == kAXErrorSuccess && value) {
        full = CFGetTypeID(value) == CFBooleanGetTypeID() && CFBooleanGetValue(value);
        CFRelease(value);
    }
    return full;
}

- (void)toggleFullScreen:(WindowModel *)win {
    if (!win || !win.windowRef) return;
    if (win.isMinimized) [self unminimizeWindow:win];
    BOOL full = [WindowManager isFullScreen:win];
    AXUIElementSetAttributeValue(win.windowRef, CFSTR("AXFullScreen"), full ? kCFBooleanFalse : kCFBooleanTrue);
}

- (void)closeWindow:(WindowModel *)win {
    if (!win || !win.windowRef) return;
    AXUIElementRef closeBtn = NULL;
    AXError err = AXUIElementCopyAttributeValue(win.windowRef, kAXCloseButtonAttribute, (CFTypeRef *)&closeBtn);
    if (err == kAXErrorSuccess && closeBtn) {
        NSNumber *wid = @(win.windowId);
        dispatch_async(_scanQueue, ^{ [self->_offSpaceTracker windowIsClosing:wid]; });
        AXUIElementPerformAction(closeBtn, kAXPressAction);
        CFRelease(closeBtn);
    }
}

- (void)showDesktop {
    [self toggleShowDesktop];
}

- (void)toggleShowDesktop {
    if (!_isDesktopShown) {
        // Bring Finder forward first: macOS often ignores a request to hide the frontmost app.
        NSRunningApplication *finder = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.finder"].firstObject;
        [finder activateWithOptions:0];

        NSMutableArray<NSRunningApplication *> *appsToHide = [NSMutableArray array];
        pid_t myPid = [NSRunningApplication currentApplication].processIdentifier;
        for (NSRunningApplication *app in [[NSWorkspace sharedWorkspace] runningApplications]) {
            if (app.activationPolicy == NSApplicationActivationPolicyRegular &&
                app.processIdentifier != myPid &&
                app != finder &&
                !app.isHidden) {
                [appsToHide addObject:app];
                [app hide];
            }
        }
        _desktopHiddenApps = appsToHide;
        _isDesktopShown = YES;

        // Retry apps that were still in front when asked to hide.
        NSArray<NSRunningApplication *> *hidden = [appsToHide copy];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!self->_isDesktopShown) return;
            for (NSRunningApplication *app in hidden) {
                if (app.isTerminated || app.isHidden) continue;
                // The frontmost app may ignore -hide; the Accessibility "hidden" attribute still works.
                AXUIElementRef axApp = AXUIElementCreateApplication(app.processIdentifier);
                AXUIElementSetAttributeValue(axApp, kAXHiddenAttribute, kCFBooleanTrue);
                CFRelease(axApp);
            }
        });
    } else {
        // Restore every window that was hidden
        for (NSRunningApplication *app in _desktopHiddenApps) {
            if (!app.isTerminated) {
                [app unhide];
                AXUIElementRef axApp = AXUIElementCreateApplication(app.processIdentifier);
                AXUIElementSetAttributeValue(axApp, kAXHiddenAttribute, kCFBooleanFalse);
                CFRelease(axApp);
            }
        }
        [_desktopHiddenApps removeAllObjects];
        _isDesktopShown = NO;
    }
}

- (void)resetDesktopShown {
    _isDesktopShown = NO;
    [_desktopHiddenApps removeAllObjects];
}

@end
