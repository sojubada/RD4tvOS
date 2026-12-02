// RDVncSession.h — 맥 화면 공유(VNC/RFB) 백엔드
//
// 왜 직접 쓰는가:
//   RoyalVNCKit 은 Swift/SPM 이라 이 CMake+ObjC 빌드에 넣으면 빌드 체계를 통째로
//   바꿔야 한다. libvncclient 는 GPL 이라 MIT 앱에 쓸 수 없다. RFB 는 프로토콜이
//   작아서, 우리에게 필요한 범위만 쓰는 쪽이 의존을 늘리는 것보다 싸다.
//
// 구현 범위
//   핸드셰이크 : RFB 003.008 (003.003/003.007 도 받아 준다)
//   인증       : None(1) / VNC(2, DES) / Apple ARD(30, DH + MD5 + AES-128)
//   인코딩     : Raw, CopyRect, zlib, DesktopSize(의사)
//   입력       : PointerEvent, KeyEvent (HID usage → X11 keysym)
//
// macOS 쪽 준비: 시스템 설정 → 일반 → 공유 → 화면 공유 켬.
//   계정과 비밀번호로 붙으면 ARD 인증(30)이고, '컴퓨터 설정…' 에서 VNC 암호를
//   지정했으면 VNC 인증(2)이다. 둘 다 지원한다.
#import <Foundation/Foundation.h>
#import "RDSession.h"

NS_ASSUME_NONNULL_BEGIN

@interface RDVncSession : NSObject <RDSession>
@end

NS_ASSUME_NONNULL_END
