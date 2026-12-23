#import <Cocoa/Cocoa.h>
#import "SwitcherModel.h"

typedef NS_ENUM(NSInteger, SwitcherAction) {
    SwitcherActionClose = 0,
    SwitcherActionMinimize,
    SwitcherActionFullScreen,
    SwitcherActionHideApp,
    SwitcherActionQuitApp,
};

@class SwitcherPanel;
@protocol SwitcherPanelDelegate <NSObject>
/// Returns YES if the key was used.
- (BOOL)switcherPanel:(SwitcherPanel *)panel handleKeyDown:(NSEvent *)event;
- (void)switcherPanelDidChoose:(SwitcherPanel *)panel;
- (void)switcherPanel:(SwitcherPanel *)panel performAction:(SwitcherAction)action;
- (void)switcherPanel:(SwitcherPanel *)panel didSearch:(NSString *)text;
/// Moves the selection from the search field: -1/+1 sideways, or a whole row.
- (void)switcherPanel:(SwitcherPanel *)panel moveBy:(NSInteger)delta row:(BOOL)row;
/// The selection changed or the panel was drawn anew.
- (void)switcherPanelSelectionDidChange:(SwitcherPanel *)panel;
- (void)switcherPanelDidCancel:(SwitcherPanel *)panel;
- (void)switcherPanelDidResignKey:(SwitcherPanel *)panel;
@end

/// The window switcher's floating panel. It takes the keyboard without activating Taskline.
@interface SwitcherPanel : NSPanel

@property (nonatomic, weak) id<SwitcherPanelDelegate> switcherDelegate;
@property (nonatomic, strong) SwitcherModel *model;
@property (nonatomic, assign) SwitcherStyle style;
@property (nonatomic, readonly) BOOL searching;
@property (nonatomic, readonly) NSInteger columns;
/// Snapshots by window id. Call `redraw` after changing them.
@property (nonatomic, readonly) NSMutableDictionary<NSNumber *, NSImage *> *thumbnails;

- (void)presentOnScreen:(NSScreen *)screen;
/// Resizes to the model's windows and redraws.
- (void)relayout;
- (void)selectionDidChange;
- (void)redraw;
- (void)startSearch;
- (void)dismiss;
/// Size of the picture area of a tile, in points.
- (CGSize)thumbnailSize;

@end
