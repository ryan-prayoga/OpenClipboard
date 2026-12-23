#import "Native.h"
#import "AccessibilityGuide.h"
#import "Results.h"
#import "Tabs.h"
#import "Toolbar.h"
#import "Motion.h"
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>

// The toolbar pieces float above the results surface, separated by a gap.
static const CGFloat ToolbarGap = 8;
static const CGFloat CompactSurfaceInset = 10;
static const CGFloat BottomSurfaceInset = 12;
static const CGFloat CompactSurfaceRadius = 22;
static const CGFloat BottomSurfaceRadius = 30;
static const CGFloat BottomScreenInset = 17;
// Clear space around the glass inside its window, so the shadow the glass draws is not cut off.
static const CGFloat ShadowMargin = 32;
static const CGFloat FooterHeight = 25;
static const NSTimeInterval FeedbackFadeDuration = 0.15;
static const CGFloat BottomPanelSlide = 36;
static const CGFloat CompactPanelScale = 0.92;
static const CGFloat ToolbarPillInset = 3;

static void FadeInFeedback(NSView *view) {
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) return;
    view.wantsLayer = YES;
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @0.35;
    fade.toValue = @1;
    fade.duration = FeedbackFadeDuration;
    fade.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.23 :1 :0.32 :1];
    [view.layer addAnimation:fade forKey:@"appear"];
}

static CGFloat SurfaceTopPadding(BOOL bottom) { return bottom ? 9 : 6; }
static CGFloat SurfaceBottomPadding(BOOL bottom) { return bottom ? 10 : 8; }

static CGFloat PanelChromeHeight(BOOL bottom) {
    return OCToolbarHeight + ToolbarGap + SurfaceTopPadding(bottom) + SurfaceBottomPadding(bottom);
}
static const CGFloat SearchFieldInset = 33;
static const CGFloat SearchTextInset = 2;

static CGFloat Clamp(CGFloat value, CGFloat low, CGFloat high) {
    return MAX(low, MIN(value, high));
}

static double DayOf(NSDictionary *row) {
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:[row[@"last_used"] doubleValue] / 1000.0];
    return [NSCalendar.currentCalendar startOfDayForDate:date].timeIntervalSince1970;
}

// Index of the first clip of the next or previous day. Rows are sorted by last use.
static NSInteger DayGroupIndex(NSArray<NSDictionary *> *rows, NSInteger index, BOOL forward) {
    NSInteger count = (NSInteger)rows.count;
    if (!count) return -1;
    index = Clamp(index, 0, count - 1);
    double day = DayOf(rows[(NSUInteger)index]);
    if (forward) {
        for (NSInteger i = index + 1; i < count; i++) if (DayOf(rows[(NSUInteger)i]) != day) return i;
        return count - 1;
    }
    NSInteger start = index;
    while (start > 0 && DayOf(rows[(NSUInteger)start - 1]) == day) start--;
    if (start < index) return start;
    if (start == 0) return 0;
    double previous = DayOf(rows[(NSUInteger)start - 1]);
    NSInteger first = start - 1;
    while (first > 0 && DayOf(rows[(NSUInteger)first - 1]) == previous) first--;
    return first;
}

static NSScreen *ScreenAt(NSPoint point) {
    for (NSScreen *screen in NSScreen.screens) {
        if (NSPointInRect(point, screen.frame)) return screen;
    }
    return NSScreen.mainScreen ?: NSScreen.screens.firstObject;
}

@interface OCPanel : NSPanel
@end

@implementation OCPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if ([super performKeyEquivalent:event]) return YES;
    return OCPerformEditShortcut(event, self.firstResponder);
}
@end

@interface OCHorizontalScrollView : NSScrollView
@end

@implementation OCHorizontalScrollView
- (void)scrollWheel:(NSEvent *)event {
    if (event.hasPreciseScrollingDeltas || event.scrollingDeltaX != 0 || event.scrollingDeltaY == 0) {
        [super scrollWheel:event];
        return;
    }

    [(OCResults *)self.documentView scrollBy:-event.scrollingDeltaY * self.horizontalLineScroll];
}
@end

// Gives a floating window clear space around `rect` and returns the view that fills `rect`.
// Glass draws its own shadow; the window's would trace that shadow with a jagged dark outline.
static NSView *PrepareSurfaceWindow(NSPanel *panel, NSRect rect) {
    panel.hasShadow = !OCUsesGlass();
    [panel setFrame:NSInsetRect(rect,-ShadowMargin,-ShadowMargin) display:NO];
    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0,0,NSWidth(panel.frame),NSHeight(panel.frame))];
    NSView *stage = [[NSView alloc] initWithFrame:NSInsetRect(root.bounds,ShadowMargin,ShadowMargin)];
    stage.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [root addSubview:stage];
    panel.contentView = root;
    return stage;
}

static NSPanel *MakePanel(NSRect rect, NSString *title, NSView **stage) {
    OCPanel *panel = [[OCPanel alloc] initWithContentRect:rect
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
          backing:NSBackingStoreBuffered defer:NO];
    panel.title = title;
    panel.releasedWhenClosed = NO;
    panel.hidesOnDeactivate = NO;
    panel.backgroundColor = NSColor.clearColor;
    panel.opaque = NO;
    panel.floatingPanel = YES;
    panel.becomesKeyOnlyIfNeeded = NO;
    panel.level = NSFloatingWindowLevel;
    panel.collectionBehavior = NSWindowCollectionBehaviorMoveToActiveSpace |
        NSWindowCollectionBehaviorFullScreenAuxiliary;
    // The gaps between the floating pieces belong to the panel too.
    panel.ignoresMouseEvents = NO;
    *stage = PrepareSurfaceWindow(panel,rect);
    return panel;
}

static void SetCollectionColorDot(NSMenuItem *item, NSString *key, int64_t identifier) {
    NSColor *color = OCTabColor(key,identifier);
    item.image = [NSImage imageWithSize:NSMakeSize(10,10) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [color setFill];
        [[NSBezierPath bezierPathWithOvalInRect:rect] fill];
        return YES;
    }];
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 270000
    if (@available(macOS 27.0, *)) {
        item.preferredImageVisibility = NSMenuItemImageVisibilityVisible;
    }
#endif
}

static void ReportMetric(const char *metric, BOOL bottom, NSTimeInterval started) {
    static BOOL enabled;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        enabled = [defaults stringForKey:@"OCTestDataDirectory"].length && [defaults boolForKey:@"OCTestMetrics"];
    });
    if (enabled && started > 0) {
        fprintf(stderr, "OC_METRIC %s %s %.3f\n", metric, bottom ? "bottom" : "compact",
                (NSProcessInfo.processInfo.systemUptime - started) * 1000);
    }
}

typedef NS_ENUM(NSInteger, OCPayloadMode) { OCIdle, OCPaste, OCCopy, OCPreview };

@interface OCToolbarSearchField : NSSearchField
@property(nonatomic, weak) NSButton *clearButton;
- (void)refreshClearButton;
@end

@implementation OCToolbarSearchField
- (void)setPlaceholderString:(NSString *)placeholderString {
    [super setPlaceholderString:placeholderString];
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    // Lighter than typed text, but still readable on the panel.
    NSColor *color = [NSColor colorWithName:nil dynamicProvider:^NSColor *(__unused NSAppearance *appearance) {
        return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast
            ? OCPanelSecondaryColor() : [NSColor.labelColor colorWithAlphaComponent:0.6];
    }];
    self.placeholderAttributedString = [[NSAttributedString alloc] initWithString:placeholderString ?: @""
        attributes:@{NSFontAttributeName:[NSFont systemFontOfSize:13 weight:NSFontWeightMedium],
            NSForegroundColorAttributeName:color, NSParagraphStyleAttributeName:style}];
    [self setAccessibilityLabel:placeholderString];
}

- (void)setStringValue:(NSString *)stringValue {
    [super setStringValue:stringValue];
    [self refreshClearButton];
}

- (void)refreshClearButton {
    self.clearButton.hidden = self.stringValue.length == 0;
}
@end

// Ring that drains over the undo window, with the whole seconds left in its centre.
// The ring drains smoothly on the GPU; only the digit is updated from a timer.
static const CGFloat UndoCountdownSize = 20;
static const CGFloat UndoPillHeight = 26;
static const NSTimeInterval UndoUrgentSeconds = 3;

@interface OCUndoCountdown : NSView
- (void)runUntil:(NSTimeInterval)deadline window:(NSTimeInterval)window;
- (void)stop;
@end

@implementation OCUndoCountdown {
    CAShapeLayer *_track;
    CAShapeLayer *_ring;
    NSTextField *_digits;
    NSTimer *_timer;
    NSTimeInterval _deadline;
    NSTimeInterval _window;
    NSInteger _shownSeconds;
    BOOL _urgent;
}

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.wantsLayer = YES;
    _track = [CAShapeLayer layer];
    _ring = [CAShapeLayer layer];
    for (CAShapeLayer *layer in @[_track, _ring]) {
        layer.fillColor = nil;
        layer.lineWidth = 2;
        layer.lineCap = kCALineCapRound;
        layer.contentsScale = NSScreen.mainScreen.backingScaleFactor;
        [self.layer addSublayer:layer];
    }
    _digits = OCLabel(@"", 9, NSFontWeightSemibold);
    _digits.font = [NSFont monospacedDigitSystemFontOfSize:9 weight:NSFontWeightSemibold];
    _digits.alignment = NSTextAlignmentCenter;
    _digits.lineBreakMode = NSLineBreakByClipping;
    _digits.cell.truncatesLastVisibleLine = NO;
    [self addSubview:_digits];
    _shownSeconds = -1;
    [self setAccessibilityElement:NO];
    return self;
}

- (BOOL)isFlipped { return NO; }

// The ring sits on the Undo button's leading edge; clicks on it belong to the button.
- (NSView *)hitTest:(NSPoint)point { return nil; }

- (void)layout {
    [super layout];
    NSRect bounds = self.bounds;
    CGFloat inset = _ring.lineWidth / 2;
    CGRect circle = CGRectInset(NSRectToCGRect(bounds), inset, inset);
    CGFloat radius = CGRectGetWidth(circle) / 2;
    CGPoint centre = CGPointMake(CGRectGetMidX(circle), CGRectGetMidY(circle));
    // Starts at twelve o'clock and runs clockwise, so draining retreats counter-clockwise.
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddArc(path, NULL, centre.x, centre.y, radius, M_PI_2, M_PI_2 - 2 * M_PI, true);
    for (CAShapeLayer *layer in @[_track, _ring]) {
        layer.frame = NSRectToCGRect(bounds);
        layer.path = path;
    }
    CGPathRelease(path);
    CGFloat height = 12;
    // The text cell pads both sides, so let the label overhang the ring to keep "10" whole.
    _digits.frame = NSMakeRect(-4, round((NSHeight(bounds) - height) / 2), NSWidth(bounds) + 8, height);
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self applyColors];
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    CGFloat scale = self.window.backingScaleFactor ?: 2;
    _track.contentsScale = scale;
    _ring.contentsScale = scale;
}

- (void)applyColors {
    NSColor *accent = _urgent ? NSColor.systemOrangeColor : NSColor.controlAccentColor;
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        self->_track.strokeColor = [NSColor.tertiaryLabelColor colorWithAlphaComponent:0.35].CGColor;
        self->_ring.strokeColor = accent.CGColor;
        [CATransaction commit];
    }];
    _digits.textColor = _urgent ? NSColor.systemOrangeColor : NSColor.secondaryLabelColor;
}

- (void)runUntil:(NSTimeInterval)deadline window:(NSTimeInterval)window {
    if (deadline == _deadline && _timer) return;
    [self stop];
    _deadline = deadline;
    _window = MAX(window, 0.1);
    _shownSeconds = -1;
    [self layoutSubtreeIfNeeded];

    NSTimeInterval remaining = MAX(0, deadline - NSProcessInfo.processInfo.systemUptime);
    CGFloat fraction = (CGFloat)MIN(1, remaining / _window);
    [_ring removeAnimationForKey:@"drain"];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _ring.strokeEnd = 0;
    [CATransaction commit];
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        // Without motion, the ring steps once per second together with the digit.
        _ring.strokeEnd = fraction;
    } else if (remaining > 0) {
        CABasicAnimation *drain = [CABasicAnimation animationWithKeyPath:@"strokeEnd"];
        drain.fromValue = @(fraction);
        drain.toValue = @0;
        drain.duration = remaining;
        drain.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
        drain.removedOnCompletion = YES;
        [_ring addAnimation:drain forKey:@"drain"];
    }
    [self tick];
    __weak OCUndoCountdown *weakSelf = self;
    _timer = [NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) {
        OCUndoCountdown *view = weakSelf;
        if (!view || !view.window) { [timer invalidate]; return; }
        [view tick];
    }];
    _timer.tolerance = 0.03;
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)tick {
    NSTimeInterval remaining = MAX(0, _deadline - NSProcessInfo.processInfo.systemUptime);
    NSInteger seconds = (NSInteger)ceil(remaining);
    if (seconds == _shownSeconds) return;
    _shownSeconds = seconds;
    _digits.stringValue = [NSString stringWithFormat:@"%ld", (long)seconds];
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _ring.strokeEnd = (CGFloat)MIN(1, seconds / _window);
        [CATransaction commit];
    }
    BOOL urgent = seconds <= UndoUrgentSeconds;
    if (urgent != _urgent) {
        _urgent = urgent;
        [self applyColors];
    }
}

- (void)stop {
    [_timer invalidate];
    _timer = nil;
    _deadline = 0;
    [_ring removeAnimationForKey:@"drain"];
    _urgent = NO;
    [self applyColors];
}

- (void)dealloc {
    [_timer invalidate];
}
@end

static const NSUInteger CatalogPageSize = 100;
static const NSUInteger CatalogPrefetchRows = 12;

@interface OCPicker () <NSSearchFieldDelegate, NSPopoverDelegate>
@property(nonatomic, strong) NSPanel *panel;
@property(nonatomic, strong) OCPanelMotion *motion;
@property(nonatomic, strong) OCPanelMotion *closing;
@property(nonatomic, strong) OCPanelMotion *toastMotion;
@property(nonatomic, strong) OCSpring *footer;
@property(nonatomic, strong) OCSpring *tabsWidth;
@property(nonatomic, strong) NSView *tabsSurface; // glass strip behind the bottom panel's tabs
@property(nonatomic) CGFloat basePanelHeight;
@property(nonatomic) CGFloat reservedFooterHeight;
@property(nonatomic) BOOL compactAboveAnchor;
@property(nonatomic, strong) NSRunningApplication *origin;
@property(nonatomic, strong) NSSearchField *search;
@property(nonatomic, strong) NSButton *action;
@property(nonatomic, strong) NSButton *filter;
@property(nonatomic, copy) NSString *kindFilter; // clip kind to show, or empty for every kind
@property(nonatomic, strong) NSTextField *status;
@property(nonatomic, strong) NSButton *undoButton;
@property(nonatomic) uint64_t undoTicket;
@property(nonatomic) BOOL undoPending;
@property(nonatomic) NSUInteger undoCount;
// System-uptime moment the worker closes the undo window, and that window's length.
@property(nonatomic) NSTimeInterval undoDeadline;
@property(nonatomic) NSTimeInterval undoWindow;
@property(nonatomic, strong) OCUndoCountdown *undoCountdown;
// Glass (or soft capsule) holding the countdown ring and the Undo button.
@property(nonatomic, strong) NSView *undoPill;
// Clips in a collection need a second Delete press; this is the set awaiting that confirmation.
@property(nonatomic, copy) NSSet<NSNumber *> *pendingDeleteIDs;
@property(nonatomic) uint64_t deleteConfirmTicket;
@property(nonatomic, strong) OCResults *results;
@property(nonatomic, strong) NSScrollView *scroll;
@property(nonatomic, strong) NSPopover *preview;
@property(nonatomic, strong) id keyMonitor;
@property(nonatomic, strong) id mouseMonitor;
@property(nonatomic, strong) id appMouseMonitor;
@property(nonatomic, strong) id resignObserver;
@property(nonatomic, strong) id workspaceObserver;
@property(nonatomic, strong) id scrollObserver;
@property(nonatomic, copy) NSArray<NSDictionary *> *collections;
@property(nonatomic, copy) NSArray<NSDictionary *> *clips;
@property(nonatomic, strong) NSMutableDictionary<NSNumber *, NSImage *> *images;
@property(nonatomic, strong) NSMutableSet<NSNumber *> *requested;
@property(nonatomic) BOOL bottom;
@property(nonatomic, strong) OCTabs *tabs;
@property(nonatomic) int64_t activeTab;
@property(nonatomic) BOOL revealTab;
@property(nonatomic) uint64_t catalogTicket;
@property(nonatomic) BOOL catalogPending;
@property(nonatomic) BOOL catalogAppending;
@property(nonatomic) BOOL catalogHasMore;
@property(nonatomic) BOOL catalogFailed;
@property(nonatomic) NSTimeInterval searchStarted;
@property(nonatomic) uint64_t payloadTicket;
@property(nonatomic) uint64_t nextPayloadTicket;
@property(nonatomic, copy) NSDictionary<NSNumber *, NSNumber *> *dragClips;
@property(nonatomic, strong) NSMutableDictionary<NSNumber *, NSArray<NSPasteboardItem *> *> *dragItems;
@property(nonatomic) uint64_t panelToken;
@property(nonatomic) OCPayloadMode payloadMode;
@property(nonatomic, strong) NSPanel *toast;
@property(nonatomic) uint64_t toastTicket;
@property(nonatomic) uint64_t messageTicket;
@end

@implementation OCPicker
- (instancetype)init {
    self = [super init];
    if (self) {
        _collections = @[];
        _clips = @[];
        _kindFilter = @"";
        _images = [NSMutableDictionary dictionary];
        _requested = [NSMutableSet set];
    }
    return self;
}

- (void)setRecordingStatus:(NSString *)recordingStatus {
    _recordingStatus = [recordingStatus copy];
    if (self.panel.visible) [self setMessage:self.recordingStatus];
}

- (void)showAtBottom:(BOOL)bottom started:(NSTimeInterval)started {
    if (self.panel.visible) {
        [self dismissRestoringFocus:YES];
        return;
    }
    self.panelToken++;
    self.bottom = bottom;
    self.activeTab = 0;
    self.kindFilter = @"";
    self.revealTab = NO;
    self.clips = @[];
    self.payloadMode = OCIdle;
    self.searchStarted = 0;
    self.catalogPending = NO;
    self.catalogHasMore = NO;
    self.catalogFailed = NO;
    [self.images removeAllObjects];
    [self.requested removeAllObjects];

    self.origin = NSWorkspace.sharedWorkspace.frontmostApplication;
    NSPoint pointer = NSEvent.mouseLocation;
    NSRect caret = NSZeroRect;
    BOOL hasCaret = !bottom && OCGetCaret(self.origin.processIdentifier,&caret);
    if (!bottom && !hasCaret) OCPrepareCaret(self.origin);
    NSPoint anchor = hasCaret ? caret.origin : pointer;
    NSScreen *screen = ScreenAt(anchor);
    CGFloat screenInset = bottom ? BottomScreenInset : 12;
    NSRect room = NSInsetRect(screen.visibleFrame, screenInset, screenInset);
    CGFloat width = bottom ? NSWidth(room) : NSWidth(room) >= 520 ? 520 : MIN(432, NSWidth(room));
    self.reservedFooterHeight = self.recordingStatus.length || self.undoTicket ? FooterHeight : 0;
    CGFloat chrome = PanelChromeHeight(bottom) + self.reservedFooterHeight;
    CGFloat targetHeight = chrome + (bottom ? [OCResults cardViewportHeight]
        : [OCResults compactViewportHeightWithin:CGFLOAT_MAX]);
    CGFloat height = MIN(targetHeight, room.size.height);
    CGFloat x = NSMinX(room);
    CGFloat y = NSMinY(room);
    if (!bottom) {
        const CGFloat gap = 8;
        CGFloat textInset = hasCaret ? SearchFieldInset+SearchTextInset : 0;
        x = Clamp(anchor.x-textInset,NSMinX(room),NSMaxX(room)-width);
        CGFloat below = anchor.y-gap-NSMinY(room);
        CGFloat upperEdge = (hasCaret ? NSMaxY(caret) : anchor.y)+gap;
        CGFloat above = NSMaxY(room)-upperEdge;
        BOOL placeBelow = below >= height || below >= above;
        self.compactAboveAnchor = !placeBelow;
        height = MIN(height,MAX(140,placeBelow ? below : above));
        height = chrome + [OCResults compactViewportHeightWithin:height-chrome];
        y = Clamp(placeBelow ? anchor.y-gap-height : upperEdge,NSMinY(room),NSMaxY(room)-height);
    }

    self.basePanelHeight = height - self.reservedFooterHeight;
    NSRect restingFrame = NSMakeRect(x,y,width,height);
    // Reopening while the old panel is still leaving picks up from its place.
    CGFloat progress = 0;
    if (self.closing) {
        if (bottom == (NSWidth(self.closing.panel.frame) > 600)) progress = self.closing.progress;
        [self.closing.panel orderOut:nil];
        self.closing = nil;
    }
    NSView *stage = nil;
    NSPanel *panel = MakePanel(restingFrame, OCText(@"Riwayat OpenClipboard", @"OpenClipboard History"), &stage);
    self.panel = panel;
    [self buildMain:stage];
    [self installMonitors];
    // The compact panel grows out of the text cursor, the bottom panel rises from the screen edge.
    self.motion = [[OCPanelMotion alloc] initWithPanel:panel slide:bottom ? BottomPanelSlide : 0
        scale:bottom ? 1 : CompactPanelScale
        pivot:NSMakePoint(ShadowMargin+Clamp(anchor.x-x,0,width),ShadowMargin+(self.compactAboveAnchor ? height : 0))];
    [self.motion presentFrom:progress];
    [panel makeKeyAndOrderFront:nil];
    if ([panel makeFirstResponder:self.results]) ReportMetric("open", self.bottom, started);
    [self fetchCatalog];
}

- (void)buildMain:(NSView *)view {
    CGFloat w = view.bounds.size.width, h = view.bounds.size.height;
    CGFloat edge = self.bottom ? BottomSurfaceInset : CompactSurfaceInset;
    CGFloat control = OCToolbarHeight, gap = ToolbarGap;
    CGFloat barY = h - control;
    CGFloat buttonX = w - control;
    CGFloat footerY = SurfaceBottomPadding(self.bottom);
    CGFloat resultsBottom = footerY + self.reservedFooterHeight;
    CGFloat resultsTop = barY - gap - SurfaceTopPadding(self.bottom);
    CGFloat resultsHeight = MAX(35,resultsTop-resultsBottom);
    __weak OCPicker *weakSelf = self;

    NSView *body = nil;
    NSView *surface = OCGlassSurface(NSMakeRect(0,0,w,barY-gap), view,
        self.bottom ? BottomSurfaceRadius : CompactSurfaceRadius, NO, &body);
    surface.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    NSView *bar = OCGlassGroup(NSMakeRect(0,barY,w,control), view);

    self.action = OCToolbarIcon(NSMakeRect(buttonX,0,control,control), bar,
        @"ellipsis", OCText(@"Tindakan", @"Actions"), self, @selector(actions:));
    CGFloat railWidth = 0, filterX = buttonX - gap - control;
    self.tabsSurface = nil;
    if (self.bottom) {
        CGFloat searchWidth = MAX(120,MIN(260,(buttonX-gap)*0.4));
        self.search = [self makeSearch:NSMakeRect(0,0,searchWidth,control) view:bar];
        filterX = searchWidth + gap;
        CGFloat tabsX = filterX + control + gap, tabsRoom = MAX(60,buttonX-gap-tabsX);
        NSView *strip = nil;
        self.tabsSurface = OCGlassSurface(NSMakeRect(tabsX,0,tabsRoom,control), bar, control/2, YES, &strip);
        self.tabs = [[OCTabs alloc] initWithFrame:NSInsetRect(strip.bounds,ToolbarPillInset,0)
            orientation:OCTabsHorizontal];
        self.tabs.autoresizingMask = NSViewWidthSizable;
        [strip addSubview:self.tabs];
        // The strip is as wide as its tabs and grows with a new collection.
        NSView *tabsSurface = self.tabsSurface;
        self.tabsWidth = [[OCSpring alloc] initWithResponse:0.35 precision:0.3 update:^(NSRect value) {
            [tabsSurface setFrameSize:NSMakeSize(value.origin.x,control)];
        }];
        self.tabs.onLengthChange = ^{
            OCPicker *picker = weakSelf;
            if (picker.tabsSurface != tabsSurface) return;
            CGFloat width = MIN(tabsRoom,ceil(picker.tabs.contentLength)+2*ToolbarPillInset);
            if (picker.panel.visible) {
                [picker.tabsWidth animateTo:OCScalar(width) completion:nil];
            } else {
                picker.tabsWidth.value = OCScalar(width);
                [tabsSurface setFrameSize:NSMakeSize(width,control)];
            }
        };
    } else {
        self.search = [self makeSearch:NSMakeRect(0,0,filterX-gap,control) view:bar];
        railWidth = w >= 500 ? 112 : 96;
        self.tabs = [[OCTabs alloc] initWithFrame:NSMakeRect(edge-4,resultsBottom,railWidth,resultsHeight)
            orientation:OCTabsVertical];
        [body addSubview:self.tabs];
    }
    self.filter = OCToolbarIcon(NSMakeRect(filterX,0,control,control), bar,
        @"line.3.horizontal.decrease", @"", self, @selector(showFilter:));
    [self refreshFilter];
    self.tabs.collections = self.collections;
    self.tabs.selectedID = self.activeTab;
    self.tabs.onSelect = ^(int64_t identifier) { [weakSelf selectTab:identifier]; };
    self.tabs.onAdd = ^{ [weakSelf createCollection:nil]; };
    self.tabs.onDropClips = ^BOOL(int64_t identifier) { return [weakSelf addDraggedClipsTo:identifier]; };
    self.tabs.onClickEmpty = ^{
        OCPicker *picker = weakSelf;
        [picker.panel makeFirstResponder:picker.results];
    };
    self.tabs.onCommit = ^(int64_t identifier, NSString *name) {
        [weakSelf sendAction:identifier
            ? @{@"action":@"rename_collection",@"id":@(identifier),@"name":name}
            : @{@"action":@"create_collection",@"name":name}];
    };
    self.tabs.onEndEditing = ^{
        OCPicker *picker = weakSelf;
        [picker.panel makeFirstResponder:picker.results];
    };
    self.tabs.onContext = ^NSMenu *(int64_t identifier) {
        OCPicker *picker = weakSelf;
        NSDictionary *row = [picker collectionRowForID:identifier];
        return row ? [picker contextFor:row] : nil;
    };

    CGFloat scrollInset = railWidth ? railWidth + 6 : 0;
    self.scroll = [self makeScroll:NSMakeRect(edge-2+scrollInset,resultsBottom,w-2*(edge-2)-scrollInset,
        resultsHeight) inView:body horizontal:self.bottom];
    self.results = (OCResults *)self.scroll.documentView;

    self.status = OCLabel(self.recordingStatus ?: @"", 11, NSFontWeightMedium);
    self.status.textColor = OCPanelSecondaryColor();
    self.status.frame = NSMakeRect(edge+2,footerY,w-2*edge-2,16);
    [body addSubview:self.status];

    [self makeUndoPillIn:body right:w-edge+2 y:footerY-3];
    self.status.hidden = YES;
    self.scroll.autoresizingMask = NSViewMinYMargin;
    if (!self.bottom) self.tabs.autoresizingMask = NSViewMinYMargin;
    [self refreshUndoControls];
    [self setMessage:self.recordingStatus];
    self.results.picked = ^(NSInteger index, OCResultAction action) {
        [weakSelf pick:index in:weakSelf.results action:action];
    };
    self.results.contextMenu = ^NSMenu *(NSInteger index) {
        OCPicker *picker = weakSelf;
        return picker ? [picker contextFor:picker.results.rows[(NSUInteger)index]] : nil;
    };
    self.results.prepareDrag = ^(NSArray<NSDictionary *> *rows) {
        [weakSelf prepareDragForRows:rows];
    };
    self.scrollObserver = [self observeScroll:self.scroll];
}

- (NSSearchField *)makeSearch:(NSRect)rect view:(NSView *)view {
    NSView *surface = nil;
    OCGlassSurface(rect,view,NSHeight(rect)/2,YES,&surface);
    NSImageSymbolConfiguration *symbols = [NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightMedium];
    NSImage *glyph = [[NSImage imageWithSystemSymbolName:@"magnifyingglass" accessibilityDescription:nil]
        imageWithSymbolConfiguration:symbols];
    NSImageView *icon = [NSImageView imageViewWithImage:glyph];
    icon.frame = NSMakeRect(11,11,14,14);
    icon.contentTintColor = NSColor.labelColor;
    [surface addSubview:icon];

    const CGFloat fieldHeight = 22;
    // Borderless NSSearchField draws its text above the middle of its frame.
    CGFloat fieldY = (NSHeight(rect)-fieldHeight)/2 - 3;
    OCToolbarSearchField *search = [[OCToolbarSearchField alloc] initWithFrame:
        NSMakeRect(SearchFieldInset,fieldY,MAX(10,NSWidth(rect)-61),fieldHeight)];
    search.autoresizingMask = NSViewWidthSizable;
    search.placeholderString = OCText(@"Cari klip", @"Search clips");
    search.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    search.bezeled = NO;
    search.bordered = NO;
    search.drawsBackground = NO;
    search.focusRingType = NSFocusRingTypeNone;
    search.delegate = self;
    NSSearchFieldCell *cell = (NSSearchFieldCell *)search.cell;
    cell.searchButtonCell = nil;
    cell.cancelButtonCell = nil;
    [surface addSubview:search];

    NSImage *clearGlyph = [[NSImage imageWithSystemSymbolName:@"xmark.circle.fill" accessibilityDescription:nil]
        imageWithSymbolConfiguration:symbols];
    NSButton *clear = [NSButton buttonWithImage:clearGlyph target:self action:@selector(clearSearch:)];
    clear.frame = NSMakeRect(NSWidth(rect)-27,7,21,22);
    clear.autoresizingMask = NSViewMinXMargin;
    clear.bordered = NO;
    clear.contentTintColor = NSColor.labelColor;
    [clear setAccessibilityLabel:OCText(@"Hapus pencarian", @"Clear search")];
    [surface addSubview:clear];
    search.clearButton = clear;
    [search refreshClearButton];
    return search;
}

- (void)clearSearch:(NSButton *)sender {
    NSSearchField *search = self.activeSearch;
    if (search.superview != sender.superview) return;
    [search.window makeFirstResponder:nil];
    search.stringValue = @"";
    [search.window makeFirstResponder:search];
    [self controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:search]];
}

- (NSScrollView *)makeScroll:(NSRect)rect inView:(NSView *)view horizontal:(BOOL)horizontal {
    NSScrollView *scroll = horizontal ? [[OCHorizontalScrollView alloc] initWithFrame:rect]
                                     : [[NSScrollView alloc] initWithFrame:rect];
    scroll.drawsBackground = NO;
    scroll.borderType = NSNoBorder;
    scroll.hasVerticalScroller = NO;
    scroll.hasHorizontalScroller = NO;
    OCResults *canvas = [[OCResults alloc] initWithFrame:NSMakeRect(0,0,NSWidth(rect),NSHeight(rect))];
    canvas.horizontal = horizontal;
    canvas.images = self.images;
    scroll.documentView = canvas;
    [view addSubview:scroll];
    return scroll;
}

- (OCResults *)activeResults { return self.results; }
- (NSSearchField *)activeSearch { return self.search; }
- (NSPanel *)activePanel { return self.panel; }

- (id)observeScroll:(NSScrollView *)scroll {
    scroll.contentView.postsBoundsChangedNotifications = YES;
    __weak OCPicker *weakSelf = self;
    return [NSNotificationCenter.defaultCenter addObserverForName:NSViewBoundsDidChangeNotification
        object:scroll.contentView queue:nil usingBlock:^(__unused NSNotification *note) { [weakSelf loadVisibleImages]; }];
}

- (void)installMonitors {
    __weak OCPicker *weakSelf = self;
    self.keyMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown
        handler:^NSEvent *(NSEvent *event) { return [weakSelf handleKey:event]; }];
    NSEventMask click = NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown;
    self.mouseMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:click handler:^(__unused NSEvent *event) {
        [weakSelf dismissRestoringFocus:NO];
    }];
    self.appMouseMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:click | NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged
        handler:^NSEvent *(NSEvent *event) {
        OCPicker *picker = weakSelf;
        if (!picker) return event;
        if ([event.window.identifier isEqualToString:OCSettingsWindowIdentifier] && event.type != NSEventTypeLeftMouseUp) {
            [picker dismissRestoringFocus:NO];
            return event;
        }
        BOOL press = event.type != NSEventTypeLeftMouseDragged && event.type != NSEventTypeLeftMouseUp;
        if (press && event.window == picker.panel &&
            !NSPointInRect(event.locationInWindow,NSInsetRect(event.window.contentView.bounds,ShadowMargin,ShadowMargin))) {
            // The clear space around the panel is outside it.
            [picker dismissRestoringFocus:NO];
            return nil;
        }
        if (event.type == NSEventTypeLeftMouseDragged || event.type == NSEventTypeLeftMouseUp) {
            OCResults *results = picker.results;
            if (![results hasPointerGesture]) return event;
            if (event.type == NSEventTypeLeftMouseDragged) {
                if (event.window == picker.panel) [results mouseDragged:event];
            } else {
                [picker clearPendingDrag];
                [results mouseUp:event.window == picker.panel ? event : nil];
            }
            return nil;
        }
        if (event.type != NSEventTypeLeftMouseDown) return event;
        OCResults *results = event.window == picker.panel ? picker.results : nil;
        if (![results containsPickerClick:event]) return event;
        [picker clearPendingDrag];
        [results mouseDown:event];
        return nil;
    }];
    self.resignObserver = [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidResignActiveNotification
        object:NSApp queue:nil usingBlock:^(__unused NSNotification *note) { [weakSelf dismissRestoringFocus:NO]; }];
    self.workspaceObserver = [NSWorkspace.sharedWorkspace.notificationCenter
        addObserverForName:NSWorkspaceDidActivateApplicationNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) {
            OCPicker *picker = weakSelf;
            NSRunningApplication *active = note.userInfo[NSWorkspaceApplicationKey];
            if (picker && active.processIdentifier != picker.origin.processIdentifier &&
                active.processIdentifier != NSProcessInfo.processInfo.processIdentifier) {
                [picker dismissRestoringFocus:NO];
            }
        }];
}

- (void)dismissRestoringFocus:(BOOL)restore {
    [self dismissRestoringFocus:restore animate:YES];
}

- (void)dismissRestoringFocus:(BOOL)restore animate:(BOOL)animate {
    NSPanel *panel = self.panel;
    if (!panel) return;
    [self clearPendingDrag];
    if (self.keyMonitor) [NSEvent removeMonitor:self.keyMonitor];
    if (self.mouseMonitor) [NSEvent removeMonitor:self.mouseMonitor];
    if (self.appMouseMonitor) [NSEvent removeMonitor:self.appMouseMonitor];
    if (self.resignObserver) [NSNotificationCenter.defaultCenter removeObserver:self.resignObserver];
    if (self.workspaceObserver) [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self.workspaceObserver];
    if (self.scrollObserver) [NSNotificationCenter.defaultCenter removeObserver:self.scrollObserver];
    self.keyMonitor = nil;
    self.mouseMonitor = nil;
    self.appMouseMonitor = nil;
    self.resignObserver = nil;
    self.workspaceObserver = nil;
    self.scrollObserver = nil;
    self.preview.animates = NO;
    [self clearPreview];
    NSRunningApplication *origin = self.origin;
    self.tabs = nil;
    self.panel = nil;
    self.origin = nil;
    self.panelToken++;
    self.catalogTicket++;
    self.results = nil;
    self.scroll = nil;
    self.status = nil;
    self.filter = nil;
    self.undoButton = nil;
    [self.undoCountdown stop];
    self.undoCountdown = nil;
    self.undoPill = nil;
    [self.images removeAllObjects];
    [self.requested removeAllObjects];
    [self.footer stop];
    self.footer = nil;
    self.tabsSurface = nil;
    OCPanelMotion *motion = self.motion;
    self.motion = nil;
    if (animate) {
        // The closing window is visual only. A subsequent shortcut can open a new picker immediately.
        panel.ignoresMouseEvents = YES;
        self.closing = motion;
        __weak OCPicker *weakSelf = self;
        [motion dismiss:^{
            OCPicker *picker = weakSelf;
            if (picker.closing.panel == panel) picker.closing = nil;
        }];
    } else {
        [panel orderOut:nil];
    }
    if (restore && NSApp.isActive && origin && !origin.terminated &&
        origin.processIdentifier != NSProcessInfo.processInfo.processIdentifier &&
        NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier != origin.processIdentifier) {
        if (@available(macOS 14.0, *)) {
            [NSApp yieldActivationToApplication:origin];
            [origin activateWithOptions:0];
        } else {
            [origin activateWithOptions:NSApplicationActivateIgnoringOtherApps];
        }
    }
}

- (void)fetchCatalog {
    [self requestCatalogAppending:NO limit:CatalogPageSize];
}

- (void)requestCatalogAppending:(BOOL)append limit:(NSUInteger)limit {
    if (!self.panel) return;
    NSDictionary *last = append ? self.clips.lastObject : nil;
    NSArray *cursor = last ? @[last[@"last_used"], last[@"id"]] : nil;
    self.catalogAppending = append;
    if (!append) self.catalogHasMore = NO;
    uint64_t ticket = ++self.catalogTicket;
    if (self.catalogFailed && !self.results.rows.count) {
        [self.results showEmptyTitle:nil detail:nil symbol:nil announce:NO];
        [self.results layoutRows];
    }
    self.catalogPending = YES;
    self.catalogFailed = NO;
    if (!OCSend(@{@"action":@"catalog", @"ticket":@(ticket),
        @"query":self.search.stringValue ?: @"", @"kind":self.kindFilter, @"collection":@(self.activeTab),
        @"after":cursor ?: NSNull.null, @"limit":@(limit)})) {
        [self catalogDidFail];
        return;
    }
    if (!self.results.rows.count) {
        __weak OCPicker *weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            OCPicker *picker = weakSelf;
            if (picker.catalogTicket != ticket || !picker.catalogPending || picker.results.rows.count) return;
            [picker.results showEmptyTitle:OCText(@"Memuat klip…", @"Loading clips…") detail:nil symbol:nil announce:NO];
            [picker.results layoutRows];
        });
    }
}

- (void)catalogDidFail {
    self.catalogPending = NO;
    if (self.catalogAppending) {
        [self setWarning:OCText(@"Klip berikutnya gagal dimuat.", @"Could not load more clips.")];
        return;
    }
    self.catalogFailed = YES;
    if (self.results.actionsSuspended) self.results.rows = @[];
    if (!self.results.rows.count) {
        [self.results showEmptyTitle:OCText(@"Riwayat gagal dimuat", @"Could not load history") detail:OCText(@"Tekan Enter untuk mencoba lagi.", @"Press Enter to retry.") symbol:@"exclamationmark.triangle" announce:YES];
        [self.results layoutRows];
    } else {
        [self setWarning:OCText(@"Riwayat gagal diperbarui.", @"Could not refresh history.")];
    }
}

- (void)suspendResultActions {
    [self clearPendingDrag];
    self.results.actionsSuspended = YES;
    self.results.selected = -1;
    [self.results showEmptyTitle:nil detail:nil symbol:nil announce:NO];
    [self.results layoutRows];
}

- (void)controlTextDidChange:(NSNotification *)notification {
    if (notification.object != self.activeSearch) return;
    [(OCToolbarSearchField *)notification.object refreshClearButton];
    [self clearPreview];
    [self suspendResultActions];
    self.searchStarted = NSProcessInfo.processInfo.systemUptime;
    [self fetchCatalog];
}

- (void)receiveEvent:(NSDictionary *)event {
    NSString *kind = event[@"kind"];
    if ([kind isEqualToString:@"deleted"]) {
        self.undoTicket = [event[@"ticket"] unsignedLongLongValue];
        self.undoPending = NO;
        self.undoCount = [event[@"count"] unsignedIntegerValue];
        // Every delete in the window restarts it, so the countdown restarts too.
        NSNumber *window = event[@"window_ms"];
        self.undoWindow = window ? window.doubleValue / 1000.0 : 10;
        self.undoDeadline = NSProcessInfo.processInfo.systemUptime + self.undoWindow;
        [self refreshUndoControls];
        [self setMessage:self.recordingStatus];
        return;
    }
    if ([kind isEqualToString:@"undo_expired"] || [kind isEqualToString:@"delete_undone"]) {
        if ([event[@"ticket"] unsignedLongLongValue] != self.undoTicket) return;
        self.undoTicket = 0;
        self.undoPending = NO;
        self.undoCount = 0;
        self.undoDeadline = 0;
        [self refreshUndoControls];
        [self setMessage:[kind isEqualToString:@"delete_undone"] ? OCText(@"Klip dipulihkan.", @"Clips restored.") : self.recordingStatus];
        return;
    }
    if ([kind isEqualToString:@"undo_failed"]) {
        if ([event[@"ticket"] unsignedLongLongValue] != self.undoTicket) return;
        self.undoPending = NO;
        [self refreshUndoControls];
        [self setWarning:[event[@"reason"] isEqualToString:@"undo_full"]
            ? OCText(@"Batas riwayat tercapai.", @"History limit reached.") : OCText(@"Klip belum dipulihkan.", @"Could not restore the clips.")];
        return;
    }
    if (!self.panel) return;
    if ([kind isEqualToString:@"changed"]) {
        NSUInteger limit = self.results.actionsSuspended ? CatalogPageSize : MAX(CatalogPageSize, self.clips.count);
        [self requestCatalogAppending:NO limit:limit];
    } else if ([kind isEqualToString:@"created"]) {
        [self setMessage:OCText(@"Koleksi dibuat.", @"Collection created.")];
        if (event[@"id"]) [self selectTab:[event[@"id"] longLongValue]];
        else [self fetchCatalog];
    } else if ([kind isEqualToString:@"error"]) {
        NSString *reason = event[@"reason"];
        [self clearPendingDrag];
        if (self.payloadMode == OCPreview) [self clearPreview];
        self.payloadMode = OCIdle;
        NSString *description = @{@"full":OCText(@"Ruang penyimpanan tidak cukup.", @"There is not enough storage."),
            @"missing":OCText(@"Klip ini sudah tidak tersedia.", @"This clip is no longer available."), @"collection_name":OCText(@"Nama koleksi kosong, terlalu panjang, atau sudah dipakai.", @"The collection name is empty, too long, or already in use."),
            @"collection_missing":OCText(@"Koleksi sudah tidak tersedia.", @"This collection is no longer available.")}[reason];
        [self setWarning:description ?: OCText(@"Tindakan gagal. Coba lagi.", @"The action failed. Try again.")];
    } else if ([kind isEqualToString:@"catalog_failed"]) {
        if ([event[@"ticket"] unsignedLongLongValue] == self.catalogTicket) [self catalogDidFail];
    } else if ([kind isEqualToString:@"catalog"] && [event[@"ticket"] unsignedLongLongValue] == self.catalogTicket) {
        self.catalogPending = NO;
        self.catalogFailed = NO;
        self.results.actionsSuspended = NO;
        NSDictionary *catalog = event[@"catalog"];
        NSArray *nextCollections = catalog[@"collections"] ?: @[];
        self.collections = nextCollections;
        self.tabs.collections = nextCollections;
        NSMutableDictionary<NSNumber *, NSDictionary *> *info = [NSMutableDictionary dictionaryWithCapacity:nextCollections.count];
        for (NSDictionary *collection in nextCollections) {
            NSNumber *identifier = collection[@"id"];
            info[identifier] = @{@"color":OCTabColor(collection[@"color"],identifier.longLongValue),
                                 @"name":collection[@"name"] ?: @""};
        }
        self.results.collectionInfo = info;
        if (self.activeTab && ![self collectionRowForID:self.activeTab]) {
            [self selectTab:0];
            return;
        }
        [self refreshTabState];
        if (self.revealTab) {
            self.revealTab = NO;
            [self.tabs scrollSelectedToVisible];
        }
        NSArray *page = catalog[@"clips"] ?: @[];
        self.catalogHasMore = [catalog[@"has_more"] boolValue];
        self.clips = self.catalogAppending ? [self.clips arrayByAddingObjectsFromArray:page] : page;
        OCResults *result = self.activeResults;
        BOOL query = self.activeSearch.stringValue.length || self.kindFilter.length;
        NSString *title = query ? OCText(@"Tidak ada hasil", @"No results") : self.activeTab ? OCText(@"Koleksi masih kosong", @"This collection is empty") : OCText(@"Belum ada klip", @"No clips yet");
        NSString *detail = nil;
        NSString *symbol = query ? @"magnifyingglass" : self.activeTab ? @"folder" : @"doc.on.clipboard";
        if (query) {
            detail = self.kindFilter.length ? OCText(@"Coba kata kunci lain atau ubah filter jenis.", @"Try a different search term or change the type filter.")
                : OCText(@"Coba kata kunci lain.", @"Try a different search term.");
        } else if (self.activeTab) {
            detail = OCText(@"Seret klip dari Riwayat ke tab ini, atau klik kanan klip lalu pilih Tambahkan ke koleksi.",
                            @"Drag a clip from History to this tab, or right-click it and choose Add to Collection.");
        } else {
            detail = self.shortcutLabel.length
                ? [NSString stringWithFormat:OCText(@"Salin teks atau gambar, lalu tekan %@.", @"Copy text or an image, then press %@."),self.shortcutLabel]
                : OCText(@"Salin teks atau gambar untuk mulai mengisi riwayat.", @"Copy text or an image to start building your history.");
        }
        [self renderRows:self.clips in:result emptyTitle:title detail:detail symbol:symbol announce:query];
        [self loadVisibleImages];
        ReportMetric("search", self.bottom, self.searchStarted);
        self.searchStarted = 0;
    }
}

- (void)renderRows:(NSArray<NSDictionary *> *)rows in:(OCResults *)result
        emptyTitle:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol announce:(BOOL)announce {
    NSNumber *previous = [self selectedIn:result][@"id"];
    BOOL selectedWasVisible = previous && NSIntersectsRect([result rowFrame:result.selected],result.visibleRect);
    // Where the previewed row sits on screen, so that it can stay there.
    NSPoint held = NSZeroPoint;
    if (self.preview.shown) {
        [result finishScrolling];
        NSRect row = [result rowFrame:result.selected];
        held = NSMakePoint(NSMinX(row) - NSMinX(result.visibleRect), NSMinY(row) - NSMinY(result.visibleRect));
    }
    [result replaceRowsPreservingSelection:rows];
    NSInteger index = result.selected;
    [result showEmptyTitle:title detail:detail symbol:symbol announce:announce];
    [result layoutRows];
    if (index >= 0 && (selectedWasVisible || ![previous isEqual:rows[(NSUInteger)index][@"id"]]))
        [result scrollRowToVisible:index];
    // New or removed clips move the rows under an open preview.
    if (self.preview.shown) {
        if (index >= 0 && [previous isEqual:rows[(NSUInteger)index][@"id"]]) {
            [result holdRow:index at:held];
            self.preview.positioningRect = [self previewAnchorIn:result];
        } else [self clearPreview];
    }
    NSAccessibilityPostNotification(result, NSAccessibilityLayoutChangedNotification);
}

- (NSDictionary *)collectionRowForID:(int64_t)identifier {
    for (NSDictionary *collection in self.collections) {
        if ([collection[@"id"] longLongValue] == identifier)
            return @{@"id":collection[@"id"],@"title":collection[@"name"] ?: @"",@"kind":@"koleksi",
                     @"color":collection[@"color"] ?: @""};
    }
    return nil;
}

- (void)refreshTabState {
    self.tabs.selectedID = self.activeTab;
    NSString *name = [self collectionRowForID:self.activeTab][@"title"];
    self.search.placeholderString = self.activeTab && name
        ? [NSString stringWithFormat:OCText(@"Cari di %@", @"Search in %@"),name] : OCText(@"Cari klip", @"Search clips");
}

- (void)selectTab:(int64_t)collectionID {
    if (!self.panel) return;
    if (collectionID == self.activeTab) {
        if (self.catalogFailed) [self fetchCatalog];
        return;
    }
    [self clearPreview];
    self.activeTab = collectionID;
    self.revealTab = YES;
    self.search.stringValue = @"";
    self.kindFilter = @"";
    [self refreshFilter];
    [self refreshTabState];
    [self.tabs scrollSelectedToVisible];
    self.results.rows = @[];
    [self suspendResultActions];
    [self.panel makeFirstResponder:self.results];
    [self fetchCatalog];
}

- (void)selectTabAtIndex:(NSInteger)index {
    if (self.tabs) [self selectTab:[self.tabs collectionIDAtIndex:index]];
}

- (void)stepTab:(NSInteger)delta {
    if (!self.tabs) return;
    [self selectTabAtIndex:(NSInteger)oc_tab_step(self.tabs.selectedIndex,self.tabs.tabCount,delta)];
}

- (NSDictionary *)selectedIn:(OCResults *)results {
    return results.selected >= 0 && (NSUInteger)results.selected < results.rows.count
        ? results.rows[(NSUInteger)results.selected] : nil;
}

- (void)pick:(NSInteger)index in:(OCResults *)canvas confirm:(BOOL)confirm {
    [self pick:index in:canvas action:confirm ? OCResultConfirm : OCResultSelect];
}

- (void)pick:(NSInteger)index in:(OCResults *)canvas action:(OCResultAction)action {
    if (canvas.actionsSuspended || index < 0 || (NSUInteger)index >= canvas.rows.count) return;
    // An open preview follows a plain selection change.
    BOOL follow = self.preview.shown && action == OCResultSelect && index != canvas.selected;
    if (!follow && (index != canvas.selected || action == OCResultExtendSelection || action == OCResultToggleSelection))
        [self clearPreview];
    if (action == OCResultExtendSelection) [canvas extendSelectionTo:index];
    else if (action == OCResultToggleSelection) [canvas toggleSelectionAt:index];
    else canvas.selected = index;
    [canvas scrollRowToVisible:index];
    if (follow) [self useSelected:OCPreview];
    if (action == OCResultConfirm) [self useSelected:OCPaste];
}

// One capsule: countdown ring on the leading edge, "Undo" after it. The whole capsule is the
// button; a blank leading image reserves the ring's room inside the button's own layout.
- (void)makeUndoPillIn:(NSView *)view right:(CGFloat)right y:(CGFloat)y {
    NSButton *button = [NSButton buttonWithTitle:OCText(@"Urungkan", @"Undo") target:self action:@selector(undoDelete:)];
    button.bordered = NO;
    button.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    button.contentTintColor = NSColor.labelColor;
    button.image = [[NSImage alloc] initWithSize:NSMakeSize(UndoCountdownSize, 1)];
    button.imagePosition = NSImageLeading;
    button.imageHugsTitle = YES;
    button.toolTip = OCText(@"Pulihkan klip yang baru dihapus (⌘Z saat fokus di hasil)", @"Restore deleted clips (⌘Z when results are focused)");
    [button setAccessibilityLabel:OCText(@"Urungkan hapus", @"Undo delete")];
    [button sizeToFit];
    // The ring hugs the capsule's round end (concentric); the label gets a wider trailing margin.
    CGFloat leading = 3, trailing = 10;
    CGFloat width = ceil(NSWidth(button.frame)) + leading + trailing;

    NSView *pill = OCFillSurface(NSMakeRect(right-width,y,width,UndoPillHeight), view, UndoPillHeight/2);
    pill.hidden = YES;
    // The button centres its contents, so shift its frame left to make the margins uneven.
    button.frame = NSMakeRect(0,0,width-(trailing-leading),UndoPillHeight);
    [pill addSubview:button];

    // Centre the ring in the blank image's slot.
    NSRect slot = [button.cell imageRectForBounds:button.bounds];
    CGFloat inset = (UndoPillHeight - UndoCountdownSize) / 2;
    OCUndoCountdown *countdown = [[OCUndoCountdown alloc] initWithFrame:NSMakeRect(
        round(NSMidX(slot) - UndoCountdownSize/2), inset, UndoCountdownSize, UndoCountdownSize)];
    [pill addSubview:countdown];

    self.undoPill = pill;
    self.undoButton = button;
    self.undoCountdown = countdown;
}

- (void)refreshUndoControls {
    BOOL available = self.undoTicket != 0;
    NSButton *button = self.undoButton;
    if (!available && button.window.firstResponder == button)
        [button.window makeFirstResponder:self.results.rows.count ? self.results : self.search];
    NSView *pill = self.undoPill;
    BOOL appeared = available && pill.hidden;
    pill.hidden = !available;
    button.hidden = !available;
    button.enabled = !self.undoPending;
    OCUndoCountdown *countdown = self.undoCountdown;
    countdown.alphaValue = self.undoPending ? 0.4 : 1;
    if (available) [countdown runUntil:self.undoDeadline window:self.undoWindow];
    else [countdown stop];
    if (appeared && self.panel.visible) FadeInFeedback(pill);
    [self updateStatusLayout];
}

- (void)updateStatusLayout {
    NSTextField *label = self.status;
    if (!label) return;
    BOOL hasText = label.stringValue.length > 0;
    BOOL appeared = hasText && label.hidden;
    label.hidden = !hasText;
    NSRect frame = label.frame;
    CGFloat edge = NSMinX(frame)-2;
    frame.size.width = MAX(0,NSWidth(label.superview.bounds)-2*edge-2-(self.undoPill.hidden ? 0 : NSWidth(self.undoPill.frame)+8));
    label.frame = frame;
    if (appeared && self.panel.visible) FadeInFeedback(label);
    [self updateFooterSpace:hasText || !self.undoPill.hidden];
}

- (void)updateFooterSpace:(BOOL)visible {
    CGFloat footer = visible ? FooterHeight : 0;
    if (!self.footer) {
        __weak OCPicker *weakSelf = self;
        self.footer = [[OCSpring alloc] initWithResponse:0.3 precision:0.3 update:^(NSRect value) {
            [weakSelf applyFooter:value.origin.x];
        }];
        self.footer.value = OCScalar(self.reservedFooterHeight);
    }
    if (footer == self.footer.target.origin.x) return;
    if (self.panel.visible) {
        [self.footer animateTo:OCScalar(footer) completion:nil];
    } else {
        self.footer.value = OCScalar(footer);
        [self applyFooter:footer];
    }
}

- (void)applyFooter:(CGFloat)footer {
    if (!self.panel) return;
    self.reservedFooterHeight = footer;
    NSRect frame = NSInsetRect(self.panel.frame,ShadowMargin,ShadowMargin);
    NSScreen *screen = self.panel.screen ?: ScreenAt(frame.origin);
    NSRect room = NSInsetRect(screen.visibleFrame,0,self.bottom ? BottomScreenInset : 12);
    BOOL keepBottom = self.bottom || self.compactAboveAnchor;
    CGFloat available = keepBottom ? NSMaxY(room)-NSMinY(frame) : NSMaxY(frame)-NSMinY(room);
    CGFloat height = round(MIN(self.basePanelHeight+footer,MAX(self.basePanelHeight,available)));
    if (!keepBottom) frame.origin.y = NSMaxY(frame)-height;
    frame.size.height = height;
    [self.panel setFrame:NSInsetRect(frame,-ShadowMargin,-ShadowMargin) display:NO];

    NSRect viewport = self.scroll.frame;
    CGFloat bottom = NSMinY(self.status.frame)+round(footer);
    viewport.size.height = MAX(0,NSMaxY(viewport)-bottom);
    viewport.origin.y = bottom;
    self.scroll.frame = viewport;
    if (!self.bottom) {
        NSRect rail = self.tabs.frame;
        rail.origin.y = bottom;
        rail.size.height = viewport.size.height;
        self.tabs.frame = rail;
    }
    [self.results layoutRows];
}

- (void)undoDelete:(id)sender {
    if (!self.undoTicket || self.undoPending) return;
    self.undoPending = OCSend(@{@"action":@"undo_delete",@"ticket":@(self.undoTicket)});
    if (!self.undoPending) [self setWarning:OCText(@"Riwayat sedang sibuk. Coba lagi.", @"History is busy. Try again.")];
    [self refreshUndoControls];
}

// Neutral status. A non-empty recording status (blocked clipboard, full storage) is a
// standing problem, so it keeps the warning style until it clears.
- (void)setMessage:(NSString *)message {
    BOOL standing = message.length && [message isEqualToString:self.recordingStatus];
    if (!standing) self.messageTicket++;
    [self presentStatus:message warning:standing announce:NO];
}

- (BOOL)addDraggedClipsTo:(int64_t)collection {
    NSArray<NSNumber *> *identifiers = self.results.draggedIDs;
    if (!identifiers.count) return NO;
    if (!OCSend(@{@"action":@"membership",@"ids":identifiers,@"collection":@(collection),@"add":@YES})) {
        [self setWarning:OCText(@"Riwayat sedang sibuk. Coba lagi.", @"History is busy. Try again.")];
        return NO;
    }
    [self setMessage:[NSString stringWithFormat:OCText(@"Ditambahkan ke %@.", @"Added to %@."),
        [self collectionRowForID:collection][@"title"]]];
    [self clearMessageAfter:3];
    return YES;
}

- (void)clearMessageAfter:(int64_t)seconds {
    uint64_t ticket = self.messageTicket;
    __weak OCPicker *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, seconds * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        OCPicker *picker = weakSelf;
        if (picker && picker.panel && picker.messageTicket == ticket) [picker setMessage:picker.recordingStatus];
    });
}

// Failed action. Shown with a warning icon, announced to VoiceOver, and cleared after a while.
- (void)setWarning:(NSString *)message {
    self.messageTicket++;
    [self presentStatus:message warning:YES announce:YES];
    [self clearMessageAfter:6];
}

- (void)presentStatus:(NSString *)message warning:(BOOL)warning announce:(BOOL)announce {
    NSTextField *label = self.status;
    if (!label) return;
    NSString *undoMessage = self.undoTicket
        ? [NSString stringWithFormat:OCText(@"%lu klip dihapus.", @"Deleted %lu."), (unsigned long)self.undoCount]
        : @"";
    NSString *text = message.length ? message : undoMessage;
    warning = warning && text.length;
    if (warning) {
        NSTextAttachment *attachment = [NSTextAttachment new];
        NSImage *symbol = [NSImage imageWithSystemSymbolName:@"exclamationmark.triangle.fill" accessibilityDescription:nil];
        attachment.image = [symbol imageWithSymbolConfiguration:
            [NSImageSymbolConfiguration configurationWithPaletteColors:@[NSColor.systemOrangeColor]]];
        attachment.bounds = NSMakeRect(0,-2,13,12);
        NSMutableAttributedString *content = [[NSMutableAttributedString alloc]
            initWithAttributedString:[NSAttributedString attributedStringWithAttachment:attachment]];
        NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
        style.lineBreakMode = NSLineBreakByTruncatingTail;
        [content appendAttributedString:[[NSAttributedString alloc] initWithString:[@"  " stringByAppendingString:text]
            attributes:@{NSFontAttributeName:[NSFont systemFontOfSize:12 weight:NSFontWeightMedium],
                NSForegroundColorAttributeName:NSColor.labelColor, NSParagraphStyleAttributeName:style}]];
        label.attributedStringValue = content;
    } else {
        label.font = [NSFont systemFontOfSize:11 weight:NSFontWeightMedium];
        label.textColor = OCPanelSecondaryColor();
        label.stringValue = text;
    }
    label.accessibilityLabel = warning ? [OCText(@"Peringatan: ", @"Warning: ") stringByAppendingString:text] : nil;
    if (announce && warning) {
        NSAccessibilityPostNotificationWithUserInfo(label,NSAccessibilityAnnouncementRequestedNotification,
            @{NSAccessibilityAnnouncementKey:text,NSAccessibilityPriorityKey:@(NSAccessibilityPriorityHigh)});
    }
    [self updateStatusLayout];
}

- (void)sendAction:(NSDictionary *)request {
    if (!OCSend(request)) [self setWarning:OCText(@"Riwayat sedang sibuk. Coba lagi.", @"History is busy. Try again.")];
}

- (void)loadNextCatalogPageIfNeeded {
    OCResults *result = self.activeResults;
    NSUInteger count = result.rows.count;
    if (!self.catalogHasMore || self.catalogPending || result.actionsSuspended ||
        !count || count != self.clips.count) return;
    NSInteger threshold = (NSInteger)(count - MIN(count, CatalogPrefetchRows));
    NSRect row = [result rowFrame:threshold];
    NSRect visible = result.visibleRect;
    BOOL nearEnd = self.bottom ? NSMaxX(visible) >= NSMinX(row) : NSMaxY(visible) >= NSMinY(row);
    if (nearEnd) [self requestCatalogAppending:YES limit:CatalogPageSize];
}

- (void)loadVisibleImages {
    if (!self.panel) return;
    [self loadNextCatalogPageIfNeeded];
    NSArray *visible = self.activeResults.visibleRows;
    if (self.images.count > 36) {
        NSMutableSet *keep = [NSMutableSet set];
        for (NSDictionary *row in visible) [keep addObject:row[@"id"]];
        for (NSNumber *key in self.images.allKeys)
            if (![keep containsObject:key]) [self.images removeObjectForKey:key];
    }
    for (NSDictionary *row in visible) {
        NSNumber *identifier = row[@"id"];
        if ([row[@"kind"] isEqualToString:@"gambar"] && !self.images[identifier] && ![self.requested containsObject:identifier]) {
            if (OCSend(@{@"action":@"thumbnail",@"ticket":@(self.panelToken),@"id":identifier}))
                [self.requested addObject:identifier];
        }
    }
}

- (void)receiveThumbnail:(NSData *)data ticket:(uint64_t)ticket id:(int64_t)clip {
    if (!self.panel || ticket != self.panelToken) return;
    NSNumber *identifier = @(clip);
    [self.requested removeObject:identifier];
    for (NSDictionary *entry in self.activeResults.visibleRows) {
        if ([entry[@"id"] isEqual:identifier] && [entry[@"kind"] isEqualToString:@"gambar"]) {
            NSImage *image = [[NSImage alloc] initWithData:data];
            if (image) {
                self.images[identifier] = image;
                [self.activeResults invalidateClip:identifier];
            }
            break;
        }
    }
}

- (void)clearPendingDrag {
    self.dragClips = nil;
    self.dragItems = nil;
    self.results.preparingDrag = NO;
}

- (void)prepareDragForRows:(NSArray<NSDictionary *> *)rows {
    NSMutableDictionary<NSNumber *, NSNumber *> *clips = [NSMutableDictionary dictionary];
    for (NSDictionary *row in rows) {
        NSNumber *ticket = @(++self.nextPayloadTicket);
        NSNumber *identifier = row[@"id"];
        if (!OCSend(@{@"action":@"payload",@"id":identifier,@"ticket":ticket})) {
            [self setWarning:OCText(@"Riwayat sedang sibuk. Coba lagi.", @"History is busy. Try again.")];
            return;
        }
        clips[ticket] = identifier;
    }
    self.dragClips = clips;
    self.dragItems = [NSMutableDictionary dictionary];
    __weak OCPicker *weakSelf = self;
    NSDictionary *request = self.dragClips;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        OCPicker *picker = weakSelf;
        if (picker.dragClips == request) picker.results.preparingDrag = YES;
    });
}

- (void)useSelected:(OCPayloadMode)mode {
    OCResults *canvas = self.activeResults;
    NSDictionary *row = [self selectedIn:canvas];
    if (!row || canvas.actionsSuspended) return;
    int64_t identifier = [row[@"id"] longLongValue];
    if (mode == OCPaste) {
        // Without permission to post key events the clip is only copied, so any origin works.
        if (CGPreflightPostEventAccess() && ![self canPasteToOrigin]) return;
    }
    self.payloadMode = mode;
    uint64_t ticket = self.payloadTicket = ++self.nextPayloadTicket;
    if (!OCSend(@{@"action":@"payload",@"id":@(identifier),@"ticket":@(ticket)})) {
        [self clearPreview];
        [self setWarning:OCText(@"Riwayat sedang sibuk. Coba lagi.", @"History is busy. Try again.")];
    }
}

- (void)receivePayload:(NSArray<NSDictionary *> *)parts ticket:(uint64_t)ticket
                    id:(int64_t)clip {
    NSNumber *dragTicket = @(ticket);
    if ([self.dragClips[dragTicket] isEqual:@(clip)]) {
        NSArray<NSPasteboardItem *> *items = OCPasteboardItems(parts);
        if (!items.count) {
            [self clearPendingDrag];
            [self setWarning:OCText(@"Klip gagal disiapkan untuk diseret.", @"Could not prepare the clip for dragging.")];
            return;
        }
        self.dragItems[dragTicket] = items;
        if (self.dragItems.count == self.dragClips.count) {
            NSMutableArray<NSPasteboardItem *> *selection = [NSMutableArray array];
            for (NSNumber *key in [self.dragClips.allKeys sortedArrayUsingSelector:@selector(compare:)])
                [selection addObjectsFromArray:self.dragItems[key]];
            [self clearPendingDrag];
            [self.results beginPreparedDrag:selection];
        }
        return;
    }
    if (!self.panel || self.payloadMode == OCIdle || ticket != self.payloadTicket ||
        [[self selectedIn:self.activeResults][@"id"] longLongValue] != clip) return;
    OCPayloadMode mode = self.payloadMode;
    self.payloadMode = OCIdle;
    if (mode == OCPaste || mode == OCCopy) {
        BOOL direct = mode == OCPaste && CGPreflightPostEventAccess();
        if (direct && ![self canPasteToOrigin]) return;
        NSInteger version;
        if (self.prepareClipboardWrite && !self.prepareClipboardWrite()) {
            [self setWarning:OCText(@"Clipboard sedang direkam. Coba lagi sebentar.", @"The clipboard is being captured. Try again in a moment.")];
            return;
        }
        if (!OCWriteClipboard(parts,&version)) {
            [self setWarning:OCText(@"Klip gagal disalin ke clipboard.", @"Could not copy the clip to the clipboard.")];
            return;
        }
        NSRunningApplication *destination = self.origin;
        NSScreen *screen = self.activePanel.screen;
        [self dismissRestoringFocus:YES animate:!direct];
        if (mode == OCCopy) {
            [self showToast:OCText(@"Disalin ke clipboard.", @"Copied to the clipboard.") onScreen:screen];
            if (!OCSend(@{@"action":@"pasted",@"id":@(clip)}))
                NSLog(@"OpenClipboard could not update the copied clip's position in history.");
            return;
        }
        if (!direct) {
            // No permission to send ⌘V: the clip is on the clipboard, so tell the user to paste it.
            [self showToast:OCAccessibilityReady() ? OCText(@"Disalin. Tekan ⌘V untuk menempel.", @"Copied. Press ⌘V to paste.")
                : OCText(@"Disalin. Tekan ⌘V. Aktifkan Aksesibilitas untuk tempel otomatis.", @"Copied. Press ⌘V. Enable Accessibility to paste automatically.") onScreen:screen];
            return;
        }
        uint64_t token = self.panelToken;
        // Let the original window regain the key focus before dispatching the paste.
        dispatch_async(dispatch_get_main_queue(), ^{
            [self pasteTo:destination clip:clip version:version token:token retries:4];
        });
        return;
    }
    [self showPreview:parts];
}

- (void)showToast:(NSString *)text onScreen:(NSScreen *)preferred {
    [self.toast orderOut:nil];
    NSScreen *screen = preferred ?: NSScreen.mainScreen ?: NSScreen.screens.firstObject;
    NSRect room = NSInsetRect(screen.visibleFrame,20,20);
    NSTextField *label = OCLabel(text,13,NSFontWeightMedium);
    label.textColor = NSColor.labelColor;
    CGFloat width = MIN(NSWidth(room),ceil([label.attributedStringValue size].width)+48), height = 38;
    NSRect frame = NSMakeRect(NSMidX(room)-width/2,NSMinY(room)+24,width,height);
    NSPanel *toast = [[NSPanel alloc] initWithContentRect:frame
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    toast.title = OCText(@"Pemberitahuan OpenClipboard", @"OpenClipboard Notification");
    toast.releasedWhenClosed = NO;
    toast.hidesOnDeactivate = NO;
    toast.floatingPanel = YES;
    toast.level = NSFloatingWindowLevel;
    toast.opaque = NO;
    toast.backgroundColor = NSColor.clearColor;
    toast.ignoresMouseEvents = YES;
    toast.collectionBehavior = NSWindowCollectionBehaviorMoveToActiveSpace |
        NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorTransient;
    NSView *stage = PrepareSurfaceWindow(toast,frame);
    NSView *background = nil;
    OCGlassSurface(stage.bounds,stage,height/2,NO,&background);
    label.alignment = NSTextAlignmentCenter;
    label.frame = NSMakeRect(18,(height-18)/2,width-36,18);
    [background addSubview:label];
    OCPanelMotion *motion = [[OCPanelMotion alloc] initWithPanel:toast slide:16 scale:0.94
        pivot:NSMakePoint(ShadowMargin+width/2,ShadowMargin+height)];
    self.toastMotion = motion;
    [motion presentFrom:0];
    self.toast = toast;
    [toast orderFrontRegardless];
    NSAccessibilityPostNotificationWithUserInfo(NSApp,NSAccessibilityAnnouncementRequestedNotification,
        @{NSAccessibilityAnnouncementKey:text,NSAccessibilityPriorityKey:@(NSAccessibilityPriorityHigh)});

    uint64_t ticket = ++self.toastTicket;
    __weak OCPicker *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2800 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        OCPicker *picker = weakSelf;
        if (!picker || picker.toastTicket != ticket) return;
        [motion dismiss:^{
            OCPicker *currentPicker = weakSelf;
            if (currentPicker.toast != motion.panel) return;
            currentPicker.toast = nil;
            currentPicker.toastMotion = nil;
        }];
    });
}

- (BOOL)canPasteToOrigin {
    pid_t own = NSProcessInfo.processInfo.processIdentifier;
    NSRunningApplication *origin = self.origin;
    if (!origin || origin.terminated || origin.processIdentifier == own) {
        [self setWarning:OCText(@"Buka panel dari aplikasi tujuan tempel.", @"Open the panel from the app you want to paste into.")];
        return NO;
    }
    pid_t front = NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
    if (front == origin.processIdentifier || front == own) return YES;
    [self setWarning:OCText(@"Aplikasi tujuan sudah berganti.", @"The destination app has changed.")];
    return NO;
}

- (void)pasteTo:(NSRunningApplication *)destination clip:(int64_t)clip version:(NSInteger)version
          token:(uint64_t)token retries:(NSUInteger)retries {
    if (token != self.panelToken) return;
    pid_t target = destination.processIdentifier;
    pid_t front = NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
    if (!destination.terminated && front == target && OCPostPaste(target,version)) {
        if (!OCSend(@{@"action":@"pasted",@"id":@(clip)}))
            NSLog(@"OpenClipboard could not update the pasted clip's position in history.");
    } else if (!destination.terminated && front == NSProcessInfo.processInfo.processIdentifier && retries) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            [self pasteTo:destination clip:clip version:version token:token retries:retries-1];
        });
    } else {
        [self showToast:OCText(@"Tempel otomatis gagal. Periksa clipboard sebelum menempel.", @"Auto-paste failed. Check the clipboard before pasting.") onScreen:nil];
    }
}

- (void)showPreview:(NSArray<NSDictionary *> *)parts {
    BOOL replacing = self.preview.shown;
    if (!replacing) [self clearPreview];
    NSRect available = (self.activePanel.screen ?: NSScreen.mainScreen).visibleFrame;
    NSSize size = NSMakeSize(floor(MIN(640, NSWidth(available) * 0.72)),
                             floor(MIN(460, NSHeight(available) * 0.55)));
    NSRect body = NSMakeRect(16,14,size.width-32,size.height-54);
    NSViewController *controller = [NSViewController new];
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0,0,size.width,size.height)];
    controller.view = view;
    NSTextField *title = OCLabel(OCText(@"Pratinjau", @"Preview"),13,NSFontWeightSemibold);
    title.frame = NSMakeRect(NSMinX(body),size.height-29,NSWidth(body),19);
    [view addSubview:title];

    NSString *kind = [self selectedIn:self.activeResults][@"kind"];
    NSString *text = nil;
    NSImage *image = nil;
    for (NSDictionary *part in parts) {
        NSString *type = part[@"type"];
        NSData *bytes = part[@"data"];
        if (!text && ([type isEqualToString:NSPasteboardTypeString] || [type isEqualToString:NSPasteboardTypeURL]))
            text = [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding];
        if (!text && [type hasPrefix:@"public.utf16"]) {
            // Without a byte order mark the data is little-endian, as in Part::text on the Rust side.
            const uint8_t *head = bytes.bytes;
            BOOL marked = bytes.length >= 2 &&
                ((head[0] == 0xff && head[1] == 0xfe) || (head[0] == 0xfe && head[1] == 0xff));
            text = [[NSString alloc] initWithData:bytes
                encoding:marked ? NSUTF16StringEncoding : NSUTF16LittleEndianStringEncoding];
        }
        if (!image && [OCImagePasteboardTypes() containsObject:type])
            image = [[NSImage alloc] initWithData:bytes];
    }
    if (image) {
        NSImageView *preview = [NSImageView imageViewWithImage:image];
        preview.frame = body;
        preview.imageScaling = NSImageScaleProportionallyUpOrDown;
        [view addSubview:preview];
    } else {
        if (text) {
            NSTextField *count = OCLabel(OCCharacterCountLabel(OCCharacterCount(text)),12,NSFontWeightRegular);
            count.textColor = NSColor.secondaryLabelColor;
            count.alignment = NSTextAlignmentRight;
            CGFloat halfWidth = floor(NSWidth(body)/2);
            title.frame = NSMakeRect(NSMinX(body),size.height-29,halfWidth,19);
            count.frame = NSMakeRect(NSMinX(body)+halfWidth,size.height-29,NSWidth(body)-halfWidth,19);
            [view addSubview:count];
        }
        NSScrollView *scroll = [NSTextView scrollableTextView];
        scroll.frame = body;
        scroll.autohidesScrollers = YES;
        NSTextView *preview = (NSTextView *)scroll.documentView;
        if ([kind isEqualToString:@"json"] && text.length) {
            id object = [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
            if (object) {
                NSData *formatted = [NSJSONSerialization dataWithJSONObject:object options:NSJSONWritingPrettyPrinted error:nil];
                if (formatted) text = [[NSString alloc] initWithData:formatted encoding:NSUTF8StringEncoding];
            }
        }
        preview.string = text ?: [self selectedIn:self.activeResults][@"title"] ?: @"";
        preview.editable = NO;
        preview.selectable = YES;
        preview.drawsBackground = NO;
        preview.font = ([kind isEqualToString:@"json"] || [kind isEqualToString:@"kode"])
            ? [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular] : [NSFont systemFontOfSize:13];
        scroll.drawsBackground = NO;
        [view addSubview:scroll];
    }
    OCResults *results = self.activeResults;
    NSRect visibleClip = [self previewAnchorIn:results];
    if (replacing) {
        self.preview.contentViewController = controller;
        self.preview.contentSize = size;
        self.preview.positioningRect = visibleClip;
        return;
    }
    self.preview = [NSPopover new];
    self.preview.animates = !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    self.preview.behavior = NSPopoverBehaviorTransient;
    self.preview.delegate = self;
    self.preview.contentViewController = controller;
    self.preview.contentSize = size;
    [self.preview showRelativeToRect:visibleClip ofView:results
                      preferredEdge:self.bottom ? NSRectEdgeMaxY : NSRectEdgeMaxX];
}

// The selected row in view, where the preview points.
- (NSRect)previewAnchorIn:(OCResults *)results {
    [results finishScrolling];
    NSRect row = [results rowFrame:results.selected];
    if (!NSIntersectsRect(row, results.visibleRect)) [results scrollRectToVisible:row];
    return NSIntersectionRect(row, results.visibleRect);
}

- (void)clearPreview {
    self.payloadTicket++;
    self.payloadMode = OCIdle;
    self.preview.delegate = nil;
    [self.preview close];
    self.preview = nil;
}

- (void)popoverDidClose:(NSNotification *)notification {
    if (notification.object != self.preview) return;
    [self clearPreview];
    [self setMessage:self.recordingStatus];
}

- (BOOL)focusSearchForTyping:(NSEvent *)event inWindow:(NSWindow *)window field:(NSSearchField *)search {
    NSString *characters = event.characters.length ? event.characters : event.charactersIgnoringModifiers;
    if (!characters.length || event.keyCode == kVK_Space) return NO;
    unichar first = [characters characterAtIndex:0];
    if ([NSCharacterSet.controlCharacterSet characterIsMember:first] ||
        (first >= NSUpArrowFunctionKey && first <= NSModeSwitchFunctionKey)) return NO;
    if (![window makeFirstResponder:search]) return NO;
    NSText *editor = search.currentEditor;
    editor.selectedRange = NSMakeRange(editor.string.length,0);
    return YES;
}

- (NSEvent *)handleKey:(NSEvent *)event {
    NSWindow *previewWindow = self.preview.contentViewController.view.window;
    if (!self.panel || (event.window != self.panel && event.window != previewWindow)) return event;
    NSEventModifierFlags flags = event.modifierFlags &
        (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagShift);
    uint16_t key = event.keyCode;
    NSWindow *window = self.activePanel;
    OCResults *results = self.activeResults;
    NSResponder *focused = window.firstResponder;
    NSSearchField *search = self.activeSearch;
    NSText *editor = search.currentEditor;
    BOOL searchFocused = focused == search || (editor && focused == editor);
    BOOL resultFocused = focused == results;
    BOOL composing = [editor isKindOfClass:NSTextView.class] && [(NSTextView *)editor hasMarkedText];
    BOOL emptySearch = searchFocused && !composing && !(editor ? editor.string.length : search.stringValue.length);
    BOOL preview = self.preview.shown;
    BOOL previewPending = self.payloadMode == OCPreview;
    BOOL horizontalArrow = results.horizontal && (key == kVK_LeftArrow || key == kVK_RightArrow);
    NSButton *undoButton = self.undoButton;

    // The popover hands focus to its text view; plain arrows still move through the clips.
    NSView *previewView = self.preview.contentViewController.view;
    if (preview && !flags && (key == kVK_UpArrow || key == kVK_DownArrow || horizontalArrow) &&
        [focused isKindOfClass:NSView.class] && [(NSView *)focused isDescendantOf:previewView] &&
        [window makeFirstResponder:results]) {
        focused = results;
        resultFocused = YES;
    }

    if (self.tabs.editing) {
        // The inline name field owns the keyboard; Return and editing keys reach it untouched.
        if (key == kVK_Escape) { [self.tabs cancelEditing]; return nil; }
        return event;
    }

    if (flags == NSEventModifierFlagCommand && key == kVK_ANSI_Z && resultFocused && self.undoTicket) {
        if (!event.isARepeat) [self undoDelete:nil];
        return nil;
    }
    if (flags == NSEventModifierFlagCommand && !composing && event.window == window) {
        // ⌘1…⌘9 jump to a tab; ⌘ with any arrow steps tabs, so both axes work in both layouts.
        static const uint16_t digitKeys[] = {kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                                             kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9};
        for (NSInteger digit = 1; digit <= 9; digit++) {
            if (key != digitKeys[digit-1]) continue;
            int64_t index = oc_tab_for_digit(digit,self.tabs.tabCount);
            if (!event.isARepeat && index >= 0) [self selectTabAtIndex:(NSInteger)index];
            return nil;
        }
        BOOL back = key == kVK_LeftArrow || key == kVK_UpArrow;
        BOOL forward = key == kVK_RightArrow || key == kVK_DownArrow;
        if (back || forward) {
            if (!event.isARepeat) [self stepTab:back ? -1 : 1];
            return nil;
        }
    }
    if (flags == NSEventModifierFlagCommand && event.window == window && results.selected >= 0 &&
        (resultFocused || emptySearch) && (key == kVK_ANSI_C || key == kVK_ANSI_P || key == kVK_ANSI_K)) {
        if (event.isARepeat) return nil;
        if (key == kVK_ANSI_C) [self copySelected:nil];
        else if (key == kVK_ANSI_P) [self togglePinned:nil];
        else [self showClipActions];
        return nil;
    }
    if (resultFocused && !preview && event.window == window &&
        !(flags & (NSEventModifierFlagCommand | NSEventModifierFlagControl)) &&
        [self focusSearchForTyping:event inWindow:window field:search]) {
        return event;
    }
    if (flags == NSEventModifierFlagOption && horizontalArrow && !composing && !preview &&
        results.rows.count && (resultFocused || emptySearch)) {
        // ⌥← / ⌥→ jump between days in the card row.
        if (searchFocused && ![window makeFirstResponder:results]) return event;
        [self pick:DayGroupIndex(results.rows,results.selected,key == kVK_RightArrow) in:results action:OCResultSelect];
        return nil;
    }
    if (flags & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption)) return event;

    if (!flags && (key == kVK_Delete || key == kVK_ForwardDelete) &&
        resultFocused && !preview) {
        if (!event.isARepeat) [self deleteSelected];
        return nil;
    }
    if (!flags && key == kVK_Space &&
        (preview || ((resultFocused || emptySearch) && (previewPending || results.selected >= 0)))) {
        if (!event.isARepeat) {
            if (preview || previewPending) [self clearPreview];
            else [self useSelected:OCPreview];
        }
        return nil;
    }
    if (key == kVK_Escape) {
        if (preview || previewPending) [self clearPreview];
        else [self dismissRestoringFocus:YES];
        return nil;
    }
    if (focused == self.tabs && !flags) {
        uint16_t previousKey = self.bottom ? kVK_LeftArrow : kVK_UpArrow;
        uint16_t nextKey = self.bottom ? kVK_RightArrow : kVK_DownArrow;
        if (key == previousKey || key == nextKey) {
            [self stepTab:key == nextKey ? 1 : -1];
            [window makeFirstResponder:self.tabs];
            return nil;
        }
    }
    if (key == kVK_Tab) {
        NSMutableArray<NSView *> *order = [NSMutableArray arrayWithObject:search];
        if (results.rows.count) [order addObject:results];
        [order addObject:self.tabs];
        if (self.filter) [order addObject:self.filter];
        [order addObject:self.action];
        if (undoButton && !undoButton.hidden && undoButton.enabled) [order addObject:undoButton];
        NSUInteger index = searchFocused ? 0 : [order indexOfObjectIdenticalTo:(NSView *)focused];
        if (index == NSNotFound) index = 0;
        NSInteger step = flags & NSEventModifierFlagShift ? -1 : 1;
        NSInteger next = ((NSInteger)order.count + (NSInteger)index + step) % (NSInteger)order.count;
        [window makeFirstResponder:order[(NSUInteger)next]];
        return nil;
    }
    if (key == kVK_Return || key == kVK_ANSI_KeypadEnter) {
        if (preview) { [self useSelected:OCPaste]; return nil; }
        if (focused == self.tabs) {
            if (self.catalogFailed) [self fetchCatalog];
            return nil;
        }
        if (focused == self.action || focused == self.filter || (undoButton && focused == undoButton)) {
            [(NSButton *)focused performClick:nil];
            return nil;
        }
        if (searchFocused && composing) return event;
        if (searchFocused || resultFocused) {
            if (self.catalogFailed && (results.actionsSuspended || !results.rows.count)) [self fetchCatalog];
            else [self pick:results.selected in:results confirm:YES];
            return nil;
        }
    }
    if (resultFocused && (flags & NSEventModifierFlagShift) && key == kVK_F10) {
        [self showClipActions];
        return nil;
    }
    BOOL extend = flags == NSEventModifierFlagShift &&
        (key == kVK_UpArrow || key == kVK_DownArrow || horizontalArrow);
    if (!results.actionsSuspended && results.rows.count && (!flags || extend)) {
        BOOL downFromSearch = searchFocused && !composing && key == kVK_DownArrow;
        BOOL horizontalFromSearch = horizontalArrow && emptySearch && !preview;
        BOOL previous = key == kVK_UpArrow || (horizontalArrow && key == kVK_LeftArrow);
        BOOL next = key == kVK_DownArrow || (horizontalArrow && key == kVK_RightArrow);
        BOOL extendFromSearch = extend && emptySearch;
        if ((!flags && (downFromSearch || horizontalFromSearch)) || extendFromSearch ||
            (resultFocused && (previous || next))) {
            if (searchFocused && ![window makeFirstResponder:results]) return event;
            NSInteger index = Clamp(results.selected + (previous ? -1 : 1),0,(NSInteger)results.rows.count-1);
            [self pick:index in:results action:extend ? OCResultExtendSelection : OCResultSelect];
            return nil;
        }
    }
    return event;
}

- (NSMenuItem *)item:(NSString *)title action:(SEL)action value:(id)value {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""];
    item.target = self;
    item.representedObject = value;
    return item;
}

- (NSMenuItem *)item:(NSString *)title action:(SEL)action value:(id)value key:(NSString *)key flags:(NSEventModifierFlags)flags {
    NSMenuItem *item = [self item:title action:action value:value];
    item.keyEquivalent = key;
    item.keyEquivalentModifierMask = flags;
    return item;
}

- (void)actions:(NSButton *)sender {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:OCText(@"Tindakan", @"Actions")];
    for (NSInteger i = 0; i < self.tabs.tabCount; i++) {
        NSString *title = i == 0 ? OCText(@"Riwayat", @"History") : self.collections[(NSUInteger)i-1][@"name"];
        NSMenuItem *tab = [self item:title action:@selector(navigateMenu:) value:@(i)];
        if (i < 9) tab.keyEquivalent = [NSString stringWithFormat:@"%ld",(long)i+1];
        tab.state = i == self.tabs.selectedIndex ? NSControlStateValueOn : NSControlStateValueOff;
        [menu addItem:tab];
    }
    [menu addItem:[self item:OCText(@"Tambah koleksi…", @"Add Collection…") action:@selector(createCollection:) value:nil]];
    NSDictionary *activeCollection = [self collectionRowForID:self.activeTab];
    if (activeCollection) {
        NSString *title = OCText(@"Tindakan koleksi", @"Collection Actions");
        NSMenuItem *collectionActions = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
        collectionActions.submenu = [[NSMenu alloc] initWithTitle:title];
        [self addCollectionActionsFor:activeCollection toMenu:collectionActions.submenu];
        [menu addItem:collectionActions];
    }

    [menu addItem:NSMenuItem.separatorItem];
    NSDictionary *row = [self selectedIn:self.activeResults];
    if (row) {
        NSMenuItem *clipActions = [[NSMenuItem alloc] initWithTitle:OCText(@"Tindakan klip", @"Clip Actions") action:nil keyEquivalent:@""];
        clipActions.submenu = [self contextFor:row];
        [menu addItem:clipActions];
    }
    [menu addItem:[self item:OCText(@"Bersihkan riwayat…", @"Clear History…") action:@selector(clearHistory:) value:nil]];

    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:[self item:OCText(@"Pengaturan…", @"Settings…") action:@selector(settings:) value:nil]];
    [menu addItem:[self item:OCText(@"Tentang OpenClipboard", @"About OpenClipboard") action:@selector(showAbout:) value:nil]];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:[self item:OCText(@"Keluar", @"Quit") action:@selector(quitApp:) value:nil]];
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0,0) inView:sender];
}

static NSArray<NSDictionary *> *KindChoices(void) {
    return @[@{@"key":@"",@"title":OCText(@"Semua jenis", @"All types")}, @{@"key":@"teks",@"title":OCText(@"Teks", @"Text")},
        @{@"key":@"url",@"title":OCText(@"Tautan", @"Link")}, @{@"key":@"gambar",@"title":OCText(@"Gambar", @"Image")},
        @{@"key":@"warna",@"title":OCText(@"Warna", @"Color")}, @{@"key":@"kode",@"title":OCText(@"Kode", @"Code")},
        @{@"key":@"json",@"title":@"JSON"}];
}

- (void)refreshFilter {
    NSString *title = @"";
    for (NSDictionary *choice in KindChoices())
        if ([choice[@"key"] isEqualToString:self.kindFilter]) title = choice[@"title"];
    self.filter.contentTintColor = self.kindFilter.length ? NSColor.controlAccentColor : NSColor.labelColor;
    self.filter.toolTip = [NSString stringWithFormat:OCText(@"Filter jenis: %@", @"Type filter: %@"),title];
    [self.filter setAccessibilityLabel:self.filter.toolTip];
}

- (void)showFilter:(NSButton *)sender {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:OCText(@"Filter jenis", @"Type filter")];
    for (NSDictionary *choice in KindChoices()) {
        NSMenuItem *item = [self item:choice[@"title"] action:@selector(changeFilter:) value:choice[@"key"]];
        item.state = [choice[@"key"] isEqualToString:self.kindFilter] ? NSControlStateValueOn : NSControlStateValueOff;
        [menu addItem:item];
    }
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0,0) inView:sender];
}

- (void)changeFilter:(NSMenuItem *)sender {
    if (!self.panel || [self.kindFilter isEqualToString:sender.representedObject]) return;
    self.kindFilter = sender.representedObject;
    [self refreshFilter];
    [self clearPreview];
    [self suspendResultActions];
    [self.panel makeFirstResponder:self.results];
    [self fetchCatalog];
}

- (void)settings:(id)sender { if (self.openSettings) self.openSettings(); }
- (void)showAbout:(id)sender {
    [self dismissRestoringFocus:NO];
    if (@available(macOS 14.0, *)) {
        [NSApp activate];
    } else {
        [NSApp activateIgnoringOtherApps:YES];
    }
    [NSApp orderFrontStandardAboutPanel:sender];
}
- (void)quitApp:(id)sender {
    [self dismissRestoringFocus:NO];
    if (self.quit) self.quit();
}
- (void)clearHistory:(id)sender {
    [self clearPreview];
    OCConfirmClearHistory(self.activePanel,NO,^{ [self sendAction:@{@"action":@"clear",@"all":@NO}]; });
}
- (void)navigateMenu:(NSMenuItem *)sender { [self selectTabAtIndex:[sender.representedObject integerValue]]; }

- (void)createCollection:(id)sender {
    [self clearPreview];
    [self.tabs beginEditingCollectionID:0];
}

- (void)renameCollection:(NSMenuItem *)sender {
    [self clearPreview];
    [self.tabs beginEditingCollectionID:[sender.representedObject[@"id"] longLongValue]];
}

- (void)deleteCollection:(NSMenuItem *)sender {
    NSDictionary *collection = sender.representedObject;
    NSPanel *panel = self.activePanel;
    if (!collection || !panel || panel.attachedSheet) return;
    NSAlert *alert = [NSAlert new];
    alert.alertStyle = NSAlertStyleWarning;
    alert.messageText = OCText(@"Hapus koleksi?", @"Delete collection?");
    alert.informativeText = [NSString stringWithFormat:OCText(@"Klip dari “%@” tetap ada di Riwayat.", @"Clips from “%@” are kept in History."), collection[@"title"]];
    NSButton *cancel = [alert addButtonWithTitle:OCText(@"Batal", @"Cancel")];
    cancel.keyEquivalent = @"\e";
    [alert addButtonWithTitle:OCText(@"Hapus koleksi", @"Delete Collection")].hasDestructiveAction = YES;
    [alert beginSheetModalForWindow:panel completionHandler:^(NSModalResponse response) {
        if (response == NSAlertSecondButtonReturn) {
            if ([collection[@"id"] longLongValue] == self.activeTab) [self selectTab:0];
            [self sendAction:@{@"action":@"delete_collection",@"id":collection[@"id"]}];
        }
    }];
}

- (void)addCollectionActionsFor:(NSDictionary *)row toMenu:(NSMenu *)menu {
    [menu addItem:[self item:OCText(@"Ubah nama…", @"Rename…") action:@selector(renameCollection:) value:row]];
    NSMenu *colors = [[NSMenu alloc] initWithTitle:OCText(@"Warna", @"Color")];
    NSNumber *identifier = row[@"id"];
    NSString *current = row[@"color"] ?: @"";
    NSMutableArray<NSDictionary *> *choices = [NSMutableArray arrayWithObject:@{@"key":@"",@"title":OCText(@"Otomatis", @"Automatic")}];
    [choices addObjectsFromArray:OCTabPalette()];
    for (NSDictionary *choice in choices) {
        NSMenuItem *item = [self item:choice[@"title"] action:@selector(runMenuAction:)
            value:@{@"action":@"set_collection_color",@"id":identifier,@"color":choice[@"key"]}];
        SetCollectionColorDot(item,choice[@"key"],identifier.longLongValue);
        item.state = [choice[@"key"] isEqualToString:current] ? NSControlStateValueOn : NSControlStateValueOff;
        [colors addItem:item];
    }
    NSMenuItem *colorItem = [[NSMenuItem alloc] initWithTitle:OCText(@"Warna", @"Color") action:nil keyEquivalent:@""];
    colorItem.submenu = colors;
    [menu addItem:colorItem];
    [menu addItem:[self item:OCText(@"Hapus koleksi…", @"Delete Collection…") action:@selector(deleteCollection:) value:row]];
}

- (NSMenu *)contextFor:(NSDictionary *)row {
    if ([row[@"kind"] isEqualToString:@"koleksi"]) {
        NSMenu *menu = [[NSMenu alloc] initWithTitle:OCText(@"Tindakan koleksi", @"Collection Actions")];
        [self addCollectionActionsFor:row toMenu:menu];
        return menu;
    }
    // Actions cover the whole selection when the clip is part of it.
    NSArray<NSDictionary *> *rows = self.selectedRows;
    if (![[rows valueForKey:@"id"] containsObject:row[@"id"]]) rows = @[row];
    NSArray<NSNumber *> *identifiers = [rows valueForKey:@"id"];
    BOOL single = rows.count == 1;
    NSMenu *menu = [[NSMenu alloc] initWithTitle:OCText(@"Tindakan klip", @"Clip Actions")];
    if (single) {
        [menu addItem:[self item:OCText(@"Tempel", @"Paste") action:@selector(pasteMenu:) value:nil key:@"\r" flags:0]];
        [menu addItem:[self item:OCText(@"Salin", @"Copy") action:@selector(copySelected:) value:nil
            key:@"c" flags:NSEventModifierFlagCommand]];
        [menu addItem:[self item:OCText(@"Pratinjau", @"Preview") action:@selector(previewMenu:) value:nil key:@" " flags:0]];
        [menu addItem:NSMenuItem.separatorItem];
    }

    BOOL pinned = ![[rows valueForKey:@"pinned"] containsObject:@NO];
    NSString *pinTitle = single
        ? (pinned ? OCText(@"Lepas sematan", @"Unpin") : OCText(@"Sematkan", @"Pin"))
        : [NSString stringWithFormat:pinned ? OCText(@"Lepas %lu sematan", @"Unpin %lu Clips")
            : OCText(@"Sematkan %lu klip", @"Pin %lu Clips"),(unsigned long)rows.count];
    [menu addItem:[self item:pinTitle action:@selector(togglePinned:) value:nil key:@"p" flags:NSEventModifierFlagCommand]];

    if (self.collections.count) {
        NSMenu *collections = [[NSMenu alloc] initWithTitle:OCText(@"Koleksi", @"Collections")];
        for (NSDictionary *collection in self.collections) {
            NSNumber *collectionID = collection[@"id"];
            NSUInteger members = 0;
            for (NSDictionary *clip in rows) if ([clip[@"collections"] containsObject:collectionID]) members++;
            BOOL all = members == rows.count;
            NSMenuItem *choice = [self item:collection[@"name"] action:@selector(runMenuAction:)
                value:@{@"action":@"membership",@"ids":identifiers,@"collection":collectionID,@"add":(all ? @NO : @YES)}];
            SetCollectionColorDot(choice,collection[@"color"],collectionID.longLongValue);
            choice.state = all ? NSControlStateValueOn : members ? NSControlStateValueMixed : NSControlStateValueOff;
            [collections addItem:choice];
        }
        NSMenuItem *assigned = [[NSMenuItem alloc] initWithTitle:OCText(@"Tambahkan ke koleksi", @"Add to Collection") action:nil keyEquivalent:@""];
        assigned.submenu = collections;
        [menu addItem:assigned];
    }
    if (self.activeTab) {
        [menu addItem:[self item:OCText(@"Keluarkan dari koleksi", @"Remove from Collection") action:@selector(runMenuAction:)
            value:@{@"action":@"membership",@"ids":identifiers,@"collection":@(self.activeTab),@"add":@NO}]];
    }

    [menu addItem:NSMenuItem.separatorItem];
    NSString *deleteTitle = single ? OCText(@"Hapus", @"Delete")
        : [NSString stringWithFormat:OCText(@"Hapus %lu klip", @"Delete %lu Clips"),(unsigned long)rows.count];
    [menu addItem:[self item:deleteTitle action:@selector(deleteMenu:) value:nil key:@"\b" flags:0]];
    return menu;
}

- (void)showClipActions {
    OCResults *results = self.activeResults;
    NSDictionary *row = [self selectedIn:results];
    if (!row) return;
    [results finishScrolling];
    NSRect rect = [results rowFrame:results.selected];
    [[self contextFor:row] popUpMenuPositioningItem:nil
        atLocation:NSMakePoint(NSMinX(rect)+12, NSMaxY(rect)) inView:results];
}

- (NSArray<NSDictionary *> *)selectedRows {
    OCResults *results = self.activeResults;
    NSMutableArray<NSDictionary *> *rows = [NSMutableArray array];
    [results.selectedIndexes enumerateIndexesUsingBlock:^(NSUInteger index, __unused BOOL *stop) {
        if (index < results.rows.count) [rows addObject:results.rows[index]];
    }];
    return rows;
}

- (void)pasteMenu:(id)sender { [self useSelected:OCPaste]; }
- (void)deleteMenu:(id)sender { [self deleteSelected]; }

- (void)copySelected:(id)sender {
    if (self.selectedRows.count > 1) {
        [self setWarning:OCText(@"Pilih satu klip untuk disalin.", @"Select one clip to copy.")];
        return;
    }
    [self useSelected:OCCopy];
}

// Pins the whole selection, or unpins it when every clip is already pinned.
- (void)togglePinned:(id)sender {
    NSArray<NSDictionary *> *rows = self.selectedRows;
    if (!rows.count || self.activeResults.actionsSuspended) return;
    BOOL pin = [[rows valueForKey:@"pinned"] containsObject:@NO];
    [self sendAction:@{@"action":@"pin",@"ids":[rows valueForKey:@"id"],@"pinned":pin ? @YES : @NO}];
}

- (void)previewMenu:(id)sender { [self useSelected:OCPreview]; }

- (void)runMenuAction:(NSMenuItem *)sender {
    [self clearPreview];
    [self sendAction:sender.representedObject];
}

- (void)deleteSelected {
    OCResults *results = self.activeResults;
    if (!results.selectedIndexes.count) return;
    NSMutableArray<NSNumber *> *identifiers = [NSMutableArray arrayWithCapacity:results.selectedIndexes.count];
    __block NSUInteger protectedCount = 0;
    [results.selectedIndexes enumerateIndexesUsingBlock:^(NSUInteger index, __unused BOOL *stop) {
        if (index >= results.rows.count) return;
        NSDictionary *row = results.rows[index];
        [identifiers addObject:row[@"id"]];
        if ([row[@"collections"] count]) protectedCount++;
    }];
    if (!identifiers.count) return;
    if (protectedCount) {
        // Clips that live in a collection are only deleted by a second Delete on the same selection.
        NSSet<NSNumber *> *selection = [NSSet setWithArray:identifiers];
        if (![selection isEqualToSet:self.pendingDeleteIDs]) {
            self.pendingDeleteIDs = selection;
            uint64_t ticket = ++self.deleteConfirmTicket;
            __weak OCPicker *weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                OCPicker *picker = weakSelf;
                if (picker && picker.deleteConfirmTicket == ticket) picker.pendingDeleteIDs = nil;
            });
            [self setWarning:protectedCount == 1
                ? OCText(@"Klip ada di koleksi. Hapus sekali lagi untuk mengonfirmasi.",
                         @"Clip is in a collection. Delete again to confirm.")
                : [NSString stringWithFormat:OCText(@"%lu klip ada di koleksi. Hapus sekali lagi untuk mengonfirmasi.",
                                                    @"%lu clips are in collections. Delete again to confirm."),
                    (unsigned long)protectedCount]];
            return;
        }
    }
    self.pendingDeleteIDs = nil;
    self.deleteConfirmTicket++;
    [self clearPreview];
    [self sendAction:@{@"action":@"delete_many",@"ids":identifiers}];
}
@end
