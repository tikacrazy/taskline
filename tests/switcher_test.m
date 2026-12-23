// Tests for the window switcher's logic. Run with `make test`.
#import "../src/WindowRecency.h"
#import "../src/OffSpaceTracker.h"
#import "../src/SwitcherModel.h"
#import "../src/SwitcherConfig.h"

static int failures = 0;
#define CHECK(...) do { if (!(__VA_ARGS__)) { failures++; printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); } } while (0)

static WindowModel *Win(CGWindowID wid, pid_t pid, NSString *app, NSString *title) {
    WindowModel *w = [[WindowModel alloc] initWithPID:pid appBundleId:[@"test." stringByAppendingString:app] appName:app appIcon:nil
                                          windowTitle:title windowRef:NULL isMinimized:NO isFocused:NO screenIndex:wid % 2 app:nil];
    w.windowId = wid;
    return w;
}
static NSArray<WindowModel *> *Wins(NSInteger n) {
    NSMutableArray *a = [NSMutableArray array];
    for (NSInteger i = 1; i <= n; i++) [a addObject:Win((CGWindowID)i, 10, @"App", @"Window")];
    return a;
}

int main(void) {
    @autoreleasepool {
        // Most recently used order
        WindowRecency *r = [WindowRecency new];
        NSArray *ids = @[@1, @2, @3];
        CHECK([[r sortedIds:ids] isEqual:ids]);
        [r seedWithOrder:@[@3, @1, @0]];
        CHECK([[r sortedIds:ids] isEqual:(@[@3, @1, @2])]);
        [r noteWindow:1]; [r noteWindow:2]; [r noteWindow:0];
        CHECK([[r sortedIds:ids] isEqual:(@[@2, @1, @3])]);
        for (int i = 0; i < 20; i++) { // back and forth between two windows
            uint32_t target = [[r sortedIds:ids][1] unsignedIntValue];
            CHECK(target == (i % 2 ? 2u : 1u));
            [r noteWindow:target];
        }
        CHECK([[r sortedIds:@[@9, @3, @3]] isEqual:(@[@3, @9])]);
        for (uint32_t i = 1; i < 2000; i++) [r noteWindow:i];
        CHECK([[r sortedIds:@[@1, @1999]] isEqual:(@[@1999, @1])]);

        // Windows on another Space
        BOOL (^exists)(NSNumber *) = ^(NSNumber *n) { return YES; };
        NSSet *(^S)(NSArray *) = ^(NSArray *a) { return [NSSet setWithArray:a]; };
        OffSpaceTracker *t = [OffSpaceTracker new];
        CHECK([t updateWithPresent:S(@[@1, @2]) spaceChange:0 now:100 existing:exists].count == 0);
        CHECK([t updateWithPresent:S(@[@1]) spaceChange:0 now:105 existing:exists].count == 0); // 2 was closed
        CHECK([t updateWithPresent:S(@[@1]) spaceChange:110 now:110 existing:exists].count == 0);
        CHECK([[t updateWithPresent:S(@[@3]) spaceChange:110 now:110.5 existing:exists] isEqual:S(@[@1])]);
        CHECK([[t updateWithPresent:S(@[@3]) spaceChange:110 now:200 existing:exists] isEqual:S(@[@1])]); // stays known
        CHECK([[t updateWithPresent:S(@[@1]) spaceChange:201 now:201 existing:exists] isEqual:S(@[@3])]);
        CHECK([[t updateWithPresent:S(@[@1]) spaceChange:201 now:202 existing:^(NSNumber *n) { return NO; }] count] == 0);
        // The window vanishes just before macOS reports the Space change
        CHECK([t updateWithPresent:S(@[]) spaceChange:201 now:299 existing:exists].count == 0);
        CHECK([[t updateWithPresent:S(@[]) spaceChange:299.5 now:299.6 existing:exists] isEqual:S(@[@1])]);

        // Closed right after a Space change
        t = [OffSpaceTracker new];
        [t updateWithPresent:S(@[@1, @2]) spaceChange:400 now:400 existing:exists];
        [t windowIsClosing:@1];
        CHECK([[t updateWithPresent:S(@[]) spaceChange:400 now:401 existing:exists] isEqual:S(@[@2])]);
        CHECK(![t isUndecided:@1 now:401]);

        // Selection
        SwitcherModel *m = [SwitcherModel new];
        CHECK(m.selected == nil && m.selectedIndex == -1);
        [m moveBy:1]; [m moveRow:1 columns:4];
        CHECK(m.selectedIndex == -1);
        [m setWindows:Wins(1)]; [m moveBy:1];
        CHECK(m.selectedIndex == 0);
        [m setWindows:Wins(50)]; [m selectIndex:1];
        [m moveBy:-1]; [m moveBy:-1];
        CHECK(m.selectedIndex == 49);
        [m moveBy:1];
        CHECK(m.selectedIndex == 0);
        [m setWindows:Wins(10)]; [m selectIndex:3]; // rows of 4: 0-3, 4-7, 8-9
        [m moveRow:1 columns:4]; CHECK(m.selectedIndex == 7);
        [m moveRow:1 columns:4]; CHECK(m.selectedIndex == 9);
        [m selectIndex:1]; [m moveRow:-1 columns:4]; CHECK(m.selectedIndex == 9);
        NSArray *abc = @[Win(1, 1, @"A", @""), Win(2, 1, @"A", @""), Win(3, 1, @"A", @"")];
        [m setWindows:abc]; [m selectIndex:1];
        [m setWindows:@[abc[1], abc[0], abc[2]]]; CHECK(m.selected.windowId == 2 && m.selectedIndex == 0);
        [m selectIndex:1]; [m setWindows:@[abc[1], abc[2]]]; CHECK(m.selected.windowId == 3); // closed: the next one
        [m setWindows:@[abc[1]]]; CHECK(m.selected.windowId == 2);
        [m setWindows:@[]]; CHECK(m.selected == nil);

        // Search
        [m setWindows:@[Win(1, 1, @"Ghi chú", @"Tài liệu học"), Win(2, 2, @"Safari", @"Đồ ăn ngon"), Win(3, 3, @"TextEdit", @"RÉSUMÉ")]];
        m.query = @"tai lieu"; CHECK(m.visible.count == 1 && m.selected.windowId == 1);
        m.query = @"do an"; CHECK(m.visible.count == 1 && m.selected.windowId == 2);
        m.query = @"Đồ"; CHECK(m.visible.count == 1 && m.selected.windowId == 2);
        m.query = @"  resume text "; CHECK(m.visible.count == 1 && m.selected.windowId == 3);
        m.query = @"nothing here"; CHECK(m.visible.count == 0 && m.selected == nil);
        m.query = @""; CHECK(m.visible.count == 3 && m.selectedIndex == 0);
        m.query = nil; CHECK(m.visible.count == 3);

        // Filters
        SwitcherFilter *f = [SwitcherFilter new];
        WindowModel *min = Win(2, 20, @"B", @"b"); min.isMinimized = YES;
        WindowModel *pin = Win(9, 0, @"P", @"p"); pin.isPinnedPlaceholder = YES;
        WindowModel *away = Win(5, 40, @"D", @"Báo cáo"); away.isOnOtherSpace = YES;
        WindowModel *full = Win(7, 50, @"E", @"e"); full.isFullScreen = YES;
        WindowModel *none = Win(0x80000001, 60, @"AA", @"AA"); none.isWindowless = YES;
        NSArray *mix = @[Win(1, 10, @"A", @"a"), min, Win(3, 20, @"B", @"c"), pin, Win(0, 30, @"C", @"no id"), away, full, none];
        NSArray *(^Ids)(void) = ^{ return [[f sort:[f apply:mix]] valueForKey:@"windowId"]; };
        CHECK([Ids() isEqual:(@[@1, @2, @3, @5, @7])]);
        SwitcherProfile *p = f.profile;
        p.minimized = SwitcherShowNever; CHECK([Ids() isEqual:(@[@1, @3, @5, @7])]);
        p.minimized = SwitcherShowLast; CHECK([Ids() isEqual:(@[@1, @3, @5, @7, @2])]);
        p.minimized = 0; p.fullScreen = SwitcherShowNever; CHECK([Ids() isEqual:(@[@1, @2, @3, @5])]);
        p.fullScreen = 0; p.spaces = SwitcherSpacesVisible; CHECK([Ids() isEqual:(@[@1, @2, @3, @7])]);
        p.spaces = SwitcherSpacesOther; CHECK([Ids() isEqual:(@[@5])]);
        p.spaces = 0; p.apps = SwitcherAppsActive; f.activePid = 20; CHECK([Ids() isEqual:(@[@2, @3])]);
        p.apps = SwitcherAppsOther; CHECK([Ids() isEqual:(@[@1, @5, @7])]);
        p.apps = SwitcherAppsUnderPointer; f.pointerPid = 50; CHECK([Ids() isEqual:(@[@7])]);
        p.apps = 0; p.screens = 1; f.screen = 0; CHECK([Ids() isEqual:(@[@2])]);
        p.screens = 0; p.windowless = SwitcherShowNormal; CHECK([Ids() isEqual:(@[@1, @2, @3, @5, @7, @0x80000001])]);
        p.order = SwitcherOrderName; CHECK([Ids() isEqual:(@[@1, @0x80000001, @2, @3, @5, @7])]);
        p.windowless = SwitcherShowLast; CHECK([[Ids() lastObject] isEqual:@0x80000001]);
        p.order = SwitcherOrderNewest; CHECK([Ids() isEqual:(@[@7, @5, @3, @2, @1, @0x80000001])]);
        p.windowless = SwitcherShowNever; p.order = SwitcherOrderSpace; CHECK([Ids() isEqual:(@[@1, @2, @3, @7, @5])]);
        full.spacePosition = 1; away.spacePosition = 2; min.spacePosition = 3;
        CHECK([Ids() isEqual:(@[@1, @3, @7, @5, @2])]);
        full.spacePosition = away.spacePosition = min.spacePosition = 0;
        p.order = 0;

        // Exceptions
        SwitcherRule *(^Rule)(NSInteger, NSString *, BOOL) = ^(NSInteger k, NSString *s, BOOL h) { return [SwitcherRule ruleWithMatch:k text:s hides:h yields:2]; };
        f.rules = @[Rule(SwitcherMatchApp, @"test.b", YES)]; CHECK([Ids() isEqual:(@[@1, @5, @7])]);
        f.rules = @[Rule(SwitcherMatchPrefix, @"test.", YES)]; CHECK(Ids().count == 0);
        f.rules = @[Rule(SwitcherMatchApp, @"test.", YES)]; CHECK(Ids().count == 5);
        f.rules = @[Rule(SwitcherMatchTitle, @"bao cao", YES)]; CHECK([Ids() isEqual:(@[@1, @2, @3, @7])]);
        f.rules = @[Rule(SwitcherMatchApp, @"test.B", NO)]; CHECK(Ids().count == 5); // only leaves the keys
        CHECK([SwitcherRule ruleFromDictionary:@{ @"text": @"  " }] == nil && [SwitcherRule ruleFromDictionary:@"x"] == nil);
        CHECK([SwitcherRule ruleFromDictionary:@{ @"text": @5 }] == nil);
        SwitcherRule *rr = [SwitcherRule ruleFromDictionary:[Rule(1, @"com.x", YES) dictionary]];
        CHECK(rr.match == 1 && rr.hides && rr.yields == 2 && [rr.text isEqual:@"com.x"]);
        for (SwitcherRule *d in [SwitcherRule defaultRules]) CHECK(!d.hides && d.yields == SwitcherYieldFullScreen);

        // Saved shortcuts
        SwitcherProfile *a = [SwitcherProfile new]; a.keyCode = 48; a.modifiers = NSEventModifierFlagOption; a.order = 2; a.windowless = 0;
        CHECK([((SwitcherProfile *)[a copy]).dictionary isEqual:a.dictionary]);
        SwitcherProfile *bad = [SwitcherProfile profileFromDictionary:@{ @"keyCode": @"48", @"order": @99, @"style": @-1, @"apps": @3, @"modifiers": @1e30 }];
        CHECK(bad.keyCode == -1 && bad.order == 0 && bad.style == 0 && bad.apps == 3 && bad.modifiers == 0 && bad.windowless == SwitcherShowNever);
        CHECK([SwitcherProfile profileFromDictionary:@[]] == nil);
        SwitcherProfile *b2 = [a copy]; CHECK([a clashesWith:b2]);
        b2.modifiers |= NSEventModifierFlagShift; CHECK([a clashesWith:b2]);
        b2.modifiers = NSEventModifierFlagControl; CHECK(![a clashesWith:b2]);
        b2.modifiers = a.modifiers; b2.keyCode = 50; CHECK(![a clashesWith:b2]);
        CHECK(![[SwitcherProfile new] clashesWith:[SwitcherProfile new]]);

        // Settings: values from Taskline 1.2 carry over, bad values are ignored
        NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
        [ud setVolatileDomain:@{ @"TasklineSwitcherShortcut": @1, @"TasklineSwitcherStyle": @2, @"TasklineSwitcherCurrentScreenOnly": @YES,
                                 @"TasklineSwitcherShowsMinimizedAndHidden": @NO, @"TasklineSwitcherIgnoredBundleIDs": @[@"com.old"],
                                 @"TasklineSwitcherDelay": @5000, @"TasklineSwitcherMaxWidth": @50 } forName:NSArgumentDomain];
        NSArray<SwitcherProfile *> *old = [SwitcherConfig profiles];
        CHECK(old.count == 2 && old[0].keyCode == 48 && old[1].keyCode == 50 && old[1].apps == SwitcherAppsActive);
        CHECK(old[0].modifiers == NSEventModifierFlagCommand && old[0].style == 2 && old[0].screens == 1 && old[0].hidden == SwitcherShowNever);
        CHECK([SwitcherConfig rules].firstObject.hides && [[SwitcherConfig rules].firstObject.text isEqual:@"com.old"]);
        CHECK([SwitcherConfig option:SwitcherOptDelay] == 100 && [SwitcherConfig option:SwitcherOptMaxWidth] == 50);
        NSMutableArray *many = [NSMutableArray arrayWithObject:@"junk"];
        for (int i = 0; i < 20; i++) [many addObject:a.dictionary];
        [ud setVolatileDomain:@{ @"TasklineSwitcherShortcuts": many } forName:NSArgumentDomain];
        CHECK([SwitcherConfig profiles].count == 9 && [SwitcherConfig profiles][0].order == 2);

        // Layout
        CGSize screens[] = { {1600 * 0.85, 1200 * 0.8}, {1920 * 0.85, 1080 * 0.8}, {1024 * 0.85, 640 * 0.8} };
        NSInteger counts[] = { 0, 1, 5, 20, 60, 200 };
        for (int s = 0; s < 3; s++) for (int c = 0; c < 6; c++) for (int style = 0; style < 3; style++) for (int k = 0; k < 4; k++) {
            SwitcherMetrics looks[] = { {1, 12, YES}, {0.75, 10, NO}, {1.3, 20, YES}, {1.3, 12, NO} };
            SwitcherLayout l = SwitcherLayoutMake(style, counts[c], screens[s], looks[k]);
            CHECK(l.tile.width > 20 && l.tile.height > 20);
            CHECK(l.viewport.width <= screens[s].width + 0.5 && l.viewport.height <= screens[s].height + 0.5);
            CHECK(l.columns * l.rows >= counts[c]);
            CGRect last = SwitcherTileRect(l, MAX(0, counts[c] - 1));
            CHECK(CGRectGetMaxX(last) <= l.content.width + 0.5 && CGRectGetMaxY(last) <= l.content.height + 0.5);
        }
        SwitcherMetrics usual = { 1, 12, YES };
        CHECK(SwitcherLayoutMake(SwitcherStyleThumbnails, 4, screens[0], usual).tile.width > SwitcherLayoutMake(SwitcherStyleThumbnails, 60, screens[0], usual).tile.width);
    }
    if (failures) { printf("❌ %d check(s) failed\n", failures); return 1; }
    printf("✅ All switcher tests passed\n");
    return 0;
}
