#import "WindowModel.h"

extern AXError _AXUIElementGetWindow(AXUIElementRef, CGWindowID*);

@implementation WindowModel

- (instancetype)initWithPID:(pid_t)pid
                appBundleId:(NSString *)appBundleId
                    appName:(NSString *)appName
                    appIcon:(NSImage *)appIcon
                windowTitle:(NSString *)windowTitle
                  windowRef:(AXUIElementRef)windowRef
                isMinimized:(BOOL)isMinimized
                  isFocused:(BOOL)isFocused
                screenIndex:(NSInteger)screenIndex
                        app:(NSRunningApplication *)app {
    self = [super init];
    if (self) {
        _pid = pid;
        _appBundleId = [appBundleId copy];
        _appName = [appName copy];
        _appIcon = appIcon;
        _windowTitle = (windowTitle && windowTitle.length > 0) ? [windowTitle copy] : [appName copy];
        if (windowRef) {
            _windowRef = (AXUIElementRef)CFRetain(windowRef);
            CGWindowID wid = 0;
            if (_AXUIElementGetWindow(windowRef, &wid) == kAXErrorSuccess && wid > 0) {
                _windowId = wid;
            } else {
                _windowId = (CGWindowID)CFHash(windowRef);
            }
        } else {
            _windowRef = NULL;
            _windowId = 0;
        }
        _isMinimized = isMinimized;
        _isFocused = isFocused;
        _screenIndex = screenIndex;
        _app = app;
    }
    return self;
}

- (void)dealloc {
    if (_windowRef) {
        CFRelease(_windowRef);
        _windowRef = NULL;
    }
}

- (BOOL)isEqualToWindowModel:(WindowModel *)other {
    if (!other) return NO;
    if (_isPinnedPlaceholder != other.isPinnedPlaceholder) return NO;
    if (_isPinnedPlaceholder) {
        return [_appBundleId isEqualToString:other.appBundleId];
    }
    if (_pid != other.pid) return NO;
    if (_isMinimized != other.isMinimized) return NO;
    if (_isFocused != other.isFocused) return NO;
    if (_screenIndex != other.screenIndex) return NO;
    if (_badgeValue != other.badgeValue && ![_badgeValue isEqualToString:other.badgeValue]) return NO;
    if (![_windowTitle isEqualToString:other.windowTitle]) return NO;
    if (_windowRef && other.windowRef) {
        return CFEqual(_windowRef, other.windowRef);
    }
    return YES;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<WindowModel: %@ - '%@' (PID %d, Screen %ld, Min: %d, Focus: %d)>",
            _appName, _windowTitle, _pid, (long)_screenIndex, _isMinimized, _isFocused];
}

@end
