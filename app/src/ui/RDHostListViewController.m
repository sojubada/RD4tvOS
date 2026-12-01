#import "RDHostListViewController.h"
#import "RDHostEditViewController.h"
#import "RDSessionViewController.h"
#import "DiagViewController.h"
#import "RDHost.h"
#import "RDTheme.h"
#import "DiagLog.h"

@interface RDHostListViewController () <UITableViewDataSource, UITableViewDelegate>
@end

@implementation RDHostListViewController {
    UITableView *_table;
    NSArray<RDHost *> *_hosts;
    UILabel *_empty;
    NSIndexPath *_focused;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = RDTheme.background;

    UILabel *title = [UILabel new];
    title.text = @"원격 데스크탑";
    title.font = RDTheme.titleFont;
    title.textColor = RDTheme.text;
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:title];

    UILabel *sub = [UILabel new];
    sub.text = @"마우스·키보드·조이스틱으로 윈도우와 맥을 TV 에서 씁니다   ·   재생/일시정지 버튼으로 편집";
    sub.font = RDTheme.captionFont;
    sub.textColor = RDTheme.textDim;
    sub.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:sub];

    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _table.backgroundColor = UIColor.clearColor;
    _table.separatorStyle = UITableViewCellSeparatorStyleNone;
    _table.dataSource = self;
    _table.delegate = self;
    _table.rowHeight = 120;
    _table.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_table];

    _empty = [UILabel new];
    _empty.text = @"저장된 연결이 없습니다.\n아래 ‘새 연결’ 로 PC 를 등록하십시오.";
    _empty.numberOfLines = 0;
    _empty.textAlignment = NSTextAlignmentCenter;
    _empty.font = RDTheme.bodyFont;
    _empty.textColor = RDTheme.textDim;
    _empty.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_empty];

    UIButton *add = [self _button:@"새 연결" action:@selector(_add)];
    UIButton *diag = [self _button:@"진단" action:@selector(_diag)];
    UIStackView *bar = [[UIStackView alloc] initWithArrangedSubviews:@[add, diag]];
    bar.axis = UILayoutConstraintAxisHorizontal;
    bar.spacing = 40;
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:bar];

    UILayoutGuide *g = self.view.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:g.topAnchor constant:20],
        [title.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],
        [sub.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:8],
        [sub.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],

        [_table.topAnchor constraintEqualToAnchor:sub.bottomAnchor constant:40],
        [_table.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],
        [_table.trailingAnchor constraintEqualToAnchor:g.trailingAnchor],
        [_table.bottomAnchor constraintEqualToAnchor:bar.topAnchor constant:-30],

        [_empty.centerXAnchor constraintEqualToAnchor:_table.centerXAnchor],
        [_empty.centerYAnchor constraintEqualToAnchor:_table.centerYAnchor],

        [bar.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],
        [bar.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-20],
    ]];
    UITapGestureRecognizer *pp = [[UITapGestureRecognizer alloc]
        initWithTarget:self action:@selector(_editFocused)];
    pp.allowedPressTypes = @[@(UIPressTypePlayPause)];
    [self.view addGestureRecognizer:pp];

    DLogI(DLCatUI, @"host list 화면 진입");
}

- (UIButton *)_button:(NSString *)t action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:t forState:UIControlStateNormal];
    b.titleLabel.font = RDTheme.rowTitleFont;
    [b addTarget:self action:sel forControlEvents:UIControlEventPrimaryActionTriggered];
    return b;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self _reload];
}

- (void)_reload {
    _hosts = [RDHostStore allHosts];
    _empty.hidden = _hosts.count > 0;
    [_table reloadData];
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
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"h"];
    if (!c) {
        c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
                                   reuseIdentifier:@"h"];
        c.backgroundColor = UIColor.clearColor;
        c.textLabel.font = RDTheme.rowTitleFont;
        c.detailTextLabel.font = RDTheme.captionFont;
    }
    RDHost *h = _hosts[ip.row];
    c.textLabel.text = h.name;
    c.detailTextLabel.text = h.subtitle;
    c.textLabel.textColor = RDTheme.text;
    c.detailTextLabel.textColor = RDTheme.textDim;
    return c;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    RDHost *h = _hosts[ip.row];
    DLogI(DLCatUI, @"connect 선택 host=%@", h.name);
    RDSessionViewController *vc = [[RDSessionViewController alloc] initWithHost:h];
    vc.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:vc animated:YES completion:nil];
}

// 재생/일시정지 버튼으로 편집에 들어간다 — tvOS 의 관례다.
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
                         message:h.subtitle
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
    return _hosts.count ? @[_table] : @[];
}

@end
