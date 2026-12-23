#import "SwitcherSettingsController.h"
#import "SwitcherConfig.h"
#import "SwitcherController.h"
#import "ShortcutRecorder.h"
#import "HotkeyManager.h"
#import "SettingsKit.h"
#import "TasklinePrefs.h"
#import "Localization.h"

static const CGFloat kWidth = 560;

@interface SwitcherSettingsController () <NSWindowDelegate>
@end

@implementation SwitcherSettingsController {
    NSSegmentedControl *_pages;
    NSInteger _shortcut; // the one being edited
    NSTextField *_problem;
}

+ (instancetype)sharedController {
    static SwitcherSettingsController *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [SwitcherSettingsController new]; });
    return instance;
}

- (instancetype)init {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, kWidth, 600)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskFullSizeContentView
                                                     backing:NSBackingStoreBuffered defer:YES];
    window.title = L(@"Window Switcher");
    window.titlebarAppearsTransparent = YES;
    window.releasedWhenClosed = NO;
    self = [super initWithWindow:window];
    if (!self) return nil;
    window.delegate = self;

    _pages = [NSSegmentedControl segmentedControlWithLabels:@[L(@"Shortcuts"), L(@"Appearance"), L(@"Behavior"), L(@"Exceptions")]
                                               trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(changePage:)];
    _pages.selectedSegment = 0;
    NSView *bar = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kWidth, 40)];
    _pages.translatesAutoresizingMaskIntoConstraints = NO;
    [bar addSubview:_pages];
    [NSLayoutConstraint activateConstraints:@[
        [_pages.centerXAnchor constraintEqualToAnchor:bar.centerXAnchor],
        [_pages.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
    ]];
    NSTitlebarAccessoryViewController *accessory = [NSTitlebarAccessoryViewController new];
    accessory.view = bar;
    accessory.layoutAttribute = NSLayoutAttributeBottom;
    [window addTitlebarAccessoryViewController:accessory];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateProblem) name:TasklinePrefsDidChangeNotification object:nil];
    return self;
}

- (void)showPage:(NSInteger)page {
    _pages.selectedSegment = page;
    BOOL first = !self.window.isVisible;
    [self build];
    if (first) [self.window center];
    [NSApp activateIgnoringOtherApps:YES];
    [self showWindow:nil];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)changePage:(id)sender { [self build]; }

- (void)windowDidBecomeKey:(NSNotification *)notification { [self updateProblem]; }

/// Building the page anew keeps every control in step with the saved settings.
- (void)build {
    NSWindow *window = self.window;
    NSPoint topLeft = NSMakePoint(NSMinX(window.frame), NSMaxY(window.frame));
    for (NSView *v in [window.contentView.subviews copy]) [v removeFromSuperview];
    _problem = nil;
    NSArray<NSView *> *views;
    switch (_pages.selectedSegment) {
        case 1: views = [self appearancePage]; break;
        case 2: views = [self behaviorPage]; break;
        case 3: views = [self exceptionsPage]; break;
        default: views = [self shortcutsPage]; break;
    }
    window.contentMinSize = NSZeroSize;
    window.contentMaxSize = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
    [SettingsKit installForm:[SettingsKit formWithViews:views width:kWidth] inWindow:window];
    [window setFrameTopLeftPoint:topLeft];
    [self updateProblem];
}

#pragma mark - Controls

- (NSPopUpButton *)popUp:(NSArray<NSString *> *)titles selected:(NSInteger)selected name:(NSString *)name action:(SEL)action {
    NSPopUpButton *p = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    for (NSString *t in titles) [p.menu addItemWithTitle:t action:nil keyEquivalent:@""];
    [p selectItemAtIndex:MAX(0, MIN(selected, (NSInteger)titles.count - 1))];
    p.identifier = name;
    p.target = self;
    p.action = action;
    return p;
}

/// Controls side by side, kept together at the right edge of a row.
- (NSStackView *)group:(NSArray<NSView *> *)controls {
    NSStackView *stack = [NSStackView stackViewWithViews:controls];
    [stack setHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    return stack;
}

/// A menu for one property of the shortcut being edited.
- (NSView *)row:(NSString *)title property:(NSString *)property choices:(NSArray<NSString *> *)choices {
    NSInteger value = [[[self profile] valueForKey:property] integerValue];
    return [SettingsKit rowWithTitle:title subtitle:nil control:[self popUp:choices selected:value name:property action:@selector(changeProperty:)]];
}

- (NSView *)row:(NSString *)title option:(NSString *)option choices:(NSArray<NSString *> *)choices {
    return [SettingsKit rowWithTitle:title subtitle:nil
                             control:[self popUp:choices selected:[SwitcherConfig option:option] name:option action:@selector(changeOption:)]];
}

- (NSView *)row:(NSString *)title subtitle:(NSString *)subtitle toggle:(NSString *)option {
    NSSwitch *s = [SettingsKit switchWithTarget:self action:@selector(toggleOption:)];
    s.state = [SwitcherConfig option:option] ? NSControlStateValueOn : NSControlStateValueOff;
    s.identifier = option;
    return [SettingsKit rowWithTitle:title subtitle:subtitle control:s];
}

- (NSString *)valueText:(NSString *)option {
    NSInteger v = [SwitcherConfig option:option];
    if ([option isEqualToString:SwitcherOptDelay]) return [NSString stringWithFormat:@"%ld ms", (long)v];
    if ([option isEqualToString:SwitcherOptFontSize]) return [NSString stringWithFormat:@"%ld pt", (long)v];
    return [NSString stringWithFormat:@"%ld%%", (long)v];
}

- (NSView *)row:(NSString *)title slider:(NSString *)option step:(NSInteger)step {
    NSRange limits = [SwitcherConfig limitsOf:option];
    NSSlider *slider = [NSSlider sliderWithValue:[SwitcherConfig option:option] minValue:limits.location maxValue:NSMaxRange(limits)
                                          target:self action:@selector(moveSlider:)];
    slider.continuous = NO;
    slider.numberOfTickMarks = limits.length / step + 1;
    slider.allowsTickMarkValuesOnly = YES;
    slider.identifier = option;
    slider.accessibilityLabel = title;
    [slider.widthAnchor constraintEqualToConstant:170].active = YES;
    NSTextField *value = [NSTextField labelWithString:[self valueText:option]];
    value.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
    value.textColor = NSColor.secondaryLabelColor;
    value.alignment = NSTextAlignmentRight;
    [value.widthAnchor constraintEqualToConstant:56].active = YES;
    return [SettingsKit rowWithTitle:title subtitle:nil control:[self group:@[slider, value]]];
}

- (void)moveSlider:(NSSlider *)sender {
    [SwitcherConfig setOption:sender.identifier to:lround(sender.doubleValue)];
    NSTextField *value = ((NSStackView *)sender.superview).arrangedSubviews.lastObject;
    value.stringValue = [self valueText:sender.identifier];
}

- (void)changeOption:(NSPopUpButton *)sender { [SwitcherConfig setOption:sender.identifier to:sender.indexOfSelectedItem]; }
- (void)toggleOption:(NSSwitch *)sender { [SwitcherConfig setOption:sender.identifier to:sender.state == NSControlStateValueOn]; }

- (NSView *)resetRow:(SEL)action {
    return [SettingsKit rowWithTitle:L(@"Go back to the original settings on this page") subtitle:nil
                             control:[NSButton buttonWithTitle:L(@"Reset") target:self action:action]];
}

#pragma mark - Shortcuts

- (SwitcherProfile *)profile {
    NSArray<SwitcherProfile *> *all = [SwitcherConfig profiles];
    _shortcut = MAX(0, MIN(_shortcut, (NSInteger)all.count - 1));
    return all.count ? all[_shortcut] : nil;
}

- (NSString *)nameOf:(SwitcherProfile *)p index:(NSInteger)i {
    NSString *keys = p.keyCode < 0 ? L(@"No keys yet") : [HotkeyManager displayStringForKeyCode:(UInt32)p.keyCode modifiers:p.modifiers];
    return [NSString stringWithFormat:@"%ld.  %@", (long)i + 1, keys];
}

- (void)editProfile:(void (^)(SwitcherProfile *p))change {
    NSArray<SwitcherProfile *> *all = [SwitcherConfig profiles];
    if (_shortcut >= (NSInteger)all.count) return;
    change(all[_shortcut]);
    [SwitcherConfig setProfiles:all];
}

- (NSArray<NSView *> *)shortcutsPage {
    NSArray<SwitcherProfile *> *all = [SwitcherConfig profiles];
    SwitcherProfile *p = [self profile];
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)all.count; i++) [names addObject:[self nameOf:all[i] index:i]];

    NSPopUpButton *chooser = [self popUp:names selected:_shortcut name:nil action:@selector(chooseShortcut:)];
    chooser.enabled = all.count > 0;
    chooser.accessibilityLabel = L(@"Shortcut");
    NSButton *add = [NSButton buttonWithTitle:L(@"Add") target:self action:@selector(addShortcut:)];
    add.enabled = (NSInteger)all.count < [SwitcherConfig maxProfiles];
    NSButton *remove = [NSButton buttonWithTitle:L(@"Remove") target:self action:@selector(removeShortcut:)];
    remove.enabled = all.count > 0;
    NSStackView *buttons = [self group:@[chooser, add, remove]];

    NSMutableArray<NSView *> *views = [NSMutableArray arrayWithObject:[SettingsKit cardWithRows:@[
        [SettingsKit rowWithTitle:L(@"Shortcut to edit") subtitle:L(@"Up to 9, each with its own windows and style") control:buttons],
    ]]];
    if (p) {
        ShortcutRecorder *recorder = [[ShortcutRecorder alloc] initWithFrame:NSZeroRect];
        recorder.keyCode = p.keyCode;
        recorder.modifiers = p.modifiers;
        [recorder.widthAnchor constraintGreaterThanOrEqualToConstant:130].active = YES;
        __weak typeof(self) weakSelf = self;
        recorder.onChange = ^(NSInteger keyCode, NSEventModifierFlags modifiers) {
            [weakSelf editProfile:^(SwitcherProfile *p) {
                p.keyCode = keyCode;
                p.modifiers = modifiers;
            }];
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf build]; });
        };
        NSArray *show = @[L(@"Show normally"), L(@"Don't show"), L(@"Show last")];
        _problem = [NSTextField wrappingLabelWithString:@""];
        _problem.font = [NSFont systemFontOfSize:11];
        _problem.textColor = NSColor.systemRedColor;
        [views addObject:[SettingsKit cardWithRows:@[
            [SettingsKit rowWithTitle:L(@"Keys") subtitle:L(@"Click, then press the keys. Add ⇧ to go backwards. Delete clears them.") control:recorder],
            [self row:L(@"When you let go") property:@"staysOpen" choices:@[L(@"Switch to the window"), L(@"Keep the switcher open")]],
            [self row:L(@"Style") property:@"style" choices:@[L(@"Thumbnails"), L(@"App Icons"), L(@"Titles")]],
        ]]];
        [views addObject:_problem];
        [views addObject:[SettingsKit sectionTitle:L(@"Which windows") symbol:@"line.3.horizontal.decrease" color:NSColor.systemBlueColor]];
        [views addObject:[SettingsKit cardWithRows:@[
            [self row:L(@"Apps") property:@"apps" choices:@[L(@"All apps"), L(@"The app in use"), L(@"All but the app in use"), L(@"The app under the pointer")]],
            [self row:L(@"Spaces") property:@"spaces" choices:@[L(@"All Spaces"), L(@"Visible Spaces"), L(@"Other Spaces")]],
            [self row:L(@"Displays") property:@"screens" choices:@[L(@"All displays"), L(@"The display showing the switcher")]],
            [self row:L(@"Minimized windows") property:@"minimized" choices:show],
            [self row:L(@"Hidden apps") property:@"hidden" choices:show],
            [self row:L(@"Full-screen windows") property:@"fullScreen" choices:show],
            [self row:L(@"Apps without windows") property:@"windowless" choices:show],
            [self row:L(@"Order") property:@"order" choices:@[L(@"Recently used"), L(@"Newest first"), L(@"By name"), L(@"By Space")]],
        ]]];
    }
    [views addObject:[SettingsKit cardWithRows:@[[self resetRow:@selector(resetShortcuts:)]]]];
    return views;
}

- (void)updateProblem {
    NSString *text = [[SwitcherController shared] problemWithShortcut:_shortcut];
    _problem.hidden = text == nil;
    _problem.stringValue = text ? [@"⚠︎ " stringByAppendingString:text] : @"";
}

- (void)chooseShortcut:(NSPopUpButton *)sender {
    _shortcut = sender.indexOfSelectedItem;
    [self build];
}

- (void)addShortcut:(id)sender {
    NSArray<SwitcherProfile *> *all = [SwitcherConfig profiles];
    if ((NSInteger)all.count >= [SwitcherConfig maxProfiles]) return;
    [SwitcherConfig setProfiles:[all arrayByAddingObject:[SwitcherProfile new]]];
    _shortcut = all.count;
    [self build];
}

- (void)removeShortcut:(id)sender {
    NSMutableArray<SwitcherProfile *> *all = [[SwitcherConfig profiles] mutableCopy];
    if (_shortcut >= (NSInteger)all.count) return;
    [all removeObjectAtIndex:_shortcut];
    [SwitcherConfig setProfiles:all];
    [self build];
}

- (void)changeProperty:(NSPopUpButton *)sender {
    NSInteger value = sender.indexOfSelectedItem;
    [self editProfile:^(SwitcherProfile *p) { [p setValue:@(value) forKey:sender.identifier]; }];
}

- (void)resetShortcuts:(id)sender {
    [self confirm:L(@"Reset the switcher's shortcuts?") then:^{
        [SwitcherConfig resetProfiles];
        self->_shortcut = 0;
        [self build];
    }];
}

- (void)confirm:(NSString *)question then:(dispatch_block_t)action {
    NSAlert *alert = [NSAlert new];
    alert.messageText = question;
    [alert addButtonWithTitle:L(@"Reset")];
    [alert addButtonWithTitle:L(@"Cancel")];
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
        if (r == NSAlertFirstButtonReturn) action();
    }];
}

#pragma mark - Appearance and behavior

+ (NSArray<NSString *> *)appearanceOptions {
    return @[SwitcherOptTheme, SwitcherOptContrast, SwitcherOptSize, SwitcherOptMaxWidth, SwitcherOptMaxHeight, SwitcherOptFontSize, SwitcherOptTruncation,
             SwitcherOptAlignment, SwitcherOptTitles, SwitcherOptStatus, SwitcherOptBadges, SwitcherOptSpaceNumbers, SwitcherOptButtons];
}

+ (NSArray<NSString *> *)behaviorOptions {
    return @[SwitcherOptPosition, SwitcherOptDelay, SwitcherOptFade, SwitcherOptPreview, SwitcherOptMovePointer, SwitcherOptVim, SwitcherOptTabs];
}

- (NSArray<NSView *> *)appearancePage {
    return @[
        [SettingsKit cardWithRows:@[
            [self row:L(@"Theme") option:SwitcherOptTheme choices:@[L(@"Same as macOS"), L(@"Light"), L(@"Dark")]],
            [self row:L(@"High contrast") subtitle:nil toggle:SwitcherOptContrast],
            [self row:L(@"Size") option:SwitcherOptSize choices:@[L(@"Small"), L(@"Medium"), L(@"Large")]],
            [self row:L(@"Widest, part of the display") slider:SwitcherOptMaxWidth step:5],
            [self row:L(@"Tallest, part of the display") slider:SwitcherOptMaxHeight step:5],
        ]],
        [SettingsKit cardWithRows:@[
            [self row:L(@"Titles under pictures and icons") subtitle:nil toggle:SwitcherOptTitles],
            [self row:L(@"Text size") slider:SwitcherOptFontSize step:1],
            [self row:L(@"Shorten long titles") option:SwitcherOptTruncation choices:@[L(@"At the end"), L(@"In the middle"), L(@"At the start")]],
            [self row:L(@"Title alignment") option:SwitcherOptAlignment choices:@[L(@"Automatic"), L(@"Left"), L(@"Center")]],
        ]],
        [SettingsKit cardWithRows:@[
            [self row:L(@"Marks for minimized, hidden, full screen and other Spaces") subtitle:nil toggle:SwitcherOptStatus],
            [self row:L(@"Notification badges") subtitle:nil toggle:SwitcherOptBadges],
            [self row:L(@"Space numbers") subtitle:nil toggle:SwitcherOptSpaceNumbers],
            [self row:L(@"Close, minimize and full screen buttons under the pointer") subtitle:nil toggle:SwitcherOptButtons],
        ]],
        [SettingsKit cardWithRows:@[[self resetRow:@selector(resetAppearance:)]]],
    ];
}

- (NSArray<NSView *> *)behaviorPage {
    return @[
        [SettingsKit cardWithRows:@[
            [self row:L(@"Show the switcher on") option:SwitcherOptPosition
              choices:@[L(@"The display with the pointer"), L(@"The display with the active window"), L(@"The main display")]],
            [self row:L(@"Wait before showing") slider:SwitcherOptDelay step:50],
            [self row:L(@"Fade in") subtitle:nil toggle:SwitcherOptFade],
        ]],
        [SettingsKit cardWithRows:@[
            [self row:L(@"Preview the selected window") subtitle:L(@"At its real size and place, before you switch. Needs Screen Recording access.") toggle:SwitcherOptPreview],
            [self row:L(@"Show standard tabs as windows") subtitle:L(@"For apps that use macOS tabs, such as Finder and TextEdit") toggle:SwitcherOptTabs],
            [self row:L(@"Move the pointer to the window") subtitle:nil toggle:SwitcherOptMovePointer],
            [self row:L(@"Move with H, J, K and L") subtitle:L(@"Hiding the app is then ⇧H") toggle:SwitcherOptVim],
        ]],
        [SettingsKit cardWithRows:@[[self resetRow:@selector(resetBehavior:)]]],
    ];
}

- (void)resetAppearance:(id)sender {
    [SwitcherConfig resetOptions:SwitcherSettingsController.appearanceOptions];
    [self build];
}

- (void)resetBehavior:(id)sender {
    [SwitcherConfig resetOptions:SwitcherSettingsController.behaviorOptions];
    [self build];
}

#pragma mark - Exceptions

/// Menu order of what an exception does: hides, yields.
static const NSInteger kEffects[][2] = { {1, 0}, {0, 1}, {0, 2}, {1, 1}, {1, 2} };

- (NSArray<NSView *> *)exceptionsPage {
    NSArray<SwitcherRule *> *rules = [SwitcherConfig rules];
    NSArray<NSString *> *effects = @[L(@"Don't show its windows"), L(@"Give it the shortcuts in full screen"), L(@"Always give it the shortcuts"),
                                     L(@"Don't show, shortcuts in full screen"), L(@"Don't show, always give shortcuts")];
    NSMutableArray<NSView *> *rows = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)rules.count; i++) {
        SwitcherRule *r = rules[i];
        NSInteger effect = 0;
        for (NSInteger e = 0; e < 5; e++) if (kEffects[e][0] == r.hides && kEffects[e][1] == r.yields) effect = e;
        NSString *title = r.text, *subtitle = nil;
        if (r.match == SwitcherMatchApp) {
            NSURL *url = [[NSWorkspace sharedWorkspace] URLForApplicationWithBundleIdentifier:r.text];
            if (url) {
                title = [[NSFileManager defaultManager] displayNameAtPath:url.path];
                subtitle = r.text;
            } else {
                subtitle = L(@"Not installed");
            }
        } else {
            subtitle = r.match == SwitcherMatchPrefix ? L(@"App IDs that start with this") : L(@"Windows with this in the title");
        }
        NSPopUpButton *popUp = [self popUp:effects selected:effect name:nil action:@selector(changeRule:)];
        popUp.tag = i;
        [popUp.widthAnchor constraintEqualToConstant:250].active = YES;
        NSButton *remove = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"minus.circle" accessibilityDescription:L(@"Remove")]
                                              target:self action:@selector(removeRule:)];
        remove.bordered = NO;
        remove.tag = i;
        remove.toolTip = L(@"Remove");
        [rows addObject:[SettingsKit rowWithTitle:title subtitle:subtitle control:[self group:@[popUp, remove]]]];
    }
    NSPopUpButton *add = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    [add addItemWithTitle:L(@"Add")];
    NSArray<NSRunningApplication *> *apps = [[NSWorkspace sharedWorkspace].runningApplications sortedArrayUsingComparator:^(NSRunningApplication *a, NSRunningApplication *b) {
        return [a.localizedName ?: @"" localizedCaseInsensitiveCompare:b.localizedName ?: @""];
    }];
    for (NSRunningApplication *app in apps) {
        if (app.activationPolicy != NSApplicationActivationPolicyRegular || !app.bundleIdentifier || !app.localizedName) continue;
        NSMenuItem *item = [add.menu addItemWithTitle:app.localizedName action:@selector(addApp:) keyEquivalent:@""];
        item.target = self;
        item.representedObject = app.bundleIdentifier;
    }
    [add.menu addItem:[NSMenuItem separatorItem]];
    [add.menu addItemWithTitle:L(@"App ID that starts with…") action:@selector(addTextRule:) keyEquivalent:@""].tag = SwitcherMatchPrefix;
    [add.menu addItemWithTitle:L(@"Words in a window title…") action:@selector(addTextRule:) keyEquivalent:@""].tag = SwitcherMatchTitle;
    for (NSMenuItem *item in add.menu.itemArray) if (item.action == @selector(addTextRule:)) item.target = self;

    NSMutableArray<NSView *> *views = [NSMutableArray arrayWithObject:[SettingsKit cardWithRows:@[
        [SettingsKit rowWithTitle:L(@"Add an exception")
                         subtitle:L(@"Leave windows out of the switcher, or let an app use the shortcuts itself, for example a virtual machine or remote desktop")
                          control:add],
    ]]];
    if (rows.count) [views addObject:[SettingsKit cardWithRows:rows]];
    [views addObject:[SettingsKit cardWithRows:@[[self resetRow:@selector(resetRules:)]]]];
    return views;
}

- (void)addRule:(SwitcherRule *)rule {
    if (!rule) return;
    NSMutableArray<SwitcherRule *> *rules = [[SwitcherConfig rules] mutableCopy];
    for (SwitcherRule *r in rules) {
        if (r.match == rule.match && [r.text caseInsensitiveCompare:rule.text] == NSOrderedSame) return;
    }
    [rules insertObject:rule atIndex:0];
    [SwitcherConfig setRules:rules];
    [self build];
}

- (void)addApp:(NSMenuItem *)item {
    [self addRule:[SwitcherRule ruleWithMatch:SwitcherMatchApp text:item.representedObject hides:YES yields:SwitcherYieldNever]];
}

- (void)addTextRule:(NSMenuItem *)item {
    NSInteger match = item.tag;
    NSAlert *alert = [NSAlert new];
    alert.messageText = item.title;
    alert.informativeText = match == SwitcherMatchPrefix ? L(@"For example com.adobe. for all Adobe apps") : L(@"Capital letters and accents don't matter");
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 260, 24)];
    alert.accessoryView = field;
    [alert addButtonWithTitle:L(@"Add")];
    [alert addButtonWithTitle:L(@"Cancel")];
    alert.window.initialFirstResponder = field;
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
        if (r != NSAlertFirstButtonReturn) return;
        // Goes through the same checks as saved exceptions, so an empty text is refused.
        [self addRule:[SwitcherRule ruleFromDictionary:@{ @"match": @(match), @"text": field.stringValue, @"hides": @1 }]];
    }];
}

- (void)changeRule:(NSPopUpButton *)sender {
    NSArray<SwitcherRule *> *rules = [SwitcherConfig rules];
    if (sender.tag >= (NSInteger)rules.count) return;
    rules[sender.tag].hides = kEffects[sender.indexOfSelectedItem][0];
    rules[sender.tag].yields = kEffects[sender.indexOfSelectedItem][1];
    [SwitcherConfig setRules:rules];
}

- (void)removeRule:(NSButton *)sender {
    NSMutableArray<SwitcherRule *> *rules = [[SwitcherConfig rules] mutableCopy];
    if (sender.tag >= (NSInteger)rules.count) return;
    [rules removeObjectAtIndex:sender.tag];
    [SwitcherConfig setRules:rules];
    [self build];
}

- (void)resetRules:(id)sender {
    [self confirm:L(@"Reset the exceptions?") then:^{
        [SwitcherConfig setRules:[SwitcherRule defaultRules]];
        [self build];
    }];
}

@end
