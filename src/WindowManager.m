#import "WindowManager.h"
#import <ApplicationServices/ApplicationServices.h>
#import <ServiceManagement/ServiceManagement.h>

NSString * const WindowManagerDidUpdateWindowsNotification = @"WindowManagerDidUpdateWindowsNotification";

// Maximum time to wait for an app to answer over Accessibility. The macOS default is 6s:
// right after login many apps are still starting up and don't answer, which stalls the taskbar.
static const float kAXScanTimeout = 0.5f;

@interface WindowManager () {
    NSTimer *_pollTimer;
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
    }
    return self;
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

- (void)startMonitoring {
    if (_pollTimer) return;

    NSNotificationCenter *nc = [[NSWorkspace sharedWorkspace] notificationCenter];
    [nc addObserver:self selector:@selector(onWorkspaceChange:) name:NSWorkspaceDidActivateApplicationNotification object:nil];
    [nc addObserver:self selector:@selector(onWorkspaceChange:) name:NSWorkspaceDidLaunchApplicationNotification object:nil];
    [nc addObserver:self selector:@selector(onWorkspaceChange:) name:NSWorkspaceDidTerminateApplicationNotification object:nil];
    [nc addObserver:self selector:@selector(onWorkspaceChange:) name:NSWorkspaceDidHideApplicationNotification object:nil];
    [nc addObserver:self selector:@selector(onWorkspaceChange:) name:NSWorkspaceDidUnhideApplicationNotification object:nil];

    [self updateWindows];

    _pollTimer = [NSTimer scheduledTimerWithTimeInterval:0.4 repeats:YES block:^(NSTimer * _Nonnull timer) {
        [self updateWindows];
    }];
}

- (void)stopMonitoring {
    [[[NSWorkspace sharedWorkspace] notificationCenter] removeObserver:self];
    if (_pollTimer) {
        [_pollTimer invalidate];
        _pollTimer = nil;
    }
}

- (void)onWorkspaceChange:(NSNotification *)note {
    [self updateWindows];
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
    if (!win) return;
    if (screenIdx < 0 || screenIdx >= screens.count) return;

    NSRect scrFrame = screens[screenIdx].rectValue;
    CGFloat primaryH = screens.firstObject.rectValue.size.height;

    // Top and bottom of the display in AX coordinates (y=0 at the top of the primary display)
    CGFloat screenTop = primaryH - (scrFrame.origin.y + scrFrame.size.height);
    CGFloat screenBottom = screenTop + scrFrame.size.height;
    CGFloat taskbarTop = screenBottom - 48.0; // top edge of the taskbar (48px)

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

    dispatch_async(_scanQueue, ^{
        CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
        NSMutableArray<WindowModel *> *allVisible = [NSMutableArray array];
        NSMutableArray<WindowModel *> *allHidden = [NSMutableArray array];
        [self scanApps:apps frontPid:frontPid hiddenIds:hiddenIds screenFrames:screenFrames
               visible:allVisible hidden:allHidden];
        double ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;

        dispatch_async(dispatch_get_main_queue(), ^{
            if (ms > 300.0) {
                NSLog(@"[WindowManager] Slow window scan: %.0f ms", ms);
            }
            [self applyScannedVisible:allVisible hidden:allHidden];
            self->_scanInFlight = NO;
            if (self->_needsRescan) {
                [self updateWindows];
            }
        });
    });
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
        for (WindowModel *w in allVisible) {
            NSLog(@"   -> [Screen %ld] %@: %@", (long)w.screenIndex, w.appName, w.windowTitle);
        }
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
}

- (void)minimizeWindow:(WindowModel *)win {
    if (!win || !win.windowRef) return;
    AXUIElementSetAttributeValue(win.windowRef, kAXMinimizedAttribute, kCFBooleanTrue);
}

- (void)closeWindow:(WindowModel *)win {
    if (!win || !win.windowRef) return;
    AXUIElementRef closeBtn = NULL;
    AXError err = AXUIElementCopyAttributeValue(win.windowRef, kAXCloseButtonAttribute, (CFTypeRef *)&closeBtn);
    if (err == kAXErrorSuccess && closeBtn) {
        AXUIElementPerformAction(closeBtn, kAXPressAction);
        CFRelease(closeBtn);
    }
}

- (void)showDesktop {
    [self toggleShowDesktop];
}

- (void)toggleShowDesktop {
    if (!_isDesktopShown) {
        NSMutableArray<NSRunningApplication *> *appsToHide = [NSMutableArray array];
        pid_t myPid = [NSRunningApplication currentApplication].processIdentifier;
        for (NSRunningApplication *app in [[NSWorkspace sharedWorkspace] runningApplications]) {
            if (app.activationPolicy == NSApplicationActivationPolicyRegular &&
                app.processIdentifier != myPid &&
                !app.isHidden) {
                [appsToHide addObject:app];
                [app hide];
            }
        }
        _desktopHiddenApps = appsToHide;
        _isDesktopShown = YES;

        // Activate Finder to reveal a clean desktop
        NSArray *finderApps = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.finder"];
        if (finderApps.count > 0) {
            [finderApps.firstObject activateWithOptions:0];
        }
    } else {
        // Restore every window that was hidden
        for (NSRunningApplication *app in _desktopHiddenApps) {
            if (!app.isTerminated) {
                [app unhide];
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
