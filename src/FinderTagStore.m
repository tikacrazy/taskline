#import "FinderTagStore.h"

@implementation FinderTagAppEntry {
    NSImage *_icon;
}

- (NSImage *)icon {
    if (!_icon && _path) {
        _icon = [[NSWorkspace sharedWorkspace] iconForFile:_path];
        _icon.size = NSMakeSize(64, 64);
    }
    return _icon;
}

@end

@implementation FinderTagStore

+ (NSArray<NSString *> *)searchRoots {
    return @[
        @"/Applications",
        @"/System/Applications",
        @"/System/Library/CoreServices/Applications",
        [@"~/Applications" stringByExpandingTildeInPath],
    ];
}

+ (NSArray<FinderTagAppEntry *> *)scanAllAppsWithTags {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableDictionary<NSString *, FinderTagAppEntry *> *byPath = [NSMutableDictionary dictionary];

    void (^inspectApp)(NSString *) = ^(NSString *path) {
        if (!path || byPath[path]) return;
        NSURL *url = [NSURL fileURLWithPath:path];
        id tagObj = nil;
        [url getResourceValue:&tagObj forKey:NSURLTagNamesKey error:nil];
        NSArray<NSString *> *tags = [tagObj isKindOfClass:[NSArray class]] ? tagObj : nil;

        NSString *display = [fm displayNameAtPath:path];
        if ([display.pathExtension isEqualToString:@"app"]) {
            display = display.stringByDeletingPathExtension;
        }
        FinderTagAppEntry *entry = [FinderTagAppEntry new];
        entry.path = path;
        entry.name = display.length > 0 ? display : path.lastPathComponent.stringByDeletingPathExtension;
        entry.bundleId = [NSBundle bundleWithPath:path].bundleIdentifier;
        entry.tags = tags ?: @[];
        byPath[path] = entry;
    };

    inspectApp(@"/System/Library/CoreServices/Finder.app");
    for (NSString *root in [self searchRoots]) {
        NSArray<NSString *> *contents = [fm contentsOfDirectoryAtPath:root error:nil];
        for (NSString *name in contents) {
            NSString *path = [root stringByAppendingPathComponent:name];
            if ([name.pathExtension isEqualToString:@"app"]) {
                inspectApp(path);
                continue;
            }
            BOOL isDir = NO;
            if (![name hasPrefix:@"."] && [fm fileExistsAtPath:path isDirectory:&isDir] && isDir) {
                for (NSString *sub in [fm contentsOfDirectoryAtPath:path error:nil]) {
                    if ([sub.pathExtension isEqualToString:@"app"]) {
                        inspectApp([path stringByAppendingPathComponent:sub]);
                    }
                }
            }
        }
    }

    // Keep one entry per app name, preferring /Applications (matching StartMenuPanel).
    NSMutableDictionary<NSString *, FinderTagAppEntry *> *byName = [NSMutableDictionary dictionary];
    for (FinderTagAppEntry *e in byPath.allValues) {
        NSString *key = e.name.lowercaseString ?: e.path;
        FinderTagAppEntry *existing = byName[key];
        if (!existing || ([e.path hasPrefix:@"/Applications"] && ![existing.path hasPrefix:@"/Applications"])) {
            byName[key] = e;
        }
    }

    return [byName.allValues sortedArrayUsingComparator:^NSComparisonResult(FinderTagAppEntry *a, FinderTagAppEntry *b) {
        return [a.name localizedCaseInsensitiveCompare:b.name];
    }];
}

+ (NSArray<NSString *> *)allDiscoveredTags {
    NSMutableSet<NSString *> *tagSet = [NSMutableSet set];
    for (FinderTagAppEntry *entry in [self scanAllAppsWithTags]) {
        for (NSString *tag in entry.tags) {
            if (tag.length > 0) [tagSet addObject:tag];
        }
    }
    return [[tagSet allObjects] sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [a localizedCaseInsensitiveCompare:b];
    }];
}

+ (NSArray<FinderTagAppEntry *> *)appsWithTag:(NSString *)tagName {
    if (tagName.length == 0) return @[];
    NSMutableArray<FinderTagAppEntry *> *matches = [NSMutableArray array];
    for (FinderTagAppEntry *entry in [self scanAllAppsWithTags]) {
        for (NSString *t in entry.tags) {
            if ([t isEqualToString:tagName] || [t localizedCaseInsensitiveCompare:tagName] == NSOrderedSame) {
                [matches addObject:entry];
                break;
            }
        }
    }
    return matches;
}

+ (NSColor *)colorForTag:(NSString *)tagName {
    if (tagName.length == 0) return [NSColor systemBlueColor];
    NSString *lower = [tagName lowercaseString];

    // Standard macOS Finder tag names (English & Vietnamese)
    if ([lower isEqualToString:@"red"] || [lower isEqualToString:@"đỏ"]) {
        return [NSColor systemRedColor];
    }
    if ([lower isEqualToString:@"orange"] || [lower isEqualToString:@"cam"]) {
        return [NSColor systemOrangeColor];
    }
    if ([lower isEqualToString:@"yellow"] || [lower isEqualToString:@"vàng"]) {
        return [NSColor systemYellowColor];
    }
    if ([lower isEqualToString:@"green"] || [lower isEqualToString:@"xanh lá"]) {
        return [NSColor systemGreenColor];
    }
    if ([lower isEqualToString:@"blue"] || [lower isEqualToString:@"xanh dương"]) {
        return [NSColor systemBlueColor];
    }
    if ([lower isEqualToString:@"purple"] || [lower isEqualToString:@"tím"]) {
        return [NSColor systemPurpleColor];
    }
    if ([lower isEqualToString:@"gray"] || [lower isEqualToString:@"grey"] || [lower isEqualToString:@"xám"]) {
        return [NSColor systemGrayColor];
    }

    // Try NSURLLabelColorKey from an app that has this tag as its primary tag
    for (FinderTagAppEntry *entry in [self scanAllAppsWithTags]) {
        if (entry.tags.count > 0 && [entry.tags.firstObject localizedCaseInsensitiveCompare:tagName] == NSOrderedSame) {
            id colorObj = nil;
            [[NSURL fileURLWithPath:entry.path] getResourceValue:&colorObj forKey:NSURLLabelColorKey error:nil];
            if ([colorObj isKindOfClass:[NSColor class]]) {
                return (NSColor *)colorObj;
            }
        }
    }

    // Deterministic vibrant fallback palette based on tag name hash
    NSArray<NSColor *> *palette = @[
        [NSColor colorWithCalibratedRed:0.25 green:0.58 blue:0.98 alpha:1.0],
        [NSColor colorWithCalibratedRed:0.95 green:0.42 blue:0.35 alpha:1.0],
        [NSColor colorWithCalibratedRed:0.25 green:0.78 blue:0.52 alpha:1.0],
        [NSColor colorWithCalibratedRed:0.96 green:0.65 blue:0.20 alpha:1.0],
        [NSColor colorWithCalibratedRed:0.68 green:0.42 blue:0.95 alpha:1.0],
        [NSColor colorWithCalibratedRed:0.22 green:0.76 blue:0.86 alpha:1.0],
    ];
    return palette[[tagName hash] % palette.count];
}

+ (NSImage *)tagIconForTag:(NSString *)tagName size:(CGFloat)size {
    NSColor *bgColor = [self colorForTag:tagName];
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(size, size)];
    [image lockFocus];

    NSRect badgeRect = NSMakeRect(1, 1, size - 2, size - 2);
    CGFloat radius = MAX(4.0, size * 0.24);
    [bgColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:badgeRect xRadius:radius yRadius:radius] fill];

    // Subtle inner highlight border
    [[NSColor colorWithWhite:1.0 alpha:0.22] setStroke];
    NSBezierPath *border = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(badgeRect, 0.5, 0.5)
                                                          xRadius:MAX(3.0, radius - 0.5)
                                                          yRadius:MAX(3.0, radius - 0.5)];
    border.lineWidth = 1.0;
    [border stroke];

    NSImage *sym = [NSImage imageWithSystemSymbolName:@"tag.fill" accessibilityDescription:tagName];
    if (sym) {
        NSImageSymbolConfiguration *cfg = [NSImageSymbolConfiguration configurationWithPointSize:(size * 0.50)
                                                                                          weight:NSFontWeightSemibold];
        sym = [sym imageWithSymbolConfiguration:cfg];
        NSImage *tinted = [sym copy];
        [tinted lockFocus];
        [[NSColor whiteColor] set];
        NSRectFillUsingOperation(NSMakeRect(0, 0, tinted.size.width, tinted.size.height), NSCompositingOperationSourceAtop);
        [tinted unlockFocus];

        NSSize s = tinted.size;
        NSRect symRect = NSMakeRect((size - s.width) / 2.0, (size - s.height) / 2.0, s.width, s.height);
        [tinted drawInRect:symRect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
    }

    [image unlockFocus];
    return image;
}

@end
