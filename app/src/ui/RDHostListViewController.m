#import "RDHostListViewController.h"
#import "RDHostEditViewController.h"
#import "RDSessionViewController.h"
#import "RDContactCell.h"
#import "RDSonarView.h"
#import "DiagViewController.h"
#import "RDSettingsViewController.h"
#import "RDShots.h"
#import "RDHost.h"
#import "RDTheme.h"
#import "DiagLog.h"

// 화면 구성
//   위     : 기기 타일이 가로로 늘어선다
//   아래 가운데 : '여기' 원점. 링이 여기서 위로 퍼진다
//   아래 왼쪽  : 앱 이름과 동작 버튼
//   아래 오른쪽 : 편집 안내
@interface RDHostListViewController () <UICollectionViewDataSource, UICollectionViewDelegate>
@end

@implementation RDHostListViewController {
    RDSonarView      *_sonar;
    UICollectionView *_grid;
    NSArray<RDHost *> *_hosts;
    UILabel          *_emptyTitle;
    UILabel          *_emptyBody;
    UILabel          *_hereLabel;
    UILabel          *_hint;
    NSIndexPath      *_focused;
    UIButton         *_add;
    NSLayoutConstraint *_hereTop;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = RDTheme.background;

    // 배경 이미지 + 이 화면의 유일한 모션
    _sonar = [[RDSonarView alloc] initWithFrame:self.view.bounds];
    _sonar.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_sonar];

    UICollectionViewFlowLayout *fl = [UICollectionViewFlowLayout new];
    fl.scrollDirection = UICollectionViewScrollDirectionHorizontal;
    fl.itemSize = RDContactCell.tileSize;
    fl.minimumLineSpacing = 44;
    fl.minimumInteritemSpacing = 44;

    _grid = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:fl];
    _grid.backgroundColor = UIColor.clearColor;
    _grid.dataSource = self;
    _grid.delegate = self;
    _grid.showsHorizontalScrollIndicator = NO;
    // 포커스가 타일을 1.06배로 키운다. 잘리지 않게 여백을 둔다.
    _grid.clipsToBounds = NO;
    _grid.remembersLastFocusedIndexPath = YES;
    [_grid registerClass:RDContactCell.class
forCellWithReuseIdentifier:RDContactCell.reuseId];
    _grid.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_grid];

    _emptyTitle = [UILabel new];
    _emptyTitle.text = @"아직 아무것도 잡히지 않았습니다";
    _emptyTitle.font = [UIFont systemFontOfSize:42 weight:UIFontWeightSemibold];
    _emptyTitle.textColor = RDTheme.text;
    _emptyTitle.textAlignment = NSTextAlignmentCenter;
    _emptyTitle.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_emptyTitle];

    _emptyBody = [UILabel new];
    _emptyBody.text = @"‘새 연결’ 에서 컴퓨터의 주소와 계정을 넣으십시오.\n"
                       "윈도우는 원격 데스크톱을, 맥은 화면 공유를 켜 두어야 합니다.";
    _emptyBody.numberOfLines = 0;
    _emptyBody.textAlignment = NSTextAlignmentCenter;
    _emptyBody.font = RDTheme.bodyFont;
    _emptyBody.textColor = RDTheme.textDim;
    _emptyBody.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_emptyBody];

    _hereLabel = [UILabel new];
    _hereLabel.text = @"여기";
    _hereLabel.font = [UIFont monospacedSystemFontOfSize:21 weight:UIFontWeightMedium];
    _hereLabel.textColor = [RDTheme.signal colorWithAlphaComponent:0.9];
    _hereLabel.textAlignment = NSTextAlignmentCenter;
    _hereLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_hereLabel];

    _add = [self _button:@"새 연결"  action:@selector(_add)];
    UIButton *settings = [self _button:@"설정" action:@selector(_settings)];
    UIButton *diag = [self _button:@"진단" action:@selector(_diag)];
    UIStackView *bar = [[UIStackView alloc] initWithArrangedSubviews:@[_add, settings, diag]];
    bar.axis = UILayoutConstraintAxisHorizontal;
    bar.spacing = 32;
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:bar];

    // 앱 이름은 작게. 주인공은 기기이지 앱 이름이 아니다.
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
    _hereTop = [_hereLabel.topAnchor constraintEqualToAnchor:self.view.topAnchor
                                                    constant:0];
    [NSLayoutConstraint activateConstraints:@[
        [_grid.topAnchor constraintEqualToAnchor:g.topAnchor constant:36],
        [_grid.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_grid.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_grid.heightAnchor constraintEqualToConstant:RDContactCell.tileSize.height + 40],

        [_emptyTitle.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_emptyTitle.topAnchor constraintEqualToAnchor:g.topAnchor constant:120],
        [_emptyBody.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_emptyBody.topAnchor constraintEqualToAnchor:_emptyTitle.bottomAnchor constant:18],

        _hereTop,
        [_hereLabel.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],

        [bar.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],
        [bar.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-16],
        [wordmark.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],
        [wordmark.bottomAnchor constraintEqualToAnchor:bar.topAnchor constant:-16],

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
    // '여기' 라벨은 원점 바로 아래에 붙는다. 원점 위치는 소나 뷰가 안다.
    _hereTop.constant = [_sonar originPoint].y + 18;
    // 타일이 화면 가운데에서 시작하도록 좌우 여백을 준다.
    CGFloat side = self.view.layoutMargins.left;
    _grid.contentInset = UIEdgeInsetsMake(0, side, 0, side);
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
    _grid.hidden = empty;
    _emptyTitle.hidden = !empty;
    _emptyBody.hidden = !empty;
    _hint.text = empty ? @"" : @"재생/일시정지 버튼을 누르면 선택한 연결을 편집합니다";
    [_grid reloadData];
    [self setNeedsFocusUpdate];
    [self updateFocusIfNeeded];
}

- (void)_add {
    RDHostEditViewController *vc = [[RDHostEditViewController alloc] initWithHost:nil];
    [self presentViewController:vc animated:YES completion:nil];
}

- (void)_settings {
    [self presentViewController:[RDSettingsViewController new] animated:YES completion:nil];
}

- (void)_diag {
    [self presentViewController:[DiagViewController new] animated:YES completion:nil];
}

// ---------------------------------------------------------------- grid

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s {
    return _hosts.count;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv
                  cellForItemAtIndexPath:(NSIndexPath *)ip {
    RDContactCell *c = [cv dequeueReusableCellWithReuseIdentifier:RDContactCell.reuseId
                                                     forIndexPath:ip];
    [c applyHost:_hosts[ip.item]];
    return c;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    if (ip.item >= (NSInteger)_hosts.count) return;
    RDHost *h = _hosts[ip.item];
    DLogI(DLCatUI, @"connect 선택 host=%@ proto=%ld", h.name, (long)h.proto);
    _sonar.searching = YES;
    RDSessionViewController *vc = [[RDSessionViewController alloc] initWithHost:h];
    vc.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:vc animated:YES completion:^{
        self->_sonar.searching = NO;
    }];
}

- (void)collectionView:(UICollectionView *)cv
    didUpdateFocusInContext:(UICollectionViewFocusUpdateContext *)context
   withAnimationCoordinator:(UIFocusAnimationCoordinator *)coordinator {
    _focused = context.nextFocusedIndexPath;
}

- (void)_editFocused {
    if (!_focused || _focused.item >= (NSInteger)_hosts.count) return;
    RDHost *h = _hosts[_focused.item];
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
        [RDShots removeShotForHostUUID:h.uuid];
        [self _reload];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"취소"
                                          style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (NSArray<id<UIFocusEnvironment>> *)preferredFocusEnvironments {
    return _hosts.count ? @[_grid] : @[_add];
}

@end
