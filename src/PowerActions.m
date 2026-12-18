#import "PowerActions.h"
#import "TasklinePrefs.h"
#import "Localization.h"
#import <Carbon/Carbon.h>
#import <dlfcn.h>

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

static void SendPowerEventAfterOptionalForceQuit(OSType eventID) {
    if (!TasklinePrefs.forceQuitOnShutdown) {
        SendSystemAppleEvent(eventID);
        return;
    }

    pid_t myPid = [NSRunningApplication currentApplication].processIdentifier;
    NSMutableArray<NSRunningApplication *> *targets = [NSMutableArray array];
    for (NSRunningApplication *app in [[NSWorkspace sharedWorkspace] runningApplications]) {
        if (app.activationPolicy == NSApplicationActivationPolicyRegular &&
            app.processIdentifier != myPid &&
            ![app.bundleIdentifier isEqualToString:@"com.apple.finder"] &&
            !app.isTerminated) {
            [targets addObject:app];
            [app terminate];
        }
    }

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        [NSThread sleepForTimeInterval:0.5];
        for (NSRunningApplication *app in targets) {
            if (!app.isTerminated) {
                [app forceTerminate];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            SendSystemAppleEvent(eventID);
        });
    });
}

static NSScreen *ScreenForCurrentPointer(void) {
    NSPoint mouse = [NSEvent mouseLocation];
    for (NSScreen *s in [NSScreen screens]) {
        if (NSPointInRect(mouse, s.frame)) return s;
    }
    return [NSScreen screens].firstObject;
}

static void CenterWindowOnScreen(NSWindow *win, NSScreen *screen) {
    if (!win || !screen) return;
    NSRect sf = screen.visibleFrame;
    NSRect wf = win.frame;
    CGFloat x = NSMidX(sf) - NSWidth(wf) / 2.0;
    CGFloat y = sf.origin.y + NSHeight(sf) * 0.62 - NSHeight(wf) / 2.0;
    [win setFrameOrigin:NSMakePoint(x, y)];
}

static BOOL Confirm(NSString *title, NSString *text, NSString *button) {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.alertStyle = NSAlertStyleWarning;
    alert.messageText = title;
    alert.informativeText = text;
    [alert addButtonWithTitle:button];
    NSButton *cancel = [alert addButtonWithTitle:L(@"Cancel")];
    // Return/Enter cancels; the action needs a deliberate click.
    alert.buttons.firstObject.keyEquivalent = @"";
    cancel.keyEquivalent = @"\r";
    [alert layout];

    NSScreen *targetScreen = ScreenForCurrentPointer();
    NSWindow *alertWin = alert.window;
    CenterWindowOnScreen(alertWin, targetScreen);
    dispatch_async(dispatch_get_main_queue(), ^{
        CenterWindowOnScreen(alertWin, targetScreen);
    });

    [NSApp activateIgnoringOtherApps:YES];
    return [alert runModal] == NSAlertFirstButtonReturn;
}

void TLLockScreen(void) {
    typedef int (*SACLockScreenImmediateFunc)(void);
    SACLockScreenImmediateFunc func = (SACLockScreenImmediateFunc)dlsym(RTLD_DEFAULT, "SACLockScreenImmediate");
    if (!func) {
        void *handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY);
        if (handle) func = (SACLockScreenImmediateFunc)dlsym(handle, "SACLockScreenImmediate");
    }
    if (func) func();
}

void TLSleep(void) {
    SendSystemAppleEvent(kAESleep);
}

void TLRestartAfterConfirming(void) {
    if (Confirm(L(@"Restart your Mac now?"), L(@"Apps will be asked to quit. Unsaved changes may be lost."), L(@"Restart"))) {
        SendPowerEventAfterOptionalForceQuit(kAERestart);
    }
}

void TLShutDownAfterConfirming(void) {
    if (Confirm(L(@"Shut down your Mac now?"), L(@"Apps will be asked to quit. Unsaved changes may be lost."), L(@"Shut Down"))) {
        SendPowerEventAfterOptionalForceQuit(kAEShutDown);
    }
}
