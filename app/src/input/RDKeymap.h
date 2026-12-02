// RDKeymap.h — HID usage → RDP 스캔코드
//
// GCKeyCode 는 USB HID Keyboard/Keypad(0x07) 페이지의 usage 값과 같고, RDP 는
// 스캔코드 세트 1(XT) 을 쓴다. 둘 사이 변환표다.
//
// 반환값은 하위 8비트가 스캔코드, 0x100 비트가 확장 플래그(E0)다. 0 이면 모르는 키.
// 한글/한자 키(HID 0x90/0x91)를 포함한다 — 한국어 키보드에서 꼭 필요하다.
#ifndef RD_KEYMAP_H
#define RD_KEYMAP_H

#include <stdint.h>

#define RDKEY_EXTENDED 0x100u

#ifdef __cplusplus
extern "C" {
#endif

uint16_t rd_scancode_for_hid_usage(uint16_t usage);

/// VNC(RFB) 는 스캔코드가 아니라 X11 keysym 을 쓴다. 0 이면 모르는 키.
/// 맥에서는 Super(0xFFEB/0xFFEC)가 Command 로, Alt 가 Option 으로 들어간다.
uint32_t rd_keysym_for_hid_usage(uint16_t usage);
const char *rd_key_name_for_hid_usage(uint16_t usage);

#ifdef __cplusplus
}
#endif
#endif
