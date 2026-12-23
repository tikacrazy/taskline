#import "WindowModel.h"

/// Standard macOS tabs, read over Accessibility.
@interface SwitcherTabs : NSObject
/// The background tabs of a window, as models that stand for them. Slow: don't call it on the main thread.
+ (NSArray<WindowModel *> *)backgroundTabsOf:(WindowModel *)window;
/// Brings a tab returned above to the front of its window.
+ (void)select:(WindowModel *)tab;
+ (void)close:(WindowModel *)tab;
@end
