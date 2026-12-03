#import "Toolbar.h"
#import "Native.h"

@implementation OCEditableTextField
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (self.window.firstResponder == self.currentEditor && OCPerformEditShortcut(event, self.currentEditor)) return YES;
    return [super performKeyEquivalent:event];
}
@end

const CGFloat OCToolbarHeight = 36;
static const CGFloat OCToolbarRadius = 11;

@interface OCToolbarCapsule : NSView
@property(nonatomic) CGFloat radius;
@end

@implementation OCToolbarCapsule
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) _radius = OCToolbarRadius;
    return self;
}

- (void)drawRect:(NSRect)dirtyRect {
    BOOL dark = [[self.effectiveAppearance bestMatchFromAppearancesWithNames:
        @[NSAppearanceNameAqua,NSAppearanceNameDarkAqua]] isEqualToString:NSAppearanceNameDarkAqua];
    NSRect frame = NSInsetRect(self.bounds, 0.5, 0.5);
    CGFloat radius = MIN(self.radius, NSHeight(frame) / 2);
    NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect:frame xRadius:radius yRadius:radius];
    NSColor *fill = [NSColor.whiteColor colorWithAlphaComponent:dark ? 0.085 : 0.40];
    BOOL contrast = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    NSColor *outline = [(dark ? NSColor.whiteColor : NSColor.blackColor)
        colorWithAlphaComponent:contrast ? 0.6 : dark ? 0.19 : 0.15];
    [fill setFill];
    [shape fill];
    [outline setStroke];
    shape.lineWidth = 1;
    [shape stroke];
}
@end

NSView *OCToolbarSurface(NSRect frame, NSView *parent) {
    OCToolbarCapsule *surface = [[OCToolbarCapsule alloc] initWithFrame:frame];
    [parent addSubview:surface];
    return surface;
}

NSView *OCGlassSurface(NSRect frame, NSView *parent, CGFloat radius, NSView **content) {
    NSView *surface = nil;
    NSView *inner = [[NSView alloc] initWithFrame:NSMakeRect(0,0,NSWidth(frame),NSHeight(frame))];
    if (@available(macOS 26.0, *)) {
        if ([NSUserDefaults.standardUserDefaults boolForKey:OCLiquidGlassPreference]) {
            NSGlassEffectView *glass = [[NSGlassEffectView alloc] initWithFrame:frame];
            glass.cornerRadius = radius;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 270000
            if (@available(macOS 27.0, *)) {
                glass.effectIsInteractive = YES;
            }
#endif
            glass.contentView = inner;
            [parent addSubview:glass];
            surface = glass;
        }
    }
    if (!surface) {
        OCToolbarCapsule *capsule = [[OCToolbarCapsule alloc] initWithFrame:frame];
        capsule.radius = radius;
        [parent addSubview:capsule];
        [capsule addSubview:inner];
        surface = capsule;
    }
    if (content) *content = inner;
    return surface;
}

NSPopUpButton *OCGlassPopup(NSRect frame, NSView *parent) {
    NSView *content = nil;
    OCGlassSurface(frame, parent, OCToolbarRadius, &content);

    NSPopUpButton *button = [[NSPopUpButton alloc] initWithFrame:NSInsetRect(content.bounds,10,0) pullsDown:NO];
    button.controlSize = NSControlSizeLarge;
    button.bordered = NO;
    [content addSubview:button];
    return button;
}

NSButton *OCToolbarIcon(NSRect frame, NSView *parent, NSString *symbol, NSString *label, id target, SEL action) {
    NSView *surface = OCToolbarSurface(frame, parent);
    NSImage *icon = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    NSImageSymbolConfiguration *config = [NSImageSymbolConfiguration configurationWithPointSize:14 weight:NSFontWeightSemibold];
    NSButton *button = [NSButton buttonWithImage:[icon imageWithSymbolConfiguration:config] target:target action:action];
    button.frame = surface.bounds;
    button.bordered = NO;
    button.imagePosition = NSImageOnly;
    button.contentTintColor = NSColor.labelColor;
    button.toolTip = label;
    [button setAccessibilityLabel:label];
    [surface addSubview:button];
    return button;
}
