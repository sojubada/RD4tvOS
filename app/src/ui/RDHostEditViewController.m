#import "RDHostEditViewController.h"
#import "RDHost.h"
#import "RDTheme.h"
#import "DiagLog.h"

@interface RDHostEditViewController () <UITextFieldDelegate>
@end

@implementation RDHostEditViewController {
    RDHost *_host;
    BOOL _isNew;
    UITextField *_name, *_hostname, *_port, *_user, *_domain, *_pass;
    UISegmentedControl *_proto, *_security, *_res, *_audio;
    UILabel *_hint;
}

- (instancetype)initWithHost:(RDHost *)host {
    if ((self = [super init])) {
        _isNew = (host == nil);
        _host = host ? [host copy] : [RDHost newHost];
    }
    return self;
}

- (UITextField *)_field:(NSString *)placeholder value:(NSString *)value
               keyboard:(UIKeyboardType)kt secure:(BOOL)secure {
    UITextField *f = [UITextField new];
    f.placeholder = placeholder;
    f.text = value;
    f.font = RDTheme.bodyFont;
    f.textColor = RDTheme.text;
    f.keyboardType = kt;
    f.secureTextEntry = secure;
    f.autocapitalizationType = UITextAutocapitalizationTypeNone;
    f.autocorrectionType = UITextAutocorrectionTypeNo;
    f.backgroundColor = RDTheme.surface;
    f.borderStyle = UITextBorderStyleRoundedRect;
    f.delegate = self;
    return f;
}

- (UIView *)_row:(NSString *)label control:(UIView *)control {
    UILabel *l = [UILabel new];
    l.text = label;
    l.font = RDTheme.captionFont;
    l.textColor = RDTheme.textDim;
    [l setContentHuggingPriority:UILayoutPriorityRequired
                         forAxis:UILayoutConstraintAxisHorizontal];
    [l.widthAnchor constraintEqualToConstant:260].active = YES;
    UIStackView *sv = [[UIStackView alloc] initWithArrangedSubviews:@[l, control]];
    sv.axis = UILayoutConstraintAxisHorizontal;
    sv.spacing = 24;
    sv.alignment = UIStackViewAlignmentCenter;
    return sv;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = RDTheme.background;

    UILabel *title = [UILabel new];
    title.text = _isNew ? @"새 연결" : @"연결 편집";
    title.font = RDTheme.titleFont;
    title.textColor = RDTheme.text;

    _name = [self _field:@"거실 PC" value:_host.name keyboard:UIKeyboardTypeDefault secure:NO];
    _hostname = [self _field:@"192.168.0.10" value:_host.hostname
                    keyboard:UIKeyboardTypeURL secure:NO];
    _port = [self _field:@"비우면 기본값"
                   value:_host.port ? @(_host.port).stringValue : @""
                keyboard:UIKeyboardTypeNumberPad secure:NO];
    _user = [self _field:@"계정" value:_host.username keyboard:UIKeyboardTypeDefault secure:NO];
    _domain = [self _field:@"없으면 비움" value:_host.domain
                  keyboard:UIKeyboardTypeDefault secure:NO];
    _pass = [self _field:@"비밀번호" value:[_host loadPassword] ?: @""
                keyboard:UIKeyboardTypeDefault secure:YES];

    _proto = [[UISegmentedControl alloc] initWithItems:@[@"윈도우 (RDP)", @"맥 (VNC)"]];
    _proto.selectedSegmentIndex = (_host.proto == RDProtocolVNC) ? 1 : 0;

    _security = [[UISegmentedControl alloc] initWithItems:@[@"자동", @"NLA", @"TLS", @"RDP"]];
    _security.selectedSegmentIndex = _host.security;

    _res = [[UISegmentedControl alloc] initWithItems:@[@"1280×720", @"1920×1080", @"2560×1440"]];
    _res.selectedSegmentIndex = (_host.width >= 2560) ? 2 : (_host.width >= 1920 ? 1 : 0);

    _audio = [[UISegmentedControl alloc] initWithItems:@[@"켬", @"끔"]];
    _audio.selectedSegmentIndex = _host.audio ? 0 : 1;

    _hint = [UILabel new];
    _hint.numberOfLines = 0;
    _hint.font = RDTheme.captionFont;
    _hint.textColor = RDTheme.textDim;
    _hint.text = @"비밀번호는 이 애플TV 의 키체인에만 저장됩니다.\n"
                  "윈도우(RDP)는 기본 3389, 맥(VNC)은 5900 입니다. 포트를 비우면 기본값을 씁니다.\n"
                  "맥은 시스템 설정 → 일반 → 공유 → 화면 공유를 켜 두어야 합니다. "
                  "계정·비밀번호로 붙으면 ARD 인증, ‘컴퓨터 설정…’ 에서 VNC 암호를 정했으면 "
                  "그 암호(8자까지)를 씁니다.";

    UIButton *save = [UIButton buttonWithType:UIButtonTypeSystem];
    [save setTitle:@"저장" forState:UIControlStateNormal];
    save.titleLabel.font = RDTheme.rowTitleFont;
    [save addTarget:self action:@selector(_save)
   forControlEvents:UIControlEventPrimaryActionTriggered];

    UIButton *cancel = [UIButton buttonWithType:UIButtonTypeSystem];
    [cancel setTitle:@"취소" forState:UIControlStateNormal];
    cancel.titleLabel.font = RDTheme.rowTitleFont;
    [cancel addTarget:self action:@selector(_cancel)
     forControlEvents:UIControlEventPrimaryActionTriggered];

    UIStackView *buttons = [[UIStackView alloc] initWithArrangedSubviews:@[save, cancel]];
    buttons.axis = UILayoutConstraintAxisHorizontal;
    buttons.spacing = 48;

    UIStackView *form = [[UIStackView alloc] initWithArrangedSubviews:@[
        title,
        [self _row:@"이름" control:_name],
        [self _row:@"종류" control:_proto],
        [self _row:@"주소" control:_hostname],
        [self _row:@"포트" control:_port],
        [self _row:@"계정" control:_user],
        [self _row:@"도메인" control:_domain],
        [self _row:@"비밀번호" control:_pass],
        [self _row:@"보안" control:_security],
        [self _row:@"해상도" control:_res],
        [self _row:@"소리" control:_audio],
        _hint,
        buttons,
    ]];
    form.axis = UILayoutConstraintAxisVertical;
    form.spacing = 22;
    form.translatesAutoresizingMaskIntoConstraints = NO;

    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:form];
    [self.view addSubview:scroll];

    UILayoutGuide *g = self.view.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:g.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:g.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:g.bottomAnchor],
        [form.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:20],
        [form.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
        [form.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [form.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-20],
        [form.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
    ]];
}

- (void)_cancel {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)_save {
    NSString *hostname = [_hostname.text stringByTrimmingCharactersInSet:
                          NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (hostname.length == 0) {
        [self _alert:@"주소를 넣으십시오" message:@"예: 192.168.0.10"];
        return;
    }
    _host.name = _name.text.length ? _name.text : hostname;
    _host.hostname = hostname;
    _host.port = (uint16_t)_port.text.intValue;
    _host.username = _user.text ?: @"";
    _host.domain = _domain.text ?: @"";
    _host.proto = (_proto.selectedSegmentIndex == 1) ? RDProtocolVNC : RDProtocolRDP;
    _host.security = (RDSecurity)_security.selectedSegmentIndex;
    switch (_res.selectedSegmentIndex) {
    case 0: _host.width = 1280; _host.height = 720; break;
    case 2: _host.width = 2560; _host.height = 1440; break;
    default: _host.width = 1920; _host.height = 1080; break;
    }
    _host.audio = (_audio.selectedSegmentIndex == 0);
    [_host savePassword:_pass.text];
    [RDHostStore upsert:_host];
    DLogI(DLCatUI, @"host 저장 %@ %@:%u proto=%ld",
          _host.name, _host.hostname, _host.effectivePort, (long)_host.proto);
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)_alert:(NSString *)t message:(NSString *)m {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:t message:m
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"확인" style:UIAlertActionStyleDefault
                                        handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

@end
