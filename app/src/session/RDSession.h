// RDSession.h — 화면 백엔드 공통 인터페이스
//
// 입력 계층과 화면 UI 는 이 프로토콜만 안다. RDP 든 VNC 든 폴백이든
// 바꿔 끼워도 입력·UI 코드를 다시 쓰지 않는다.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "RDInput.h"

@class RDHost;

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, RDSessionState) {
    RDSessionIdle = 0,
    RDSessionConnecting,
    RDSessionAuthenticating,
    RDSessionConnected,
    RDSessionDisconnected,
    RDSessionFailed,
};

/// 커서 모양. 원격이 알려 준다.
typedef NS_ENUM(NSInteger, RDCursorKind) {
    RDCursorKindDefault = 0,  // 아직 못 받았거나 원격이 기본값을 쓰라고 함 → 로컬 화살표
    RDCursorKindHidden,       // 원격이 숨김(전체화면 영상·게임)
    RDCursorKindImage,        // 원격이 보낸 모양
};

@protocol RDSession;

@protocol RDSessionDelegate <NSObject>
- (void)session:(id<RDSession>)s didChangeState:(RDSessionState)state detail:(nullable NSString *)detail;
/// 새 프레임. 호출자는 image 를 레이어에 바로 걸 수 있다(이미 retain 된 상태로 온다).
- (void)session:(id<RDSession>)s didProduceFrame:(CGImageRef)image size:(CGSize)size;
- (void)session:(id<RDSession>)s didFailWithMessage:(NSString *)message code:(NSInteger)code;
/// 커서 모양이 바뀌었다. image 는 kind 가 Image 일 때만 유효하며 이미 retain 된 상태로 온다.
/// hotspot 은 image 픽셀 기준 좌표다 — 그림의 왼쪽 위가 아니라 이 점이 클릭 지점이다.
- (void)session:(id<RDSession>)s didChangeCursorKind:(RDCursorKind)kind
          image:(nullable CGImageRef)image hotspot:(CGPoint)hotspot;
@end

@protocol RDSession <NSObject, RDInputSink>
@property (nonatomic, weak, nullable) id<RDSessionDelegate> delegate;
@property (nonatomic, readonly) RDSessionState state;
@property (nonatomic, readonly) CGSize remoteSize;
@property (nonatomic, readonly) NSString *protocolName;
- (instancetype)initWithHost:(RDHost *)host;
- (void)connect;
- (void)disconnect;
/// 진단 화면에 뿌릴 한 줄 요약. 숫자가 들어가야 원인이 갈린다.
- (NSString *)statusLine;
@end

NS_ASSUME_NONNULL_END
