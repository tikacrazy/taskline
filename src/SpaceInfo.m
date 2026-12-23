#import "SpaceInfo.h"
#import <dlfcn.h>

typedef int (*ConnectionFunc)(void);
typedef CFArrayRef (*DisplaySpacesFunc)(int connection);
typedef CFArrayRef (*WindowSpacesFunc)(int connection, int mask, CFArrayRef windowIds);

static ConnectionFunc sConnection;
static DisplaySpacesFunc sDisplaySpaces;
static WindowSpacesFunc sWindowSpaces;

@implementation SpaceInfo {
    NSMutableDictionary<NSNumber *, NSNumber *> *_numbers;
    NSMutableDictionary<NSNumber *, NSNumber *> *_positions;
    NSMutableSet<NSNumber *> *_visible;
}

static NSNumber *IdOf(id space) {
    if (![space isKindOfClass:NSDictionary.class]) return nil;
    id value = space[@"id64"];
    return [value isKindOfClass:NSNumber.class] ? value : nil;
}

+ (instancetype)current {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sConnection = (ConnectionFunc)dlsym(RTLD_DEFAULT, "CGSMainConnectionID");
        sDisplaySpaces = (DisplaySpacesFunc)dlsym(RTLD_DEFAULT, "CGSCopyManagedDisplaySpaces");
        sWindowSpaces = (WindowSpacesFunc)dlsym(RTLD_DEFAULT, "CGSCopySpacesForWindows");
    });
    if (!sConnection || !sDisplaySpaces || !sWindowSpaces) return nil;
    id displays = CFBridgingRelease(sDisplaySpaces(sConnection()));
    if (![displays isKindOfClass:NSArray.class]) return nil;
    SpaceInfo *info = [SpaceInfo new];
    info->_numbers = [NSMutableDictionary dictionary];
    info->_positions = [NSMutableDictionary dictionary];
    info->_visible = [NSMutableSet set];
    NSInteger number = 0, position = 0;
    for (id display in displays) {
        if (![display isKindOfClass:NSDictionary.class]) return nil;
        NSNumber *now = IdOf(display[@"Current Space"]);
        if (now) [info->_visible addObject:now];
        id spaces = display[@"Spaces"];
        if (![spaces isKindOfClass:NSArray.class]) return nil;
        for (id space in spaces) {
            NSNumber *spaceId = IdOf(space);
            if (!spaceId) continue;
            info->_positions[spaceId] = @(++position);
            id type = space[@"type"];
            if ([type isKindOfClass:NSNumber.class] && [type integerValue] == 0) info->_numbers[spaceId] = @(++number);
        }
    }
    return info->_visible.count && position ? info : nil;
}

- (uint64_t)spaceOfWindow:(CGWindowID)windowId {
    id spaces = CFBridgingRelease(sWindowSpaces(sConnection(), 7, (__bridge CFArrayRef)@[@(windowId)])); // 7 = every kind of Space
    if (![spaces isKindOfClass:NSArray.class]) return 0;
    uint64_t first = 0;
    for (id s in spaces) { // a window on several Spaces counts as being on the visible one
        if (![s isKindOfClass:NSNumber.class]) continue;
        if ([_visible containsObject:s]) return [s unsignedLongLongValue];
        if (!first) first = [s unsignedLongLongValue];
    }
    return first;
}

- (BOOL)isVisible:(uint64_t)space { return [_visible containsObject:@(space)]; }
- (NSInteger)numberOfSpace:(uint64_t)space { return _numbers[@(space)].integerValue; }
- (NSInteger)positionOfSpace:(uint64_t)space { return _positions[@(space)].integerValue; }

@end
