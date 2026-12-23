#import "WindowModel.h"
#import "SwitcherConfig.h"

typedef NS_ENUM(NSInteger, SwitcherStyle) {
    SwitcherStyleThumbnails = 0,
    SwitcherStyleIcons,
    SwitcherStyleTitles,
};

/// Which windows the switcher offers, and in which order.
@interface SwitcherFilter : NSObject
@property (nonatomic, copy) SwitcherProfile *profile;
@property (nonatomic, copy) NSArray<SwitcherRule *> *rules;
@property (nonatomic, assign) pid_t activePid;
@property (nonatomic, assign) pid_t pointerPid;     // app under the pointer
@property (nonatomic, assign) NSInteger screen;     // display showing the switcher
/// `windows` come most recently used first. That is also the result's order, except that kinds set to
/// "last" go to the end.
- (NSArray<WindowModel *> *)apply:(NSArray<WindowModel *> *)windows;
/// Puts the result of `apply:` into the profile's order.
- (NSArray<WindowModel *> *)sort:(NSArray<WindowModel *> *)windows;
@end

/// The list shown in the switcher: search text and selection. No UI.
@interface SwitcherModel : NSObject

@property (nonatomic, readonly) NSArray<WindowModel *> *visible;
@property (nonatomic, readonly) NSInteger selectedIndex; // -1 when nothing is visible
@property (nonatomic, readonly) WindowModel *selected;
@property (nonatomic, copy) NSString *query;

/// Replaces the windows. The selected window stays selected; if it is gone, the next one is.
- (void)setWindows:(NSArray<WindowModel *> *)windows;
- (void)selectIndex:(NSInteger)index;
/// Moves the selection and wraps around at both ends.
- (void)moveBy:(NSInteger)delta;
/// Moves one row up (-1) or down (+1) in a grid, staying in the same column where possible.
- (void)moveRow:(NSInteger)direction columns:(NSInteger)columns;

/// Lowercase, without accents (also turns "đ" into "d").
+ (NSString *)fold:(NSString *)text;

@end

typedef struct {
    NSInteger columns;
    NSInteger rows;
    CGSize tile;
    CGFloat spacing;
    CGSize content;  // size of the whole grid
    CGSize viewport; // visible part; shorter than content when it has to scroll
} SwitcherLayout;

typedef struct {
    CGFloat scale;    // 1 = medium
    CGFloat fontSize;
    BOOL titles;      // a title under each picture or icon
} SwitcherMetrics;

/// The biggest tiles that show `count` windows within `maxSize`; scrolls when even the smallest don't fit.
SwitcherLayout SwitcherLayoutMake(SwitcherStyle style, NSInteger count, CGSize maxSize, SwitcherMetrics metrics);
/// Height left for the title under a picture or icon.
CGFloat SwitcherLabelHeight(SwitcherStyle style, SwitcherMetrics metrics);
CGRect SwitcherTileRect(SwitcherLayout layout, NSInteger index);
