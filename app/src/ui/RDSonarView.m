#import "RDSonarView.h"
#import "RDTheme.h"

@implementation RDSonarView {
    CAGradientLayer *_depth;
    NSMutableArray<CAShapeLayer *> *_rings;
    CAShapeLayer *_origin;
    NSTimer *_timer;
    NSUInteger _next;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        self.userInteractionEnabled = NO;

        // 배경은 평평한 검정이 아니다. 원점 쪽이 밝은 방사형 그라디언트라
        // '여기에서 바깥으로' 라는 방향이 생긴다.
        _depth = [CAGradientLayer layer];
        _depth.type = kCAGradientLayerRadial;
        _depth.colors = @[(id)RDTheme.depth.CGColor,
                          (id)[RDTheme.depth colorWithAlphaComponent:0.55].CGColor,
                          (id)RDTheme.background.CGColor];
        _depth.locations = @[@0.0, @0.45, @1.0];
        _depth.startPoint = CGPointMake(0.14, 0.5);
        _depth.endPoint = CGPointMake(1.25, 1.35);
        [self.layer addSublayer:_depth];

        _rings = [NSMutableArray array];
        for (int i = 0; i < 3; i++) {
            CAShapeLayer *r = [CAShapeLayer layer];
            r.fillColor = UIColor.clearColor.CGColor;
            r.strokeColor = [RDTheme.signal colorWithAlphaComponent:0.5].CGColor;
            r.lineWidth = 2;
            r.opacity = 0;
            [self.layer addSublayer:r];
            [_rings addObject:r];
        }

        _origin = [CAShapeLayer layer];
        _origin.fillColor = RDTheme.signal.CGColor;
        _origin.shadowColor = RDTheme.signal.CGColor;
        _origin.shadowOpacity = 0.9;
        _origin.shadowRadius = 14;
        _origin.shadowOffset = CGSizeZero;
        [self.layer addSublayer:_origin];
    }
    return self;
}

- (CGPoint)_originPoint {
    return CGPointMake(self.bounds.size.width * 0.14, self.bounds.size.height * 0.5);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _depth.frame = self.bounds;
    CGPoint o = [self _originPoint];
    const CGFloat dot = 9;
    _origin.path = [UIBezierPath bezierPathWithOvalInRect:
                    CGRectMake(o.x - dot, o.y - dot, dot * 2, dot * 2)].CGPath;
    // 링은 화면 대각선보다 크게 자라야 끝까지 퍼진 것처럼 보인다.
    CGFloat maxR = hypot(self.bounds.size.width - o.x, self.bounds.size.height * 0.5) * 1.1;
    for (CAShapeLayer *r in _rings) {
        r.path = [UIBezierPath bezierPathWithArcCenter:o radius:maxR
                                            startAngle:0 endAngle:M_PI * 2
                                             clockwise:YES].CGPath;
        r.bounds = self.bounds;
        r.position = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    }
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self _startTimer]; else [self _stopTimer];
}

- (void)setSearching:(BOOL)searching {
    _searching = searching;
    if (self.window) [self _startTimer];
}

- (void)_startTimer {
    [self _stopTimer];
    if (UIAccessibilityIsReduceMotionEnabled()) {
        // 동작을 줄이라고 했으면 링을 정지 상태로 한 겹만 남긴다.
        _rings.firstObject.opacity = 0.18;
        _rings.firstObject.transform = CATransform3DMakeScale(0.55, 0.55, 1);
        return;
    }
    NSTimeInterval period = _searching ? 1.1 : 4.5;
    _timer = [NSTimer scheduledTimerWithTimeInterval:period target:self
                                            selector:@selector(_ping)
                                            userInfo:nil repeats:YES];
    [self _ping];
}

- (void)_stopTimer {
    [_timer invalidate];
    _timer = nil;
}

- (void)_ping {
    if (_rings.count == 0) return;
    CAShapeLayer *r = _rings[_next % _rings.count];
    _next++;

    NSTimeInterval dur = _searching ? 1.6 : 3.4;
    CABasicAnimation *scale = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    scale.fromValue = @0.02;
    scale.toValue = @1.0;
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    // 중간에 가장 밝고 끝에서 사라진다. 처음부터 밝으면 원점이 번쩍이는 것처럼 보인다.
    fade.fromValue = @0.0;
    fade.toValue = @0.0;
    CAKeyframeAnimation *kf = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    kf.values = @[@0.0, @0.55, @0.0];
    kf.keyTimes = @[@0.0, @0.25, @1.0];

    CAAnimationGroup *g = [CAAnimationGroup animation];
    g.animations = @[scale, kf];
    g.duration = dur;
    g.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [r removeAllAnimations];
    [r addAnimation:g forKey:@"ping"];
}

- (void)dealloc { [_timer invalidate]; }

@end
