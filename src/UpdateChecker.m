#import "UpdateChecker.h"
#import "Localization.h"

@implementation UpdateChecker {
    NSString *_repo;
    NSString *_prefix;
    BOOL _checking;
}

- (instancetype)initWithRepository:(NSString *)repo defaultsPrefix:(NSString *)prefix {
    self = [super init];
    if (self) {
        _repo = [repo copy];
        _prefix = [prefix copy];
    }
    return self;
}

- (NSString *)key:(NSString *)name {
    return [_prefix stringByAppendingString:name];
}

+ (NSComparisonResult)compareVersion:(NSString *)a toVersion:(NSString *)b {
    NSArray<NSString *> *pa = [a componentsSeparatedByString:@"."];
    NSArray<NSString *> *pb = [b componentsSeparatedByString:@"."];
    NSUInteger n = MAX(pa.count, pb.count);
    for (NSUInteger i = 0; i < n; i++) {
        NSInteger x = i < pa.count ? pa[i].integerValue : 0;
        NSInteger y = i < pb.count ? pb[i].integerValue : 0;
        if (x < y) return NSOrderedAscending;
        if (x > y) return NSOrderedDescending;
    }
    return NSOrderedSame;
}

- (void)checkInBackgroundIfDue {
    NSDate *last = [[NSUserDefaults standardUserDefaults] objectForKey:[self key:@"LastUpdateCheck"]];
    if (last && [[NSDate date] timeIntervalSinceDate:last] < 24 * 60 * 60) return;
    [self checkInteractive:NO];
}

- (void)checkNow {
    [self checkInteractive:YES];
}

- (void)checkInteractive:(BOOL)interactive {
    if (_checking) return;
    _checking = YES;

    NSString *urlString = [NSString stringWithFormat:@"https://api.github.com/repos/%@/releases/latest", _repo];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlString]];
    [req setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    req.timeoutInterval = 15;

    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    NSURLSession *session = [NSURLSession sessionWithConfiguration:cfg];
    [[session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSDictionary *json = nil;
        if (data && !error && [(NSHTTPURLResponse *)response statusCode] == 200) {
            json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_checking = NO;
            [self handleRelease:([json isKindOfClass:[NSDictionary class]] ? json : nil) interactive:interactive];
        });
    }] resume];
    [session finishTasksAndInvalidate];
}

- (void)handleRelease:(NSDictionary *)json interactive:(BOOL)interactive {
    NSString *appName = [NSBundle mainBundle].infoDictionary[@"CFBundleName"] ?: @"";
    NSString *current = [NSBundle mainBundle].infoDictionary[@"CFBundleShortVersionString"] ?: @"0";
    NSString *tag = json[@"tag_name"];

    if (![tag isKindOfClass:[NSString class]]) {
        if (interactive) {
            [self showAlertWithTitle:L(@"Couldn't Check for Updates")
                                text:L(@"GitHub could not be reached. Check your internet connection and try again.")
                             buttons:@[L(@"OK")]];
        }
        return;
    }
    [[NSUserDefaults standardUserDefaults] setObject:[NSDate date] forKey:[self key:@"LastUpdateCheck"]];

    NSString *latest = [tag hasPrefix:@"v"] ? [tag substringFromIndex:1] : tag;
    NSString *skipped = [[NSUserDefaults standardUserDefaults] stringForKey:[self key:@"SkippedVersion"]];
    BOOL newer = [UpdateChecker compareVersion:current toVersion:latest] == NSOrderedAscending;

    if (!newer || (!interactive && [skipped isEqualToString:latest])) {
        if (interactive) {
            [self showAlertWithTitle:[NSString stringWithFormat:L(@"%@ is up to date"), appName]
                                text:[NSString stringWithFormat:L(@"You have the latest version (%@)."), current]
                             buttons:@[L(@"OK")]];
        }
        return;
    }

    NSString *page = [json[@"html_url"] isKindOfClass:[NSString class]] ? json[@"html_url"]
        : [NSString stringWithFormat:@"https://github.com/%@/releases/latest", _repo];
    NSModalResponse r = [self showAlertWithTitle:[NSString stringWithFormat:L(@"%@ %@ is available"), appName, latest]
                                            text:[NSString stringWithFormat:L(@"You have version %@. Download the new version from GitHub, then replace the app in your Applications folder."), current]
                                         buttons:@[L(@"Download"), L(@"Later"), L(@"Skip This Version")]];
    if (r == NSAlertFirstButtonReturn) {
        [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:page]];
    } else if (r == NSAlertThirdButtonReturn) {
        [[NSUserDefaults standardUserDefaults] setObject:latest forKey:[self key:@"SkippedVersion"]];
    }
}

- (NSModalResponse)showAlertWithTitle:(NSString *)title text:(NSString *)text buttons:(NSArray<NSString *> *)buttons {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = title;
    alert.informativeText = text;
    for (NSString *b in buttons) [alert addButtonWithTitle:b];
    [NSApp activateIgnoringOtherApps:YES];
    return [alert runModal];
}

@end
