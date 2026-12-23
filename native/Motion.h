#import <AppKit/AppKit.h>

// Critically damped spring driven by the display. A new target keeps the current position and
// velocity, so repeated key presses and reversals stay continuous. Reduce Motion jumps to the target.
@interface OCSpring : NSObject
@property(nonatomic) NSRect value;            // setting it stops the spring there
@property(nonatomic, readonly) NSRect target;
@property(nonatomic, readonly) BOOL running;
@property(nonatomic) CGFloat response;        // seconds; lower is snappier
- (instancetype)initWithResponse:(CGFloat)response precision:(CGFloat)precision update:(void (^)(NSRect value))update;
- (void)animateTo:(NSRect)target completion:(dispatch_block_t)completion;
- (void)stop;
@end

static inline NSRect OCScalar(CGFloat value) { return NSMakeRect(value,0,0,0); }

// Shows and hides a floating panel along one path: a fade with a small slide or a scale from `pivot`.
@interface OCPanelMotion : NSObject
@property(nonatomic, readonly) NSPanel *panel;
@property(nonatomic, readonly) CGFloat progress; // 0 hidden, 1 resting
- (instancetype)initWithPanel:(NSPanel *)panel slide:(CGFloat)slide scale:(CGFloat)scale pivot:(NSPoint)pivot;
- (void)presentFrom:(CGFloat)progress;
- (void)dismiss:(dispatch_block_t)completion;
@end
