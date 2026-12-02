#import "RDSettingsViewController.h"
#import "RDSettings.h"
#import "RDTheme.h"
#import "RDInputRouter.h"
#import "RDX1Mouse.h"
#import "DiagLog.h"

// 속도는 기기마다 체감이 크게 다르다. 1679 는 1800 DPI 라 1.0 이면 너무 빠르다.
// 기본 0.4 는 Moonlight 의 나눗수 2.5 와 같은 값이다.
@implementation RDSettingsViewController {
    UILabel  *_speedValue;
    UISegmentedControl *_enabled, *_accel;
    UILabel  *_status;
    RDInputRouter *_router;
    RDX1Mouse *_mouse;
    NSTimer  *_timer;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = RDTheme.background;

    UILabel *title = [UILabel new];
    title.text = @"마우스 설정";
    title.font = RDTheme.titleFont;
    title.textColor = RDTheme.text;

    // tvOS 에는 UISlider 가 없다. 리모컨으로는 연속 조절이 어차피 어려우니
    // 0.1 단위 − / 값 / + 가 더 맞다. 포커스가 버튼에 머물러 연타도 쉽다.
    _speedValue = [UILabel new];
    _speedValue.font = RDTheme.monoFont;
    _speedValue.textColor = RDTheme.signal;
    _speedValue.textAlignment = NSTextAlignmentCenter;
    [_speedValue.widthAnchor constraintEqualToConstant:140].active = YES;

    UIButton *down = [self _stepButton:@"−" action:@selector(_speedDown)];
    UIButton *up   = [self _stepButton:@"+" action:@selector(_speedUp)];
    UIStackView *speedRow =
        [[UIStackView alloc] initWithArrangedSubviews:@[down, _speedValue, up]];
    speedRow.axis = UILayoutConstraintAxisHorizontal;
    speedRow.spacing = 12;
    speedRow.alignment = UIStackViewAlignmentCenter;

    _enabled = [[UISegmentedControl alloc] initWithItems:@[@"켬", @"끔"]];
    _enabled.selectedSegmentIndex = RDSettings.shared.mouseEnabled ? 0 : 1;
    [_enabled addTarget:self action:@selector(_enabledChanged)
       forControlEvents:UIControlEventValueChanged];

    _accel = [[UISegmentedControl alloc] initWithItems:@[@"켬", @"끔"]];
    _accel.selectedSegmentIndex = RDSettings.shared.mouseAcceleration ? 0 : 1;
    [_accel addTarget:self action:@selector(_accelChanged)
     forControlEvents:UIControlEventValueChanged];

    _status = [UILabel new];
    _status.font = RDTheme.bodyFont;
    _status.textColor = RDTheme.textDim;
    _status.numberOfLines = 0;

    UILabel *note = [UILabel new];
    note.numberOfLines = 0;
    note.font = RDTheme.captionFont;
    note.textColor = RDTheme.textDim;
    note.text = @"속도를 낮추면 천천히 움직일 때 더 정밀해집니다. "
                 "가속을 켜면 빠르게 휘두를 때 최대 3배까지 더 갑니다 — "
                 "넓은 화면을 가로지를 때 편합니다.";

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setTitle:@"닫기" forState:UIControlStateNormal];
    close.titleLabel.font = RDTheme.rowTitleFont;
    [close addTarget:self action:@selector(_close)
    forControlEvents:UIControlEventPrimaryActionTriggered];

    UIStackView *form = [[UIStackView alloc] initWithArrangedSubviews:@[
        title,
        [self _row:@"커서 속도" control:speedRow],
        [self _row:@"마우스 사용" control:_enabled],
        [self _row:@"가속" control:_accel],
        [self _row:@"중계기" control:_status],
        note,
        close,
    ]];
    form.axis = UILayoutConstraintAxisVertical;
    form.spacing = 28;
    form.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:form];

    UILayoutGuide *g = self.view.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [form.topAnchor constraintEqualToAnchor:g.topAnchor constant:40],
        [form.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],
        [form.trailingAnchor constraintEqualToAnchor:g.trailingAnchor],
    ]];

    [self _updateLabels];
}

- (UIButton *)_stepButton:(NSString *)title action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = RDTheme.rowTitleFont;
    [b addTarget:self action:sel forControlEvents:UIControlEventPrimaryActionTriggered];
    [b.widthAnchor constraintEqualToConstant:90].active = YES;
    return b;
}

- (UIView *)_row:(NSString *)label control:(UIView *)control {
    UILabel *l = [UILabel new];
    l.text = label;
    l.font = RDTheme.bodyFont;
    l.textColor = RDTheme.textDim;
    [l.widthAnchor constraintEqualToConstant:280].active = YES;
    UIStackView *sv = [[UIStackView alloc] initWithArrangedSubviews:@[l, control]];
    sv.axis = UILayoutConstraintAxisHorizontal;
    sv.spacing = 28;
    sv.alignment = UIStackViewAlignmentCenter;
    return sv;
}

/// 세션에서 열 때 넘기면 연결 상태를 그대로 보여 준다.
- (void)attachRouter:(RDInputRouter *)router mouse:(RDX1Mouse *)mouse {
    _router = router;
    _mouse = mouse;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _timer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self
                                            selector:@selector(_updateLabels)
                                            userInfo:nil repeats:YES];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_timer invalidate];
    _timer = nil;
}

- (void)_updateLabels {
    _speedValue.text = [NSString stringWithFormat:@"%.1f", RDSettings.shared.mouseSpeed];
    _status.text = _mouse ? _mouse.statusLine
                          : @"세션을 열면 연결 상태가 여기 표시됩니다";
}

- (void)_nudgeSpeed:(CGFloat)step {
    // 0.1 단위. RDSettings 가 0.1~2.0 으로 잘라 주므로 여기서 또 자르지 않는다.
    CGFloat v = round((RDSettings.shared.mouseSpeed + step) * 10.0) / 10.0;
    RDSettings.shared.mouseSpeed = v;
    [self _updateLabels];
    DLogI(DLCatUI, @"settings speed=%.1f", (double)RDSettings.shared.mouseSpeed);
}

- (void)_speedDown { [self _nudgeSpeed:-0.1]; }
- (void)_speedUp   { [self _nudgeSpeed:+0.1]; }

- (void)_enabledChanged {
    RDSettings.shared.mouseEnabled = (_enabled.selectedSegmentIndex == 0);
    DLogI(DLCatUI, @"settings mouseEnabled=%d", RDSettings.shared.mouseEnabled);
}

- (void)_accelChanged {
    RDSettings.shared.mouseAcceleration = (_accel.selectedSegmentIndex == 0);
    DLogI(DLCatUI, @"settings accel=%d", RDSettings.shared.mouseAcceleration);
}

- (void)_close { [self dismissViewControllerAnimated:YES completion:nil]; }

@end
