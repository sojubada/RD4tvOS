#import "RDSettingsViewController.h"
#import "RDSettings.h"
#import "RDTheme.h"
#import "RDInputRouter.h"
#import "RDX1Mouse.h"
#import "DiagLog.h"

// 속도는 기기마다 체감이 크게 다르다. 1679 는 1800 DPI 라 1.0 이면 너무 빠르다.
// 기본 0.4 는 Moonlight 의 나눗수 2.5 와 같은 값이다.
@implementation RDSettingsViewController {
    UISlider *_speed;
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

    _speed = [UISlider new];
    _speed.minimumValue = 0.1;
    _speed.maximumValue = 2.0;
    _speed.value = RDSettings.shared.mouseSpeed;
    _speed.minimumTrackTintColor = RDTheme.signal;
    [_speed addTarget:self action:@selector(_speedChanged)
     forControlEvents:UIControlEventValueChanged];

    _speedValue = [UILabel new];
    _speedValue.font = RDTheme.monoFont;
    _speedValue.textColor = RDTheme.signal;
    [_speedValue.widthAnchor constraintEqualToConstant:120].active = YES;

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
        [self _row:@"커서 속도" control:_speed trailing:_speedValue],
        [self _row:@"마우스 사용" control:_enabled trailing:nil],
        [self _row:@"가속" control:_accel trailing:nil],
        [self _row:@"중계기" control:_status trailing:nil],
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

- (UIView *)_row:(NSString *)label control:(UIView *)control
        trailing:(UIView *)trailing {
    UILabel *l = [UILabel new];
    l.text = label;
    l.font = RDTheme.bodyFont;
    l.textColor = RDTheme.textDim;
    [l.widthAnchor constraintEqualToConstant:280].active = YES;
    NSMutableArray *views = [NSMutableArray arrayWithObjects:l, control, nil];
    if (trailing) [views addObject:trailing];
    UIStackView *sv = [[UIStackView alloc] initWithArrangedSubviews:views];
    sv.axis = UILayoutConstraintAxisHorizontal;
    sv.spacing = 28;
    sv.alignment = UIStackViewAlignmentCenter;
    return sv;
}

/// 목록 화면이 넘겨 준다. 연결 상태를 그대로 보여 주기 위해서다.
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

- (void)_speedChanged {
    // 0.1 단위로 맞춘다. 슬라이더는 연속이지만 값은 눈금에 떨어져야 읽기 쉽다.
    CGFloat v = round(_speed.value * 10.0) / 10.0;
    RDSettings.shared.mouseSpeed = v;
    _speed.value = RDSettings.shared.mouseSpeed;
    [self _updateLabels];
}

- (void)_enabledChanged {
    RDSettings.shared.mouseEnabled = (_enabled.selectedSegmentIndex == 0);
}

- (void)_accelChanged {
    RDSettings.shared.mouseAcceleration = (_accel.selectedSegmentIndex == 0);
}

- (void)_close { [self dismissViewControllerAnimated:YES completion:nil]; }

@end
