// RDKeyboard.h — 블루투스 키보드 (GameController)
//
// tvOS 에서 물리 키보드는 GCKeyboard 로 들어온다. UIKey 경로는 텍스트 필드에
// 포커스가 있을 때만 동작하므로 원격 세션에는 쓸 수 없다.
// GCKeyCode 값은 USB HID Keyboard/Keypad(0x07) 페이지의 usage 와 같다.
#import <Foundation/Foundation.h>

@class RDInputRouter;

NS_ASSUME_NONNULL_BEGIN

@interface RDKeyboard : NSObject
- (instancetype)initWithRouter:(RDInputRouter *)router;
@property (nonatomic, readonly) BOOL available;
@property (nonatomic, readonly) NSUInteger keyEvents;
- (void)start;
- (void)stop;
- (NSString *)statusLine;
@end

NS_ASSUME_NONNULL_END
