// Tests for the window switcher's logic. Run with `make test`.
#import "../src/WindowRecency.h"
#import "../src/OffSpaceTracker.h"
#import "../src/SwitcherModel.h"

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
        NSArray *mix = @[Win(1, 10, @"A", @"a"), min, Win(3, 20, @"B", @"c"), pin, Win(0, 30, @"C", @"no id")];
        CHECK([f apply:mix].count == 3);
        f.skipMinimizedAndHidden = YES; CHECK([f apply:mix].count == 2);
        f.skipMinimizedAndHidden = NO; f.onlyPid = 20; CHECK([f apply:mix].count == 2);
        f.onlyPid = 0; f.onlyScreen = 0; CHECK([f apply:mix].count == 1);
        f.onlyScreen = -1; f.ignoredBundleIds = [NSSet setWithObject:@"test.B"]; CHECK([f apply:mix].count == 1);

        // Layout
        CGSize screens[] = { {1600 * 0.85, 1200 * 0.8}, {1920 * 0.85, 1080 * 0.8}, {1024 * 0.85, 640 * 0.8} };
        NSInteger counts[] = { 0, 1, 5, 20, 60, 200 };
        for (int s = 0; s < 3; s++) for (int c = 0; c < 6; c++) for (int style = 0; style < 3; style++) {
            SwitcherLayout l = SwitcherLayoutMake(style, counts[c], screens[s]);
            CHECK(l.tile.width > 20 && l.tile.height > 20);
            CHECK(l.viewport.width <= screens[s].width + 0.5 && l.viewport.height <= screens[s].height + 0.5);
            CHECK(l.columns * l.rows >= counts[c]);
            CGRect last = SwitcherTileRect(l, MAX(0, counts[c] - 1));
            CHECK(CGRectGetMaxX(last) <= l.content.width + 0.5 && CGRectGetMaxY(last) <= l.content.height + 0.5);
        }
        CHECK(SwitcherLayoutMake(SwitcherStyleThumbnails, 4, screens[0]).tile.width > SwitcherLayoutMake(SwitcherStyleThumbnails, 60, screens[0]).tile.width);
    }
    if (failures) { printf("❌ %d check(s) failed\n", failures); return 1; }
    printf("✅ All switcher tests passed\n");
    return 0;
}
