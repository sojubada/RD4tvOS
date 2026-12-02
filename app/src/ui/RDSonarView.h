// RDSonarView.h — 배경 + '여기' 원점과 거기서 퍼지는 링
//
// 원점은 화면 아래 가운데이고 링은 위로 퍼진다. 배경 이미지의 지평선 빛과 겹친다.
// 이 화면에서 움직이는 것은 이것 하나뿐이다. 4.5초에 한 번 링이 퍼진다.
// 여러 요소가 각자 움직이면 화면이 산만해지고, 거실에서 3m 떨어져 보면 더 그렇다.
// 손떨림·멀미에 민감한 사용자를 위해 '동작 줄이기' 설정을 따른다.
#import <UIKit/UIKit.h>

@interface RDSonarView : UIView
/// 접속 시도 중에는 링을 빠르게 돌린다. 기다리는 동안 뭔가 돌고 있다는 표시다.
@property (nonatomic) BOOL searching;
/// 원점의 화면 좌표. '여기' 라벨을 그 아래에 붙이는 데 쓴다.
- (CGPoint)originPoint;
@end
