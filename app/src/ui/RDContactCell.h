// RDContactCell.h — 저장된 기기 한 대. '접촉점'.
//
// tvOS 기본 셀의 흰 포커스 하이라이트는 이 화면의 색과 싸운다.
// focusStyle 을 custom 으로 두고 포커스 표현을 직접 만든다.
#import <UIKit/UIKit.h>
@class RDHost;

@interface RDContactCell : UITableViewCell
+ (NSString *)reuseId;
- (void)applyHost:(RDHost *)host;
@end
