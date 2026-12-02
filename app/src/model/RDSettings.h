// RDSettings.h — 사용자가 바꾸는 값. 앱 전역.
//
// 마우스 속도는 기기마다 체감이 크게 달라서(1679 는 1800 DPI) 설정으로 빼야 한다.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface RDSettings : NSObject

+ (instancetype)shared;

/// 0.1 ~ 2.0. 기본 0.4 — Moonlight 의 나눗수 2.5 와 같은 값이다.
/// 1679 는 1800 DPI 라 1.0 이면 너무 빠르다.
@property (nonatomic) CGFloat mouseSpeed;
/// 마우스 중계기 사용 여부. 끄면 스캔도 하지 않는다.
@property (nonatomic) BOOL mouseEnabled;
/// 빠르게 휘두를 때 더 멀리 가게 할지.
@property (nonatomic) BOOL mouseAcceleration;

/// 리포트 하나의 이동량 d 에 곱할 배율. 합산 전에 리포트 단위로 적용한다.
///   gain = speed × min(3.0, 1 + 0.06 × max(0, |d| − 3))
/// 천천히 움직이면 설정 속도 그대로(정밀), 빠르게 휘두르면 최대 3배.
- (CGFloat)gainForMagnitude:(CGFloat)magnitude;

@end

NS_ASSUME_NONNULL_END
