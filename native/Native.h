#import <AppKit/AppKit.h>
#import "Bridge.h"

static NSString *const OCLanguagePreference = @"OCAppLanguage";
static NSString *const OCSettingsWindowIdentifier = @"OCSettingsWindow";

static inline BOOL OCUsesEnglish(void) {
    return [[NSUserDefaults.standardUserDefaults stringForKey:OCLanguagePreference] isEqualToString:@"en"];
}

static inline NSString *OCText(NSString *indonesian, NSString *english) {
    return OCUsesEnglish() ? english : indonesian;
}

static inline NSUInteger OCCharacterCount(NSString *text) {
    __block NSUInteger count = 0;
    [text enumerateSubstringsInRange:NSMakeRange(0,text.length)
        options:NSStringEnumerationByComposedCharacterSequences | NSStringEnumerationSubstringNotRequired
        usingBlock:^(__unused NSString *substring, __unused NSRange substringRange,
                     __unused NSRange enclosingRange, __unused BOOL *stop) {
            count++;
        }];
    return count;
}

static inline NSString *OCCharacterCountLabel(NSUInteger count) {
    NSString *format = OCUsesEnglish() ? (count == 1 ? @"%lu character" : @"%lu characters") : @"%lu karakter";
    return [NSString localizedStringWithFormat:format,(unsigned long)count];
}

// Secondary text on the translucent panels. The system secondary color drops below a readable
// contrast there, and Increase Contrast needs the full label color.
static inline NSColor *OCPanelSecondaryColor(void) {
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(__unused NSAppearance *appearance) {
        return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast
            ? NSColor.labelColor : [NSColor.labelColor colorWithAlphaComponent:0.72];
    }];
}

@class OCPicker;
@class OCRecorder;

static inline NSTextField *OCLabel(NSString *text, CGFloat size, NSFontWeight weight) {
    NSTextField *label = [NSTextField labelWithString:text];
    label.font = [NSFont systemFontOfSize:size weight:weight];
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    return label;
}

// Accessory apps can lack a working main menu while a panel is key, so text editing
// shortcuts are routed to the first responder directly.
static inline BOOL OCPerformEditShortcut(NSEvent *event, NSResponder *target) {
    NSEventModifierFlags flags = event.modifierFlags & (NSEventModifierFlagCommand |
        NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagShift);
    NSString *key = event.charactersIgnoringModifiers.lowercaseString;
    SEL action = NULL;
    if (flags == NSEventModifierFlagCommand) {
        if ([key isEqualToString:@"x"]) action = @selector(cut:);
        else if ([key isEqualToString:@"c"]) action = @selector(copy:);
        else if ([key isEqualToString:@"v"]) action = @selector(paste:);
        else if ([key isEqualToString:@"a"]) action = @selector(selectAll:);
        else if ([key isEqualToString:@"z"]) action = NSSelectorFromString(@"undo:");
    } else if (flags == (NSEventModifierFlagCommand | NSEventModifierFlagShift) && [key isEqualToString:@"z"]) {
        action = NSSelectorFromString(@"redo:");
    }
    if (!action || !target || ![target respondsToSelector:action]) return NO;
    return [NSApp sendAction:action to:target from:nil];
}

extern NSString *const OCLiquidGlassPreference;

BOOL OCSend(NSDictionary *command);
void OCConfirmClearHistory(NSWindow *window, BOOL all, dispatch_block_t confirm);
BOOL OCGetCaret(pid_t pid, NSRect *result);
void OCPrepareCaret(NSRunningApplication *application);
NSArray<NSPasteboardType> *OCImagePasteboardTypes(void);
NSArray<NSPasteboardItem *> *OCPasteboardItems(NSArray<NSDictionary *> *parts);
BOOL OCWriteClipboard(NSArray<NSDictionary *> *parts, NSInteger *version);
BOOL OCPostPaste(pid_t destination, NSInteger version);

@interface OCRecorder : NSObject
@property(nonatomic, copy, readonly) NSString *status;
@property(nonatomic, copy, readonly) NSString *policy;
@property(nonatomic, copy) void (^statusChanged)(void);
- (void)startTimer;
- (BOOL)updateStatus;
- (void)retry;
- (void)resetBaseline;
- (void)captureNow;
- (BOOL)prepareClipboardWrite;
- (void)storageFull:(BOOL)full;
@end

@interface OCPicker : NSObject
@property(nonatomic, copy) dispatch_block_t openSettings;
@property(nonatomic, copy) dispatch_block_t quit;
@property(nonatomic, copy) NSString *recordingStatus;
@property(nonatomic, copy) NSString *shortcutLabel;
- (void)showAtBottom:(BOOL)bottom started:(NSTimeInterval)started;
- (void)dismissRestoringFocus:(BOOL)restore;
- (void)receiveEvent:(NSDictionary *)event;
- (void)receivePayload:(NSArray<NSDictionary *> *)parts ticket:(uint64_t)ticket
                    id:(int64_t)clip;
- (void)receiveThumbnail:(NSData *)image ticket:(uint64_t)ticket id:(int64_t)clip;
@property(nonatomic, copy) BOOL (^prepareClipboardWrite)(void);
@end
