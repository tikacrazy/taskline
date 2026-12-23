#import "SwitcherConfig.h"
#import "SwitcherModel.h"
#import "TasklinePrefs.h"
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>

static const NSUInteger kModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption | NSEventModifierFlagControl | NSEventModifierFlagShift;

static NSInteger Number(id value, NSInteger low, NSInteger high, NSInteger fallback) {
    if (![value isKindOfClass:NSNumber.class]) return fallback;
    double d = [value doubleValue];
    return d >= low && d <= high ? (NSInteger)d : fallback;
}

#pragma mark - Shortcuts

@implementation SwitcherProfile

/// Property name → largest value. The smallest and default value is 0, except for windowless.
+ (NSDictionary<NSString *, NSNumber *> *)choices {
    return @{ @"apps": @3, @"spaces": @2, @"screens": @1, @"minimized": @2, @"hidden": @2, @"fullScreen": @2,
              @"windowless": @2, @"order": @3, @"style": @2, @"staysOpen": @1 };
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _keyCode = -1;
        _windowless = SwitcherShowNever;
    }
    return self;
}

+ (instancetype)profileFromDictionary:(id)d {
    if (![d isKindOfClass:NSDictionary.class]) return nil;
    SwitcherProfile *p = [SwitcherProfile new];
    p.keyCode = Number(d[@"keyCode"], 0, 127, -1);
    p.modifiers = (NSUInteger)Number(d[@"modifiers"], 0, 0xFFFFFFFF, 0) & kModifierMask;
    [self.choices enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSNumber *max, BOOL *stop) {
        [p setValue:@(Number(d[name], 0, max.integerValue, [[p valueForKey:name] integerValue])) forKey:name];
    }];
    return p;
}

- (NSDictionary *)dictionary {
    NSMutableDictionary *d = [@{ @"keyCode": @(_keyCode), @"modifiers": @(_modifiers) } mutableCopy];
    for (NSString *name in SwitcherProfile.choices) d[name] = [self valueForKey:name];
    return d;
}

- (id)copyWithZone:(NSZone *)zone { return [SwitcherProfile profileFromDictionary:self.dictionary]; }

- (BOOL)clashesWith:(SwitcherProfile *)other {
    if (_keyCode < 0 || _keyCode != other.keyCode) return NO;
    return (_modifiers | NSEventModifierFlagShift) == (other.modifiers | NSEventModifierFlagShift);
}

@end

#pragma mark - Exceptions

@implementation SwitcherRule

+ (instancetype)ruleWithMatch:(NSInteger)match text:(NSString *)text hides:(BOOL)hides yields:(NSInteger)yields {
    SwitcherRule *r = [SwitcherRule new];
    r.match = match;
    r.text = text;
    r.hides = hides;
    r.yields = yields;
    return r;
}

+ (instancetype)ruleFromDictionary:(id)d {
    if (![d isKindOfClass:NSDictionary.class] || ![d[@"text"] isKindOfClass:NSString.class]) return nil;
    NSString *text = [d[@"text"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (text.length == 0 || text.length > 200) return nil; // an empty text would match everything
    return [self ruleWithMatch:Number(d[@"match"], 0, 2, 0) text:text hides:Number(d[@"hides"], 0, 1, 0) yields:Number(d[@"yields"], 0, 2, 0)];
}

- (NSDictionary *)dictionary {
    return @{ @"match": @(_match), @"text": _text ?: @"", @"hides": @(_hides), @"yields": @(_yields) };
}

- (BOOL)matchesBundleId:(NSString *)bundleId title:(NSString *)title {
    if (_text.length == 0) return NO;
    switch (_match) {
        case SwitcherMatchApp: return bundleId && [bundleId caseInsensitiveCompare:_text] == NSOrderedSame;
        case SwitcherMatchPrefix: return bundleId && [bundleId.lowercaseString hasPrefix:_text.lowercaseString];
        case SwitcherMatchTitle: return title.length > 0 && [[SwitcherModel fold:title] containsString:[SwitcherModel fold:_text]];
        default: return NO;
    }
}

+ (NSArray<SwitcherRule *> *)defaultRules {
    NSMutableArray *rules = [NSMutableArray array];
    for (NSString *bid in @[@"com.apple.ScreenSharing", @"com.microsoft.rdc.macos", @"com.parallels.desktop.console", @"com.vmware.fusion",
                            @"com.utmapp.UTM", @"com.teamviewer.TeamViewer", @"com.philandro.anydesk"]) {
        [rules addObject:[self ruleWithMatch:SwitcherMatchApp text:bid hides:NO yields:SwitcherYieldFullScreen]];
    }
    for (NSString *prefix in @[@"org.virtualbox.app.", @"com.citrix.receiver."]) {
        [rules addObject:[self ruleWithMatch:SwitcherMatchPrefix text:prefix hides:NO yields:SwitcherYieldFullScreen]];
    }
    return rules;
}

@end

#pragma mark - Shared settings

NSString * const SwitcherOptTheme = @"Theme";
NSString * const SwitcherOptContrast = @"HighContrast";
NSString * const SwitcherOptSize = @"Size";
NSString * const SwitcherOptMaxWidth = @"MaxWidth";
NSString * const SwitcherOptMaxHeight = @"MaxHeight";
NSString * const SwitcherOptFontSize = @"FontSize";
NSString * const SwitcherOptTruncation = @"Truncation";
NSString * const SwitcherOptAlignment = @"Alignment";
NSString * const SwitcherOptDelay = @"Delay";
NSString * const SwitcherOptFade = @"Fade";
NSString * const SwitcherOptTitles = @"ShowsTitles";
NSString * const SwitcherOptStatus = @"ShowsStatus";
NSString * const SwitcherOptBadges = @"ShowsBadges";
NSString * const SwitcherOptSpaceNumbers = @"ShowsSpaceNumbers";
NSString * const SwitcherOptButtons = @"ShowsButtons";
NSString * const SwitcherOptPosition = @"Position";
NSString * const SwitcherOptPreview = @"Preview";
NSString * const SwitcherOptMovePointer = @"MovesPointer";
NSString * const SwitcherOptVim = @"VimKeys";
NSString * const SwitcherOptTabs = @"ShowsTabs";

static NSString * const kProfilesKey = @"TasklineSwitcherShortcuts";
static NSString * const kRulesKey = @"TasklineSwitcherExceptions";

@implementation SwitcherConfig

/// name → smallest, largest, default
+ (NSDictionary<NSString *, NSArray<NSNumber *> *> *)table {
    static NSDictionary *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        table = @{
            SwitcherOptTheme: @[@0, @2, @0], SwitcherOptContrast: @[@0, @1, @0], SwitcherOptSize: @[@0, @2, @1],
            SwitcherOptMaxWidth: @[@30, @100, @85], SwitcherOptMaxHeight: @[@30, @100, @80], SwitcherOptFontSize: @[@10, @20, @12],
            SwitcherOptTruncation: @[@0, @2, @0], SwitcherOptAlignment: @[@0, @2, @0], SwitcherOptDelay: @[@0, @1000, @100],
            SwitcherOptFade: @[@0, @1, @0], SwitcherOptTitles: @[@0, @1, @1], SwitcherOptStatus: @[@0, @1, @1],
            SwitcherOptBadges: @[@0, @1, @1], SwitcherOptButtons: @[@0, @1, @1], SwitcherOptPosition: @[@0, @2, @0],
            SwitcherOptPreview: @[@0, @1, @0], SwitcherOptMovePointer: @[@0, @1, @0], SwitcherOptVim: @[@0, @1, @0],
            SwitcherOptTabs: @[@0, @1, @0], SwitcherOptSpaceNumbers: @[@0, @1, @0],
        };
    });
    return table;
}

+ (NSString *)keyFor:(NSString *)name { return [@"TasklineSwitcher" stringByAppendingString:name]; }

+ (NSInteger)option:(NSString *)name {
    NSArray<NSNumber *> *t = self.table[name];
    return Number([NSUserDefaults.standardUserDefaults objectForKey:[self keyFor:name]], t[0].integerValue, t[1].integerValue, t[2].integerValue);
}

+ (void)setOption:(NSString *)name to:(NSInteger)value {
    NSArray<NSNumber *> *t = self.table[name];
    if (!t) return;
    value = MAX(t[0].integerValue, MIN(t[1].integerValue, value));
    if (value == [self option:name]) return;
    [NSUserDefaults.standardUserDefaults setInteger:value forKey:[self keyFor:name]];
    [TasklinePrefs postChange];
}

+ (NSRange)limitsOf:(NSString *)name {
    NSArray<NSNumber *> *t = self.table[name];
    return NSMakeRange(t[0].unsignedIntegerValue, t[1].unsignedIntegerValue - t[0].unsignedIntegerValue);
}

+ (void)resetOptions:(NSArray<NSString *> *)names {
    for (NSString *name in names) [NSUserDefaults.standardUserDefaults removeObjectForKey:[self keyFor:name]];
    [TasklinePrefs postChange];
}

+ (NSInteger)maxProfiles { return 9; }

/// The two shortcuts Taskline starts with.
+ (NSArray<SwitcherProfile *> *)startingWith:(SwitcherProfile *)all {
    all.keyCode = kVK_Tab;
    SwitcherProfile *app = [all copy];
    app.keyCode = kVK_ANSI_Grave;
    app.apps = SwitcherAppsActive;
    return @[all, app];
}

/// Until the shortcuts are edited they follow the simpler settings of Taskline 1.2.
+ (NSArray<SwitcherProfile *> *)profilesFromOldSettings {
    static const NSUInteger mods[] = { NSEventModifierFlagOption, NSEventModifierFlagCommand, NSEventModifierFlagControl };
    SwitcherProfile *all = [SwitcherProfile new];
    all.modifiers = mods[TasklinePrefs.switcherShortcut];
    all.style = TasklinePrefs.switcherStyle;
    all.screens = TasklinePrefs.switcherCurrentScreenOnly ? 1 : 0;
    all.minimized = all.hidden = TasklinePrefs.switcherShowsMinimizedAndHidden ? SwitcherShowNormal : SwitcherShowNever;
    return [self startingWith:all];
}

+ (void)resetProfiles {
    SwitcherProfile *all = [SwitcherProfile new];
    all.modifiers = NSEventModifierFlagOption;
    [self setProfiles:[self startingWith:all]];
}

+ (NSArray<SwitcherProfile *> *)profiles {
    NSArray *saved = [NSUserDefaults.standardUserDefaults arrayForKey:kProfilesKey];
    if (!saved) return [self profilesFromOldSettings];
    NSMutableArray<SwitcherProfile *> *result = [NSMutableArray array];
    for (id d in saved) {
        SwitcherProfile *p = [SwitcherProfile profileFromDictionary:d];
        if (p && (NSInteger)result.count < self.maxProfiles) [result addObject:p];
    }
    return result;
}

+ (void)setProfiles:(NSArray<SwitcherProfile *> *)profiles {
    [NSUserDefaults.standardUserDefaults setObject:[profiles valueForKey:@"dictionary"] forKey:kProfilesKey];
    [TasklinePrefs postChange];
}

+ (NSArray<SwitcherRule *> *)rules {
    NSArray *saved = [NSUserDefaults.standardUserDefaults arrayForKey:kRulesKey];
    NSMutableArray<SwitcherRule *> *result = [NSMutableArray array];
    if (!saved) { // apps skipped in Taskline 1.2
        for (NSString *bid in TasklinePrefs.switcherIgnoredBundleIds) {
            [result addObject:[SwitcherRule ruleWithMatch:SwitcherMatchApp text:bid hides:YES yields:SwitcherYieldNever]];
        }
        [result addObjectsFromArray:[SwitcherRule defaultRules]];
        return result;
    }
    for (id d in saved) {
        SwitcherRule *r = [SwitcherRule ruleFromDictionary:d];
        if (r) [result addObject:r];
    }
    return result;
}

+ (void)setRules:(NSArray<SwitcherRule *> *)rules {
    [NSUserDefaults.standardUserDefaults setObject:[rules valueForKey:@"dictionary"] forKey:kRulesKey];
    [TasklinePrefs postChange];
}

@end
