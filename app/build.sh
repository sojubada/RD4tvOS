#!/usr/bin/env bash
# RD4tvOS 빌드 — 라이브러리부터 IPA 까지
#
# 맥에 Xcode 가 없으므로 전부 CI 에서 돈다. 산출물 IPA 는 GitHub 릴리즈로 올려야
# 애플TV 에 설치된다(릴리즈하지 않은 빌드물은 설치 불가).
#
# 레시피는 FreeRDP tvOS 스파이크에서 확정된 것을 그대로 쓴다.
# 세부 근거는 docs/SPIKE_FREERDP_TVOS.md 와 프로젝트 문서 §7.2 를 본다.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
WORK="${WORK:-$PWD/app-work}"
OUT="${OUT:-$PWD/app-out}"
DEPLOY_TARGET="${DEPLOY_TARGET:-16.0}"
FREERDP_REF="${FREERDP_REF:-auto}"
APP_VERSION="${APP_VERSION:-0.1.0}"
PREFIX="$WORK/prefix"

mkdir -p "$WORK" "$OUT"
say() { printf '\n=== %s ===\n' "$*"; }

# ---------------------------------------------------------------- 1. 툴체인
say "1. ios-cmake 툴체인"
[ -d "$WORK/ios-cmake" ] || git clone --depth 1 https://github.com/leetal/ios-cmake "$WORK/ios-cmake" >/dev/null 2>&1
TOOLCHAIN="$WORK/ios-cmake/ios.toolchain.cmake"
[ -f "$TOOLCHAIN" ] || { echo "툴체인을 받지 못했다"; exit 1; }

# ------------------------------------------------- 2. OpenSSL (tvOS arm64)
say "2. OpenSSL tvOS arm64"
if [ ! -f "$WORK/openssl-tvos/lib/libcrypto.a" ]; then
  [ -d "$WORK/openssl-apple" ] || git clone --depth 1 https://github.com/passepartoutvpn/openssl-apple "$WORK/openssl-apple" >/dev/null 2>&1
  # 기기 타깃은 tvos-cross-arm64 다. tvos-sim-* 은 시뮬레이터이므로 배제한다.
  # --deprecated 가 필요하다 — 기본값 no-deprecated 로 빌드하면 OpenSSL 3.x 에서
  # SSL_get_peer_certificate 호환 매크로가 사라져 libfreerdp/crypto/tls.c 가 깨진다.
  ( cd "$WORK/openssl-apple" && ./build-libssl.sh --targets="tvos-cross-arm64" \
      --deprecated --min-tvos-sdk="$DEPLOY_TARGET" ) > "$OUT/openssl-build.log" 2>&1
  mkdir -p "$WORK/openssl-tvos/lib" "$WORK/openssl-tvos/include"
  lib="$(find "$WORK/openssl-apple" -name 'libcrypto*.a' | head -1)"
  [ -n "$lib" ] || { echo "libcrypto 를 찾지 못했다 — openssl-build.log 를 보라"; exit 1; }
  cp "$lib" "$WORK/openssl-tvos/lib/libcrypto.a"
  cp "$(dirname "$lib")"/libssl*.a "$WORK/openssl-tvos/lib/libssl.a"
  inc="$(find "$WORK/openssl-apple" -type d -name openssl -path '*include*' | head -1)"
  cp -R "$(dirname "$inc")/." "$WORK/openssl-tvos/include/"
fi
OPENSSL_ROOT="$WORK/openssl-tvos"
# 플랫폼을 문서가 아니라 로드 커맨드로 확인한다
for f in "$OPENSSL_ROOT"/lib/*.a; do
  p="$(otool -lv "$f" 2>/dev/null | awk '/LC_BUILD_VERSION/{f=1} f&&/platform/{print $2; exit}')"
  echo "  $(basename "$f") platform=$p arch=$(lipo -archs "$f")"
  [ "$p" = "TVOS" ] || { echo "OpenSSL 이 tvOS 가 아니다 ($p) — 중단"; exit 1; }
done

# ----------------------------------------------------- 3. winpr (+freerdp)
say "3. FreeRDP/winpr tvOS 빌드·설치"
if [ ! -f "$PREFIX/lib/libwinpr3.a" ]; then
  if [ "$FREERDP_REF" = "auto" ]; then
    FREERDP_REF="$(git ls-remote --tags --refs https://github.com/FreeRDP/FreeRDP \
      | awk -F/ '{print $NF}' | grep -E '^3\.[0-9]+\.[0-9]+$' \
      | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"
  fi
  echo "  FreeRDP ref = $FREERDP_REF"
  [ -d "$WORK/FreeRDP" ] || git clone --depth 1 --branch "$FREERDP_REF" \
      https://github.com/FreeRDP/FreeRDP "$WORK/FreeRDP" >/dev/null 2>&1

  # VideoToolbox 조건에 tvOS 분기를 더한다(1b 의 H.264 경로를 위해 미리).
  python3 "$ROOT/../spike/freerdp-tvos/patch_videotoolbox.py" \
      "$WORK/FreeRDP/cmake/ConfigOptionsVideoToolbox.cmake" || true

  cmake -S "$WORK/FreeRDP" -B "$WORK/build-libs" \
    -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" -DPLATFORM=TVOS \
    -DDEPLOYMENT_TARGET="$DEPLOY_TARGET" -DENABLE_BITCODE=OFF -DENABLE_ARC=ON \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PREFIX" \
    -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF \
    -DWITH_SERVER=OFF -DWITH_SAMPLE=OFF -DWITH_PROXY=OFF -DWITH_SHADOW=OFF \
    -DWITH_CLIENT=ON -DWITH_CLIENT_COMMON=ON -DWITH_CLIENT_CHANNELS=ON \
    -DWITH_CLIENT_SDL=OFF -DWITH_CLIENT_MAC=OFF -DWITH_CLIENT_WINDOWS=OFF \
    -DBUILTIN_CHANNELS=ON -DWITH_WINPR_TOOLS=OFF -DWITH_MANPAGES=OFF \
    -DWITH_KRB5=OFF -DWITH_PKCS11=OFF -DWITH_PCSC=OFF \
    -DWITH_X11=OFF -DWITH_WAYLAND=OFF -DWITH_CUPS=OFF \
    -DWITH_ALSA=OFF -DWITH_PULSE=OFF -DWITH_OSS=OFF -DWITH_IOSAUDIO=ON \
    -DWITH_FFMPEG=OFF -DWITH_SWSCALE=OFF -DWITH_CAIRO=OFF \
    -DWITH_OPENH264=OFF -DWITH_LIBSYSTEMD=OFF -DWITH_SOXR=OFF \
    -DWITH_JSON_DISABLED=ON -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=OFF \
    -DWITH_OPENSSL=ON -DOPENSSL_USE_STATIC_LIBS=ON \
    -DOPENSSL_ROOT_DIR="$OPENSSL_ROOT" -DOPENSSL_INCLUDE_DIR="$OPENSSL_ROOT/include" \
    -DWITH_INTERNAL_RC4=ON -DWITH_INTERNAL_MD4=ON \
    -DCMAKE_C_FLAGS="-include $ROOT/../spike/freerdp-tvos/tvos_shim.h" \
    > "$OUT/libs-configure.log" 2>&1
  cmake --build "$WORK/build-libs" --config Release -- -j3 > "$OUT/libs-build.log" 2>&1
  cmake --install "$WORK/build-libs" --config Release > "$OUT/libs-install.log" 2>&1 || true
fi

# 설치 경로 구조를 추측하지 않고 찾아낸다
WINPR_LIB="$(find "$PREFIX" "$WORK/build-libs" -name 'libwinpr3.a' 2>/dev/null | head -1)"
FREERDP_LIB="$(find "$PREFIX" "$WORK/build-libs" -name 'libfreerdp3.a' 2>/dev/null | head -1)"
# 채널(소리 rdpsnd, GFX 파이프라인)은 libfreerdp-client 에 들어 있다.
FREERDP_CLIENT_LIB="$(find "$PREFIX" "$WORK/build-libs" -name 'libfreerdp-client3.a' 2>/dev/null | head -1)"
[ -n "$WINPR_LIB" ]   || { echo "libwinpr3.a 를 찾지 못했다"; tail -30 "$OUT/libs-build.log"; exit 1; }
[ -n "$FREERDP_LIB" ] || { echo "libfreerdp3.a 를 찾지 못했다"; tail -30 "$OUT/libs-build.log"; exit 1; }
[ -n "$FREERDP_CLIENT_LIB" ] || {
  echo "libfreerdp-client3.a 를 찾지 못했다 — 소리와 GFX 가속을 쓸 수 없다"
  tail -30 "$OUT/libs-build.log"; exit 1; }
echo "  winpr   = $WINPR_LIB"
echo "  freerdp = $FREERDP_LIB"
echo "  client  = $FREERDP_CLIENT_LIB"
for f in "$WINPR_LIB" "$FREERDP_LIB" "$FREERDP_CLIENT_LIB"; do
  p="$(otool -lv "$f" 2>/dev/null | awk '/LC_BUILD_VERSION/{f=1} f&&/platform/{print $2; exit}')"
  echo "  $(basename "$f") platform=$p"
  [ "$p" = "TVOS" ] || { echo "$(basename "$f") 가 tvOS 가 아니다 ($p) — 중단"; exit 1; }
done

# 헤더 경로를 모은다. 소스 트리의 공개 헤더와 빌드 트리의 생성 헤더가 둘 다 필요하다
# (freerdp/config.h, freerdp/settings_keys.h, winpr/config.h 는 CMake 가 만든다).
INC_LIST="$WORK/FreeRDP/include;$WORK/FreeRDP/winpr/include"
for d in $(find "$WORK/build-libs" -type d \( -path '*/include' \) 2>/dev/null); do
  if [ -f "$d/freerdp/config.h" ] || [ -f "$d/winpr/config.h" ] \
     || [ -f "$d/freerdp/settings_keys.h" ] || [ -f "$d/freerdp/version.h" ] \
     || [ -f "$d/winpr/version.h" ] || [ -f "$d/freerdp/build-config.h" ]; then
    INC_LIST="$INC_LIST;$d"
  fi
done
echo "  include dirs:"
echo "$INC_LIST" | tr ';' '\n' | sed 's/^/    /'
# 생성 헤더를 하나도 못 찾았으면 링크는 돼도 컴파일에서 깨진다. 여기서 끊는다.
# (파이프 안의 while 은 서브셸이라 set -e 에 걸려 첫 실패에서 통째로 끝난다. 쓰지 않는다.)
KEYS_FOUND=0
OLD_IFS="$IFS"; IFS=';'
for d in $INC_LIST; do
  if [ -f "$d/freerdp/settings_keys.h" ]; then KEYS_FOUND=1; fi
done
IFS="$OLD_IFS"
if [ "$KEYS_FOUND" != 1 ]; then
  echo "freerdp/settings_keys.h 를 찾지 못했다 — 생성 헤더 경로를 못 잡았다"
  find "$WORK/build-libs" -name 'settings_keys.h' 2>/dev/null | head -5
  exit 1
fi

# ------------------------------------------------------------- 4. 앱 빌드
say "4. 앱 빌드"
cmake -S "$ROOT" -B "$WORK/build-app" -G Xcode \
  -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" -DPLATFORM=TVOS \
  -DDEPLOYMENT_TARGET="$DEPLOY_TARGET" -DENABLE_BITCODE=OFF -DENABLE_ARC=ON \
  -DFREERDP_INCLUDE_DIRS="$INC_LIST" \
  -DWINPR_LIBRARY="$WINPR_LIB" \
  -DFREERDP_LIBRARY="$FREERDP_LIB" \
  -DFREERDP_CLIENT_LIBRARY="$FREERDP_CLIENT_LIB" \
  -DOPENSSL_ROOT="$OPENSSL_ROOT" \
  -DAPP_VERSION="$APP_VERSION" \
  -DAPP_BUILD="${GITHUB_RUN_NUMBER:-1}" \
  > "$OUT/app-configure.log" 2>&1 || { tail -40 "$OUT/app-configure.log"; exit 1; }
cmake --build "$WORK/build-app" --config Release > "$OUT/app-build.log" 2>&1 || {
  echo "--- 앱 빌드 오류 ---"
  grep -E "error:|warning:" "$OUT/app-build.log" | head -40
  exit 1
}

APP="$(find "$WORK/build-app" -maxdepth 3 -name 'rd4tvos.app' -type d | head -1)"
[ -n "$APP" ] || { echo "앱 번들을 찾지 못했다"; tail -40 "$OUT/app-build.log"; exit 1; }
echo "  app = $APP"
otool -lv "$APP/rd4tvos" 2>/dev/null | awk '/LC_BUILD_VERSION/{f=1} f&&/(platform|minos)/{print "  "$1" "$2}' | head -2
if [ -f "$APP/Assets.car" ]; then
  echo "  Assets.car = $(wc -c < "$APP/Assets.car") bytes"
else
  echo "  경고: Assets.car 가 없다 — 아이콘이 기본값으로 뜬다"
  grep -iE "actool|asset" "$OUT/app-build.log" | tail -5 || true
fi

# ------------------------------------------------------------ 5. IPA 포장
say "5. IPA 포장"
rm -rf "$WORK/Payload" "$OUT/rd4tvos.ipa"
mkdir -p "$WORK/Payload"
cp -R "$APP" "$WORK/Payload/"
( cd "$WORK" && zip -qry "$OUT/rd4tvos.ipa" Payload )
ls -la "$OUT/rd4tvos.ipa"
echo "완료. 애플TV 설치는 GitHub 릴리즈 URL 로만 가능하다."
