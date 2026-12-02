// RDRdpSession.h — FreeRDP 코어를 쓰는 RDP 백엔드
//
// 왜 RDP 인가: 요구사항이 "PC 모니터는 그대로 두고 TV 에서 별도 세션으로 로그인" 이다.
// 화면 미러링 계열(Sunshine+Moonlight, 윈도우에 VNC 서버)은 현재 세션을 복제하므로
// 이 요구를 만족하지 못한다. 그래서 가장 무거운 경로를 택했다.
//
// 스레드: FreeRDP 호출은 전부 세션 전용 스레드에서만 한다. 입력은 큐에 쌓아
// 이벤트 루프가 꺼내 실행한다 — 다른 스레드에서 전송 계층을 건드리지 않는다.
#import <Foundation/Foundation.h>
#import "RDSession.h"

NS_ASSUME_NONNULL_BEGIN

@interface RDRdpSession : NSObject <RDSession>
/// 사설 대역 주소인가. 연결 프로파일(LAN/WAN)을 가르는 데 쓴다.
+ (BOOL)isPrivateHost:(NSString *)host;
/// 채널이 붙거나 떨어질 때 C 콜백이 부른다.
- (void)noteChannel:(NSString *)name up:(BOOL)up;
/// 커서 모양 콜백이 부른다.
- (void)deliverCursorKind:(RDCursorKind)kind image:(nullable CGImageRef)image
                  hotspot:(CGPoint)hotspot;
@end

NS_ASSUME_NONNULL_END
