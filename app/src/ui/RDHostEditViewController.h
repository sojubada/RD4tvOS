// RDHostEditViewController.h — 연결 정보 입력·수정
#import <UIKit/UIKit.h>
@class RDHost;

@interface RDHostEditViewController : UIViewController
/// host 가 nil 이면 새로 만든다.
- (instancetype)initWithHost:(RDHost *)host;
@end
