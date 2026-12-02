#import "RDSonarView.h"
#import "RDTheme.h"

// 원점은 화면 아래 가운데다. 링은 거기서 위로 퍼진다 — 내가 선 자리에서
// 바깥(위)으로 신호를 보내는 그림이다. 배경 이미지의 지평선 빛과 원점이 겹친다.
//
// 이 화면에서 움직이는 것은 이것 하나뿐이다. 여러 요소가 각자 움직이면
// 거실에서 3m 떨어져 볼 때 산만하다.
@implementation RDSonarView {
    UIImageView *_backdrop;
    NSMutableArray<CAShapeLayer *> *_rings;
    CAShapeLayer *_origin;
    CALayer      *_originGlow;
    NSTimer *_timer;
    NSUInteger _next;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = RDTheme.background;
        self.userInteractionEnabled = NO;
        self.clipsToBounds = YES;

        _backdrop = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"Backdrop"]];
        _backdrop.contentMode = UIViewContentModeScaleAspectFill;
        _backdrop.autoresizingMask =
            UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _backdrop.frame = self.bounds;
        [self addSubview:_backdrop];

        _rings = [NSMutableArray array];
        for (int i = 0; i < 3; i++) {
            CAShapeLayer *r = [CAShapeLayer layer];
            r.fillColor = UIColor.clearColor.CGColor;
            r.strokeColor = [RDTheme.signal colorWithAlphaComponent:0.55].CGColor;
            r.lineWidth = 2.5;
            r.opacity = 0;
            [self.layer addSublayer:r];
            [_rings addObject:r];
        }

        _originGlow = [CALayer layer];
        _originGlow.backgroundColor = RDTheme.signal.CGColor;
        _originGlow.shadowColor = RDTheme.signal.CGColor;
        _originGlow.shadowOpacity = 1.0;
        _originGlow.shadowRadius = 22;
        _originGlow.shadowOffset = CGSizeZero;
        _originGlow.opacity = 0.55;
        [self.layer addSublayer:_originGlow];

        _origin = [CAShapeLayer layer];
        _origin.fillColor = RDTheme.signal.CGColor;
        [self.layer addSublayer:_origin];
    }
    return self;
}

/// 아래 가운데. 라벨과 버튼이 들어갈 자리를 남겨 바닥에서 조금 띄운다.
- (CGPoint)originPoint {
    return CGPointMake(self.bounds.size.width * 0.5,
                       self.bounds.size.height - 112);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _backdrop.frame = self.bounds;
    CGPoint o = [self originPoint];
    const CGFloat dot = 8;
    _origin.path = [UIBezierPath bezierPathWithOvalInRect:
                    CGRectMake(o.x - dot, o.y - dot, dot * 2, dot * 2)].CGPath;
    _originGlow.bounds = CGRectMake(0, 0, dot * 2, dot * 2);
    _originGlow.cornerRadius = dot;
    _originGlow.position = o;

    // 위쪽 끝까지 닿도록 키운다. 화면 밖으로 나간 부분은 잘린다.
    CGFloat maxR = hypot(self.bounds.size.width * 0.55, o.y) * 1.08;
    for (CAShapeLayer *r in _rings) {
        r.path = [UIBezierPath bezierPathWithArcCenter:o radius:maxR
                                            startAngle:0 endAngle:M_PI * 2
                                             clockwise:YES].CGPath;
        r.bounds = self.bounds;
        r.position = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
        // 원점을 기준으로 커져야 한다. 뷰 한가운데가 아니다.
        r.anchorPoint = CGPointMake(o.x / self.bounds.size.width,
                                    o.y / self.bounds.size.height);
        r.position = o;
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
        _rings.firstObject.opacity = 0.2;
        _rings.firstObject.transform = CATransform3DMakeScale(0.5, 0.5, 1);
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

    NSTimeInterval dur = _searching ? 1.7 : 3.6;
    CABasicAnimation *scale = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    scale.fromValue = @0.02;
    scale.toValue = @1.0;
    CAKeyframeAnimation *kf = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    // 처음부터 밝으면 원점이 번쩍이는 것처럼 보인다. 조금 퍼진 뒤 가장 밝다.
    kf.values = @[@0.0, @0.6, @0.0];
    kf.keyTimes = @[@0.0, @0.22, @1.0];

    CAAnimationGroup *g = [CAAnimationGroup animation];
    g.animations = @[scale, kf];
    g.duration = dur;
    g.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [r removeAllAnimations];
    [r addAnimation:g forKey:@"ping"];
}

- (void)dealloc { [_timer invalidate]; }

@end
