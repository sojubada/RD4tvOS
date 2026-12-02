#import "RDHost.h"
#import "DiagLog.h"

#import <Security/Security.h>

static NSString *const kDefaultsKey = @"RD4tvOS.hosts";
static NSString *const kKeychainService = @"com.sojubada.rd4tvos.credentials";

@implementation RDHost

+ (instancetype)newHost {
    RDHost *h = [RDHost new];
    h.uuid = NSUUID.UUID.UUIDString;
    h.name = @"새 연결";
    h.proto = RDProtocolRDP;
    h.hostname = @"";
    h.port = 0;
    h.username = @"";
    h.domain = @"";
    h.security = RDSecurityAuto;
    h.width = 1920;
    h.height = 1080;
    h.colorDepth = 32;
    h.audio = YES;
    h.disableWallpaper = YES;
    h.disableThemes = NO;
    return h;
}

- (id)copyWithZone:(NSZone *)zone {
    return [RDHost fromDictionary:self.toDictionary];
}

- (uint16_t)effectivePort {
    if (_port) return _port;
    return (_proto == RDProtocolRDP) ? 3389 : 5900;
}

- (CGSize)effectiveSize {
    return CGSizeMake(_width ?: 1920, _height ?: 1080);
}

- (NSString *)subtitle {
    NSString *p = (_proto == RDProtocolRDP) ? @"RDP" : @"VNC";
    NSString *u = _username.length ? _username : @"(계정 없음)";
    return [NSString stringWithFormat:@"%@  %@:%u  %@", p, _hostname, self.effectivePort, u];
}

- (NSDictionary *)toDictionary {
    return @{
        @"uuid": _uuid ?: NSUUID.UUID.UUIDString,
        @"name": _name ?: @"",
        @"proto": @(_proto),
        @"hostname": _hostname ?: @"",
        @"port": @(_port),
        @"username": _username ?: @"",
        @"domain": _domain ?: @"",
        @"security": @(_security),
        @"width": @(_width),
        @"height": @(_height),
        @"colorDepth": @(_colorDepth),
        @"audio": @(_audio),
        @"disableWallpaper": @(_disableWallpaper),
        @"disableThemes": @(_disableThemes),
    };
}

+ (instancetype)fromDictionary:(NSDictionary *)d {
    RDHost *h = [RDHost new];
    h.uuid = d[@"uuid"] ?: NSUUID.UUID.UUIDString;
    h.name = d[@"name"] ?: @"";
    h.proto = (RDProtocol)[d[@"proto"] integerValue];
    h.hostname = d[@"hostname"] ?: @"";
    h.port = (uint16_t)[d[@"port"] unsignedIntValue];
    h.username = d[@"username"] ?: @"";
    h.domain = d[@"domain"] ?: @"";
    h.security = (RDSecurity)[d[@"security"] integerValue];
    h.width = [d[@"width"] unsignedIntValue] ?: 1920;
    h.height = [d[@"height"] unsignedIntValue] ?: 1080;
    h.colorDepth = [d[@"colorDepth"] unsignedIntValue] ?: 32;
    // 기존에 저장된 연결에는 audio 키가 없다. 그때는 켠 것으로 본다.
    h.audio = d[@"audio"] ? [d[@"audio"] boolValue] : YES;
    h.disableWallpaper = [d[@"disableWallpaper"] boolValue];
    h.disableThemes = [d[@"disableThemes"] boolValue];
    return h;
}

// ---------------------------------------------------------------- 키체인

- (NSMutableDictionary *)_query {
    return [@{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kKeychainService,
        (__bridge id)kSecAttrAccount: _uuid ?: @"",
    } mutableCopy];
}

- (NSString *)loadPassword {
    NSMutableDictionary *q = [self _query];
    q[(__bridge id)kSecReturnData] = @YES;
    q[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef out = NULL;
    OSStatus st = SecItemCopyMatching((__bridge CFDictionaryRef)q, &out);
    if (st != errSecSuccess) {
        if (st != errSecItemNotFound) {
            DLogW(DLCatStorage, @"keychain read st=%d host=%@", (int)st, _name);
        }
        return nil;
    }
    NSData *d = (__bridge_transfer NSData *)out;
    return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
}

- (void)savePassword:(NSString *)password {
    NSMutableDictionary *q = [self _query];
    SecItemDelete((__bridge CFDictionaryRef)q);
    if (password.length == 0) {
        DLogI(DLCatStorage, @"keychain cleared host=%@", _name);
        return;
    }
    q[(__bridge id)kSecValueData] = [password dataUsingEncoding:NSUTF8StringEncoding];
    q[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlock;
    OSStatus st = SecItemAdd((__bridge CFDictionaryRef)q, NULL);
    // 비밀번호 자체는 절대 로그에 남기지 않는다. 성공 여부만 남긴다.
    if (st == errSecSuccess) {
        DLogI(DLCatStorage, @"keychain saved host=%@ len=%lu", _name,
              (unsigned long)password.length);
    } else {
        DLogE(DLCatStorage, @"keychain", st, @"저장 실패 host=%@", _name);
    }
}

@end

@implementation RDHostStore

+ (NSArray<RDHost *> *)allHosts {
    NSArray *raw = [NSUserDefaults.standardUserDefaults arrayForKey:kDefaultsKey];
    NSMutableArray *out = [NSMutableArray array];
    for (id d in raw) {
        if ([d isKindOfClass:NSDictionary.class]) [out addObject:[RDHost fromDictionary:d]];
    }
    return out;
}

+ (void)_save:(NSArray<RDHost *> *)hosts {
    NSMutableArray *raw = [NSMutableArray array];
    for (RDHost *h in hosts) [raw addObject:h.toDictionary];
    [NSUserDefaults.standardUserDefaults setObject:raw forKey:kDefaultsKey];
    DLogI(DLCatStorage, @"hosts saved n=%lu", (unsigned long)hosts.count);
}

+ (void)upsert:(RDHost *)host {
    NSMutableArray *all = [[self allHosts] mutableCopy];
    NSUInteger idx = NSNotFound;
    for (NSUInteger i = 0; i < all.count; i++) {
        if ([((RDHost *)all[i]).uuid isEqualToString:host.uuid]) { idx = i; break; }
    }
    if (idx == NSNotFound) [all addObject:host]; else all[idx] = host;
    [self _save:all];
}

+ (void)remove:(RDHost *)host {
    NSMutableArray *all = [[self allHosts] mutableCopy];
    [all filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(RDHost *h, id _) {
        return ![h.uuid isEqualToString:host.uuid];
    }]];
    [host savePassword:nil];
    [self _save:all];
}

+ (RDHost *)hostWithUUID:(NSString *)uuid {
    for (RDHost *h in [self allHosts]) {
        if ([h.uuid isEqualToString:uuid]) return h;
    }
    return nil;
}

@end
