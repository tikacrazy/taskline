#import "TasklineUI.h"
#import <dlfcn.h>

NSString * const TaskbarButtonStyleDidChangeNotification = @"TaskbarButtonStyleDidChangeNotification";

typedef CGImageRef (*CGWindowListCreateImageFunc)(CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption);

CGImageRef CreateLiveWindowImage(CGWindowID wid) {
    static CGWindowListCreateImageFunc sFunc = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sFunc = (CGWindowListCreateImageFunc)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    });
    if (sFunc) {
        return sFunc(CGRectNull, kCGWindowListOptionIncludingWindow, wid, kCGWindowImageBoundsIgnoreFraming | kCGWindowImageNominalResolution);
    }
    return NULL;
}

NSImage *RealMacTrashIcon(CGFloat size) {
    NSString *trashPath = [@"~/.Trash" stringByExpandingTildeInPath];
    NSArray *items = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:trashPath error:nil];
    BOOL empty = YES;
    for (NSString *item in items) {
        if (![item isEqualToString:@".DS_Store"]) {
            empty = NO;
            break;
        }
    }
    NSString *dockPath = empty ?
        @"/System/Library/CoreServices/Dock.app/Contents/Resources/trashempty@2x.png" :
        @"/System/Library/CoreServices/Dock.app/Contents/Resources/trashfull@2x.png";
    NSImage *img = [[NSImage alloc] initWithContentsOfFile:dockPath];
    if (!img) {
        NSString *corePath = empty ?
            @"/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/TrashIcon.icns" :
            @"/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/FullTrashIcon.icns";
        img = [[NSImage alloc] initWithContentsOfFile:corePath];
    }
    if (img) {
        NSImage *copy = [img copy];
        [copy setSize:NSMakeSize(size, size)];
        return copy;
    }
    return nil;
}

// ICON NORMALIZER (SAME CANVAS FOR EVERY ICON SO THEY LINE UP)
NSImage *MakeAppMenuIcon(NSString *path, CGFloat canvasSize, CGFloat iconSize) {
    NSString *expanded = [path stringByExpandingTildeInPath];
    NSImage *appIcon = [[NSWorkspace sharedWorkspace] iconForFile:expanded];
    return [NSImage imageWithSize:NSMakeSize(canvasSize, canvasSize) flipped:NO drawingHandler:^BOOL(NSRect dstRect) {
        CGFloat offset = (canvasSize - iconSize) / 2.0;
        NSRect targetRect = NSMakeRect(offset, offset, iconSize, iconSize);
        if (appIcon) {
            [appIcon drawInRect:targetRect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
        }
        return YES;
    }];
}

NSImage *MakeTrashMenuIcon(CGFloat canvasSize, CGFloat iconSize) {
    return [NSImage imageWithSize:NSMakeSize(canvasSize, canvasSize) flipped:NO drawingHandler:^BOOL(NSRect dstRect) {
        NSImage *trashImg = RealMacTrashIcon(iconSize);
        CGFloat offset = (canvasSize - iconSize) / 2.0;
        NSRect targetRect = NSMakeRect(offset, offset, iconSize, iconSize);
        if (trashImg) {
            [trashImg drawInRect:targetRect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
        }
        return YES;
    }];
}

NSImage *MakeSymbolBadgeMenuIcon(NSString *symbolName, CGFloat canvasSize, CGFloat badgeSize, CGFloat pointSize, NSColor *bgColor, NSColor *tintColor) {
    return [NSImage imageWithSize:NSMakeSize(canvasSize, canvasSize) flipped:NO drawingHandler:^BOOL(NSRect dstRect) {
        CGFloat offset = (canvasSize - badgeSize) / 2.0;
        NSRect badgeRect = NSMakeRect(offset, offset, badgeSize, badgeSize);
        if (bgColor) {
            [bgColor setFill];
            NSBezierPath *bgPath = [NSBezierPath bezierPathWithRoundedRect:badgeRect xRadius:6.0 yRadius:6.0];
            [bgPath fill];
        }
        NSImageSymbolConfiguration *cfg = [NSImageSymbolConfiguration configurationWithPointSize:pointSize weight:NSFontWeightSemibold];
        if (tintColor) {
            cfg = [cfg configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithHierarchicalColor:tintColor]];
        }
        NSImage *sym = [[NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:nil] imageWithSymbolConfiguration:cfg];
        if (sym) {
            NSSize symSize = sym.size;
            NSRect symRect = NSMakeRect(offset + (badgeSize - symSize.width) / 2.0,
                                        offset + (badgeSize - symSize.height) / 2.0,
                                        symSize.width, symSize.height);
            [sym drawInRect:symRect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
        }
        return YES;
    }];
}

void StyleMenuItem(NSMenuItem *item, CGFloat fontSize, BOOL isBold) {
    if (!item || !item.title) return;
    NSFont *font = isBold ? [NSFont boldSystemFontOfSize:fontSize] : [NSFont systemFontOfSize:fontSize weight:NSFontWeightMedium];
    item.attributedTitle = [[NSAttributedString alloc] initWithString:item.title attributes:@{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: [NSColor labelColor]
    }];
}
