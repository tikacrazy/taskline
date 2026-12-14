#import "PowerActions.h"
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
        SendSystemAppleEvent(kAERestart);
    }
}

void TLShutDownAfterConfirming(void) {
    if (Confirm(L(@"Shut down your Mac now?"), L(@"Apps will be asked to quit. Unsaved changes may be lost."), L(@"Shut Down"))) {
        SendSystemAppleEvent(kAEShutDown);
    }
}
