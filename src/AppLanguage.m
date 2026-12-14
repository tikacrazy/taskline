#import "AppLanguage.h"
#import "Localization.h"

static BOOL sRelaunching = NO;

@interface AppLanguage ()
+ (void)popUpChanged:(NSPopUpButton *)sender;
@end

@implementation AppLanguage

+ (BOOL)isRelaunching { return sRelaunching; }

/// Bundled languages, English first, then in the order of CFBundleLocalizations.
+ (NSArray<NSString *> *)codes {
    NSArray<NSString *> *declared = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleLocalizations"];
    NSMutableArray<NSString *> *codes = [NSMutableArray arrayWithObject:@"en"];
    for (NSString *code in declared) {
        if (![codes containsObject:code]) [codes addObject:code];
    }
    return codes;
}

/// The language chosen in the app, or nil when it follows macOS.
+ (nullable NSString *)chosenCode {
    NSString *bundleId = [NSBundle mainBundle].bundleIdentifier;
    if (!bundleId) return nil;
    NSArray *langs = [[NSUserDefaults standardUserDefaults] persistentDomainForName:bundleId][@"AppleLanguages"];
    return [langs isKindOfClass:[NSArray class]] ? langs.firstObject : nil;
}

+ (NSString *)nativeNameForCode:(NSString *)code {
    NSLocale *locale = [NSLocale localeWithLocaleIdentifier:code];
    NSString *name = [locale localizedStringForLanguageCode:code];
    if ([code isEqualToString:@"zh-Hans"]) name = @"简体中文";
    if (name.length == 0) return code;
    return [[name substringToIndex:1].uppercaseString stringByAppendingString:[name substringFromIndex:1]];
}

+ (NSPopUpButton *)popUpButton {
    NSPopUpButton *popUp = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [popUp addItemWithTitle:L(@"System Default")];
    popUp.lastItem.representedObject = @"";
    [popUp.menu addItem:[NSMenuItem separatorItem]];
    for (NSString *code in [self codes]) {
        [popUp addItemWithTitle:[self nativeNameForCode:code]];
        popUp.lastItem.representedObject = code;
    }
    NSString *chosen = [self chosenCode];
    NSInteger index = chosen ? [popUp indexOfItemWithRepresentedObject:chosen] : 0;
    [popUp selectItemAtIndex:(index >= 0 ? index : 0)];
    popUp.target = self;
    popUp.action = @selector(popUpChanged:);
    return popUp;
}

+ (void)popUpChanged:(NSPopUpButton *)sender {
    NSString *code = sender.selectedItem.representedObject;
    NSString *previous = [self chosenCode] ?: @"";
    if ([code isEqualToString:previous]) return;

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (code.length) {
        [defaults setObject:@[code] forKey:@"AppleLanguages"];
    } else {
        [defaults removeObjectForKey:@"AppleLanguages"];
    }
    [defaults synchronize];

    NSString *appName = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleName"];
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = [NSString stringWithFormat:L(@"Restart %@ to use the new language?"), appName];
    [alert addButtonWithTitle:L(@"Restart Now")];
    [alert addButtonWithTitle:L(@"Later")];
    void (^handle)(NSModalResponse) = ^(NSModalResponse response) {
        if (response == NSAlertFirstButtonReturn) [self relaunch];
    };
    if (sender.window) {
        [alert beginSheetModalForWindow:sender.window completionHandler:handle];
    } else {
        handle([alert runModal]);
    }
}

+ (void)relaunch {
    sRelaunching = YES;
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:@"/bin/sh"];
    task.arguments = @[@"-c", @"sleep 1; /usr/bin/open \"$0\"", [NSBundle mainBundle].bundlePath];
    [task launchAndReturnError:nil];
    [NSApp terminate:nil];
}

@end
