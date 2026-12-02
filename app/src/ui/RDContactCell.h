// RDContactCell.h — 저장된 기기 한 대. '접촉점'.
//
// 가로로 늘어선 네모 타일이다. 목록 행보다 한 눈에 들어오고, 리모컨 좌우 이동이
// 자연스럽다. tvOS 기본 포커스 하이라이트는 이 화면의 색과 싸우므로 직접 만든다.
#import <UIKit/UIKit.h>
@class RDHost;

@interface RDContactCell : UICollectionViewCell
+ (NSString *)reuseId;
+ (CGSize)tileSize;
- (void)applyHost:(RDHost *)host;
@end
