#import "RDKeyboard.h"
#import "RDInputRouter.h"
#import "DiagLog.h"

#import <GameController/GameController.h>

@implementation RDKeyboard {
    __weak RDInputRouter *_router;
    id _connectObs, _disconnectObs;
    NSUInteger _n;
    BOOL _hooked;
}

- (instancetype)initWithRouter:(RDInputRouter *)router {
    if ((self = [super init])) _router = router;
    return self;
}

- (BOOL)available {
    // 클래스 자체가 없을 수 있다. 가용성은 가정하지 않고 런타임에 확인한다.
    Class kb = NSClassFromString(@"GCKeyboard");
    return kb && [kb respondsToSelector:@selector(coalescedKeyboard)] &&
           [kb performSelector:@selector(coalescedKeyboard)] != nil;
}

- (NSUInteger)keyEvents { return _n; }

- (NSString *)statusLine {
    if (!NSClassFromString(@"GCKeyboard")) return @"이 tvOS 에는 키보드 API 가 없습니다";
    return self.available ? [NSString stringWithFormat:@"연결됨  키 %lu", (unsigned long)_n]
                          : @"키보드 없음";
}

- (void)start {
    if (!NSClassFromString(@"GCKeyboard")) {
        DLogW(DLCatInput, @"GCKeyboard 클래스가 없다 — 키보드 경로 사용 불가");
        return;
    }
    __weak typeof(self) ws = self;
    _connectObs = [NSNotificationCenter.defaultCenter
        addObserverForName:GCKeyboardDidConnectNotification object:nil
                     queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification *n) { [ws _hook]; }];
    _disconnectObs = [NSNotificationCenter.defaultCenter
        addObserverForName:GCKeyboardDidDisconnectNotification object:nil
                     queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification *n) {
        __strong typeof(ws) s = ws;
        if (!s) return;
        s->_hooked = NO;
        DLogW(DLCatInput, @"keyboard disconnected keys=%lu", (unsigned long)s->_n);
        [s->_router noteSource:RDInputSourceKeyboard available:NO name:nil];
    }];
    [self _hook];
}

- (void)_hook {
    GCKeyboard *kb = GCKeyboard.coalescedKeyboard;
    if (!kb || !kb.keyboardInput) {
        DLogI(DLCatInput, @"keyboard 아직 없음 — 연결되면 붙는다");
        return;
    }
    __weak typeof(self) ws = self;
    kb.keyboardInput.keyChangedHandler =
        ^(GCKeyboardInput *k, GCControllerButtonInput *b, GCKeyCode code, BOOL pressed) {
        __strong typeof(ws) s = ws;
        if (!s) return;
        s->_n++;
        // GCKeyCode 는 HID usage 와 같은 값이다. 변환 없이 그대로 넘긴다.
        [s->_router applyKeyHIDUsage:(uint16_t)code down:pressed];
    };
    _hooked = YES;
    DLogI(DLCatInput, @"keyboard hooked vendor=%@", kb.vendorName ?: @"-");
    [_router noteSource:RDInputSourceKeyboard available:YES name:kb.vendorName];
}

- (void)stop {
    GCKeyboard *kb = NSClassFromString(@"GCKeyboard") ? GCKeyboard.coalescedKeyboard : nil;
    kb.keyboardInput.keyChangedHandler = nil;
    if (_connectObs) [NSNotificationCenter.defaultCenter removeObserver:_connectObs];
    if (_disconnectObs) [NSNotificationCenter.defaultCenter removeObserver:_disconnectObs];
    _connectObs = _disconnectObs = nil;
    DLogI(DLCatInput, @"keyboard stop keys=%lu", (unsigned long)_n);
}

@end
