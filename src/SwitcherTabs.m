#import "SwitcherTabs.h"

static id Attribute(AXUIElementRef element, CFStringRef name) {
    CFTypeRef value = NULL;
    AXUIElementCopyAttributeValue(element, name, &value);
    return CFBridgingRelease(value);
}

static NSArray *Children(AXUIElementRef element) {
    id children = Attribute(element, kAXChildrenAttribute);
    return [children isKindOfClass:NSArray.class] ? children : @[];
}

@implementation SwitcherTabs

+ (NSArray<WindowModel *> *)backgroundTabsOf:(WindowModel *)window {
    if (!window.windowRef || window.isMinimized) return @[];
    AXUIElementSetMessagingTimeout(window.windowRef, 0.3f);
    for (id child in Children(window.windowRef)) {
        AXUIElementRef group = (__bridge AXUIElementRef)child;
        if (![Attribute(group, kAXRoleAttribute) isEqual:(__bridge NSString *)kAXTabGroupRole]) continue;
        NSMutableArray<WindowModel *> *tabs = [NSMutableArray array];
        NSUInteger index = 0;
        for (id item in Children(group)) {
            AXUIElementRef tab = (__bridge AXUIElementRef)item;
            // Only window tabs: the tabs of a settings pane have another subrole.
            if (![Attribute(tab, kAXSubroleAttribute) isEqual:@"AXTabButton"]) continue;
            index++;
            id value = Attribute(tab, kAXValueAttribute);
            if ([value respondsToSelector:@selector(boolValue)] && [value boolValue]) continue; // the window itself
            NSString *title = Attribute(tab, kAXTitleAttribute);
            WindowModel *m = [[WindowModel alloc] initWithPID:window.pid appBundleId:window.appBundleId appName:window.appName appIcon:window.appIcon
                                                  windowTitle:[title isKindOfClass:NSString.class] && title.length ? title : window.appName
                                                    windowRef:window.windowRef isMinimized:NO isFocused:NO screenIndex:window.screenIndex app:window.app];
            // A made-up number, out of the range macOS uses and stable while the window is open.
            m.windowId = 0x40000000u | ((window.windowId & 0x3FFFFFu) << 8) | (CGWindowID)MIN(index, 255u);
            m.isOnOtherSpace = window.isOnOtherSpace;
            m.isFullScreen = window.isFullScreen;
            m.spaceNumber = window.spaceNumber;
            m.tabElement = item;
            m.tabParent = window;
            [tabs addObject:m];
        }
        return tabs;
    }
    return @[];
}

+ (void)select:(WindowModel *)tab {
    if (tab.tabElement) AXUIElementPerformAction((__bridge AXUIElementRef)tab.tabElement, kAXPressAction);
}

+ (void)close:(WindowModel *)tab {
    if (!tab.tabElement) return;
    for (id child in Children((__bridge AXUIElementRef)tab.tabElement)) {
        AXUIElementRef button = (__bridge AXUIElementRef)child;
        if (![Attribute(button, kAXRoleAttribute) isEqual:(__bridge NSString *)kAXButtonRole]) continue;
        AXUIElementPerformAction(button, kAXPressAction);
        return;
    }
}

@end
