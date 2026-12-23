#import "SwitcherModel.h"

@implementation SwitcherFilter

- (instancetype)init {
    self = [super init];
    if (self) {
        _profile = [SwitcherProfile new];
        _rules = @[];
    }
    return self;
}

- (BOOL)isExcepted:(WindowModel *)w {
    for (SwitcherRule *r in _rules) {
        if (r.hides && [r matchesBundleId:w.appBundleId title:w.isWindowless ? nil : w.windowTitle]) return YES;
    }
    return NO;
}

- (NSArray<WindowModel *> *)apply:(NSArray<WindowModel *> *)windows {
    SwitcherProfile *p = _profile;
    NSMutableArray<WindowModel *> *result = [NSMutableArray array];
    for (WindowModel *w in windows) {
        if (w.isPinnedPlaceholder || w.isPinnedTag || w.windowId == 0) continue;
        if (p.apps == SwitcherAppsActive && w.pid != _activePid) continue;
        if (p.apps == SwitcherAppsOther && w.pid == _activePid) continue;
        if (p.apps == SwitcherAppsUnderPointer && w.pid != _pointerPid) continue;
        if (w.isWindowless) {
            if (p.windowless == SwitcherShowNever) continue;
        } else {
            if (p.spaces == SwitcherSpacesVisible && w.isOnOtherSpace) continue;
            if (p.spaces == SwitcherSpacesOther && !w.isOnOtherSpace) continue;
            if (p.screens == 1 && w.screenIndex != _screen) continue;
            if (p.minimized == SwitcherShowNever && w.isMinimized) continue;
            if (p.fullScreen == SwitcherShowNever && w.isFullScreen) continue;
        }
        if (p.hidden == SwitcherShowNever && w.app.isHidden) continue;
        if ([self isExcepted:w]) continue;
        [result addObject:w];
    }
    return [self moveLast:result];
}

- (BOOL)goesLast:(WindowModel *)w {
    SwitcherProfile *p = _profile;
    return (p.minimized == SwitcherShowLast && w.isMinimized) || (p.hidden == SwitcherShowLast && w.app.isHidden) ||
           (p.fullScreen == SwitcherShowLast && w.isFullScreen) || (p.windowless == SwitcherShowLast && w.isWindowless);
}

- (NSArray<WindowModel *> *)moveLast:(NSArray<WindowModel *> *)windows {
    NSMutableArray *first = [NSMutableArray array], *last = [NSMutableArray array];
    for (WindowModel *w in windows) [([self goesLast:w] ? last : first) addObject:w];
    return [first arrayByAddingObjectsFromArray:last];
}

- (NSArray<WindowModel *> *)sort:(NSArray<WindowModel *> *)windows {
    NSComparator compare = nil;
    switch (_profile.order) {
        case SwitcherOrderNewest: // window numbers only go up
            compare = ^NSComparisonResult(WindowModel *a, WindowModel *b) {
                if (a.isWindowless != b.isWindowless) return a.isWindowless ? NSOrderedDescending : NSOrderedAscending;
                return a.windowId > b.windowId ? NSOrderedAscending : a.windowId < b.windowId ? NSOrderedDescending : NSOrderedSame;
            };
            break;
        case SwitcherOrderName:
            compare = ^NSComparisonResult(WindowModel *a, WindowModel *b) {
                NSComparisonResult r = [a.appName ?: @"" localizedStandardCompare:b.appName ?: @""];
                return r != NSOrderedSame ? r : [a.windowTitle ?: @"" localizedStandardCompare:b.windowTitle ?: @""];
            };
            break;
        case SwitcherOrderSpace:
            compare = ^NSComparisonResult(WindowModel *a, WindowModel *b) {
                // Where macOS doesn't tell the Space: visible ones first.
                NSInteger x = a.spacePosition ?: (a.isOnOtherSpace ? NSIntegerMax : 0), y = b.spacePosition ?: (b.isOnOtherSpace ? NSIntegerMax : 0);
                return x < y ? NSOrderedAscending : x > y ? NSOrderedDescending : NSOrderedSame;
            };
            break;
        default: return windows;
    }
    return [self moveLast:[windows sortedArrayWithOptions:NSSortStable usingComparator:compare]];
}

@end

@implementation SwitcherModel {
    NSArray<WindowModel *> *_all;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _all = @[];
        _visible = @[];
        _query = @"";
        _selectedIndex = -1;
    }
    return self;
}

+ (NSString *)fold:(NSString *)text {
    NSString *s = [(text ?: @"") stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch
                                                     locale:nil];
    return [s stringByReplacingOccurrencesOfString:@"đ" withString:@"d" options:NSCaseInsensitiveSearch range:NSMakeRange(0, s.length)];
}

- (WindowModel *)selected {
    return (_selectedIndex >= 0 && _selectedIndex < (NSInteger)_visible.count) ? _visible[_selectedIndex] : nil;
}

- (void)rebuildVisible {
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    for (NSString *w in [[SwitcherModel fold:_query] componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet]) {
        if (w.length > 0) [words addObject:w];
    }
    if (words.count == 0) {
        _visible = _all;
        return;
    }
    NSMutableArray<WindowModel *> *result = [NSMutableArray array];
    for (WindowModel *w in _all) {
        NSString *text = [SwitcherModel fold:[NSString stringWithFormat:@"%@ %@", w.appName ?: @"", w.windowTitle ?: @""]];
        BOOL match = YES;
        for (NSString *word in words) {
            if (![text containsString:word]) { match = NO; break; }
        }
        if (match) [result addObject:w];
    }
    _visible = result;
}

- (void)setWindows:(NSArray<WindowModel *> *)windows {
    CGWindowID selectedId = self.selected.windowId;
    NSInteger oldIndex = _selectedIndex;
    _all = [windows copy];
    [self rebuildVisible];
    if (_visible.count == 0) {
        _selectedIndex = -1;
        return;
    }
    for (NSUInteger i = 0; i < _visible.count; i++) {
        if (selectedId != 0 && _visible[i].windowId == selectedId) {
            _selectedIndex = i;
            return;
        }
    }
    [self selectIndex:MAX(0, oldIndex)];
}

- (void)setQuery:(NSString *)query {
    _query = [query copy] ?: @"";
    [self rebuildVisible];
    _selectedIndex = _visible.count > 0 ? 0 : -1; // the best match while typing is the most recent one
}

- (void)selectIndex:(NSInteger)index {
    _selectedIndex = _visible.count == 0 ? -1 : MAX(0, MIN(index, (NSInteger)_visible.count - 1));
}

- (void)moveBy:(NSInteger)delta {
    NSInteger n = _visible.count;
    if (n == 0) return;
    _selectedIndex = ((_selectedIndex + delta) % n + n) % n;
}

- (void)moveRow:(NSInteger)direction columns:(NSInteger)columns {
    NSInteger n = _visible.count;
    if (n == 0 || columns < 1) return;
    NSInteger rows = (n + columns - 1) / columns;
    NSInteger row = ((_selectedIndex / columns + direction) % rows + rows) % rows;
    [self selectIndex:row * columns + _selectedIndex % columns];
}

@end

#pragma mark - Layout

static SwitcherLayout Grid(CGSize tile, CGFloat spacing, NSInteger count, CGSize maxSize, NSInteger maxColumns) {
    SwitcherLayout l = { .tile = tile, .spacing = spacing };
    NSInteger fit = MAX(1, (NSInteger)floor((maxSize.width + spacing) / (tile.width + spacing)));
    l.columns = MAX(1, MIN(MIN(count, fit), maxColumns));
    l.rows = MAX(1, (count + l.columns - 1) / l.columns);
    l.content = CGSizeMake(l.columns * (tile.width + spacing) - spacing, l.rows * (tile.height + spacing) - spacing);
    l.viewport = CGSizeMake(l.content.width, MIN(l.content.height, maxSize.height));
    return l;
}

CGFloat SwitcherLabelHeight(SwitcherStyle style, SwitcherMetrics m) {
    if (!m.titles) return 0;
    return m.fontSize + (style == SwitcherStyleIcons ? 2 : 10);
}

SwitcherLayout SwitcherLayoutMake(SwitcherStyle style, NSInteger count, CGSize maxSize, SwitcherMetrics m) {
    count = MAX(1, count);
    if (style == SwitcherStyleTitles) {
        return Grid(CGSizeMake(MIN(round(560 * m.scale), maxSize.width), round(MAX(28, 34 * m.scale)) + MAX(0, m.fontSize - 12)), 2, count, maxSize, 1);
    }
    BOOL icons = style == SwitcherStyleIcons;
    CGFloat step = icons ? 4 : 10;
    CGFloat biggest = round((icons ? 128 : 280) * m.scale), smallest = MIN(biggest, icons ? 84 : 140);
    CGFloat label = SwitcherLabelHeight(style, m);
    SwitcherLayout l = { 0 };
    for (CGFloat w = MIN(biggest, maxSize.width); ; w -= step) {
        CGFloat h = icons ? w - 2 + label : round(w * 0.62) + 8 + label;
        l = Grid(CGSizeMake(w, h), 8, count, maxSize, NSIntegerMax);
        if (l.content.height <= maxSize.height || w - step < smallest) return l;
    }
}

CGRect SwitcherTileRect(SwitcherLayout l, NSInteger index) {
    return CGRectMake((index % l.columns) * (l.tile.width + l.spacing), (index / l.columns) * (l.tile.height + l.spacing),
                      l.tile.width, l.tile.height);
}
