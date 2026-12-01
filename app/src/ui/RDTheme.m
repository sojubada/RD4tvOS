#import "RDTheme.h"

@implementation RDTheme
+ (UIColor *)background { return [UIColor colorWithRed:0.07 green:0.09 blue:0.12 alpha:1]; }
+ (UIColor *)surface    { return [UIColor colorWithRed:0.12 green:0.15 blue:0.19 alpha:1]; }
+ (UIColor *)text       { return [UIColor colorWithWhite:0.96 alpha:1]; }
+ (UIColor *)textDim    { return [UIColor colorWithWhite:0.62 alpha:1]; }
+ (UIColor *)accent     { return [UIColor colorWithRed:0.35 green:0.76 blue:0.96 alpha:1]; }
+ (UIColor *)danger     { return [UIColor colorWithRed:0.95 green:0.45 blue:0.40 alpha:1]; }
+ (UIFont *)titleFont   { return [UIFont systemFontOfSize:56 weight:UIFontWeightBold]; }
+ (UIFont *)rowTitleFont{ return [UIFont systemFontOfSize:38 weight:UIFontWeightSemibold]; }
+ (UIFont *)bodyFont    { return [UIFont systemFontOfSize:30 weight:UIFontWeightRegular]; }
+ (UIFont *)captionFont { return [UIFont systemFontOfSize:24 weight:UIFontWeightRegular]; }
+ (UIFont *)monoFont    { return [UIFont monospacedSystemFontOfSize:22 weight:UIFontWeightRegular]; }
@end
