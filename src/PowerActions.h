#import <Cocoa/Cocoa.h>

// Lock, sleep, restart and shut down. Restart and Shut Down always ask first:
// one stray click must never turn the Mac off.

void TLLockScreen(void);
void TLSleep(void);
void TLRestartAfterConfirming(void);
void TLShutDownAfterConfirming(void);
