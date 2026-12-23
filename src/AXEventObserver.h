#import <Foundation/Foundation.h>

/// Watches apps over Accessibility (AXObserver) on a private background thread, so a
/// hung app can never stall the taskbar. Reports "something changed" through onEvent.
@interface AXEventObserver : NSObject

/// Called on the observer thread. geometryOnly is YES for window move/resize events.
@property (nonatomic, copy) void (^onEvent)(BOOL geometryOnly);

/// Called on the observer thread when an app's focused window changes.
@property (nonatomic, copy) void (^onFocus)(pid_t pid, uint32_t windowId);

- (void)observePid:(pid_t)pid;
- (void)stopObservingPid:(pid_t)pid;
- (void)stopAll;

@end
