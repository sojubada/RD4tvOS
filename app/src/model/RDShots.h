// RDShots.h — 접속했던 컴퓨터의 마지막 화면을 타일 미리보기로 쓴다
//
// 보관 위치가 Library/Caches 가 아니라 환경설정인 이유: Caches 는 앱이 닫힌 사이
// 시스템이 비울 수 있다. 미리보기가 사라지면 "접속한 적 없는 기기"처럼 보인다.
// 그래서 작게 줄여(320×180, JPEG 0.55) 환경설정에 넣는다 — 한 장 15~25KB 수준이다.
#import <CoreGraphics/CoreGraphics.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface RDShots : NSObject

/// 원격 화면을 줄여 uuid 로 보관한다. image 가 NULL 이면 아무것도 하지 않는다.
+ (void)saveShot:(nullable CGImageRef)image forHostUUID:(NSString *)uuid;

/// 없으면 nil.
+ (nullable UIImage *)shotForHostUUID:(NSString *)uuid;

/// 기기를 지울 때 같이 지운다.
+ (void)removeShotForHostUUID:(NSString *)uuid;

@end

NS_ASSUME_NONNULL_END
