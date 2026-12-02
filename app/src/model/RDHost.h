// RDHost.h — 접속 정보 한 건
//
// 비밀번호는 여기 저장하지 않는다. 키체인에만 넣고, 이 객체는 계정 식별자만 들고 있다.
// 자격증명을 코드·CI·저장소 어디에도 넣지 않는다는 것이 이 프로젝트의 보안 결정사항이다.
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, RDProtocol) {
    RDProtocolRDP = 0,   // 윈도우 — 별도 세션 로그인
    RDProtocolVNC,       // 맥 — 화면 공유
};

typedef NS_ENUM(NSInteger, RDSecurity) {
    RDSecurityAuto = 0,  // 협상 (권장)
    RDSecurityNLA,       // CredSSP/NLA 강제
    RDSecurityTLS,       // TLS 만
    RDSecurityRDP,       // 구형 RDP 보안 (최후)
};

@interface RDHost : NSObject <NSCopying>

@property (nonatomic, copy) NSString *uuid;
@property (nonatomic, copy) NSString *name;        // 화면에 보일 이름
@property (nonatomic) RDProtocol proto;
@property (nonatomic, copy) NSString *hostname;
@property (nonatomic) uint16_t port;               // 0 이면 기본값(RDP 3389 / VNC 5900)
@property (nonatomic, copy) NSString *username;
@property (nonatomic, copy) NSString *domain;
@property (nonatomic) RDSecurity security;
@property (nonatomic) uint32_t width;              // 0 이면 1920
@property (nonatomic) uint32_t height;             // 0 이면 1080
@property (nonatomic) uint32_t colorDepth;         // 16 / 32
@property (nonatomic) BOOL audio;              // 원격 소리를 TV 스피커로
@property (nonatomic) BOOL disableWallpaper;
@property (nonatomic) BOOL disableThemes;

+ (instancetype)newHost;
- (uint16_t)effectivePort;
- (CGSize)effectiveSize;
- (NSString *)subtitle;

- (NSDictionary *)toDictionary;
+ (instancetype)fromDictionary:(NSDictionary *)d;

// 비밀번호는 키체인에만 있다.
- (nullable NSString *)loadPassword;
- (void)savePassword:(nullable NSString *)password;

@end

@interface RDHostStore : NSObject
+ (NSArray<RDHost *> *)allHosts;
+ (void)upsert:(RDHost *)host;
+ (void)remove:(RDHost *)host;
+ (nullable RDHost *)hostWithUUID:(NSString *)uuid;
@end

NS_ASSUME_NONNULL_END
