#import "ShortcutRecorder.h"
#import "SwitcherController.h"
#import "HotkeyManager.h"
#import "Localization.h"
#import <Carbon/Carbon.h>

static const NSEventModifierFlags kModifiers = NSEventModifierFlagCommand | NSEventModifierFlagOption | NSEventModifierFlagControl | NSEventModifierFlagShift;

@implementation ShortcutRecorder {
    BOOL _recording;
    id _monitor;
}

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.bezelStyle = NSBezelStyleRounded;
        self.target = self;
        self.action = @selector(toggleRecording:);
        _keyCode = -1;
        [self updateTitle];
    }
    return self;
}

- (void)dealloc {
    if (_monitor) [NSEvent removeMonitor:_monitor];
}

- (void)setKeyCode:(NSInteger)keyCode { _keyCode = keyCode; [self updateTitle]; }
- (void)setModifiers:(NSEventModifierFlags)modifiers { _modifiers = modifiers; [self updateTitle]; }

- (void)updateTitle {
    if (_recording) self.title = L(@"Type a shortcut…");
    else if (_keyCode < 0) self.title = L(@"Click to record");
    else self.title = [HotkeyManager displayStringForKeyCode:(UInt32)_keyCode modifiers:_modifiers];
}

- (void)toggleRecording:(id)sender {
    if (_recording) {
        [self stop];
        return;
    }
    _recording = YES;
    [self updateTitle];
    __weak typeof(self) weakSelf = self;
    _monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown | NSEventMaskLeftMouseDown handler:^NSEvent *(NSEvent *event) {
        ShortcutRecorder *s = weakSelf;
        if (event.type == NSEventTypeKeyDown) {
            [s take:event.keyCode modifiers:event.modifierFlags & kModifiers];
            return nil;
        }
        // A click elsewhere stops recording; a click on the button does so through its action.
        if (event.window != s.window || !NSPointInRect([s convertPoint:event.locationInWindow fromView:nil], s.bounds)) [s stop];
        return event;
    }];
    [[SwitcherController shared] recordKeys:^(NSInteger keyCode) {
        [weakSelf take:keyCode modifiers:NSEventModifierFlagCommand];
    }];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(stop) name:NSApplicationDidResignActiveNotification object:nil];
}

- (void)stop {
    if (!_recording) return;
    _recording = NO;
    [NSEvent removeMonitor:_monitor];
    _monitor = nil;
    [[NSNotificationCenter defaultCenter] removeObserver:self name:NSApplicationDidResignActiveNotification object:nil];
    [[SwitcherController shared] recordKeys:nil];
    [self updateTitle];
}

- (void)viewWillMoveToWindow:(NSWindow *)window {
    [super viewWillMoveToWindow:window];
    if (!window) [self stop];
}

- (void)take:(NSInteger)keyCode modifiers:(NSEventModifierFlags)mods {
    if (!_recording) return;
    if (keyCode == kVK_Escape && mods == 0) {
        [self stop];
        return;
    }
    if ((keyCode == kVK_Delete || keyCode == kVK_ForwardDelete) && mods == 0) {
        _keyCode = -1;
        _modifiers = 0;
    } else {
        static const NSInteger functionKeys[] = { kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                                                  kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19 };
        BOOL function = NO;
        for (size_t i = 0; i < sizeof(functionKeys) / sizeof(*functionKeys); i++) function |= functionKeys[i] == keyCode;
        // Needs ⌘, ⌥ or ⌃, so the shortcut never swallows normal typing.
        if (!function && !(mods & ~NSEventModifierFlagShift)) {
            NSBeep();
            return;
        }
        _keyCode = keyCode;
        _modifiers = mods;
    }
    [self stop];
    if (self.onChange) self.onChange(_keyCode, _modifiers);
}

@end
