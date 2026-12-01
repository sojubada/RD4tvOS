#import "RDInputRouter.h"
#import "DiagLog.h"

#import <QuartzCore/QuartzCore.h>

// 조이스틱 커서 이동은 프레임마다 돌아야 해서 타이머가 필요하다.
// 마우스는 이벤트가 올 때만 움직이므로 타이머를 쓰지 않는다.
static const CGFloat kStickMaxPxPerSec = 1400.0;
static const CGFloat kStickDeadzone    = 0.15;

@implementation RDInputRouter {
    CGPoint      _cursor;
    RDButtonMask _buttons;
    CADisplayLink *_link;
    CGFloat      _stickX, _stickY;
    CFTimeInterval _lastTick;
    // 통계 — 진단 로그에 숫자로 남긴다
    uint32_t _nDelta, _nStick, _nButton, _nWheel, _nKey, _nClampX, _nClampY;
}

- (instancetype)init {
    if ((self = [super init])) {
        _remoteSize = CGSizeMake(1920, 1080);
        _cursor = CGPointMake(960, 540);
        _sensitivity = 1.0;
        _acceleration = YES;
    }
    return self;
}

- (CGPoint)cursor { return _cursor; }
- (RDButtonMask)buttons { return _buttons; }

- (void)start {
    if (_link) return;
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(_tick:)];
    _link.preferredFramesPerSecond = 60;
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    _lastTick = CACurrentMediaTime();
    DLogI(DLCatInput, @"router start remote=%.0fx%.0f sens=%.2f accel=%d",
          _remoteSize.width, _remoteSize.height, _sensitivity, (int)_acceleration);
}

- (void)stop {
    [_link invalidate];
    _link = nil;
    DLogI(DLCatInput, @"router stop delta=%u stick=%u btn=%u wheel=%u key=%u clamp=%u/%u",
          _nDelta, _nStick, _nButton, _nWheel, _nKey, _nClampX, _nClampY);
}

- (void)centerCursor {
    _cursor = CGPointMake(_remoteSize.width / 2, _remoteSize.height / 2);
    [self _emitMove];
}

- (void)setRemoteSize:(CGSize)remoteSize {
    if (remoteSize.width < 1 || remoteSize.height < 1) return;
    _remoteSize = remoteSize;
    // 비율을 유지하며 커서를 새 범위 안으로 옮긴다
    _cursor.x = MIN(MAX(_cursor.x, 0), remoteSize.width - 1);
    _cursor.y = MIN(MAX(_cursor.y, 0), remoteSize.height - 1);
    DLogI(DLCatInput, @"remote size -> %.0fx%.0f", remoteSize.width, remoteSize.height);
}

// ---------------------------------------------------------------- 입력 적용

- (void)applyDelta:(CGPoint)delta from:(RDInputSource)source {
    if (delta.x == 0 && delta.y == 0) return;
    _nDelta++;

    CGFloat sx = delta.x * _sensitivity;
    CGFloat sy = delta.y * _sensitivity;

    if (_acceleration) {
        // 한 리포트의 이동량이 크면 조금 더 밀어 준다. 작은 움직임은 그대로 둔다
        // (정밀 조작을 해치지 않기 위해서다).
        CGFloat mag = sqrt(sx * sx + sy * sy);
        if (mag > 6.0) {
            CGFloat k = 1.0 + MIN((mag - 6.0) / 40.0, 1.6);
            sx *= k;
            sy *= k;
        }
    }
    [self _moveBy:sx dy:sy];
}

- (void)applyStickX:(CGFloat)x y:(CGFloat)y {
    _stickX = (fabs(x) < kStickDeadzone) ? 0 : x;
    _stickY = (fabs(y) < kStickDeadzone) ? 0 : y;
}

- (void)_tick:(CADisplayLink *)link {
    CFTimeInterval now = link.timestamp;
    CFTimeInterval dt = now - _lastTick;
    _lastTick = now;
    if (dt <= 0 || dt > 0.25) return;
    if (_stickX == 0 && _stickY == 0) return;

    // 스틱은 기울기의 제곱으로 속도를 준다 — 미세 조작과 빠른 이동을 겸한다.
    CGFloat vx = _stickX * fabs(_stickX) * kStickMaxPxPerSec * _sensitivity;
    CGFloat vy = _stickY * fabs(_stickY) * kStickMaxPxPerSec * _sensitivity;
    _nStick++;
    [self _moveBy:vx * dt dy:vy * dt];
}

- (void)_moveBy:(CGFloat)dx dy:(CGFloat)dy {
    CGFloat nx = _cursor.x + dx;
    CGFloat ny = _cursor.y + dy;
    if (nx < 0) { nx = 0; _nClampX++; }
    if (ny < 0) { ny = 0; _nClampY++; }
    if (nx > _remoteSize.width - 1)  { nx = _remoteSize.width - 1;  _nClampX++; }
    if (ny > _remoteSize.height - 1) { ny = _remoteSize.height - 1; _nClampY++; }
    if (nx == _cursor.x && ny == _cursor.y) return;
    _cursor.x = nx;
    _cursor.y = ny;
    [self _emitMove];
}

- (void)_emitMove {
    [self.sink inputPointerMovedTo:_cursor buttons:_buttons];
    [self.delegate inputRouterCursorDidMove:_cursor];
}

- (void)applyButtons:(RDButtonMask)buttons from:(RDInputSource)source {
    if (buttons == _buttons) return;
    _nButton++;
    DLogD(DLCatInput, @"buttons 0x%02lx -> 0x%02lx src=%ld at=%.0f,%.0f",
          (unsigned long)_buttons, (unsigned long)buttons, (long)source,
          _cursor.x, _cursor.y);
    _buttons = buttons;
    [self.sink inputPointerButtons:buttons at:_cursor];
}

- (void)applyWheel:(NSInteger)delta from:(RDInputSource)source {
    if (delta == 0) return;
    _nWheel++;
    [self.sink inputWheel:delta at:_cursor];
}

- (void)applyKeyHIDUsage:(uint16_t)usage down:(BOOL)down {
    _nKey++;
    [self.sink inputKeyHIDUsage:usage down:down];
}

- (void)noteSource:(RDInputSource)source available:(BOOL)available
              name:(NSString *)name {
    DLogI(DLCatInput, @"source %ld %@ name=%@", (long)source,
          available ? @"available" : @"gone", name ?: @"-");
    [self.delegate inputRouterSource:source available:available name:name];
}

@end
