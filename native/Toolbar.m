#import "Toolbar.h"
#import "Native.h"

@implementation OCEditableTextField
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (self.window.firstResponder == self.currentEditor && OCPerformEditShortcut(event, self.currentEditor)) return YES;
    return [super performKeyEquivalent:event];
}
@end

const CGFloat OCToolbarHeight = 36;

@interface OCToolbarCapsule : NSView
@property(nonatomic) CGFloat radius;
@property(nonatomic) BOOL edgeOnly;
@end

@implementation OCToolbarCapsule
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
    if (!self.edgeOnly) {
        [fill setFill];
        [shape fill];
    }
    [outline setStroke];
    shape.lineWidth = 1;
    [shape stroke];
}
@end

NSView *OCFillSurface(NSRect frame, NSView *parent, CGFloat radius) {
    OCToolbarCapsule *surface = [[OCToolbarCapsule alloc] initWithFrame:frame];
    surface.radius = radius;
    [parent addSubview:surface];
    return surface;
}

// Stretchable mask, so a surface can be resized without redrawing it.
static NSImage *SurfaceMask(CGFloat radius) {
    CGFloat side = 2 * radius + 1;
    NSImage *mask = [NSImage imageWithSize:NSMakeSize(side,side) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [NSColor.blackColor setFill];
        [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius] fill];
        return YES;
    }];
    mask.capInsets = NSEdgeInsetsMake(radius,radius,radius,radius);
    mask.resizingMode = NSImageResizingModeStretch;
    return mask;
}

BOOL OCUsesGlass(void) {
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency) return NO;
    if (@available(macOS 26.0, *)) return [NSUserDefaults.standardUserDefaults boolForKey:OCLiquidGlassPreference];
    return NO;
}

NSView *OCGlassSurface(NSRect frame, NSView *parent, CGFloat radius, BOOL interactive, NSView **content) {
    const NSAutoresizingMaskOptions fill = NSViewWidthSizable | NSViewHeightSizable;
    NSRect bounds = NSMakeRect(0,0,NSWidth(frame),NSHeight(frame));
    NSView *inner = [[NSView alloc] initWithFrame:bounds];
    inner.autoresizingMask = fill;
    if (content) *content = inner;
    if (@available(macOS 26.0, *)) {
        if (OCUsesGlass()) {
            NSGlassEffectView *glass = [[NSGlassEffectView alloc] initWithFrame:frame];
            glass.style = NSGlassEffectViewStyleRegular;
            glass.cornerRadius = radius;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 270000
            if (@available(macOS 27.0, *)) {
                glass.effectIsInteractive = interactive;
            }
#endif
            if (!interactive) {
                // Large surfaces hold text. A thin veil keeps it readable over a black or white window.
                NSBox *veil = [[NSBox alloc] initWithFrame:bounds];
                veil.boxType = NSBoxCustom;
                veil.borderWidth = 0;
                veil.cornerRadius = radius;
                // Resolved per appearance, so it follows a light/dark switch.
                veil.fillColor = [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
                    BOOL dark = [[appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua,
                        NSAppearanceNameDarkAqua]] isEqualToString:NSAppearanceNameDarkAqua];
                    BOOL contrast = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
                    return [NSColor colorWithWhite:dark ? 0.12 : 1 alpha:contrast ? 0.85 : 0.35];
                }];
                veil.autoresizingMask = fill;
                [inner addSubview:veil];
            }
            glass.contentView = inner;
            [parent addSubview:glass];
            return glass;
        }
    }

    BOOL solid = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency;
    NSVisualEffectView *surface = [[NSVisualEffectView alloc] initWithFrame:frame];
    // With Reduce Transparency the system draws materials as solid fills.
    surface.material = solid ? NSVisualEffectMaterialWindowBackground : NSVisualEffectMaterialPopover;
    surface.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    surface.state = NSVisualEffectStateActive;
    surface.maskImage = SurfaceMask(radius);
    OCToolbarCapsule *edge = [[OCToolbarCapsule alloc] initWithFrame:bounds];
    edge.radius = radius;
    edge.edgeOnly = YES;
    edge.autoresizingMask = fill;
    [surface addSubview:edge];
    [surface addSubview:inner];
    [parent addSubview:surface];
    return surface;
}

NSView *OCGlassGroup(NSRect frame, NSView *parent) {
    NSView *group = [[NSView alloc] initWithFrame:NSMakeRect(0,0,NSWidth(frame),NSHeight(frame))];
    if (@available(macOS 26.0, *)) {
        if (OCUsesGlass()) {
            NSGlassEffectContainerView *container = [[NSGlassEffectContainerView alloc] initWithFrame:frame];
            container.autoresizingMask = NSViewMinYMargin;
            container.contentView = group;
            [parent addSubview:container];
            return group;
        }
    }
    group.frame = frame;
    group.autoresizingMask = NSViewMinYMargin;
    [parent addSubview:group];
    return group;
}

NSPopUpButton *OCSettingsPopup(NSRect frame, NSView *parent) {
    NSPopUpButton *button = [[NSPopUpButton alloc] initWithFrame:frame pullsDown:NO];
    button.controlSize = NSControlSizeLarge;
    [parent addSubview:button];
    return button;
}

NSButton *OCToolbarIcon(NSRect frame, NSView *parent, NSString *symbol, NSString *label, id target, SEL action) {
    NSView *content = nil;
    OCGlassSurface(frame, parent, NSHeight(frame)/2, YES, &content);
    NSImage *icon = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    NSImageSymbolConfiguration *config = [NSImageSymbolConfiguration configurationWithPointSize:14 weight:NSFontWeightSemibold];
    NSButton *button = [NSButton buttonWithImage:[icon imageWithSymbolConfiguration:config] target:target action:action];
    button.frame = content.bounds;
    button.bordered = NO;
    button.imagePosition = NSImageOnly;
    button.contentTintColor = NSColor.labelColor;
    button.toolTip = label;
    [button setAccessibilityLabel:label];
    [content addSubview:button];
    return button;
}
