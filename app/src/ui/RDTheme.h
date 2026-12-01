// RDTheme.h — 55인치, 3m 거리 기준 공통 스타일
//
// 거실에서 3m 떨어져 본다. 데스크톱 앱의 크기 감각을 그대로 가져오면 아무것도 읽히지 않는다.
// 글자는 크고 굵게, 대비는 높게, 한 화면에 담는 정보는 적게.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface RDTheme : NSObject
+ (UIColor *)background;      // 화면 바탕
+ (UIColor *)surface;         // 카드·행
+ (UIColor *)text;
+ (UIColor *)textDim;
+ (UIColor *)accent;
+ (UIColor *)danger;
+ (UIFont *)titleFont;        // 화면 제목
+ (UIFont *)rowTitleFont;     // 목록 행 제목
+ (UIFont *)bodyFont;
+ (UIFont *)monoFont;
+ (UIFont *)captionFont;
@end

NS_ASSUME_NONNULL_END
