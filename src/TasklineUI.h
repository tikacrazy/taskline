#import <Cocoa/Cocoa.h>
#import "TaskbarButton.h"

// Shared layout constants and drawing helpers for the taskbar UI.

extern NSString * const TaskbarButtonStyleDidChangeNotification;

static const CGFloat kTaskbarHeight = 48.0;
static const CGFloat kButtonSpacing = 4.0;

static inline CGFloat ButtonWidthForStyle(TaskbarButtonStyle style) {
    return (style == TaskbarButtonStyleIconOnly) ? 48.0 : 150.0;
}

/// A live snapshot of one window (CGWindowListCreateImage, looked up at runtime).
CGImageRef CreateLiveWindowImage(CGWindowID wid);

/// The Dock's own Trash icon (empty or full).
NSImage *RealMacTrashIcon(CGFloat size);
/// An app or folder icon centered on a square canvas so menu items line up.
NSImage *MakeAppMenuIcon(NSString *path, CGFloat canvasSize, CGFloat iconSize);
NSImage *MakeTrashMenuIcon(CGFloat canvasSize, CGFloat iconSize);
/// An SF Symbol on a colored rounded badge.
NSImage *MakeSymbolBadgeMenuIcon(NSString *symbolName, CGFloat canvasSize, CGFloat badgeSize, CGFloat pointSize, NSColor *bgColor, NSColor *tintColor);
void StyleMenuItem(NSMenuItem *item, CGFloat fontSize, BOOL isBold);
