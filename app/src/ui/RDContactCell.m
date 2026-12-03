#import "RDContactCell.h"
#import "RDShots.h"
#import "RDHost.h"
#import "RDTheme.h"

@implementation RDContactCell {
    UIView       *_card;
    UIImageView  *_shot;       // 접속했던 컴퓨터의 마지막 화면
    UIView       *_shotScrim;  // 글씨가 읽히게 어둡게 덮는다
    NSLayoutConstraint *_txtTop;
    UIStackView  *_txt;
    CAShapeLayer *_glyph;
    UIView       *_glyphBox;
    UILabel      *_name;
    UILabel      *_addr;
    UILabel      *_badge;
    UIView       *_badgeBox;
}

+ (NSString *)reuseId { return @"contact"; }
+ (CGSize)tileSize { return CGSizeMake(400, 380); }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;

        _card = [UIView new];
        _card.backgroundColor = [RDTheme.surface colorWithAlphaComponent:0.62];
        _card.layer.cornerRadius = 28;
        _card.layer.borderWidth = 1.5;
        _card.layer.borderColor = [RDTheme.signal colorWithAlphaComponent:0.28].CGColor;
        _card.translatesAutoresizingMaskIntoConstraints = NO;
        // 미리보기가 모서리를 넘지 않게 카드에서 자른다.
        _card.clipsToBounds = YES;
        [self.contentView addSubview:_card];

        _shot = [UIImageView new];
        _shot.contentMode = UIViewContentModeScaleAspectFill;
        _shot.clipsToBounds = YES;
        _shot.hidden = YES;
        _shot.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:_shot];

        // 배경화면이 밝으면 이름이 묻힌다. 아래쪽을 더 짙게 덮는다.
        _shotScrim = [UIView new];
        _shotScrim.backgroundColor = [RDTheme.background colorWithAlphaComponent:0.55];
        _shotScrim.hidden = YES;
        _shotScrim.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:_shotScrim];

        _glyphBox = [UIView new];
        _glyphBox.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:_glyphBox];
        _glyph = [CAShapeLayer layer];
        _glyph.fillColor = UIColor.clearColor.CGColor;
        _glyph.strokeColor = RDTheme.signal.CGColor;
        _glyph.lineWidth = 4;
        _glyph.lineJoin = kCALineJoinRound;
        [_glyphBox.layer addSublayer:_glyph];

        _name = [UILabel new];
        _name.font = [UIFont systemFontOfSize:40 weight:UIFontWeightSemibold];
        _name.textColor = RDTheme.text;
        _name.textAlignment = NSTextAlignmentCenter;
        _name.adjustsFontSizeToFitWidth = YES;
        _name.minimumScaleFactor = 0.7;

        _addr = [UILabel new];
        _addr.font = [UIFont monospacedSystemFontOfSize:22 weight:UIFontWeightRegular];
        _addr.textColor = RDTheme.textDim;
        _addr.textAlignment = NSTextAlignmentCenter;
        _addr.numberOfLines = 2;
        _addr.lineBreakMode = NSLineBreakByTruncatingMiddle;

        _txt = [[UIStackView alloc] initWithArrangedSubviews:@[_name, _addr]];
        _txt.axis = UILayoutConstraintAxisVertical;
        _txt.spacing = 8;
        _txt.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:_txt];

        _badgeBox = [UIView new];
        _badgeBox.layer.cornerRadius = 11;
        _badgeBox.layer.borderWidth = 1.5;
        _badgeBox.layer.borderColor = [RDTheme.signal colorWithAlphaComponent:0.4].CGColor;
        _badgeBox.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:_badgeBox];

        _badge = [UILabel new];
        _badge.font = [UIFont monospacedSystemFontOfSize:20 weight:UIFontWeightMedium];
        _badge.textColor = RDTheme.signal;
        _badge.translatesAutoresizingMaskIntoConstraints = NO;
        [_badgeBox addSubview:_badge];

        _txtTop = [_txt.topAnchor constraintEqualToAnchor:_glyphBox.bottomAnchor
                                                constant:26];
        [NSLayoutConstraint activateConstraints:@[
            [_card.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
            [_card.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor],
            [_card.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
            [_card.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],

            [_shot.topAnchor constraintEqualToAnchor:_card.topAnchor],
            [_shot.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor],
            [_shot.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor],
            // 아래쪽 글씨 영역은 비워 둔다 — 화면만 위쪽에 들어간다.
            [_shot.heightAnchor constraintEqualToAnchor:_card.heightAnchor multiplier:0.56],
            [_shotScrim.topAnchor constraintEqualToAnchor:_shot.topAnchor],
            [_shotScrim.leadingAnchor constraintEqualToAnchor:_shot.leadingAnchor],
            [_shotScrim.trailingAnchor constraintEqualToAnchor:_shot.trailingAnchor],
            [_shotScrim.bottomAnchor constraintEqualToAnchor:_shot.bottomAnchor],

            [_glyphBox.centerXAnchor constraintEqualToAnchor:_card.centerXAnchor],
            [_glyphBox.topAnchor constraintEqualToAnchor:_card.topAnchor constant:44],
            [_glyphBox.widthAnchor constraintEqualToConstant:112],
            [_glyphBox.heightAnchor constraintEqualToConstant:96],

            _txtTop,
            [_txt.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:22],
            [_txt.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-22],

            [_badgeBox.centerXAnchor constraintEqualToAnchor:_card.centerXAnchor],
            [_badgeBox.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor constant:-28],
            [_badge.topAnchor constraintEqualToAnchor:_badgeBox.topAnchor constant:8],
            [_badge.bottomAnchor constraintEqualToAnchor:_badgeBox.bottomAnchor constant:-8],
            [_badge.leadingAnchor constraintEqualToAnchor:_badgeBox.leadingAnchor constant:16],
            [_badge.trailingAnchor constraintEqualToAnchor:_badgeBox.trailingAnchor constant:-16],
        ]];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _glyph.frame = _glyphBox.bounds;
}

/// 기기 모양은 직접 그린다. 어느 회사의 상표도 쓰지 않는다 —
/// RDP 는 받침 달린 데스크톱, VNC 는 쐐기형 받침의 노트북 실루엣이다.
- (UIBezierPath *)_pathForProtocol:(RDProtocol)p inSize:(CGSize)s {
    UIBezierPath *b = [UIBezierPath bezierPath];
    CGFloat w = s.width, h = s.height;
    if (p == RDProtocolRDP) {
        CGRect scr = CGRectMake(3, 3, w - 6, h * 0.68);
        [b appendPath:[UIBezierPath bezierPathWithRoundedRect:scr cornerRadius:8]];
        [b moveToPoint:CGPointMake(w * 0.5, CGRectGetMaxY(scr))];
        [b addLineToPoint:CGPointMake(w * 0.5, h - 10)];
        [b moveToPoint:CGPointMake(w * 0.26, h - 8)];
        [b addLineToPoint:CGPointMake(w * 0.74, h - 8)];
    } else {
        CGRect scr = CGRectMake(w * 0.10, 6, w * 0.80, h * 0.60);
        [b appendPath:[UIBezierPath bezierPathWithRoundedRect:scr cornerRadius:6]];
        [b moveToPoint:CGPointMake(3, h - 8)];
        [b addLineToPoint:CGPointMake(w * 0.14, CGRectGetMaxY(scr))];
        [b moveToPoint:CGPointMake(w - 3, h - 8)];
        [b addLineToPoint:CGPointMake(w * 0.86, CGRectGetMaxY(scr))];
        [b moveToPoint:CGPointMake(3, h - 8)];
        [b addLineToPoint:CGPointMake(w - 3, h - 8)];
    }
    return b;
}

- (void)applyHost:(RDHost *)host {
    _name.text = host.name;
    _addr.text = [NSString stringWithFormat:@"%@:%u", host.hostname, host.effectivePort];
    CGSize sz = host.effectiveSize;
    _badge.text = [NSString stringWithFormat:@"%@ %.0f×%.0f",
                   host.proto == RDProtocolRDP ? @"RDP" : @"VNC", sz.width, sz.height];
    _glyph.path = [self _pathForProtocol:host.proto inSize:CGSizeMake(112, 96)].CGPath;

    // 한 번이라도 접속했으면 그 때의 바탕화면을 보여 준다.
    // 없으면 기기 글리프를 그대로 쓴다 — 접속한 적 없음이 한 눈에 보인다.
    UIImage *shot = [RDShots shotForHostUUID:host.uuid];
    _shot.image = shot;
    _shot.hidden = (shot == nil);
    _shotScrim.hidden = (shot == nil);
    _glyphBox.hidden = (shot != nil);
    // 글리프를 숨기면 그 자리가 비어 글씨가 아래로 처진다. 미리보기 아래에 붙인다.
    _txtTop.active = NO;
    _txtTop = shot ? [_txt.topAnchor constraintEqualToAnchor:_shot.bottomAnchor constant:20]
                   : [_txt.topAnchor constraintEqualToAnchor:_glyphBox.bottomAnchor constant:26];
    _txtTop.active = YES;
}

// 포커스: 호박색은 여기에만 쓴다. 한 색에 한 가지 일만 시킨다.
- (void)didUpdateFocusInContext:(UIFocusUpdateContext *)context
       withAnimationCoordinator:(UIFocusAnimationCoordinator *)coordinator {
    BOOL focused = (context.nextFocusedView == self);
    [coordinator addCoordinatedAnimations:^{
        self->_card.transform = focused ? CGAffineTransformMakeScale(1.06, 1.06)
                                        : CGAffineTransformIdentity;
        self->_card.backgroundColor =
            [RDTheme.surface colorWithAlphaComponent:focused ? 0.95 : 0.62];
        self->_card.layer.borderColor =
            (focused ? RDTheme.beacon : [RDTheme.signal colorWithAlphaComponent:0.28]).CGColor;
        self->_card.layer.borderWidth = focused ? 3 : 1.5;
        self->_card.layer.shadowColor = RDTheme.beacon.CGColor;
        self->_card.layer.shadowOpacity = focused ? 0.4 : 0;
        self->_card.layer.shadowRadius = 30;
        self->_card.layer.shadowOffset = CGSizeZero;
        self->_glyph.strokeColor = (focused ? RDTheme.beacon : RDTheme.signal).CGColor;
        self->_name.textColor = focused ? UIColor.whiteColor : RDTheme.text;
    } completion:nil];
}

@end
