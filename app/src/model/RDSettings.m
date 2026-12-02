#import "RDSettings.h"
#import "DiagLog.h"

static NSString *const kSpeed = @"RD4tvOS.mouseSpeed";
static NSString *const kEnabled = @"RD4tvOS.mouseEnabled";
static NSString *const kAccel = @"RD4tvOS.mouseAccel";

@implementation RDSettings

+ (instancetype)shared {
    static RDSettings *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [RDSettings new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
        [d registerDefaults:@{ kSpeed: @0.4, kEnabled: @YES, kAccel: @YES }];
        _mouseSpeed = [d doubleForKey:kSpeed];
        _mouseEnabled = [d boolForKey:kEnabled];
        _mouseAcceleration = [d boolForKey:kAccel];
        if (_mouseSpeed < 0.1 || _mouseSpeed > 2.0) _mouseSpeed = 0.4;
        DLogI(DLCatLifecycle, @"settings speed=%.2f mouse=%d accel=%d",
              _mouseSpeed, (int)_mouseEnabled, (int)_mouseAcceleration);
    }
    return self;
}

- (void)setMouseSpeed:(CGFloat)v {
    v = MAX(0.1, MIN(2.0, round(v * 10.0) / 10.0));
    if (v == _mouseSpeed) return;
    _mouseSpeed = v;
    [NSUserDefaults.standardUserDefaults setDouble:v forKey:kSpeed];
    DLogI(DLCatLifecycle, @"mouse.speed -> %.1f", v);
}

- (void)setMouseEnabled:(BOOL)v {
    if (v == _mouseEnabled) return;
    _mouseEnabled = v;
    [NSUserDefaults.standardUserDefaults setBool:v forKey:kEnabled];
    DLogI(DLCatLifecycle, @"mouse.enabled -> %d", (int)v);
}

- (void)setMouseAcceleration:(BOOL)v {
    if (v == _mouseAcceleration) return;
    _mouseAcceleration = v;
    [NSUserDefaults.standardUserDefaults setBool:v forKey:kAccel];
    DLogI(DLCatLifecycle, @"mouse.accel -> %d", (int)v);
}

- (CGFloat)gainForMagnitude:(CGFloat)d {
    if (!_mouseAcceleration) return _mouseSpeed;
    CGFloat k = 1.0 + 0.06 * MAX(0.0, fabs(d) - 3.0);
    return _mouseSpeed * MIN(3.0, k);
}

@end
