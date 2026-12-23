#import <AppKit/AppKit.h>

extern const CGFloat OCToolbarHeight;

// Text field that handles ⌘X/C/V/A/Z itself, so editing works in sheets and panels
// of an app without a main menu.
@interface OCEditableTextField : NSTextField
@end

// Quiet capsule for controls that sit on glass; glass is never stacked on glass.
NSView *OCFillSurface(NSRect frame, NSView *parent, CGFloat radius);
// A floating surface: Liquid Glass (macOS 26+), a blurred material when the preference is off, or a
// solid fill with Reduce Transparency. Subviews go into *content, which has the surface's bounds.
BOOL OCUsesGlass(void);
NSView *OCGlassSurface(NSRect frame, NSView *parent, CGFloat radius, BOOL interactive, NSView **content);
// Groups neighbouring glass surfaces so the system renders them together. Add surfaces to the result.
NSView *OCGlassGroup(NSRect frame, NSView *parent);
NSPopUpButton *OCSettingsPopup(NSRect frame, NSView *parent);
NSButton *OCToolbarIcon(NSRect frame, NSView *parent, NSString *symbol, NSString *label, id target, SEL action);
