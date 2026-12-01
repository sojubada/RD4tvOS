#import "RDGamepad.h"
#import "RDInputRouter.h"
#import "DiagLog.h"

#import <GameController/GameController.h>

@implementation RDGamepad {
    __weak RDInputRouter *_router;
    id _connectObs, _disconnectObs;
    RDButtonMask _buttons;
    NSUInteger _n;
}

- (instancetype)initWithRouter:(RDInputRouter *)router {
    if ((self = [super init])) {
        _router = router;
        _cursorFallbackEnabled = YES;
    }
    return self;
}

- (BOOL)available { return GCController.controllers.count > 0; }

- (NSString *)statusLine {
    GCController *c = GCController.controllers.firstObject;
    if (!c) return @"컨트롤러 없음";
    return [NSString stringWithFormat:@"%@  입력 %lu",
            c.vendorName ?: @"컨트롤러", (unsigned long)_n];
}

- (void)start {
    __weak typeof(self) ws = self;
    _connectObs = [NSNotificationCenter.defaultCenter
        addObserverForName:GCControllerDidConnectNotification object:nil
                     queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification *n) { [ws _hook:n.object]; }];
    _disconnectObs = [NSNotificationCenter.defaultCenter
        addObserverForName:GCControllerDidDisconnectNotification object:nil
                     queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification *n) {
        __strong typeof(ws) s = ws;
        if (!s) return;
        [s->_router applyStickX:0 y:0];
        DLogW(DLCatInput, @"gamepad disconnected");
        [s->_router noteSource:RDInputSourceGamepad available:NO name:nil];
    }];
    for (GCController *c in GCController.controllers) [self _hook:c];
    [GCController startWirelessControllerDiscoveryWithCompletionHandler:^{}];
}

- (void)_hook:(GCController *)c {
    if (!c) return;
    __weak typeof(self) ws = self;

    GCExtendedGamepad *g = c.extendedGamepad;
    if (g) {
        g.leftThumbstick.valueChangedHandler =
            ^(GCControllerDirectionPad *pad, float x, float y) {
            __strong typeof(ws) s = ws;
            if (!s || !s->_cursorFallbackEnabled) return;
            s->_n++;
            // GameController 의 y 는 위가 양수, 화면 좌표는 아래가 양수다.
            [s->_router applyStickX:x y:-y];
        };
        g.rightThumbstick.valueChangedHandler =
            ^(GCControllerDirectionPad *pad, float x, float y) {
            __strong typeof(ws) s = ws;
            if (!s) return;
            // 오른쪽 스틱 위아래는 휠로 쓴다. 문서를 읽을 때 편하다.
            static int acc = 0;
            acc += (int)(y * 3);
            if (abs(acc) >= 3) { [s->_router applyWheel:(acc > 0 ? 1 : -1) from:RDInputSourceGamepad]; acc = 0; }
        };
        g.buttonA.pressedChangedHandler =
            ^(GCControllerButtonInput *b, float v, BOOL pressed) {
            [ws _setButton:RDButtonLeft pressed:pressed];
        };
        g.buttonX.pressedChangedHandler =
            ^(GCControllerButtonInput *b, float v, BOOL pressed) {
            [ws _setButton:RDButtonRight pressed:pressed];
        };
        g.buttonY.pressedChangedHandler =
            ^(GCControllerButtonInput *b, float v, BOOL pressed) {
            [ws _setButton:RDButtonMiddle pressed:pressed];
        };
        DLogI(DLCatInput, @"gamepad hooked (extended) vendor=%@", c.vendorName ?: @"-");
        [_router noteSource:RDInputSourceGamepad available:YES name:c.vendorName];
        return;
    }

    GCMicroGamepad *m = c.microGamepad;
    if (m) {
        // 시리 리모컨. 터치면을 절대좌표가 아니라 방향 입력으로 쓴다.
        m.reportsAbsoluteDpadValues = NO;
        m.dpad.valueChangedHandler =
            ^(GCControllerDirectionPad *pad, float x, float y) {
            __strong typeof(ws) s = ws;
            if (!s || !s->_cursorFallbackEnabled) return;
            s->_n++;
            [s->_router applyStickX:x y:-y];
        };
        m.buttonA.pressedChangedHandler =
            ^(GCControllerButtonInput *b, float v, BOOL pressed) {
            [ws _setButton:RDButtonLeft pressed:pressed];
        };
        DLogI(DLCatInput, @"gamepad hooked (micro/siri) vendor=%@", c.vendorName ?: @"-");
        [_router noteSource:RDInputSourceGamepad available:YES name:c.vendorName];
    }
}

- (void)_setButton:(RDButtonMask)bit pressed:(BOOL)pressed {
    RDButtonMask m = _buttons;
    if (pressed) m |= bit; else m &= ~bit;
    if (m == _buttons) return;
    _buttons = m;
    _n++;
    [_router applyButtons:m from:RDInputSourceGamepad];
}

- (void)stop {
    if (_connectObs) [NSNotificationCenter.defaultCenter removeObserver:_connectObs];
    if (_disconnectObs) [NSNotificationCenter.defaultCenter removeObserver:_disconnectObs];
    _connectObs = _disconnectObs = nil;
    [_router applyStickX:0 y:0];
    DLogI(DLCatInput, @"gamepad stop n=%lu", (unsigned long)_n);
}

@end
