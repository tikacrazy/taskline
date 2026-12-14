#import <Cocoa/Cocoa.h>

/// Checks GitHub Releases for a newer version. Sends one anonymous HTTPS request to
/// api.github.com and nothing else; the user downloads the new version themselves.
@interface UpdateChecker : NSObject

/// repo is "owner/name". defaultsPrefix namespaces the stored dates and skipped version.
- (instancetype)initWithRepository:(NSString *)repo defaultsPrefix:(NSString *)prefix;

/// Checks if the last check was more than a day ago. Quiet unless an update is found.
- (void)checkInBackgroundIfDue;
/// Always checks and always reports the result.
- (void)checkNow;

+ (NSComparisonResult)compareVersion:(NSString *)a toVersion:(NSString *)b;

@end
