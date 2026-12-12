#import <Cocoa/Cocoa.h>
#import "AppDelegate.h"

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        // Write logs to ~/Library/Logs/Taskline.log (viewable in Console.app).
        NSString *logDir = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Logs"];
        [[NSFileManager defaultManager] createDirectoryAtPath:logDir withIntermediateDirectories:YES attributes:nil error:nil];
        freopen([[logDir stringByAppendingPathComponent:@"Taskline.log"] fileSystemRepresentation], "a+", stderr);

        NSString *version = [NSBundle mainBundle].infoDictionary[@"CFBundleShortVersionString"];
        NSLog(@"=== Taskline %@ starting ===", version);
        NSApplication *app = [NSApplication sharedApplication];
        AppDelegate *delegate = [[AppDelegate alloc] init];
        app.delegate = delegate;
        [app run];
        return 0;
    }
}
