# RD4tvOS — 애플TV용 원격 데스크탑
#
# 맥에 Xcode 가 없으므로 전부 CI 에서 돈다. 라이브러리(OpenSSL·winpr·libfreerdp)는
# app/build.sh 가 먼저 tvOS 로 빌드해 두고, 그 경로를 여기에 넘긴다.
# 경로 구조를 추측하지 않는다 — build.sh 가 실제로 찾아낸 것만 쓴다.
cmake_minimum_required(VERSION 3.20)
project(rd4tvos OBJC C)

set(FREERDP_INCLUDE_DIRS "" CACHE STRING "freerdp/winpr 헤더 디렉터리들 (;로 구분)")
set(WINPR_LIBRARY   "" CACHE FILEPATH "libwinpr3.a")
set(FREERDP_LIBRARY "" CACHE FILEPATH "libfreerdp3.a")
set(FREERDP_CLIENT_LIBRARY "" CACHE FILEPATH "libfreerdp-client3.a — 소리·GFX 채널")
set(OPENSSL_ROOT    "" CACHE PATH     "tvOS OpenSSL prefix")
set(APP_VERSION "1.0.0" CACHE STRING "표시 버전")
set(APP_BUILD   "1"     CACHE STRING "빌드 번호")

foreach(v FREERDP_INCLUDE_DIRS WINPR_LIBRARY FREERDP_LIBRARY FREERDP_CLIENT_LIBRARY
          OPENSSL_ROOT)
  if(NOT ${v})
    message(FATAL_ERROR "${v} 를 지정해야 한다. app/build.sh 를 쓰면 자동으로 채워진다.")
  endif()
endforeach()

set(MACOSX_BUNDLE_EXECUTABLE_NAME rd4tvos)
set(MACOSX_BUNDLE_GUI_IDENTIFIER com.sojubada.rd4tvos)
set(MACOSX_BUNDLE_BUNDLE_NAME "RD4tvOS")
set(MACOSX_BUNDLE_SHORT_VERSION_STRING ${APP_VERSION})
set(MACOSX_BUNDLE_BUNDLE_VERSION ${APP_BUILD})
configure_file(Info.plist.in ${CMAKE_CURRENT_BINARY_DIR}/Info.plist)

add_executable(rd4tvos MACOSX_BUNDLE
  src/main.m
  src/AppDelegate.m
  src/DiagLog.m
  src/DiagViewController.m
  src/KeyboardProbe.m
  src/NtlmSelfTest.c

  src/model/RDHost.m
  src/model/RDSettings.m
  src/model/RDShots.m

  src/input/RDInputRouter.m
  src/input/RDX1Mouse.m
  src/input/RDKeyboard.m
  src/input/RDGamepad.m
  src/input/RDKeymap.c

  src/session/RDRdpSession.m
  src/session/RDVncSession.m
  src/session/RDVncAuth.c

  src/ui/RDTheme.m
  src/ui/RDSonarView.m
  src/ui/RDContactCell.m
  src/ui/RDHostListViewController.m
  src/ui/RDHostEditViewController.m
  src/ui/RDSettingsViewController.m
  src/ui/RDSessionViewController.m
)

target_include_directories(rd4tvos PRIVATE
  src src/model src/input src/session src/ui
  ${FREERDP_INCLUDE_DIRS}
  ${OPENSSL_ROOT}/include
)

find_library(FW_UIKIT UIKit REQUIRED)
find_library(FW_FOUNDATION Foundation REQUIRED)
find_library(FW_GAMECONTROLLER GameController REQUIRED)
find_library(FW_COREBLUETOOTH CoreBluetooth REQUIRED)
find_library(FW_SECURITY Security REQUIRED)
find_library(FW_CF CoreFoundation REQUIRED)
find_library(FW_CG CoreGraphics REQUIRED)
find_library(FW_QUARTZ QuartzCore REQUIRED)
# FreeRDP 의 H.264 모듈(h264_videotoolbox.m)이 쓰는 프레임워크들.
# CoreVideo 를 빠뜨리면 CVPixelBuffer* 가 통째로 미해결 심볼로 남는다.
find_library(FW_VIDEOTOOLBOX VideoToolbox)
find_library(FW_COREMEDIA CoreMedia)
find_library(FW_COREVIDEO CoreVideo)

find_library(FW_AUDIOTOOLBOX AudioToolbox REQUIRED)

target_link_libraries(rd4tvos PRIVATE
  # 순서가 중요하다. client 가 freerdp 의 심볼을 쓴다.
  ${FREERDP_CLIENT_LIBRARY}
  ${FREERDP_LIBRARY}
  ${WINPR_LIBRARY}
  ${OPENSSL_ROOT}/lib/libssl.a
  ${OPENSSL_ROOT}/lib/libcrypto.a
  z
  iconv
  ${FW_UIKIT}
  ${FW_FOUNDATION}
  ${FW_GAMECONTROLLER}
  ${FW_COREBLUETOOTH}
  ${FW_SECURITY}
  ${FW_CF}
  ${FW_CG}
  ${FW_QUARTZ}
  ${FW_AUDIOTOOLBOX}
)
if(FW_VIDEOTOOLBOX)
  target_link_libraries(rd4tvos PRIVATE ${FW_VIDEOTOOLBOX})
endif()
if(FW_COREMEDIA)
  target_link_libraries(rd4tvos PRIVATE ${FW_COREMEDIA})
endif()
if(FW_COREVIDEO)
  target_link_libraries(rd4tvos PRIVATE ${FW_COREVIDEO})
endif()

# 아이콘·상단선반. tvOS 아이콘은 평면 이미지가 아니라 레이어드(패럴랙스) 구조여서
# 자산 카탈로그를 거쳐야 한다. app/tools/make_icons.py 가 생성한다.
set(RD_ASSETS ${CMAKE_CURRENT_SOURCE_DIR}/Assets.xcassets)
if(EXISTS ${RD_ASSETS})
  target_sources(rd4tvos PRIVATE ${RD_ASSETS})
  set_source_files_properties(${RD_ASSETS} PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
  set_target_properties(rd4tvos PROPERTIES
    XCODE_ATTRIBUTE_ASSETCATALOG_COMPILER_APPICON_NAME "App Icon & Top Shelf Image"
    # 기기 전용으로 못 박는다. 열어 두면 actool 이 시뮬레이터 자산까지 만들려다
    # 러너에 tvOS 시뮬레이터 런타임이 없어 깨진다.
    XCODE_ATTRIBUTE_SUPPORTED_PLATFORMS "appletvos"
    XCODE_ATTRIBUTE_ASSETCATALOG_COMPILER_SKIP_APP_STORE_DEPLOYMENT "YES")
else()
  message(WARNING "Assets.xcassets 가 없다 — 아이콘 없이 빌드한다")
endif()

set_target_properties(rd4tvos PROPERTIES
  MACOSX_BUNDLE_INFO_PLIST ${CMAKE_CURRENT_BINARY_DIR}/Info.plist
  XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED NO
  XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED NO
  XCODE_ATTRIBUTE_CLANG_ENABLE_OBJC_ARC YES
  XCODE_ATTRIBUTE_ENABLE_BITCODE NO
)
