#import "TasklinePrefs.h"
#import <Cocoa/Cocoa.h>

NSString * const TasklinePrefsDidChangeNotification = @"TasklinePrefsDidChangeNotification";

static NSString * const kGroupKey = @"TasklineGroupWindowsByApp";
static NSString * const kHideOnClickKey = @"TasklineHideOnTaskbarClick";
static NSString * const kForceQuitOnShutdownKey = @"TasklineForceQuitOnShutdown";
static NSString * const kAutoHideKey = @"TasklineAutoHideTaskbar";
static NSString * const kShortcutsKey = @"TasklineKeyboardShortcuts";
static NSString * const kRestoreDockKey = @"TasklineRestoreDockOnQuit";
static NSString * const kShowTaskbarKey = @"TasklineShowTaskbar";
static NSString * const kSwitcherKey = @"TasklineSwitcherEnabled";
static NSString * const kSwitcherShortcutKey = @"TasklineSwitcherShortcut";
static NSString * const kSwitcherStyleKey = @"TasklineSwitcherStyle";
static NSString * const kSwitcherScreenKey = @"TasklineSwitcherCurrentScreenOnly";
static NSString * const kSwitcherMinimizedKey = @"TasklineSwitcherShowsMinimizedAndHidden";
static NSString * const kSwitcherIgnoredKey = @"TasklineSwitcherIgnoredBundleIDs";
static NSString * const kUpdatesKey = @"TasklineCheckForUpdates";
static NSString * const kStartItemsKey = @"TasklineStartItems";
static NSString * const kPinnedTagsKey = @"TasklinePinnedTags";

@implementation TasklinePrefs

+ (void)initialize {
    if (self != [TasklinePrefs class]) return;
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{
        kGroupKey: @NO,
        kHideOnClickKey: @NO,
        kForceQuitOnShutdownKey: @NO,
        kAutoHideKey: @NO,
        kShortcutsKey: @YES,
        kRestoreDockKey: @YES,
        kUpdatesKey: @YES,
        kShowTaskbarKey: @YES,
        kSwitcherKey: @YES,
        kSwitcherMinimizedKey: @YES,
    }];
}

+ (void)setBool:(BOOL)value forKey:(NSString *)key {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d boolForKey:key] == value) return;
    [d setBool:value forKey:key];
    [self postChange];
}

+ (void)postChange {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:TasklinePrefsDidChangeNotification object:nil];
    });
}

+ (BOOL)groupWindowsByApp { return [[NSUserDefaults standardUserDefaults] boolForKey:kGroupKey]; }
+ (void)setGroupWindowsByApp:(BOOL)v { [self setBool:v forKey:kGroupKey]; }
+ (BOOL)hideOnTaskbarClick { return [[NSUserDefaults standardUserDefaults] boolForKey:kHideOnClickKey]; }
+ (void)setHideOnTaskbarClick:(BOOL)v { [self setBool:v forKey:kHideOnClickKey]; }
+ (BOOL)forceQuitOnShutdown { return [[NSUserDefaults standardUserDefaults] boolForKey:kForceQuitOnShutdownKey]; }
+ (void)setForceQuitOnShutdown:(BOOL)v { [self setBool:v forKey:kForceQuitOnShutdownKey]; }
+ (BOOL)autoHideTaskbar { return [[NSUserDefaults standardUserDefaults] boolForKey:kAutoHideKey]; }
+ (void)setAutoHideTaskbar:(BOOL)v { [self setBool:v forKey:kAutoHideKey]; }
+ (BOOL)keyboardShortcutsEnabled { return [[NSUserDefaults standardUserDefaults] boolForKey:kShortcutsKey]; }
+ (void)setKeyboardShortcutsEnabled:(BOOL)v { [self setBool:v forKey:kShortcutsKey]; }
+ (BOOL)restoreDockOnQuit { return [[NSUserDefaults standardUserDefaults] boolForKey:kRestoreDockKey]; }
+ (void)setRestoreDockOnQuit:(BOOL)v { [self setBool:v forKey:kRestoreDockKey]; }
+ (BOOL)checkForUpdatesAutomatically { return [[NSUserDefaults standardUserDefaults] boolForKey:kUpdatesKey]; }
+ (void)setCheckForUpdatesAutomatically:(BOOL)v { [self setBool:v forKey:kUpdatesKey]; }

+ (BOOL)showTaskbar { return [[NSUserDefaults standardUserDefaults] boolForKey:kShowTaskbarKey]; }
+ (void)setShowTaskbar:(BOOL)v { [self setBool:v forKey:kShowTaskbarKey]; }
+ (BOOL)switcherEnabled { return [[NSUserDefaults standardUserDefaults] boolForKey:kSwitcherKey]; }
+ (void)setSwitcherEnabled:(BOOL)v { [self setBool:v forKey:kSwitcherKey]; }
+ (BOOL)switcherCurrentScreenOnly { return [[NSUserDefaults standardUserDefaults] boolForKey:kSwitcherScreenKey]; }
+ (void)setSwitcherCurrentScreenOnly:(BOOL)v { [self setBool:v forKey:kSwitcherScreenKey]; }
+ (BOOL)switcherShowsMinimizedAndHidden { return [[NSUserDefaults standardUserDefaults] boolForKey:kSwitcherMinimizedKey]; }
+ (void)setSwitcherShowsMinimizedAndHidden:(BOOL)v { [self setBool:v forKey:kSwitcherMinimizedKey]; }

+ (NSInteger)choiceForKey:(NSString *)key {
    return MAX(0, MIN(2, [[NSUserDefaults standardUserDefaults] integerForKey:key]));
}
+ (NSInteger)switcherShortcut { return [self choiceForKey:kSwitcherShortcutKey]; }
+ (void)setSwitcherShortcut:(NSInteger)v {
    [[NSUserDefaults standardUserDefaults] setInteger:v forKey:kSwitcherShortcutKey];
    [self postChange];
}
+ (NSInteger)switcherStyle { return [self choiceForKey:kSwitcherStyleKey]; }
+ (void)setSwitcherStyle:(NSInteger)v {
    [[NSUserDefaults standardUserDefaults] setInteger:v forKey:kSwitcherStyleKey];
    [self postChange];
}
+ (NSArray<NSString *> *)switcherIgnoredBundleIds {
    return [[NSUserDefaults standardUserDefaults] stringArrayForKey:kSwitcherIgnoredKey] ?: @[];
}
+ (void)setSwitcherIgnoredBundleIds:(NSArray<NSString *> *)ids {
    [[NSUserDefaults standardUserDefaults] setObject:ids ?: @[] forKey:kSwitcherIgnoredKey];
    [self postChange];
}

+ (NSArray<NSString *> *)defaultStartItems {
    NSMutableArray<NSString *> *items = [NSMutableArray arrayWithArray:@[
        @"/System/Library/CoreServices/Finder.app",
        @"/Applications",
        @"~/Downloads",
        @"~/Documents",
    ]];
    // Apps are looked up by bundle id so the paths are right on every macOS version.
    for (NSString *bid in @[@"com.apple.systempreferences", @"com.apple.Safari", @"com.google.Chrome",
                            @"com.apple.Terminal", @"com.apple.Notes", @"com.apple.ActivityMonitor"]) {
        NSURL *url = [[NSWorkspace sharedWorkspace] URLForApplicationWithBundleIdentifier:bid];
        if (url.path) [items addObject:url.path];
    }
    return items;
}

+ (NSArray<NSString *> *)startItems {
    NSArray *saved = [[NSUserDefaults standardUserDefaults] arrayForKey:kStartItemsKey];
    return saved ?: [self defaultStartItems];
}

+ (void)setStartItems:(NSArray<NSString *> *)items {
    if (items) {
        [[NSUserDefaults standardUserDefaults] setObject:items forKey:kStartItemsKey];
    } else {
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:kStartItemsKey];
    }
    [self postChange];
}

+ (void)addStartItem:(NSString *)path {
    if (!path) return;
    NSString *abbr = [path stringByAbbreviatingWithTildeInPath];
    NSMutableArray *items = [[self startItems] mutableCopy];
    for (NSString *p in items) {
        if ([[p stringByExpandingTildeInPath] isEqualToString:[path stringByExpandingTildeInPath]]) return;
    }
    [items addObject:abbr];
    self.startItems = items;
}

+ (void)removeStartItem:(NSString *)path {
    NSString *target = [path stringByExpandingTildeInPath];
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *p in [self startItems]) {
        if (![[p stringByExpandingTildeInPath] isEqualToString:target]) [items addObject:p];
    }
    self.startItems = items;
}

+ (NSArray<NSString *> *)pinnedTags {
    NSArray *saved = [[NSUserDefaults standardUserDefaults] arrayForKey:kPinnedTagsKey];
    return saved ?: @[];
}

+ (void)setPinnedTags:(NSArray<NSString *> *)tags {
    if (tags) {
        [[NSUserDefaults standardUserDefaults] setObject:tags forKey:kPinnedTagsKey];
    } else {
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:kPinnedTagsKey];
    }
    [self postChange];
}

+ (void)pinTag:(NSString *)tagName {
    NSString *trimmed = [tagName stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0 || [self isTagPinned:trimmed]) return;
    NSMutableArray *tags = [[self pinnedTags] mutableCopy];
    [tags addObject:trimmed];
    self.pinnedTags = tags;
}

+ (void)unpinTag:(NSString *)tagName {
    if (tagName.length == 0) return;
    NSMutableArray *tags = [NSMutableArray array];
    for (NSString *t in [self pinnedTags]) {
        if (![t isEqualToString:tagName] && [t localizedCaseInsensitiveCompare:tagName] != NSOrderedSame) {
            [tags addObject:t];
        }
    }
    self.pinnedTags = tags;
}

+ (BOOL)isTagPinned:(NSString *)tagName {
    if (tagName.length == 0) return NO;
    for (NSString *t in [self pinnedTags]) {
        if ([t isEqualToString:tagName] || [t localizedCaseInsensitiveCompare:tagName] == NSOrderedSame) {
            return YES;
        }
    }
    return NO;
}

+ (CGFloat)reservedBottomHeight {
    return (self.autoHideTaskbar || !self.showTaskbar) ? 0.0 : 48.0;
}

@end
