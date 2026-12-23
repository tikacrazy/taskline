#import "HotkeyManager.h"
#import <Carbon/Carbon.h>

@implementation HotkeyManager {
    NSMutableDictionary<NSNumber *, void (^)(void)> *_handlers;
    NSMutableDictionary<NSNumber *, NSValue *> *_refs;
    NSMutableDictionary<NSNumber *, NSString *> *_groups;
    UInt32 _nextId;
    EventHandlerRef _eventHandler;
}

static OSStatus HotkeyEventHandler(EventHandlerCallRef next, EventRef event, void *userData) {
    EventHotKeyID hkID;
    if (GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID, NULL, sizeof(hkID), NULL, &hkID) == noErr) {
        HotkeyManager *mgr = (__bridge HotkeyManager *)userData;
        void (^handler)(void) = mgr->_handlers[@(hkID.id)];
        if (handler) dispatch_async(dispatch_get_main_queue(), handler);
    }
    return noErr;
}

+ (instancetype)shared {
    static HotkeyManager *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [HotkeyManager new]; });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _handlers = [NSMutableDictionary dictionary];
        _refs = [NSMutableDictionary dictionary];
        _groups = [NSMutableDictionary dictionary];
        EventTypeSpec spec = { kEventClassKeyboard, kEventHotKeyPressed };
        InstallApplicationEventHandler(&HotkeyEventHandler, 1, &spec, (__bridge void *)self, &_eventHandler);
    }
    return self;
}

static UInt32 CarbonModifiers(NSEventModifierFlags flags) {
    UInt32 m = 0;
    if (flags & NSEventModifierFlagCommand) m |= cmdKey;
    if (flags & NSEventModifierFlagOption) m |= optionKey;
    if (flags & NSEventModifierFlagControl) m |= controlKey;
    if (flags & NSEventModifierFlagShift) m |= shiftKey;
    return m;
}

- (BOOL)registerKeyCode:(UInt32)keyCode modifiers:(NSEventModifierFlags)modifiers handler:(void (^)(void))handler {
    return [self registerKeyCode:keyCode modifiers:modifiers group:@"" handler:handler];
}

- (BOOL)registerKeyCode:(UInt32)keyCode modifiers:(NSEventModifierFlags)modifiers group:(NSString *)group handler:(void (^)(void))handler {
    EventHotKeyID hkID = { .signature = 'TKCZ', .id = ++_nextId };
    EventHotKeyRef ref = NULL;
    OSStatus st = RegisterEventHotKey(keyCode, CarbonModifiers(modifiers), hkID, GetApplicationEventTarget(), 0, &ref);
    if (st != noErr || !ref) return NO;
    _handlers[@(hkID.id)] = [handler copy];
    _refs[@(hkID.id)] = [NSValue valueWithPointer:ref];
    _groups[@(hkID.id)] = group;
    return YES;
}

- (void)unregisterGroup:(NSString *)group {
    for (NSNumber *key in [_groups allKeysForObject:group]) {
        UnregisterEventHotKey((EventHotKeyRef)_refs[key].pointerValue);
        [_refs removeObjectForKey:key];
        [_groups removeObjectForKey:key];
        [_handlers removeObjectForKey:key];
    }
}

- (void)unregisterAll {
    for (NSString *group in [NSSet setWithArray:_groups.allValues]) [self unregisterGroup:group];
}

+ (NSString *)displayStringForKeyCode:(UInt32)keyCode modifiers:(NSEventModifierFlags)modifiers {
    NSMutableString *s = [NSMutableString string];
    if (modifiers & NSEventModifierFlagControl) [s appendString:@"⌃"];
    if (modifiers & NSEventModifierFlagOption) [s appendString:@"⌥"];
    if (modifiers & NSEventModifierFlagShift) [s appendString:@"⇧"];
    if (modifiers & NSEventModifierFlagCommand) [s appendString:@"⌘"];

    NSString *key = nil;
    switch (keyCode) {
        case kVK_Space: key = @"Space"; break;
        case kVK_Return: key = @"↩"; break;
        case kVK_Escape: key = @"⎋"; break;
        case kVK_Delete: key = @"⌫"; break;
        case kVK_Tab: key = @"⇥"; break;
        case kVK_LeftArrow: key = @"←"; break;
        case kVK_RightArrow: key = @"→"; break;
        case kVK_UpArrow: key = @"↑"; break;
        case kVK_DownArrow: key = @"↓"; break;
        case kVK_F1: key = @"F1"; break; case kVK_F2: key = @"F2"; break; case kVK_F3: key = @"F3"; break;
        case kVK_F4: key = @"F4"; break; case kVK_F5: key = @"F5"; break; case kVK_F6: key = @"F6"; break;
        case kVK_F7: key = @"F7"; break; case kVK_F8: key = @"F8"; break; case kVK_F9: key = @"F9"; break;
        case kVK_F10: key = @"F10"; break; case kVK_F11: key = @"F11"; break; case kVK_F12: key = @"F12"; break;
        default: break;
    }
    if (!key) {
        // Ask the current keyboard layout which character the key types.
        TISInputSourceRef source = TISCopyCurrentKeyboardLayoutInputSource();
        CFDataRef layoutData = source ? TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) : NULL;
        if (layoutData) {
            const UCKeyboardLayout *layout = (const UCKeyboardLayout *)CFDataGetBytePtr(layoutData);
            UInt32 deadKeys = 0;
            UniChar chars[4];
            UniCharCount len = 0;
            if (UCKeyTranslate(layout, (UInt16)keyCode, kUCKeyActionDisplay, 0, LMGetKbdType(),
                               kUCKeyTranslateNoDeadKeysBit, &deadKeys, 4, &len, chars) == noErr && len > 0) {
                key = [[NSString stringWithCharacters:chars length:len] uppercaseString];
            }
        }
        if (source) CFRelease(source);
    }
    [s appendString:key ?: [NSString stringWithFormat:@"#%u", keyCode]];
    return s;
}

@end
