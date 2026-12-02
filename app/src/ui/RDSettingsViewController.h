// RDSettingsViewController.h — 마우스 속도·켜기·연결 상태
#import <UIKit/UIKit.h>

@class RDInputRouter, RDX1Mouse;

@interface RDSettingsViewController : UIViewController
/// 세션에서 열 때 넘기면 연결 상태를 그대로 보여 준다. 목록에서 열면 nil 이어도 된다.
- (void)attachRouter:(RDInputRouter *)router mouse:(RDX1Mouse *)mouse;
@end
