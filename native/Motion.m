#import "Motion.h"
#import <QuartzCore/QuartzCore.h>

@implementation OCSpring {
    void (^_update)(NSRect);
    dispatch_block_t _completion;
    CGFloat _velocity[4];
    CGFloat _precision;
    CFTimeInterval _last;
    id _link;
    NSTimer *_timer;
}

- (instancetype)initWithResponse:(CGFloat)response precision:(CGFloat)precision update:(void (^)(NSRect))update {
    self = [super init];
    if (self) {
        _response = response;
        _precision = precision;
        _update = [update copy];
    }
    return self;
}

- (BOOL)running { return _link || _timer; }

- (void)setValue:(NSRect)value {
    [self stop];
    _value = value;
    _target = value;
}

- (void)stop {
    if (@available(macOS 14.0, *)) [(CADisplayLink *)_link invalidate];
    _link = nil;
    [_timer invalidate];
    _timer = nil;
    _completion = nil;
    memset(_velocity, 0, sizeof(_velocity));
}

- (void)animateTo:(NSRect)target completion:(dispatch_block_t)completion {
    _target = target;
    _completion = [completion copy];
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion || NSEqualRects(_value, target)) {
        [self finish];
        return;
    }
    if (self.running) return;
    _last = CACurrentMediaTime();
    NSScreen *screen = NSScreen.mainScreen;
    if (@available(macOS 14.0, *)) {
        if (screen) {
            CADisplayLink *link = [screen displayLinkWithTarget:self selector:@selector(step:)];
            [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
            _link = link;
            return;
        }
    }
    _timer = [NSTimer timerWithTimeInterval:1.0/60 target:self selector:@selector(step:) userInfo:nil repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)finish {
    dispatch_block_t completion = _completion;
    [self stop];
    _value = _target;
    _update(_value);
    if (completion) completion();
}

- (void)step:(__unused id)sender {
    CFTimeInterval now = CACurrentMediaTime();
    // A late frame slows the motion down instead of skipping it.
    CGFloat dt = MIN(now - _last, 1.0/30);
    _last = now;
    if (dt <= 0) return;
    CGFloat value[4] = {_value.origin.x, _value.origin.y, _value.size.width, _value.size.height};
    CGFloat target[4] = {_target.origin.x, _target.origin.y, _target.size.width, _target.size.height};
    CGFloat omega = 2 * M_PI / _response, decay = exp(-omega * dt);
    BOOL settled = YES;
    for (int i = 0; i < 4; i++) {
        CGFloat offset = value[i] - target[i], pull = _velocity[i] + omega * offset;
        value[i] = target[i] + (offset + pull * dt) * decay;
        _velocity[i] = (pull - omega * (offset + pull * dt)) * decay;
        if (fabs(value[i] - target[i]) > _precision || fabs(_velocity[i]) > _precision * 20) settled = NO;
    }
    if (settled) {
        [self finish];
        return;
    }
    _value = NSMakeRect(value[0], value[1], value[2], value[3]);
    _update(_value);
}
@end

@implementation OCPanelMotion {
    OCSpring *_spring;
    CGFloat _slide, _scale, _restingY;
    NSPoint _pivot;
}

- (instancetype)initWithPanel:(NSPanel *)panel slide:(CGFloat)slide scale:(CGFloat)scale pivot:(NSPoint)pivot {
    self = [super init];
    if (self) {
        _panel = panel;
        _slide = slide;
        _scale = scale;
        _pivot = pivot;
        _restingY = NSMinY(panel.frame);
        panel.animationBehavior = NSWindowAnimationBehaviorNone;
        panel.contentView.wantsLayer = YES;
        __weak OCPanelMotion *weakSelf = self;
        _spring = [[OCSpring alloc] initWithResponse:0.3 precision:0.002 update:^(NSRect value) {
            [weakSelf apply:value.origin.x];
        }];
        _spring.value = OCScalar(1);
    }
    return self;
}

- (CGFloat)progress { return _spring.value.origin.x; }

- (void)apply:(CGFloat)progress {
    // Opacity leads, so the surface is solid before it has finished moving.
    _panel.alphaValue = MAX(0, MIN(1, progress * 1.4));
    if (_slide != 0) [_panel setFrameOrigin:NSMakePoint(NSMinX(_panel.frame), _restingY - _slide * (1 - progress))];
    if (_scale >= 1) return;
    // The pivot is measured from the top left, which stays put when the footer changes the height.
    CALayer *layer = _panel.contentView.layer;
    CGFloat scale = _scale + (1 - _scale) * progress;
    CGFloat height = NSHeight(layer.bounds);
    CGFloat pivotY = layer.isGeometryFlipped || _panel.contentView.isFlipped ? _pivot.y : height - _pivot.y;
    CGFloat x = _pivot.x - layer.anchorPoint.x * NSWidth(layer.bounds), y = pivotY - layer.anchorPoint.y * height;
    CATransform3D transform = CATransform3DMakeTranslation(x * (1 - scale), y * (1 - scale), 0);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layer.transform = progress == 1 ? CATransform3DIdentity : CATransform3DScale(transform, scale, scale, 1);
    [CATransaction commit];
}

- (void)presentFrom:(CGFloat)progress {
    _spring.value = OCScalar(progress);
    [self apply:NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion ? 1 : progress];
    NSPanel *panel = _panel;
    [_spring animateTo:OCScalar(1) completion:^{ [panel invalidateShadow]; }];
}

- (void)dismiss:(dispatch_block_t)completion {
    _spring.response = 0.22;
    NSPanel *panel = _panel;
    [_spring animateTo:OCScalar(0) completion:^{
        [panel orderOut:nil];
        if (completion) completion();
    }];
}
@end
