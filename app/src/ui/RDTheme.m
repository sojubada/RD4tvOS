#import "RDTheme.h"

// 색은 '소나' 개념에서 나온다. 원격 접속은 어둠 속으로 신호를 보내고 응답을
// 기다리는 일이다 — 애플TV 가 '여기' 이고, 저장된 PC 들이 그 바깥의 접촉점이다.
//   심연/수심 : 배경. 평평한 검정이 아니라 원점 쪽이 밝은 방사형 그라디언트다.
//   신호      : 링·글리프·값. 청록.
//   호박색    : 포커스에만 쓴다. 한 색에 한 가지 일만 시킨다.
@implementation RDTheme
+ (UIColor *)background { return [UIColor colorWithRed:0.020 green:0.039 blue:0.071 alpha:1]; }  // #050A12
+ (UIColor *)depth      { return [UIColor colorWithRed:0.043 green:0.102 blue:0.169 alpha:1]; }  // #0B1A2B
+ (UIColor *)surface    { return [UIColor colorWithRed:0.055 green:0.110 blue:0.176 alpha:1]; }
+ (UIColor *)signal     { return [UIColor colorWithRed:0.498 green:0.831 blue:1.000 alpha:1]; }  // #7FD4FF
+ (UIColor *)beacon     { return [UIColor colorWithRed:1.000 green:0.714 blue:0.361 alpha:1]; }  // #FFB65C
+ (UIColor *)text       { return [UIColor colorWithRed:0.910 green:0.949 blue:0.980 alpha:1]; }  // #E8F2FA
+ (UIColor *)textDim    { return [UIColor colorWithRed:0.420 green:0.510 blue:0.600 alpha:1]; }  // #6B8299
+ (UIColor *)accent     { return [self signal]; }
+ (UIColor *)danger     { return [UIColor colorWithRed:0.95 green:0.45 blue:0.40 alpha:1]; }

+ (UIFont *)titleFont   { return [UIFont systemFontOfSize:44 weight:UIFontWeightBold]; }
+ (UIFont *)rowTitleFont{ return [UIFont systemFontOfSize:42 weight:UIFontWeightSemibold]; }
+ (UIFont *)bodyFont    { return [UIFont systemFontOfSize:30 weight:UIFontWeightRegular]; }
+ (UIFont *)captionFont { return [UIFont systemFontOfSize:24 weight:UIFontWeightRegular]; }
+ (UIFont *)monoFont    { return [UIFont monospacedSystemFontOfSize:26 weight:UIFontWeightRegular]; }
+ (UIFont *)monoSmallFont { return [UIFont monospacedSystemFontOfSize:21 weight:UIFontWeightMedium]; }
@end
