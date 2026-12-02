#define OPENSSL_SUPPRESS_DEPRECATED 1
#include "RDVncAuth.h"

#include <string.h>

#include <openssl/aes.h>
#include <openssl/bn.h>
#include <openssl/des.h>
#include <openssl/evp.h>
#include <openssl/md5.h>
#include <openssl/rand.h>

// ---------------------------------------------------------------- VNC 인증(2)

// RFB 의 DES 키는 비밀번호 각 바이트의 비트 순서를 뒤집은 것이다. 표준 DES 가
// 아니라 1998년 구현의 버그가 그대로 규격이 된 경우다. 뒤집지 않으면 항상 거부된다.
static uint8_t bitflip(uint8_t b)
{
    uint8_t r = 0;
    for (int i = 0; i < 8; i++) {
        if (b & (1u << i)) r |= (uint8_t)(1u << (7 - i));
    }
    return r;
}

bool rd_vnc_auth_des(const char *password, const uint8_t challenge[16],
                     uint8_t response[16])
{
    if (!password || !challenge || !response) return false;

    uint8_t key[8];
    memset(key, 0, sizeof(key));
    size_t n = strlen(password);
    if (n > 8) n = 8;                      // VNC 비밀번호는 8자까지만 쓴다
    for (size_t i = 0; i < n; i++) key[i] = bitflip((uint8_t)password[i]);

    // OpenSSL 3.x 에서 DES_* 저수준 API 는 deprecated 지만 여전히 동작한다.
    // EVP 로 바꾸려면 DES-ECB 가 legacy 프로바이더에 있어 초기화가 더 번거롭다.
    DES_key_schedule ks;
    DES_set_odd_parity((DES_cblock *)key);
    if (DES_set_key_checked((DES_cblock *)key, &ks) != 0) {
        // 패리티·약한 키 검사를 통과하지 못해도 VNC 는 그 키를 쓴다.
        DES_set_key_unchecked((DES_cblock *)key, &ks);
    }
    DES_ecb_encrypt((const_DES_cblock *)(challenge),      (DES_cblock *)(response),      &ks, DES_ENCRYPT);
    DES_ecb_encrypt((const_DES_cblock *)(challenge + 8),  (DES_cblock *)(response + 8),  &ks, DES_ENCRYPT);
    return true;
}

// ---------------------------------------------------------------- ARD 인증(30)

bool rd_vnc_auth_ard(const char *username, const char *password,
                     uint16_t generator, uint16_t keyLength,
                     const uint8_t *primeModulus, const uint8_t *peerKey,
                     uint8_t *out_cipher, uint8_t *out_pubkey)
{
    if (!username || !password || !primeModulus || !peerKey ||
        !out_cipher || !out_pubkey || keyLength == 0) {
        return false;
    }

    bool ok = false;
    BN_CTX *ctx = BN_CTX_new();
    BIGNUM *p = BN_bin2bn(primeModulus, keyLength, NULL);
    BIGNUM *g = BN_new();
    BIGNUM *priv = BN_new();
    BIGNUM *pub = BN_new();
    BIGNUM *peer = BN_bin2bn(peerKey, keyLength, NULL);
    BIGNUM *shared = BN_new();
    if (!ctx || !p || !g || !priv || !pub || !peer || !shared) goto done;

    BN_set_word(g, generator);
    // 개인키는 모듈러스와 같은 길이의 난수로 둔다.
    if (!BN_rand(priv, keyLength * 8, BN_RAND_TOP_ANY, BN_RAND_BOTTOM_ANY)) goto done;
    if (!BN_mod_exp(pub, g, priv, p, ctx)) goto done;        // pub = g^priv mod p
    if (!BN_mod_exp(shared, peer, priv, p, ctx)) goto done;  // shared = peer^priv mod p

    // 앞쪽을 0 으로 채워 정확히 keyLength 바이트로 만든다. 길이가 밀리면 키가 달라진다.
    memset(out_pubkey, 0, keyLength);
    if (BN_bn2binpad(pub, out_pubkey, keyLength) < 0) goto done;

    uint8_t sharedBuf[512];
    if (keyLength > sizeof(sharedBuf)) goto done;
    memset(sharedBuf, 0, keyLength);
    if (BN_bn2binpad(shared, sharedBuf, keyLength) < 0) goto done;

    uint8_t md5key[16];
    {
        unsigned int mdlen = 0;
        EVP_MD_CTX *mc = EVP_MD_CTX_new();
        if (!mc) goto done;
        bool mok = EVP_DigestInit_ex(mc, EVP_md5(), NULL) &&
                   EVP_DigestUpdate(mc, sharedBuf, keyLength) &&
                   EVP_DigestFinal_ex(mc, md5key, &mdlen);
        EVP_MD_CTX_free(mc);
        if (!mok || mdlen != 16) goto done;
    }

    // 평문은 128바이트 고정이다. 나머지는 난수로 채운다(애플 구현과 같다).
    uint8_t plain[128];
    if (RAND_bytes(plain, sizeof(plain)) != 1) goto done;
    size_t ul = strlen(username);
    size_t pl = strlen(password);
    if (ul > 63) ul = 63;
    if (pl > 63) pl = 63;
    memcpy(plain, username, ul);
    plain[ul] = 0;
    memcpy(plain + 64, password, pl);
    plain[64 + pl] = 0;

    {
        // AES-128-ECB, 패딩 없음. 128바이트는 블록 경계에 딱 맞는다.
        EVP_CIPHER_CTX *ec = EVP_CIPHER_CTX_new();
        if (!ec) goto done;
        int outl = 0, total = 0;
        bool eok = EVP_EncryptInit_ex(ec, EVP_aes_128_ecb(), NULL, md5key, NULL) &&
                   EVP_CIPHER_CTX_set_padding(ec, 0) &&
                   EVP_EncryptUpdate(ec, out_cipher, &outl, plain, (int)sizeof(plain));
        total = outl;
        if (eok) eok = EVP_EncryptFinal_ex(ec, out_cipher + total, &outl) != 0;
        total += outl;
        EVP_CIPHER_CTX_free(ec);
        if (!eok || total != (int)sizeof(plain)) goto done;
    }

    ok = true;

done:
    BN_clear_free(priv);
    BN_free(pub);
    BN_free(peer);
    BN_clear_free(shared);
    BN_free(g);
    BN_free(p);
    BN_CTX_free(ctx);
    return ok;
}
