#import "RDHostListViewController.h"
#import "RDHostEditViewController.h"
#import "RDSessionViewController.h"
#import "RDContactCell.h"
#import "RDSonarView.h"
#import "DiagViewController.h"
#import "RDHost.h"
#import "RDTheme.h"
#import "DiagLog.h"

@interface RDHostListViewController () <UITableViewDataSource, UITableViewDelegate>
@end

@implementation RDHostListViewController {
    RDSonarView *_sonar;
    UITableView *_table;
    NSArray<RDHost *> *_hosts;
    UILabel     *_emptyTitle;
    UILabel     *_emptyBody;
    UILabel     *_hereLabel;
    UILabel     *_hint;
    NSIndexPath *_focused;
    UIButton    *_add;
    // 표와 '여기' 라벨의 가로 위치는 소나 원점(화면 폭의 14%)에 맞춰 계산한다.
    // 오토레이아웃과 프레임 지정을 섞지 않는다 — 상수만 레이아웃 시점에 바꾼다.
    NSLayoutConstraint *_tableLeading;
    NSLayoutConstraint *_emptyLeading;
    NSLayoutConstraint *_hereLeading;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = RDTheme.background;

    // 배경이자 이 화면의 유일한 모션. 원점에서 링이 퍼진다.
    _sonar = [[RDSonarView alloc] initWithFrame:self.view.bounds];
    _sonar.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_sonar];

    // '여기' — 원점 바로 아래에 붙는 라벨. 애플TV 가 서 있는 자리다.
    _hereLabel = [UILabel new];
    _hereLabel.text = @"여기";
    _hereLabel.font = RDTheme.monoSmallFont;
    _hereLabel.textColor = [RDTheme.signal colorWithAlphaComponent:0.85];
    _hereLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_hereLabel];

    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _table.backgroundColor = UIColor.clearColor;
    _table.dataSource = self;
    _table.delegate = self;
    _table.rowHeight = 132;
    _table.showsVerticalScrollIndicator = NO;
    // 포커스가 카드를 1.03배로 키우므로 잘리지 않게 여백을 준다.
    _table.clipsToBounds = NO;
    [_table registerClass:RDContactCell.class forCellReuseIdentifier:RDContactCell.reuseId];
    _table.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_table];

    _emptyTitle = [UILabel new];
    _emptyTitle.text = @"아직 아무것도 잡히지 않았습니다";
    _emptyTitle.font = RDTheme.rowTitleFont;
    _emptyTitle.textColor = RDTheme.text;
    _emptyTitle.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_emptyTitle];

    _emptyBody = [UILabel new];
    _emptyBody.text = @"‘새 연결’ 에서 컴퓨터의 주소와 계정을 넣으십시오.\n"
                       "윈도우는 원격 데스크톱을, 맥은 화면 공유를 켜 두어야 합니다.";
    _emptyBody.numberOfLines = 0;
    _emptyBody.font = RDTheme.bodyFont;
    _emptyBody.textColor = RDTheme.textDim;
    _emptyBody.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_emptyBody];

    _add = [self _button:@"새 연결"  action:@selector(_add)];
    UIButton *diag = [self _button:@"진단" action:@selector(_diag)];
    UIStackView *bar = [[UIStackView alloc] initWithArrangedSubviews:@[_add, diag]];
    bar.axis = UILayoutConstraintAxisHorizontal;
    bar.spacing = 32;
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:bar];

    // 앱 이름은 아래로 내린다. 이 화면의 주인공은 기기이지 앱 이름이 아니다.
    UILabel *wordmark = [UILabel new];
    wordmark.text = @"원격 데스크탑";
    wordmark.font = [UIFont systemFontOfSize:26 weight:UIFontWeightSemibold];
    wordmark.textColor = [RDTheme.textDim colorWithAlphaComponent:0.85];
    wordmark.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:wordmark];

    _hint = [UILabel new];
    _hint.font = RDTheme.captionFont;
    _hint.textColor = [RDTheme.textDim colorWithAlphaComponent:0.9];
    _hint.textAlignment = NSTextAlignmentRight;
    _hint.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_hint];

    UILayoutGuide *g = self.view.layoutMarginsGuide;
    // 원점은 소나 뷰에서 (0.14w, 0.5h) 다. 라벨을 그 바로 아래에 둔다.
    _hereLeading = [_hereLabel.leadingAnchor
        constraintEqualToAnchor:self.view.leadingAnchor constant:0];
    _tableLeading = [_table.leadingAnchor
        constraintEqualToAnchor:self.view.leadingAnchor constant:0];
    _emptyLeading = [_emptyTitle.leadingAnchor
        constraintEqualToAnchor:self.view.leadingAnchor constant:0];

    [NSLayoutConstraint activateConstraints:@[
        _hereLeading,
        [_hereLabel.topAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:26],

        _tableLeading,
        [_table.trailingAnchor constraintEqualToAnchor:g.trailingAnchor],
        [_table.topAnchor constraintEqualToAnchor:g.topAnchor constant:40],
        [_table.bottomAnchor constraintEqualToAnchor:bar.topAnchor constant:-36],

        _emptyLeading,
        [_emptyTitle.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:-40],
        [_emptyBody.leadingAnchor constraintEqualToAnchor:_emptyTitle.leadingAnchor],
        [_emptyBody.topAnchor constraintEqualToAnchor:_emptyTitle.bottomAnchor constant:14],
        [_emptyBody.trailingAnchor constraintLessThanOrEqualToAnchor:g.trailingAnchor],

        [bar.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],
        [bar.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-16],

        [wordmark.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],
        [wordmark.bottomAnchor constraintEqualToAnchor:bar.topAnchor constant:-18],

        [_hint.trailingAnchor constraintEqualToAnchor:g.trailingAnchor],
        [_hint.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
    ]];

    UITapGestureRecognizer *pp = [[UITapGestureRecognizer alloc]
        initWithTarget:self action:@selector(_editFocused)];
    pp.allowedPressTypes = @[@(UIPressTypePlayPause)];
    [self.view addGestureRecognizer:pp];

    DLogI(DLCatUI, @"host list 화면 진입");
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    // 표는 소나 원점(폭의 14%)보다 오른쪽에서 시작한다. 링이 카드 뒤를 지나간다.
    CGFloat w = self.view.bounds.size.width;
    _tableLeading.constant = w * 0.235;
    _emptyLeading.constant = w * 0.235;
    _hereLeading.constant = w * 0.14 - 18;
}

- (UIButton *)_button:(NSString *)t action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:t forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:30 weight:UIFontWeightSemibold];
    [b addTarget:self action:sel forControlEvents:UIControlEventPrimaryActionTriggered];
    return b;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self _reload];
}

- (void)_reload {
    _hosts = [RDHostStore allHosts];
    BOOL empty = (_hosts.count == 0);
    _table.hidden = empty;
    _emptyTitle.hidden = !empty;
    _emptyBody.hidden = !empty;
    _hint.text = empty ? @"" : @"재생/일시정지 버튼을 누르면 선택한 연결을 편집합니다";
    [_table reloadData];
    [self setNeedsFocusUpdate];
    [self updateFocusIfNeeded];
}

- (void)_add {
    RDHostEditViewController *vc = [[RDHostEditViewController alloc] initWithHost:nil];
    [self presentViewController:vc animated:YES completion:nil];
}

- (void)_diag {
    [self presentViewController:[DiagViewController new] animated:YES completion:nil];
}

// ---------------------------------------------------------------- table

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    return _hosts.count;
}

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    RDContactCell *c = [t dequeueReusableCellWithIdentifier:RDContactCell.reuseId
                                               forIndexPath:ip];
    [c applyHost:_hosts[ip.row]];
    return c;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    if (ip.row >= (NSInteger)_hosts.count) return;
    RDHost *h = _hosts[ip.row];
    DLogI(DLCatUI, @"connect 선택 host=%@", h.name);
    _sonar.searching = YES;
    RDSessionViewController *vc = [[RDSessionViewController alloc] initWithHost:h];
    vc.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:vc animated:YES completion:^{
        self->_sonar.searching = NO;
    }];
}

- (void)tableView:(UITableView *)tableView
didUpdateFocusInContext:(UITableViewFocusUpdateContext *)context
withAnimationCoordinator:(UIFocusAnimationCoordinator *)coordinator {
    _focused = context.nextFocusedIndexPath;
}

- (void)_editFocused {
    if (!_focused || _focused.row >= (NSInteger)_hosts.count) return;
    RDHost *h = _hosts[_focused.row];
    UIAlertController *a = [UIAlertController
        alertControllerWithTitle:h.name
                         message:[NSString stringWithFormat:@"%@:%u", h.hostname,
                                  h.effectivePort]
                  preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"편집"
                                          style:UIAlertActionStyleDefault
                                        handler:^(UIAlertAction *_) {
        RDHostEditViewController *vc = [[RDHostEditViewController alloc] initWithHost:h];
        [self presentViewController:vc animated:YES completion:nil];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"삭제"
                                          style:UIAlertActionStyleDestructive
                                        handler:^(UIAlertAction *_) {
        DLogW(DLCatUI, @"host 삭제 %@", h.name);
        [RDHostStore remove:h];
        [self _reload];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"취소"
                                          style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (NSArray<id<UIFocusEnvironment>> *)preferredFocusEnvironments {
    return _hosts.count ? @[_table] : @[_add];
}

@end
