// RDVncAuth.h — RFB 인증에 쓰는 암호 처리
//
// 둘 다 표준에서 벗어난 구석이 있어 따로 둔다.
//   VNC 인증(2)  : 비밀번호 8바이트를 DES 키로 쓰는데, 각 바이트의 비트 순서를
//                  뒤집어야 한다. RFB 가 처음 만들어질 때의 구현을 그대로 굳힌 것이다.
//   ARD 인증(30) : Diffie-Hellman 으로 공유 비밀을 만들고 그 MD5 를 AES-128-ECB
//                  키로 써서 '사용자\0...비밀번호\0...' 128바이트를 암호화한다.
#ifndef RD_VNC_AUTH_H
#define RD_VNC_AUTH_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// VNC 인증(2). challenge 16바이트 → response 16바이트.
bool rd_vnc_auth_des(const char *password, const uint8_t challenge[16],
                     uint8_t response[16]);

/// ARD 인증(30).
///   generator/keyLength/primeModulus/peerKey 는 서버가 보낸 값.
///   out_cipher 128바이트, out_pubkey keyLength 바이트를 채운다.
bool rd_vnc_auth_ard(const char *username, const char *password,
                     uint16_t generator, uint16_t keyLength,
                     const uint8_t *primeModulus, const uint8_t *peerKey,
                     uint8_t *out_cipher, uint8_t *out_pubkey);

#ifdef __cplusplus
}
#endif
#endif
