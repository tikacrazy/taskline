#import "SwitcherModel.h"

@implementation SwitcherFilter

- (instancetype)init {
    self = [super init];
    if (self) {
        _onlyScreen = -1;
        _ignoredBundleIds = [NSSet set];
    }
    return self;
}

- (NSArray<WindowModel *> *)apply:(NSArray<WindowModel *> *)windows {
    NSMutableArray<WindowModel *> *result = [NSMutableArray array];
    for (WindowModel *w in windows) {
        if (w.isPinnedPlaceholder || w.isPinnedTag || w.windowId == 0) continue;
        if (_onlyPid != 0 && w.pid != _onlyPid) continue;
        if (_onlyScreen >= 0 && w.screenIndex != _onlyScreen) continue;
        if (_skipMinimizedAndHidden && (w.isMinimized || w.app.isHidden)) continue;
        if (w.appBundleId && [_ignoredBundleIds containsObject:w.appBundleId]) continue;
        [result addObject:w];
    }
    return result;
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

SwitcherLayout SwitcherLayoutMake(SwitcherStyle style, NSInteger count, CGSize maxSize) {
    count = MAX(1, count);
    if (style == SwitcherStyleTitles) {
        return Grid(CGSizeMake(MIN(560, maxSize.width), 34), 2, count, maxSize, 1);
    }
    BOOL icons = style == SwitcherStyleIcons;
    CGFloat biggest = icons ? 128 : 280, smallest = icons ? 84 : 140, step = icons ? 4 : 10;
    SwitcherLayout l = { 0 };
    for (CGFloat w = MIN(biggest, maxSize.width); ; w -= step) {
        CGFloat h = icons ? w + 12 : round(w * 0.62) + 30;
        l = Grid(CGSizeMake(w, h), 8, count, maxSize, NSIntegerMax);
        if (l.content.height <= maxSize.height || w - step < smallest) return l;
    }
}

CGRect SwitcherTileRect(SwitcherLayout l, NSInteger index) {
    return CGRectMake((index % l.columns) * (l.tile.width + l.spacing), (index / l.columns) * (l.tile.height + l.spacing),
                      l.tile.width, l.tile.height);
}
