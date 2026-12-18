#import <Cocoa/Cocoa.h>

@interface FinderTagAppEntry : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *bundleId;
@property (nonatomic, copy) NSArray<NSString *> *tags;
@property (nonatomic, readonly) NSImage *icon;
@end

/// Discovers macOS Finder tags on installed applications and resolves tag colors/icons.
@interface FinderTagStore : NSObject

/// All unique Finder tag names currently assigned to installed apps, sorted alphabetically.
+ (NSArray<NSString *> *)allDiscoveredTags;

/// All installed apps that have the given Finder tag (case-insensitive fallback), sorted by name.
+ (NSArray<FinderTagAppEntry *> *)appsWithTag:(NSString *)tagName;

/// Display color for a Finder tag name.
+ (NSColor *)colorForTag:(NSString *)tagName;

/// Rounded badge icon with a tag symbol for taskbar buttons and menus.
+ (NSImage *)tagIconForTag:(NSString *)tagName size:(CGFloat)size;

@end
