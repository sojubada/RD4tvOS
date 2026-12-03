#import "RDSessionViewController.h"
#import "RDHost.h"
#import "RDTheme.h"
#import "RDSession.h"
#import "RDRdpSession.h"
#import "RDVncSession.h"
#import "RDInputRouter.h"
#import "RDX1Mouse.h"
#import "RDKeyboard.h"
#import "RDGamepad.h"
#import "RDSettingsViewController.h"
#import "RDShots.h"
#import "DiagLog.h"

@interface RDSessionViewController () <RDSessionDelegate, RDInputRouterDelegate>
@end

@implementation RDSessionViewController {
    RDHost          *_host;
    id<RDSession>    _session;
    RDInputRouter   *_router;
    RDX1Mouse       *_mouse;
    RDKeyboard      *_keyboard;
    RDGamepad       *_gamepad;

    CALayer         *_screen;      // 원격 프레임
    CALayer         *_cursor;      // 포인터. 원격 모양을 받으면 그것으로 바뀐다
    CALayer         *_defaultCursor;
    RDCursorKind     _cursorKind;
    CGSize           _cursorPixelSize;   // 원격 픽셀 기준 크기
    CGPoint          _cursorHotspot;     // 원격 픽셀 기준
    UIView          *_overlay;     // 상태 표시
    UILabel         *_statusLabel;
    UILabel         *_inputLabel;
    UIActivityIndicatorView *_spinner;
    NSTimer         *_statusTimer;
    BOOL             _overlayPinned;
}

- (instancetype)initWithHost:(RDHost *)host {
    if ((self = [super init])) _host = host;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;

    _screen = [CALayer layer];
    _screen.contentsGravity = kCAGravityResizeAspect;
    _screen.magnificationFilter = kCAFilterLinear;
    _screen.minificationFilter = kCAFilterTrilinear;
    _screen.frame = self.view.bounds;
    [self.view.layer addSublayer:_screen];

    _defaultCursor = [self _makeCursorLayer];
    _cursor = _defaultCursor;
    _cursorKind = RDCursorKindDefault;
    [self.view.layer addSublayer:_cursor];

    [self _buildOverlay];

    // 입력 계층 — 세 입력을 모아 커서 하나로 만든다
    _router = [RDInputRouter new];
    _router.remoteSize = _host.effectiveSize;
    _router.delegate = self;
    [_router centerCursor];

    _mouse = [[RDX1Mouse alloc] initWithRouter:_router];
    _keyboard = [[RDKeyboard alloc] initWithRouter:_router];
    _gamepad = [[RDGamepad alloc] initWithRouter:_router];

    // 세션
    _session = (_host.proto == RDProtocolRDP)
        ? (id<RDSession>)[[RDRdpSession alloc] initWithHost:_host]
        : (id<RDSession>)[[RDVncSession alloc] initWithHost:_host];
    _session.delegate = self;
    _router.sink = _session;

    [_router start];
    [_mouse start];
    [_keyboard start];
    [_gamepad start];
    [_session connect];

    UITapGestureRecognizer *menu = [[UITapGestureRecognizer alloc]
        initWithTarget:self action:@selector(_menuPressed)];
    menu.allowedPressTypes = @[@(UIPressTypeMenu)];
    [self.view addGestureRecognizer:menu];

    UITapGestureRecognizer *pp = [[UITapGestureRecognizer alloc]
        initWithTarget:self action:@selector(_toggleOverlay)];
    pp.allowedPressTypes = @[@(UIPressTypePlayPause)];
    [self.view addGestureRecognizer:pp];

    _statusTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self
                                                  selector:@selector(_refreshStatus)
                                                  userInfo:nil repeats:YES];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    _screen.frame = self.view.bounds;
    [self _placeCursor:_router.cursor];
}

- (BOOL)prefersStatusBarHidden { return YES; }

// 포커스 엔진이 끼어들면 입력이 우리 쪽으로 오지 않는다. 포커스 대상을 두지 않는다.
- (NSArray<id<UIFocusEnvironment>> *)preferredFocusEnvironments { return @[]; }

// ---------------------------------------------------------------- 오버레이

- (void)_buildOverlay {
    _overlay = [UIView new];
    _overlay.backgroundColor = [UIColor colorWithWhite:0 alpha:0.72];
    _overlay.layer.cornerRadius = 16;
    _overlay.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_overlay];

    _statusLabel = [UILabel new];
    _statusLabel.font = RDTheme.rowTitleFont;
    _statusLabel.textColor = RDTheme.text;
    _statusLabel.text = @"접속 중…";

    _inputLabel = [UILabel new];
    _inputLabel.font = RDTheme.captionFont;
    _inputLabel.textColor = RDTheme.textDim;
    _inputLabel.numberOfLines = 0;

    _spinner = [[UIActivityIndicatorView alloc]
        initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    [_spinner startAnimating];

    UIStackView *sv = [[UIStackView alloc] initWithArrangedSubviews:@[_statusLabel, _inputLabel]];
    sv.axis = UILayoutConstraintAxisVertical;
    sv.spacing = 8;
    sv.translatesAutoresizingMaskIntoConstraints = NO;

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[_spinner, sv]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 24;
    row.alignment = UIStackViewAlignmentCenter;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [_overlay addSubview:row];

    [NSLayoutConstraint activateConstraints:@[
        [_overlay.leadingAnchor constraintEqualToAnchor:self.view.layoutMarginsGuide.leadingAnchor],
        [_overlay.topAnchor constraintEqualToAnchor:self.view.layoutMarginsGuide.topAnchor],
        [row.topAnchor constraintEqualToAnchor:_overlay.topAnchor constant:22],
        [row.bottomAnchor constraintEqualToAnchor:_overlay.bottomAnchor constant:-22],
        [row.leadingAnchor constraintEqualToAnchor:_overlay.leadingAnchor constant:32],
        [row.trailingAnchor constraintEqualToAnchor:_overlay.trailingAnchor constant:-32],
    ]];
}

- (void)_toggleOverlay {
    _overlayPinned = !_overlayPinned;
    [self _setOverlayHidden:!_overlayPinned];
}

- (void)_setOverlayHidden:(BOOL)hidden {
    if (_overlayPinned && hidden) return;
    [UIView animateWithDuration:0.25 animations:^{
        self->_overlay.alpha = hidden ? 0 : 1;
    }];
}

- (void)_refreshStatus {
    NSMutableArray *parts = [NSMutableArray array];
    [parts addObject:[NSString stringWithFormat:@"마우스 %@", _mouse.statusLine]];
    [parts addObject:[NSString stringWithFormat:@"키보드 %@", _keyboard.statusLine]];
    [parts addObject:[NSString stringWithFormat:@"컨트롤러 %@", _gamepad.statusLine]];
    if (_session) [parts addObject:_session.statusLine];
    _inputLabel.text = [parts componentsJoinedByString:@"\n"];
}

// ---------------------------------------------------------------- 커서

// 원격이 보낸 커서는 원격 픽셀 크기 그대로면 3m 거리에서 너무 작다.
// 비례 확대만 한다 — 핫스팟은 anchorPoint 로 비율로 주므로 클릭 지점은 정확히 유지된다.
static const CGFloat kRemoteCursorZoom = 1.6;

- (CALayer *)_makeCursorLayer {
    // 처음엔 36x56 으로 그렸는데 실사용에서 너무 크고 하얬다. 데스크톱 커서보다는
    // 커야 하지만(3m 거리) 화면을 가려서는 안 된다. 테두리를 또렷하게 해서
    // 크기 대신 대비로 보이게 한다.
    const CGFloat w = 22, h = 34;
    CAShapeLayer *l = [CAShapeLayer layer];
    UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(0, 0)];
    [p addLineToPoint:CGPointMake(0, h)];
    [p addLineToPoint:CGPointMake(w * 0.30, h * 0.74)];
    [p addLineToPoint:CGPointMake(w * 0.50, h * 1.02)];
    [p addLineToPoint:CGPointMake(w * 0.70, h * 0.92)];
    [p addLineToPoint:CGPointMake(w * 0.50, h * 0.64)];
    [p addLineToPoint:CGPointMake(w, h * 0.62)];
    [p closePath];
    l.path = p.CGPath;
    // 순백 대신 아주 옅은 청록을 섞는다. 흰 배경(문서·탐색기) 위에서 덜 눈부시고
    // 어두운 배경에서는 그대로 잘 보인다.
    l.fillColor = [UIColor colorWithRed:0.95 green:0.98 blue:1.0 alpha:1].CGColor;
    l.strokeColor = [UIColor colorWithWhite:0.06 alpha:0.95].CGColor;
    l.lineWidth = 2;
    l.lineJoin = kCALineJoinRound;
    l.shadowColor = UIColor.blackColor.CGColor;
    l.shadowOpacity = 0.45;
    l.shadowRadius = 3;
    l.shadowOffset = CGSizeMake(0.5, 1.5);
    l.bounds = CGRectMake(0, 0, w + 8, h + 8);
    // 이 화살표는 경로의 (0,0) 이 뾰족한 끝이다. 그 점이 클릭 지점이므로
    // anchorPoint 를 (0,0) 으로 둔다. 그림의 왼쪽 위를 쓰는 것과 우연히 같지만
    // 이유가 다르다 — 원격 모양에서는 핫스팟을 따로 받아 쓴다.
    l.anchorPoint = CGPointZero;
    return l;
}

- (void)session:(id<RDSession>)s didChangeCursorKind:(RDCursorKind)kind
          image:(CGImageRef)image hotspot:(CGPoint)hotspot {
    _cursorKind = kind;

    if (kind == RDCursorKindHidden) {
        _cursor.hidden = YES;
        return;
    }
    if (kind == RDCursorKindDefault || !image) {
        if (_cursor != _defaultCursor) {
            [_cursor removeFromSuperlayer];
            _cursor = _defaultCursor;
            [self.view.layer addSublayer:_cursor];
        }
        _cursor.hidden = NO;
        _cursorPixelSize = CGSizeZero;
        [self _placeCursor:_router.cursor];
        return;
    }

    // 원격 모양. 새 레이어로 갈아 끼운다.
    CGFloat w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    if (w < 1 || h < 1) return;
    CALayer *l = [CALayer layer];
    l.contents = (__bridge id)image;
    l.magnificationFilter = kCAFilterNearest;   // 커서는 또렷한 편이 낫다
    l.bounds = CGRectMake(0, 0, w, h);
    // 핫스팟을 비율로 준다. 레이어를 키워도 클릭 지점이 따라 움직이지 않는다.
    l.anchorPoint = CGPointMake(w > 0 ? hotspot.x / w : 0,
                                h > 0 ? hotspot.y / h : 0);
    l.shadowColor = UIColor.blackColor.CGColor;
    l.shadowOpacity = 0.35;
    l.shadowRadius = 3;
    l.shadowOffset = CGSizeMake(0.5, 1.5);

    [_cursor removeFromSuperlayer];
    _cursor = l;
    [self.view.layer addSublayer:_cursor];
    _cursorPixelSize = CGSizeMake(w, h);
    _cursorHotspot = hotspot;
    [self _placeCursor:_router.cursor];
}

/// 원격 좌표를 화면 좌표로 옮긴다. _screen 은 aspect-fit 이므로 레터박스를 감안한다.
- (void)_placeCursor:(CGPoint)remote {
    CGSize r = _session ? _session.remoteSize : _host.effectiveSize;
    if (r.width < 1 || r.height < 1) return;
    CGRect b = self.view.bounds;
    CGFloat scale = MIN(b.size.width / r.width, b.size.height / r.height);
    CGFloat ox = (b.size.width - r.width * scale) / 2.0;
    CGFloat oy = (b.size.height - r.height * scale) / 2.0;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (_cursorPixelSize.width > 0) {
        // 원격 픽셀 크기를 화면 배율에 맞추고, 너무 작아지지 않게 조금 키운다.
        CGFloat z = scale * kRemoteCursorZoom;
        _cursor.bounds = CGRectMake(0, 0, _cursorPixelSize.width * z,
                                    _cursorPixelSize.height * z);
    }
    _cursor.position = CGPointMake(ox + remote.x * scale, oy + remote.y * scale);
    [CATransaction commit];
}

- (void)inputRouterCursorDidMove:(CGPoint)remotePoint {
    [self _placeCursor:remotePoint];
}

- (void)inputRouterSource:(RDInputSource)source available:(BOOL)available
                     name:(NSString *)name {
    [self _refreshStatus];
    // 중계기가 붙으면 스틱 커서 폴백을 끈다. 둘이 겹치면 커서가 떤다.
    if (source == RDInputSourceX1) {
        _gamepad.cursorFallbackEnabled = !available;
    }
}

// ---------------------------------------------------------------- 세션

- (void)session:(id<RDSession>)s didChangeState:(RDSessionState)state
         detail:(NSString *)detail {
    switch (state) {
    case RDSessionConnecting:
        _statusLabel.text = [NSString stringWithFormat:@"%@ 에 접속 중…", _host.hostname];
        break;
    case RDSessionAuthenticating:
        _statusLabel.text = @"인증 중…";
        break;
    case RDSessionConnected: {
        _statusLabel.text = @"연결됨";
        [_spinner stopAnimating];
        _router.remoteSize = s.remoteSize;
        [_router centerCursor];
        // 3초 뒤 오버레이를 접는다. 화면을 가리지 않게.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [self _setOverlayHidden:YES];
        });
        break;
    }
    case RDSessionDisconnected:
        _statusLabel.text = @"연결이 끊어졌습니다";
        [self _setOverlayHidden:NO];
        break;
    case RDSessionFailed:
        [_spinner stopAnimating];
        _statusLabel.text = detail ?: @"실패";
        [self _setOverlayHidden:NO];
        break;
    default: break;
    }
    [self _refreshStatus];
}

- (void)session:(id<RDSession>)s didProduceFrame:(CGImageRef)image size:(CGSize)size {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _screen.contents = (__bridge id)image;
    [CATransaction commit];
}

- (void)session:(id<RDSession>)s didFailWithMessage:(NSString *)message code:(NSInteger)code {
    [self _fatal:message];
}

- (void)_fatal:(NSString *)message {
    UIAlertController *a = [UIAlertController
        alertControllerWithTitle:@"연결하지 못했습니다"
                         message:[NSString stringWithFormat:@"%@\n\n자세한 원인은 진단 화면의 로그에 남아 있습니다.", message]
                  preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"돌아가기"
                                          style:UIAlertActionStyleDefault
                                        handler:^(UIAlertAction *_) {
        [self _close];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

// ---------------------------------------------------------------- 종료

- (void)_menuPressed {
    UIAlertController *a = [UIAlertController
        alertControllerWithTitle:@"세션을 끝낼까요?"
                         message:@"원격 PC 의 세션은 서버 설정에 따라 유지되거나 로그오프됩니다."
                  preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"끝내기"
                                          style:UIAlertActionStyleDestructive
                                        handler:^(UIAlertAction *_) { [self _close]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"마우스 설정"
                                          style:UIAlertActionStyleDefault
                                        handler:^(UIAlertAction *_) {
        RDSettingsViewController *vc = [RDSettingsViewController new];
        [vc attachRouter:self->_router mouse:self->_mouse];
        [self presentViewController:vc animated:YES completion:nil];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"계속"
                                          style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

/// 세션에서 나올 때 마지막 원격 화면을 미리보기로 남긴다.
/// _screen.contents 가 이미 그 CGImage 를 쥐고 있으므로 프레임을 따로 붙들어
/// 둘 필요가 없다 — 매 프레임 retain 하면 그것만으로 메모리가 움직인다.
- (void)_captureShot {
    id contents = _screen.contents;
    if (!contents) { DLogW(DLCatStorage, @"shot 없음 — 받은 프레임이 없다"); return; }
    if (CFGetTypeID((CFTypeRef)contents) != CGImageGetTypeID()) return;
    [RDShots saveShot:(__bridge CGImageRef)contents forHostUUID:_host.uuid];
}

- (void)_close {
    [self _captureShot];
    [_statusTimer invalidate];
    _statusTimer = nil;
    [_session disconnect];
    [_router stop];
    [_mouse stop];
    [_keyboard stop];
    [_gamepad stop];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)dealloc {
    [_statusTimer invalidate];
}

@end
