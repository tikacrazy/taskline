#import <Foundation/Foundation.h>

/// How a kind of window (minimized, hidden…) is listed.
typedef NS_ENUM(NSInteger, SwitcherShow) { SwitcherShowNormal = 0, SwitcherShowNever, SwitcherShowLast };
typedef NS_ENUM(NSInteger, SwitcherApps) { SwitcherAppsAll = 0, SwitcherAppsActive, SwitcherAppsOther, SwitcherAppsUnderPointer };
typedef NS_ENUM(NSInteger, SwitcherSpaces) { SwitcherSpacesAll = 0, SwitcherSpacesVisible, SwitcherSpacesOther };
typedef NS_ENUM(NSInteger, SwitcherOrder) { SwitcherOrderRecent = 0, SwitcherOrderNewest, SwitcherOrderName, SwitcherOrderSpace };

/// One shortcut of the window switcher, with its own filters, order and style.
@interface SwitcherProfile : NSObject <NSCopying>
@property (nonatomic, assign) NSInteger keyCode;       // -1 = no shortcut yet
@property (nonatomic, assign) NSUInteger modifiers;    // NSEventModifierFlags
@property (nonatomic, assign) NSInteger apps;          // SwitcherApps
@property (nonatomic, assign) NSInteger spaces;        // SwitcherSpaces
@property (nonatomic, assign) NSInteger screens;       // 0 = every display, 1 = the one showing the switcher
@property (nonatomic, assign) NSInteger minimized;     // SwitcherShow
@property (nonatomic, assign) NSInteger hidden;        // SwitcherShow
@property (nonatomic, assign) NSInteger fullScreen;    // SwitcherShow
@property (nonatomic, assign) NSInteger windowless;    // SwitcherShow, apps without windows
@property (nonatomic, assign) NSInteger order;         // SwitcherOrder
@property (nonatomic, assign) NSInteger style;         // SwitcherStyle
@property (nonatomic, assign) NSInteger staysOpen;     // 0 = letting go switches, 1 = stays open
/// Missing or out-of-range values become the defaults; nil when it isn't a profile at all.
+ (instancetype)profileFromDictionary:(id)dictionary;
- (NSDictionary *)dictionary;
/// The same keys, or keys that clash because ⇧ goes backwards.
- (BOOL)clashesWith:(SwitcherProfile *)other;
@end

typedef NS_ENUM(NSInteger, SwitcherMatch) { SwitcherMatchApp = 0, SwitcherMatchPrefix, SwitcherMatchTitle };
typedef NS_ENUM(NSInteger, SwitcherYield) { SwitcherYieldNever = 0, SwitcherYieldFullScreen, SwitcherYieldAlways };

/// An exception: windows to leave out, or apps that get the switcher's shortcuts themselves.
@interface SwitcherRule : NSObject
@property (nonatomic, assign) NSInteger match; // SwitcherMatch
@property (nonatomic, copy) NSString *text;    // bundle id, start of a bundle id, or words in a title
@property (nonatomic, assign) BOOL hides;
@property (nonatomic, assign) NSInteger yields; // SwitcherYield
+ (instancetype)ruleWithMatch:(NSInteger)match text:(NSString *)text hides:(BOOL)hides yields:(NSInteger)yields;
+ (instancetype)ruleFromDictionary:(id)dictionary;
- (NSDictionary *)dictionary;
- (BOOL)matchesBundleId:(NSString *)bundleId title:(NSString *)title;
/// Virtual machines and remote desktops, which need ⌥⇥ for themselves in full screen.
+ (NSArray<SwitcherRule *> *)defaultRules;
@end

/// Settings shared by all shortcuts. Every value is a whole number kept within its limits.
extern NSString * const SwitcherOptTheme;       // 0 system, 1 light, 2 dark
extern NSString * const SwitcherOptContrast;
extern NSString * const SwitcherOptSize;        // 0 small, 1 medium, 2 large
extern NSString * const SwitcherOptMaxWidth;    // percent of the display
extern NSString * const SwitcherOptMaxHeight;
extern NSString * const SwitcherOptFontSize;
extern NSString * const SwitcherOptTruncation;  // 0 end, 1 middle, 2 start
extern NSString * const SwitcherOptAlignment;   // 0 automatic, 1 left, 2 center
extern NSString * const SwitcherOptDelay;       // milliseconds
extern NSString * const SwitcherOptFade;
extern NSString * const SwitcherOptTitles;
extern NSString * const SwitcherOptStatus;
extern NSString * const SwitcherOptBadges;
extern NSString * const SwitcherOptSpaceNumbers;
extern NSString * const SwitcherOptButtons;
extern NSString * const SwitcherOptPosition;    // 0 pointer, 1 active window, 2 menu bar
extern NSString * const SwitcherOptPreview;
extern NSString * const SwitcherOptMovePointer;
extern NSString * const SwitcherOptVim;
extern NSString * const SwitcherOptTabs;

@interface SwitcherConfig : NSObject
+ (NSInteger)option:(NSString *)name;
+ (void)setOption:(NSString *)name to:(NSInteger)value;
+ (NSRange)limitsOf:(NSString *)name; // location = smallest, NSMaxRange = largest
+ (void)resetOptions:(NSArray<NSString *> *)names;

+ (NSInteger)maxProfiles;
+ (NSArray<SwitcherProfile *> *)profiles;
+ (void)setProfiles:(NSArray<SwitcherProfile *> *)profiles;
/// ⌥⇥ for every window and ⌥` for the app in use.
+ (void)resetProfiles;
+ (NSArray<SwitcherRule *> *)rules;
+ (void)setRules:(NSArray<SwitcherRule *> *)rules;
@end
