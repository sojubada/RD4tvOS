// RDSessionViewController.h — 원격 화면
#import <UIKit/UIKit.h>
@class RDHost;

@interface RDSessionViewController : UIViewController
- (instancetype)initWithHost:(RDHost *)host;
@end
