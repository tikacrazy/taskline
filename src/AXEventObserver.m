#import "AXEventObserver.h"
#import <ApplicationServices/ApplicationServices.h>

extern AXError _AXUIElementGetWindow(AXUIElementRef, uint32_t *);

@interface AXEventObserver () {
    NSThread *_thread;
    CFRunLoopRef _runLoop;
    dispatch_semaphore_t _ready;
    NSMutableDictionary<NSNumber *, id> *_observers; // pid -> AXObserverRef (thread-confined)
}
- (void)handleNotification:(CFStringRef)name element:(AXUIElementRef)element;
@end

static void AXEventCallback(AXObserverRef observer, AXUIElementRef element, CFStringRef notification, void *refcon) {
    [(__bridge AXEventObserver *)refcon handleNotification:notification element:element];
}

@implementation AXEventObserver

- (instancetype)init {
    self = [super init];
    if (self) {
        _observers = [NSMutableDictionary dictionary];
        _ready = dispatch_semaphore_create(0);
        _thread = [[NSThread alloc] initWithTarget:self selector:@selector(threadMain) object:nil];
        _thread.name = @"io.github.tikacrazy.taskline.axobserver";
        _thread.qualityOfService = NSQualityOfServiceUtility;
        [_thread start];
        dispatch_semaphore_wait(_ready, DISPATCH_TIME_FOREVER);
    }
    return self;
}

- (void)threadMain {
    @autoreleasepool {
        _runLoop = CFRunLoopGetCurrent();
        // A dummy source keeps the run loop alive while no app is observed yet.
        [[NSRunLoop currentRunLoop] addPort:[NSMachPort port] forMode:NSDefaultRunLoopMode];
        dispatch_semaphore_signal(_ready);
        while (![[NSThread currentThread] isCancelled]) {
            @autoreleasepool {
                [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate distantFuture]];
            }
        }
    }
}

- (void)performOnThread:(dispatch_block_t)block {
    if (!_runLoop) return;
    CFRunLoopPerformBlock(_runLoop, kCFRunLoopDefaultMode, block);
    CFRunLoopWakeUp(_runLoop);
}

- (void)observePid:(pid_t)pid {
    if (pid <= 0 || pid == getpid()) return;
    __weak typeof(self) weakSelf = self;
    [self performOnThread:^{
        [weakSelf addObserverForPid:pid];
    }];
}

- (void)addObserverForPid:(pid_t)pid {
    if (_observers[@(pid)]) return;
    AXObserverRef observer = NULL;
    if (AXObserverCreate(pid, AXEventCallback, &observer) != kAXErrorSuccess || !observer) return;

    AXUIElementRef app = AXUIElementCreateApplication(pid);
    AXUIElementSetMessagingTimeout(app, 0.5f);
    // Registered on the application element, these cover all of the app's windows.
    CFStringRef names[] = {
        kAXWindowCreatedNotification,
        kAXFocusedWindowChangedNotification,
        kAXMainWindowChangedNotification,
        kAXTitleChangedNotification,
        kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification,
        kAXUIElementDestroyedNotification,
        kAXWindowMovedNotification,
        kAXWindowResizedNotification,
    };
    int registered = 0;
    for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
        if (AXObserverAddNotification(observer, app, names[i], (__bridge void *)self) == kAXErrorSuccess) {
            registered++;
        }
    }
    CFRelease(app);

    if (registered == 0) {
        // The app isn't ready yet (or doesn't support Accessibility); the periodic checks still cover it.
        CFRelease(observer);
        return;
    }
    CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), kCFRunLoopDefaultMode);
    _observers[@(pid)] = (__bridge_transfer id)observer;
}

- (void)stopObservingPid:(pid_t)pid {
    __weak typeof(self) weakSelf = self;
    [self performOnThread:^{
        [weakSelf removeObserverForPid:pid];
    }];
}

- (void)removeObserverForPid:(pid_t)pid {
    id obj = _observers[@(pid)];
    if (!obj) return;
    AXObserverRef observer = (__bridge AXObserverRef)obj;
    CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), kCFRunLoopDefaultMode);
    [_observers removeObjectForKey:@(pid)];
}

- (void)stopAll {
    NSThread *thread = _thread;
    [self performOnThread:^{
        for (NSNumber *pid in self->_observers.allKeys) {
            [self removeObserverForPid:pid.intValue];
        }
        [thread cancel];
    }];
}

- (void)handleNotification:(CFStringRef)name element:(AXUIElementRef)element {
    void (^onFocus)(pid_t, uint32_t) = self.onFocus;
    if (onFocus && CFEqual(name, kAXFocusedWindowChangedNotification)) {
        pid_t pid = 0;
        uint32_t wid = 0;
        if (AXUIElementGetPid(element, &pid) == kAXErrorSuccess && _AXUIElementGetWindow(element, &wid) == kAXErrorSuccess && wid > 0) {
            onFocus(pid, wid);
        }
    }
    BOOL geometry = CFEqual(name, kAXWindowMovedNotification) || CFEqual(name, kAXWindowResizedNotification);
    void (^handler)(BOOL) = self.onEvent;
    if (handler) handler(geometry);
}

@end
