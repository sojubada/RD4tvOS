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

@protocol RDSession;

@protocol RDSessionDelegate <NSObject>
- (void)session:(id<RDSession>)s didChangeState:(RDSessionState)state detail:(nullable NSString *)detail;
/// 새 프레임. 호출자는 image 를 레이어에 바로 걸 수 있다(이미 retain 된 상태로 온다).
- (void)session:(id<RDSession>)s didProduceFrame:(CGImageRef)image size:(CGSize)size;
- (void)session:(id<RDSession>)s didFailWithMessage:(NSString *)message code:(NSInteger)code;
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
