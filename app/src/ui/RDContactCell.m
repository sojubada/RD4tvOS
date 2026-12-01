#import "RDContactCell.h"
#import "RDHost.h"
#import "RDTheme.h"

@implementation RDContactCell {
    UIView      *_card;
    CAShapeLayer *_glyph;
    UILabel     *_name;
    UILabel     *_addr;
    UILabel     *_badge;
    UIView      *_badgeBox;
}

+ (NSString *)reuseId { return @"contact"; }

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = UIColor.clearColor;
        self.contentView.backgroundColor = UIColor.clearColor;
        self.focusStyle = UITableViewCellFocusStyleCustom;
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _card = [UIView new];
        _card.backgroundColor = [RDTheme.surface colorWithAlphaComponent:0.78];
        _card.layer.cornerRadius = 22;
        _card.layer.borderWidth = 1.5;
        _card.layer.borderColor = [RDTheme.signal colorWithAlphaComponent:0.22].CGColor;
        _card.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_card];

        UIView *glyphBox = [UIView new];
        glyphBox.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:glyphBox];
        _glyph = [CAShapeLayer layer];
        _glyph.fillColor = UIColor.clearColor.CGColor;
        _glyph.strokeColor = RDTheme.signal.CGColor;
        _glyph.lineWidth = 3;
        _glyph.lineJoin = kCALineJoinRound;
        [glyphBox.layer addSublayer:_glyph];

        _name = [UILabel new];
        _name.font = RDTheme.rowTitleFont;
        _name.textColor = RDTheme.text;

        _addr = [UILabel new];
        _addr.font = RDTheme.monoFont;
        _addr.textColor = RDTheme.textDim;

        UIStackView *txt = [[UIStackView alloc] initWithArrangedSubviews:@[_name, _addr]];
        txt.axis = UILayoutConstraintAxisVertical;
        txt.spacing = 6;
        txt.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:txt];

        _badgeBox = [UIView new];
        _badgeBox.layer.cornerRadius = 10;
        _badgeBox.layer.borderWidth = 1.5;
        _badgeBox.layer.borderColor = [RDTheme.signal colorWithAlphaComponent:0.35].CGColor;
        _badgeBox.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:_badgeBox];

        _badge = [UILabel new];
        _badge.font = RDTheme.monoSmallFont;
        _badge.textColor = RDTheme.signal;
        _badge.translatesAutoresizingMaskIntoConstraints = NO;
        [_badgeBox addSubview:_badge];

        [NSLayoutConstraint activateConstraints:@[
            [_card.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:9],
            [_card.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-9],
            [_card.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
            [_card.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],

            [glyphBox.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:34],
            [glyphBox.centerYAnchor constraintEqualToAnchor:_card.centerYAnchor],
            [glyphBox.widthAnchor constraintEqualToConstant:64],
            [glyphBox.heightAnchor constraintEqualToConstant:56],

            [txt.leadingAnchor constraintEqualToAnchor:glyphBox.trailingAnchor constant:30],
            [txt.centerYAnchor constraintEqualToAnchor:_card.centerYAnchor],
            [txt.trailingAnchor constraintLessThanOrEqualToAnchor:_badgeBox.leadingAnchor constant:-24],

            [_badgeBox.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-34],
            [_badgeBox.centerYAnchor constraintEqualToAnchor:_card.centerYAnchor],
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
    for (UIView *v in _card.subviews) {
        if (v.layer.sublayers.firstObject == _glyph) {
            _glyph.frame = v.bounds;
            break;
        }
    }
}

/// 기기 모양은 직접 그린다. 어느 회사의 상표도 쓰지 않는다 —
/// RDP 는 받침 달린 데스크톱, VNC 는 쐐기형 받침의 노트북 실루엣이다.
- (UIBezierPath *)_pathForProtocol:(RDProtocol)p inSize:(CGSize)s {
    UIBezierPath *b = [UIBezierPath bezierPath];
    CGFloat w = s.width, h = s.height;
    if (p == RDProtocolRDP) {
        CGRect scr = CGRectMake(2, 2, w - 4, h * 0.68);
        [b appendPath:[UIBezierPath bezierPathWithRoundedRect:scr cornerRadius:5]];
        [b moveToPoint:CGPointMake(w * 0.5, CGRectGetMaxY(scr))];
        [b addLineToPoint:CGPointMake(w * 0.5, h - 8)];
        [b moveToPoint:CGPointMake(w * 0.28, h - 6)];
        [b addLineToPoint:CGPointMake(w * 0.72, h - 6)];
    } else {
        CGRect scr = CGRectMake(w * 0.10, 4, w * 0.80, h * 0.60);
        [b appendPath:[UIBezierPath bezierPathWithRoundedRect:scr cornerRadius:4]];
        [b moveToPoint:CGPointMake(2, h - 6)];
        [b addLineToPoint:CGPointMake(w * 0.14, CGRectGetMaxY(scr))];
        [b moveToPoint:CGPointMake(w - 2, h - 6)];
        [b addLineToPoint:CGPointMake(w * 0.86, CGRectGetMaxY(scr))];
        [b moveToPoint:CGPointMake(2, h - 6)];
        [b addLineToPoint:CGPointMake(w - 2, h - 6)];
    }
    return b;
}

- (void)applyHost:(RDHost *)host {
    _name.text = host.name;
    _addr.text = [NSString stringWithFormat:@"%@:%u", host.hostname, host.effectivePort];
    CGSize sz = host.effectiveSize;
    _badge.text = [NSString stringWithFormat:@"%@ %.0f×%.0f",
                   host.proto == RDProtocolRDP ? @"RDP" : @"VNC", sz.width, sz.height];
    _glyph.path = [self _pathForProtocol:host.proto inSize:CGSizeMake(64, 56)].CGPath;
}

// 포커스: 호박색은 여기에만 쓴다. 한 색에 한 가지 일만 시킨다.
- (void)didUpdateFocusInContext:(UIFocusUpdateContext *)context
       withAnimationCoordinator:(UIFocusAnimationCoordinator *)coordinator {
    BOOL focused = (context.nextFocusedView == self);
    [coordinator addCoordinatedAnimations:^{
        self->_card.transform = focused ? CGAffineTransformMakeScale(1.03, 1.03)
                                        : CGAffineTransformIdentity;
        self->_card.backgroundColor =
            [RDTheme.surface colorWithAlphaComponent:focused ? 0.95 : 0.78];
        self->_card.layer.borderColor =
            (focused ? RDTheme.beacon : [RDTheme.signal colorWithAlphaComponent:0.22]).CGColor;
        self->_card.layer.borderWidth = focused ? 3 : 1.5;
        self->_card.layer.shadowColor = RDTheme.beacon.CGColor;
        self->_card.layer.shadowOpacity = focused ? 0.35 : 0;
        self->_card.layer.shadowRadius = 26;
        self->_card.layer.shadowOffset = CGSizeZero;
        self->_glyph.strokeColor = (focused ? RDTheme.beacon : RDTheme.signal).CGColor;
        self->_name.textColor = focused ? UIColor.whiteColor : RDTheme.text;
    } completion:nil];
}

@end
