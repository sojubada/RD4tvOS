// RDGamepad.h — 컨트롤러 (GameController)
//
// 조이스틱은 입력 3종의 하나이면서 포인터 대체 수단이기도 하다. 중계기가 없거나
// 꺼졌을 때 왼쪽 스틱으로 커서를 움직이는 폴백이 처음부터 들어 있어야 한다.
// 시리 리모컨도 여기로 들어온다(마이크로 게임패드).
#import <Foundation/Foundation.h>

@class RDInputRouter;

NS_ASSUME_NONNULL_BEGIN

@interface RDGamepad : NSObject
- (instancetype)initWithRouter:(RDInputRouter *)router;
@property (nonatomic, readonly) BOOL available;
/// 스틱으로 커서를 움직일지. 마우스가 붙어 있으면 꺼 둘 수 있다.
@property (nonatomic) BOOL cursorFallbackEnabled;
- (void)start;
- (void)stop;
- (NSString *)statusLine;
@end

NS_ASSUME_NONNULL_END
