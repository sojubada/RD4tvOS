#import "RDVncSession.h"
#import "RDVncAuth.h"
#import "RDHost.h"
#import "RDKeymap.h"
#import "DiagLog.h"

#import <arpa/inet.h>
#import <errno.h>
#import <fcntl.h>
#import <netdb.h>
#import <netinet/in.h>
#import <netinet/tcp.h>
#import <pthread.h>
#import <sys/socket.h>
#import <unistd.h>
#import <zlib.h>

// RFB 메시지 번호
enum { MSG_SET_PIXEL_FORMAT = 0, MSG_SET_ENCODINGS = 2, MSG_FB_UPDATE_REQ = 3,
       MSG_KEY_EVENT = 4, MSG_POINTER_EVENT = 5 };
enum { SRV_FB_UPDATE = 0, SRV_COLOURMAP = 1, SRV_BELL = 2, SRV_CUT_TEXT = 3 };

enum { ENC_RAW = 0, ENC_COPYRECT = 1, ENC_ZLIB = 6,
       ENC_CURSOR = -239, ENC_DESKTOP_SIZE = -223 };

enum { SEC_NONE = 1, SEC_VNC = 2, SEC_ARD = 30 };

// RFB 는 하드웨어 디코딩이 없다(Raw/zlib 는 CPU). 30 을 유지한다 —
// 올려 봐야 디코딩이 못 따라오고 메인 스레드만 더 먹는다.
static const NSTimeInterval kMinFrameInterval = 1.0 / 30.0;

@interface RDVncSession ()
@property (nonatomic) RDSessionState state;
@property (nonatomic) CGSize remoteSize;
@end

@implementation RDVncSession {
    RDHost   *_host;
    int       _fd;
    NSThread *_thread;
    volatile BOOL _stop;

    pthread_mutex_t _fblock;
    uint8_t  *_fb;
    size_t    _fbBytes;
    uint32_t  _fbW, _fbH;
    NSTimeInterval _lastFrameAt;

    // zlib 인코딩의 스트림은 연결 내내 이어진다. 사각형마다 새로 만들면 깨진다.
    z_stream  _zs;
    BOOL      _zsReady;
    uint8_t  *_zbuf;
    size_t    _zbufBytes;

    pthread_mutex_t _wlock;        // 보내기는 입력 스레드와 겹칠 수 있다

    uint8_t   _buttons;
    uint64_t  _frames, _framesDropped, _rects, _ptrEvents, _keyEvents, _bytesIn;
    NSString *_security;
    NSString *_serverName;
    NSInteger _lastErrno;
    NSString *_detail;
    uint64_t  _cursorChanges;
}

@synthesize delegate;

- (instancetype)initWithHost:(RDHost *)host {
    if ((self = [super init])) {
        _host = [host copy];
        _fd = -1;
        pthread_mutex_init(&_fblock, NULL);
        pthread_mutex_init(&_wlock, NULL);
        _remoteSize = host.effectiveSize;
        _state = RDSessionIdle;
        _security = @"-";
    }
    return self;
}

- (void)dealloc {
    [self disconnect];
    pthread_mutex_destroy(&_fblock);
    pthread_mutex_destroy(&_wlock);
    free(_fb);
    free(_zbuf);
    if (_zsReady) inflateEnd(&_zs);
}

- (NSString *)protocolName { return @"VNC"; }

- (NSString *)statusLine {
    return [NSString stringWithFormat:
            @"%@ %.0fx%.0f  인증 %@  프레임 %llu(드롭 %llu)  사각형 %llu  "
            @"수신 %.1fMB  포인터 %llu  키 %llu",
            [self _stateName], _remoteSize.width, _remoteSize.height, _security,
            _frames, _framesDropped, _rects, _bytesIn / 1048576.0,
            _ptrEvents, _keyEvents];
}

- (NSString *)_stateName {
    switch (_state) {
    case RDSessionIdle: return @"대기";
    case RDSessionConnecting: return @"접속 중";
    case RDSessionAuthenticating: return @"인증 중";
    case RDSessionConnected: return @"연결됨";
    case RDSessionDisconnected: return @"끊김";
    case RDSessionFailed: return @"실패";
    }
    return @"?";
}

- (void)_setState:(RDSessionState)s detail:(NSString *)detail {
    _state = s;
    _detail = detail;
    DLogI(DLCatNetwork, @"vnc state=%@ %@", [self _stateName], detail ?: @"");
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(ws) s2 = ws;
        if (s2) [s2.delegate session:s2 didChangeState:s2.state detail:detail];
    });
}

- (void)_failWith:(NSString *)msg {
    DLogE(DLCatNetwork, @"vnc", _lastErrno, @"%@", msg);
    [self _setState:RDSessionFailed detail:msg];
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(ws) s = ws;
        if (s) [s.delegate session:s didFailWithMessage:msg code:s->_lastErrno];
    });
}

// ---------------------------------------------------------------- 수명주기

- (void)connect {
    if (_thread) return;
    _stop = NO;
    [self _setState:RDSessionConnecting detail:_host.hostname];
    _thread = [[NSThread alloc] initWithTarget:self selector:@selector(_run) object:nil];
    _thread.name = @"rd4tvos.vnc";
    _thread.stackSize = 512 * 1024;
    [_thread start];
}

- (void)disconnect {
    _stop = YES;
    int fd = _fd;
    _fd = -1;
    if (fd >= 0) {
        shutdown(fd, SHUT_RDWR);   // 블로킹 read 를 깨운다
        close(fd);
    }
}

// ---------------------------------------------------------------- 소켓

- (BOOL)_connectSocket {
    char portStr[8];
    snprintf(portStr, sizeof(portStr), "%u", _host.effectivePort);

    struct addrinfo hints, *res = NULL;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    int gai = getaddrinfo(_host.hostname.UTF8String, portStr, &hints, &res);
    if (gai != 0 || !res) {
        [self _failWith:[NSString stringWithFormat:@"주소를 찾지 못했습니다 (%s)",
                         gai_strerror(gai)]];
        return NO;
    }

    int fd = -1;
    for (struct addrinfo *ai = res; ai; ai = ai->ai_next) {
        fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
        if (fd < 0) continue;

        // 연결에만 논블로킹을 쓴다. 블로킹 connect 는 시간 제한이 걸리지 않는다.
        int fl = fcntl(fd, F_GETFL, 0);
        fcntl(fd, F_SETFL, fl | O_NONBLOCK);
        int rc = connect(fd, ai->ai_addr, ai->ai_addrlen);
        if (rc < 0 && errno == EINPROGRESS) {
            fd_set wset;
            FD_ZERO(&wset);
            FD_SET(fd, &wset);
            struct timeval tv = { .tv_sec = 10, .tv_usec = 0 };
            rc = select(fd + 1, NULL, &wset, NULL, &tv);
            if (rc > 0) {
                int err = 0;
                socklen_t len = sizeof(err);
                getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len);
                rc = err ? -1 : 0;
                if (err) errno = err;
            } else {
                errno = (rc == 0) ? ETIMEDOUT : errno;
                rc = -1;
            }
        }
        fcntl(fd, F_SETFL, fl);
        if (rc == 0) break;
        _lastErrno = errno;
        close(fd);
        fd = -1;
    }
    freeaddrinfo(res);

    if (fd < 0) {
        [self _failWith:[NSString stringWithFormat:
                         @"접속하지 못했습니다 (%s). 맥에서 화면 공유가 켜져 있는지, "
                         @"주소와 포트가 맞는지 확인하십시오", strerror((int)_lastErrno)]];
        return NO;
    }

    int one = 1;
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
    struct timeval rtv = { .tv_sec = 20, .tv_usec = 0 };
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &rtv, sizeof(rtv));
    _fd = fd;
    DLogI(DLCatNetwork, @"vnc tcp 연결됨 %@:%u", _host.hostname, _host.effectivePort);
    return YES;
}

- (BOOL)_readFully:(void *)buf len:(size_t)len {
    uint8_t *p = buf;
    size_t got = 0;
    while (got < len) {
        if (_stop || _fd < 0) return NO;
        ssize_t n = recv(_fd, p + got, len - got, 0);
        if (n > 0) { got += (size_t)n; _bytesIn += (uint64_t)n; continue; }
        if (n == 0) { _lastErrno = 0; return NO; }
        if (errno == EINTR) continue;
        _lastErrno = errno;
        return NO;
    }
    return YES;
}

- (BOOL)_writeFully:(const void *)buf len:(size_t)len {
    pthread_mutex_lock(&_wlock);
    const uint8_t *p = buf;
    size_t sent = 0;
    BOOL ok = YES;
    while (sent < len) {
        if (_stop || _fd < 0) { ok = NO; break; }
        ssize_t n = send(_fd, p + sent, len - sent, 0);
        if (n > 0) { sent += (size_t)n; continue; }
        if (errno == EINTR) continue;
        _lastErrno = errno;
        ok = NO;
        break;
    }
    pthread_mutex_unlock(&_wlock);
    return ok;
}

static uint16_t rd16(const uint8_t *p) { return (uint16_t)((p[0] << 8) | p[1]); }
static uint32_t rd32(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) |
           ((uint32_t)p[2] << 8) | p[3];
}
static void wr16(uint8_t *p, uint16_t v) { p[0] = v >> 8; p[1] = v & 0xFF; }
static void wr32(uint8_t *p, uint32_t v) {
    p[0] = v >> 24; p[1] = (v >> 16) & 0xFF; p[2] = (v >> 8) & 0xFF; p[3] = v & 0xFF;
}

// ---------------------------------------------------------------- 핸드셰이크

- (BOOL)_handshake {
    uint8_t ver[12];
    if (![self _readFully:ver len:12]) {
        [self _failWith:@"서버가 응답하지 않습니다"]; return NO;
    }
    int major = 0, minor = 0;
    if (sscanf((const char *)ver, "RFB %03d.%03d", &major, &minor) != 2) {
        [self _failWith:@"VNC 서버가 아닙니다"]; return NO;
    }
    DLogI(DLCatNetwork, @"vnc 서버 버전 %d.%d", major, minor);
    int useMinor = (major > 3 || minor >= 8) ? 8 : (minor >= 7 ? 7 : 3);
    char mine[13];
    snprintf(mine, sizeof(mine), "RFB 003.%03d\n", useMinor);
    if (![self _writeFully:mine len:12]) { [self _failWith:@"버전 전송 실패"]; return NO; }

    [self _setState:RDSessionAuthenticating detail:nil];

    uint32_t chosen = 0;
    if (useMinor >= 7) {
        uint8_t n = 0;
        if (![self _readFully:&n len:1]) { [self _failWith:@"보안 방식 목록 수신 실패"]; return NO; }
        if (n == 0) {
            [self _reportServerReason:@"서버가 연결을 거부했습니다"];
            return NO;
        }
        uint8_t types[32];
        if (n > sizeof(types)) n = sizeof(types);
        if (![self _readFully:types len:n]) { [self _failWith:@"보안 방식 수신 실패"]; return NO; }

        NSMutableString *list = [NSMutableString string];
        BOOL hasArd = NO, hasVnc = NO, hasNone = NO;
        for (uint8_t i = 0; i < n; i++) {
            [list appendFormat:@"%u ", types[i]];
            if (types[i] == SEC_ARD) hasArd = YES;
            if (types[i] == SEC_VNC) hasVnc = YES;
            if (types[i] == SEC_NONE) hasNone = YES;
        }
        DLogI(DLCatAuth, @"vnc 보안 방식 [%@]", [list stringByTrimmingCharactersInSet:
                                                 NSCharacterSet.whitespaceCharacterSet]);
        // 계정이 있으면 ARD 를 먼저 쓴다 — 맥 화면 공유의 기본이다.
        if (hasArd && _host.username.length) chosen = SEC_ARD;
        else if (hasVnc) chosen = SEC_VNC;
        else if (hasArd) chosen = SEC_ARD;
        else if (hasNone) chosen = SEC_NONE;
        else {
            [self _failWith:[NSString stringWithFormat:
                             @"지원하지 않는 보안 방식입니다 [%@]", list]];
            return NO;
        }
        uint8_t pick = (uint8_t)chosen;
        if (![self _writeFully:&pick len:1]) { [self _failWith:@"보안 방식 전송 실패"]; return NO; }
    } else {
        uint8_t b[4];
        if (![self _readFully:b len:4]) { [self _failWith:@"보안 방식 수신 실패"]; return NO; }
        chosen = rd32(b);
        if (chosen == 0) { [self _reportServerReason:@"서버가 연결을 거부했습니다"]; return NO; }
    }

    _security = (chosen == SEC_ARD) ? @"ARD" : (chosen == SEC_VNC ? @"VNC" : @"없음");
    if (![self _authenticate:chosen]) return NO;

    // SecurityResult. 3.8 은 None 에서도 보낸다.
    if (useMinor >= 8 || chosen != SEC_NONE) {
        uint8_t r[4];
        if (![self _readFully:r len:4]) { [self _failWith:@"인증 결과 수신 실패"]; return NO; }
        if (rd32(r) != 0) {
            if (useMinor >= 8) {
                [self _reportServerReason:@"인증에 실패했습니다"];
            } else {
                [self _failWith:@"인증에 실패했습니다. 계정과 비밀번호를 확인하십시오"];
            }
            return NO;
        }
    }
    DLogI(DLCatAuth, @"vnc 인증 통과 (%@)", _security);
    return YES;
}

/// 3.8 은 실패 사유를 문자열로 보낸다. 그대로 보여 주는 편이 원인 찾기에 빠르다.
- (void)_reportServerReason:(NSString *)prefix {
    uint8_t lenb[4];
    NSString *reason = nil;
    if ([self _readFully:lenb len:4]) {
        uint32_t len = rd32(lenb);
        if (len > 0 && len < 4096) {
            char *buf = malloc(len + 1);
            if (buf && [self _readFully:buf len:len]) {
                buf[len] = 0;
                reason = [NSString stringWithUTF8String:buf];
            }
            free(buf);
        }
    }
    [self _failWith:reason.length ? [NSString stringWithFormat:@"%@ — %@", prefix, reason]
                                  : prefix];
}

- (BOOL)_authenticate:(uint32_t)type {
    NSString *pw = [_host loadPassword] ?: @"";
    switch (type) {
    case SEC_NONE:
        return YES;

    case SEC_VNC: {
        uint8_t challenge[16], response[16];
        if (![self _readFully:challenge len:16]) {
            [self _failWith:@"인증 챌린지 수신 실패"]; return NO;
        }
        if (!rd_vnc_auth_des(pw.UTF8String, challenge, response)) {
            [self _failWith:@"인증 응답을 만들지 못했습니다"]; return NO;
        }
        if (pw.length > 8) {
            DLogW(DLCatAuth, @"VNC 인증은 비밀번호 앞 8자만 씁니다 (len=%lu)",
                  (unsigned long)pw.length);
        }
        return [self _writeFully:response len:16];
    }

    case SEC_ARD: {
        uint8_t hdr[4];
        if (![self _readFully:hdr len:4]) { [self _failWith:@"ARD 파라미터 수신 실패"]; return NO; }
        uint16_t generator = rd16(hdr);
        uint16_t keyLength = rd16(hdr + 2);
        if (keyLength == 0 || keyLength > 512) {
            [self _failWith:@"ARD 키 길이가 이상합니다"]; return NO;
        }
        uint8_t *prime = malloc(keyLength);
        uint8_t *peer = malloc(keyLength);
        uint8_t *pub = malloc(keyLength);
        uint8_t cipher[128];
        BOOL ok = prime && peer && pub &&
                  [self _readFully:prime len:keyLength] &&
                  [self _readFully:peer len:keyLength] &&
                  rd_vnc_auth_ard(_host.username.UTF8String ?: "", pw.UTF8String,
                                  generator, keyLength, prime, peer, cipher, pub);
        if (ok) {
            ok = [self _writeFully:cipher len:sizeof(cipher)] &&
                 [self _writeFully:pub len:keyLength];
        }
        DLogI(DLCatAuth, @"ARD g=%u keyLen=%u user=%@ pw_len=%lu ok=%d",
              generator, keyLength, _host.username.length ? _host.username : @"-",
              (unsigned long)pw.length, (int)ok);
        free(prime); free(peer); free(pub);
        if (!ok) [self _failWith:@"ARD 인증 처리에 실패했습니다"];
        return ok;
    }

    default:
        [self _failWith:[NSString stringWithFormat:@"보안 방식 %u 를 지원하지 않습니다", type]];
        return NO;
    }
}

// ---------------------------------------------------------------- 초기화

- (BOOL)_initSession {
    uint8_t shared = 1;
    if (![self _writeFully:&shared len:1]) { [self _failWith:@"ClientInit 실패"]; return NO; }

    uint8_t init[24];
    if (![self _readFully:init len:24]) { [self _failWith:@"ServerInit 수신 실패"]; return NO; }
    uint16_t w = rd16(init), h = rd16(init + 2);
    uint32_t nameLen = rd32(init + 20);
    if (nameLen > 0 && nameLen < 4096) {
        char *nm = malloc(nameLen + 1);
        if (nm && [self _readFully:nm len:nameLen]) {
            nm[nameLen] = 0;
            _serverName = [NSString stringWithUTF8String:nm] ?: @"";
        }
        free(nm);
    }
    DLogI(DLCatNetwork, @"vnc ServerInit %ux%u name=%@", w, h, _serverName ?: @"-");
    [self _resizeTo:w height:h];

    // 픽셀 형식: 32bpp 리틀엔디언, R<<16 G<<8 B. 메모리 순서는 B,G,R,X 가 되어
    // CGImage 의 32Little + AlphaNoneSkipFirst 와 정확히 맞는다. 변환이 없다.
    uint8_t spf[20];
    memset(spf, 0, sizeof(spf));
    spf[0] = MSG_SET_PIXEL_FORMAT;
    spf[4] = 32;      // bits-per-pixel
    spf[5] = 24;      // depth
    spf[6] = 0;       // big-endian-flag
    spf[7] = 1;       // true-colour-flag
    wr16(spf + 8, 255); wr16(spf + 10, 255); wr16(spf + 12, 255);
    spf[14] = 16;     // red-shift
    spf[15] = 8;      // green-shift
    spf[16] = 0;      // blue-shift
    if (![self _writeFully:spf len:sizeof(spf)]) { [self _failWith:@"픽셀 형식 전송 실패"]; return NO; }

    const int32_t encodings[] = { ENC_ZLIB, ENC_COPYRECT, ENC_RAW,
                                  ENC_CURSOR, ENC_DESKTOP_SIZE };
    const int n = (int)(sizeof(encodings) / sizeof(encodings[0]));
    uint8_t se[4 + 4 * 8];
    memset(se, 0, sizeof(se));
    se[0] = MSG_SET_ENCODINGS;
    wr16(se + 2, (uint16_t)n);
    for (int i = 0; i < n; i++) wr32(se + 4 + i * 4, (uint32_t)encodings[i]);
    if (![self _writeFully:se len:4 + 4 * (size_t)n]) {
        [self _failWith:@"인코딩 전송 실패"]; return NO;
    }

    return [self _requestUpdateIncremental:NO];
}

- (BOOL)_requestUpdateIncremental:(BOOL)incremental {
    uint8_t r[10];
    r[0] = MSG_FB_UPDATE_REQ;
    r[1] = incremental ? 1 : 0;
    wr16(r + 2, 0); wr16(r + 4, 0);
    wr16(r + 6, (uint16_t)_fbW); wr16(r + 8, (uint16_t)_fbH);
    return [self _writeFully:r len:sizeof(r)];
}

- (void)_resizeTo:(uint32_t)w height:(uint32_t)h {
    pthread_mutex_lock(&_fblock);
    size_t need = (size_t)w * h * 4;
    if (need != _fbBytes) {
        free(_fb);
        _fb = calloc(1, need);
        _fbBytes = _fb ? need : 0;
    } else if (_fb) {
        memset(_fb, 0, _fbBytes);
    }
    _fbW = w;
    _fbH = h;
    pthread_mutex_unlock(&_fblock);
    _remoteSize = CGSizeMake(w, h);
    DLogI(DLCatRender, @"vnc 화면 크기 %ux%u", w, h);
}

// ---------------------------------------------------------------- 사각형

- (BOOL)_ensureZBuf:(size_t)need {
    if (_zbufBytes >= need) return YES;
    uint8_t *nb = realloc(_zbuf, need);
    if (!nb) return NO;
    _zbuf = nb;
    _zbufBytes = need;
    return YES;
}

/// 받은 픽셀을 프레임버퍼의 사각형 자리에 옮긴다. 폭이 다르므로 줄 단위로 복사한다.
- (void)_blit:(const uint8_t *)src x:(uint32_t)x y:(uint32_t)y
            w:(uint32_t)w h:(uint32_t)h {
    if (!_fb) return;
    for (uint32_t row = 0; row < h; row++) {
        uint32_t dy = y + row;
        if (dy >= _fbH) break;
        size_t dst = ((size_t)dy * _fbW + x) * 4;
        size_t cnt = (size_t)MIN(w, _fbW - x) * 4;
        if (dst + cnt > _fbBytes) break;
        memcpy(_fb + dst, src + (size_t)row * w * 4, cnt);
    }
}

- (BOOL)_readRectRaw:(uint32_t)x y:(uint32_t)y w:(uint32_t)w h:(uint32_t)h {
    size_t need = (size_t)w * h * 4;
    if (need == 0) return YES;
    if (![self _ensureZBuf:need]) return NO;
    if (![self _readFully:_zbuf len:need]) return NO;
    pthread_mutex_lock(&_fblock);
    [self _blit:_zbuf x:x y:y w:w h:h];
    pthread_mutex_unlock(&_fblock);
    return YES;
}

- (BOOL)_readRectCopy:(uint32_t)x y:(uint32_t)y w:(uint32_t)w h:(uint32_t)h {
    uint8_t s[4];
    if (![self _readFully:s len:4]) return NO;
    uint32_t sx = rd16(s), sy = rd16(s + 2);
    if (!_fb) return YES;
    pthread_mutex_lock(&_fblock);
    // 겹칠 수 있으므로 방향을 가려 복사한다. 위로 올리는 경우와 내리는 경우가 다르다.
    BOOL down = (sy < y);
    for (uint32_t i = 0; i < h; i++) {
        uint32_t row = down ? (h - 1 - i) : i;
        uint32_t dy = y + row, syy = sy + row;
        if (dy >= _fbH || syy >= _fbH) continue;
        size_t cnt = (size_t)MIN(w, MIN(_fbW - x, _fbW - sx)) * 4;
        memmove(_fb + ((size_t)dy * _fbW + x) * 4,
                _fb + ((size_t)syy * _fbW + sx) * 4, cnt);
    }
    pthread_mutex_unlock(&_fblock);
    return YES;
}

- (BOOL)_readRectZlib:(uint32_t)x y:(uint32_t)y w:(uint32_t)w h:(uint32_t)h {
    uint8_t lb[4];
    if (![self _readFully:lb len:4]) return NO;
    uint32_t clen = rd32(lb);
    if (clen > 32u * 1024 * 1024) return NO;

    uint8_t *cbuf = malloc(clen ? clen : 1);
    if (!cbuf) return NO;
    if (clen && ![self _readFully:cbuf len:clen]) { free(cbuf); return NO; }

    size_t need = (size_t)w * h * 4;
    if (![self _ensureZBuf:need]) { free(cbuf); return NO; }

    if (!_zsReady) {
        memset(&_zs, 0, sizeof(_zs));
        if (inflateInit(&_zs) != Z_OK) { free(cbuf); return NO; }
        _zsReady = YES;
    }
    _zs.next_in = cbuf;
    _zs.avail_in = clen;
    _zs.next_out = _zbuf;
    _zs.avail_out = (uInt)need;
    int rc = inflate(&_zs, Z_SYNC_FLUSH);
    BOOL ok = (rc == Z_OK || rc == Z_STREAM_END) && _zs.avail_out == 0;
    if (!ok) {
        DLogE(DLCatRender, @"zlib", rc, @"inflate 실패 남은=%u", _zs.avail_out);
    }
    free(cbuf);
    if (!ok) return NO;

    pthread_mutex_lock(&_fblock);
    [self _blit:_zbuf x:x y:y w:w h:h];
    pthread_mutex_unlock(&_fblock);
    return YES;
}

- (BOOL)_readFramebufferUpdate {
    uint8_t hdr[3];
    if (![self _readFully:hdr len:3]) return NO;
    uint16_t nrects = rd16(hdr + 1);

    for (uint16_t i = 0; i < nrects; i++) {
        uint8_t r[12];
        if (![self _readFully:r len:12]) return NO;
        uint32_t x = rd16(r), y = rd16(r + 2), w = rd16(r + 4), h = rd16(r + 6);
        int32_t enc = (int32_t)rd32(r + 8);
        _rects++;

        switch (enc) {
        case ENC_RAW:
            if (![self _readRectRaw:x y:y w:w h:h]) return NO;
            break;
        case ENC_COPYRECT:
            if (![self _readRectCopy:x y:y w:w h:h]) return NO;
            break;
        case ENC_ZLIB:
            if (![self _readRectZlib:x y:y w:w h:h]) return NO;
            break;
        case ENC_CURSOR:
            if (![self _readCursor:x y:y w:w h:h]) return NO;
            break;
        case ENC_DESKTOP_SIZE:
            [self _resizeTo:w height:h];
            // 크기가 바뀌면 전체를 다시 받아야 한다.
            if (![self _requestUpdateIncremental:NO]) return NO;
            break;
        default:
            DLogE(DLCatRender, @"vnc", enc, @"모르는 인코딩 — 더 읽을 수 없다");
            return NO;
        }
    }
    [self _publishFrame];
    return YES;
}

/// Cursor 의사 인코딩(-239). 사각형의 x,y 가 핫스팟이고 w,h 가 크기다.
/// 자료는 색상 픽셀 w*h*4 뒤에 1비트 마스크 ((w+7)/8)*h 가 붙는다.
- (BOOL)_readCursor:(uint32_t)hx y:(uint32_t)hy w:(uint32_t)w h:(uint32_t)h {
    if (w == 0 || h == 0) {
        // 크기가 0 이면 숨기라는 뜻이다.
        [self _deliverCursorKind:RDCursorKindHidden image:NULL hotspot:CGPointZero];
        return YES;
    }
    if (w > 512 || h > 512) return NO;

    size_t pixBytes = (size_t)w * h * 4;
    size_t maskBytes = (size_t)((w + 7) / 8) * h;
    uint8_t *pix = malloc(pixBytes);
    uint8_t *mask = malloc(maskBytes);
    BOOL ok = pix && mask && [self _readFully:pix len:pixBytes] &&
              [self _readFully:mask len:maskBytes];
    if (!ok) { free(pix); free(mask); return NO; }

    // 서버가 보낸 픽셀은 우리가 요청한 BGRX 다. 마스크로 알파를 채운다.
    // 알파가 0 인 자리는 RGB 도 0 으로 둔다 — premultiplied 로 그리기 때문이다.
    uint8_t *rgba = malloc(pixBytes);
    if (!rgba) { free(pix); free(mask); return NO; }
    for (uint32_t row = 0; row < h; row++) {
        const uint8_t *mrow = mask + (size_t)row * ((w + 7) / 8);
        for (uint32_t col = 0; col < w; col++) {
            size_t i = ((size_t)row * w + col) * 4;
            BOOL on = (mrow[col / 8] & (0x80 >> (col % 8))) != 0;
            if (on) {
                rgba[i + 0] = pix[i + 0];
                rgba[i + 1] = pix[i + 1];
                rgba[i + 2] = pix[i + 2];
                rgba[i + 3] = 0xFF;
            } else {
                rgba[i + 0] = rgba[i + 1] = rgba[i + 2] = rgba[i + 3] = 0;
            }
        }
    }
    free(pix);
    free(mask);

    CFDataRef data = CFDataCreate(NULL, rgba, (CFIndex)pixBytes);
    free(rgba);
    if (!data) return YES;
    CGDataProviderRef prov = CGDataProviderCreateWithCFData(data);
    CFRelease(data);
    if (!prov) return YES;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGImageRef img = CGImageCreate(w, h, 8, 32, (size_t)w * 4, cs,
                                   kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst,
                                   prov, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(cs);
    CGDataProviderRelease(prov);
    if (!img) return YES;

    [self _deliverCursorKind:RDCursorKindImage image:img
                     hotspot:CGPointMake(hx, hy)];
    CGImageRelease(img);
    return YES;
}

- (void)_deliverCursorKind:(RDCursorKind)kind image:(CGImageRef)img
                   hotspot:(CGPoint)hs {
    _cursorChanges++;
    DLogI(DLCatRender, @"cursor shape kind=%ld size=%zux%zu hotspot=%.0f,%.0f",
          (long)kind, img ? CGImageGetWidth(img) : 0,
          img ? CGImageGetHeight(img) : 0, hs.x, hs.y);
    CGImageRef retained = img ? CGImageRetain(img) : NULL;
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(ws) s = ws;
        if (s) [s.delegate session:s didChangeCursorKind:kind image:retained hotspot:hs];
        if (retained) CGImageRelease(retained);
    });
}

- (void)_publishFrame {
    NSTimeInterval now = CFAbsoluteTimeGetCurrent();
    if (now - _lastFrameAt < kMinFrameInterval) { _framesDropped++; return; }
    _lastFrameAt = now;
    if (!_fb || _fbW == 0 || _fbH == 0) return;
    _frames++;

    uint32_t w = _fbW, h = _fbH;
    CGDataProviderRef prov =
        CGDataProviderCreateWithData(NULL, _fb, (size_t)w * h * 4, NULL);
    if (!prov) return;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGImageRef img = CGImageCreate(w, h, 8, 32, (size_t)w * 4, cs,
                                   kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipFirst,
                                   prov, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(cs);
    CGDataProviderRelease(prov);
    if (!img) return;

    CGSize sz = CGSizeMake(w, h);
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(ws) s = ws;
        if (s) [s.delegate session:s didProduceFrame:img size:sz];
        CGImageRelease(img);
    });
}

// ---------------------------------------------------------------- 루프

- (void)_run {
    @autoreleasepool {
        if (![self _connectSocket]) goto done;
        if (![self _handshake]) goto done;
        if (![self _initSession]) goto done;

        [self _setState:RDSessionConnected detail:_serverName];

        while (!_stop) {
            @autoreleasepool {
                uint8_t type = 0;
                if (![self _readFully:&type len:1]) break;

                if (type == SRV_FB_UPDATE) {
                    if (![self _readFramebufferUpdate]) break;
                    if (![self _requestUpdateIncremental:YES]) break;
                } else if (type == SRV_COLOURMAP) {
                    uint8_t c[5];
                    if (![self _readFully:c len:5]) break;
                    uint16_t n = rd16(c + 3);
                    uint8_t skip[6];
                    BOOL ok = YES;
                    for (uint16_t i = 0; i < n && ok; i++) ok = [self _readFully:skip len:6];
                    if (!ok) break;
                } else if (type == SRV_BELL) {
                    // 할 일 없음
                } else if (type == SRV_CUT_TEXT) {
                    uint8_t c[7];
                    if (![self _readFully:c len:7]) break;
                    uint32_t len = rd32(c + 3);
                    // 클립보드는 범위 밖이다. 읽어서 버린다 — 안 버리면 스트림이 어긋난다.
                    uint8_t junk[512];
                    while (len > 0) {
                        size_t chunk = MIN((size_t)len, sizeof(junk));
                        if (![self _readFully:junk len:chunk]) { len = 0; break; }
                        len -= (uint32_t)chunk;
                    }
                } else {
                    DLogE(DLCatNetwork, @"vnc", type, @"모르는 서버 메시지 — 중단");
                    break;
                }
            }
        }

        DLogI(DLCatNetwork, @"vnc 루프 종료 stop=%d frames=%llu rects=%llu",
              (int)_stop, _frames, _rects);
        if (_state == RDSessionConnected) {
            [self _setState:RDSessionDisconnected detail:nil];
        }

done:
        [DiagLog logSessionSummary:@{
            @"proto": @"vnc", @"frames": @(_frames), @"drop": @(_framesDropped),
            @"rects": @(_rects), @"ptr": @(_ptrEvents), @"key": @(_keyEvents),
            @"bytes": @(_bytesIn), @"sec": _security ?: @"-",
        }];
        int fd = _fd;
        _fd = -1;
        if (fd >= 0) close(fd);
        _thread = nil;
    }
}

// ---------------------------------------------------------------- 입력

- (void)_sendPointer:(CGPoint)p {
    if (_state != RDSessionConnected) return;
    uint8_t m[6];
    m[0] = MSG_POINTER_EVENT;
    m[1] = _buttons;
    wr16(m + 2, (uint16_t)MAX(0, MIN(p.x, _remoteSize.width - 1)));
    wr16(m + 4, (uint16_t)MAX(0, MIN(p.y, _remoteSize.height - 1)));
    [self _writeFully:m len:sizeof(m)];
}

- (void)inputPointerMovedTo:(CGPoint)p buttons:(RDButtonMask)buttons {
    _ptrEvents++;
    [self _sendPointer:p];
}

- (void)inputPointerButtons:(RDButtonMask)buttons at:(CGPoint)p {
    _ptrEvents++;
    uint8_t m = 0;
    if (buttons & RDButtonLeft)   m |= 0x01;
    if (buttons & RDButtonMiddle) m |= 0x02;
    if (buttons & RDButtonRight)  m |= 0x04;
    _buttons = m;
    [self _sendPointer:p];
}

- (void)inputWheel:(NSInteger)delta at:(CGPoint)p {
    if (_state != RDSessionConnected) return;
    // RFB 에 휠 메시지는 없다. 버튼 4(위)/5(아래)를 눌렀다 떼는 것으로 보낸다.
    uint8_t bit = (delta > 0) ? 0x08 : 0x10;
    NSInteger steps = MIN(labs((long)delta), 5);
    for (NSInteger i = 0; i < steps; i++) {
        uint8_t saved = _buttons;
        _buttons = (uint8_t)(saved | bit);
        [self _sendPointer:p];
        _buttons = saved;
        [self _sendPointer:p];
    }
}

- (void)inputKeyHIDUsage:(uint16_t)usage down:(BOOL)down {
    if (_state != RDSessionConnected) return;
    uint32_t ks = rd_keysym_for_hid_usage(usage);
    if (ks == 0) {
        DLogD(DLCatInput, @"vnc unmapped hid usage 0x%02x", usage);
        return;
    }
    _keyEvents++;
    uint8_t m[8];
    memset(m, 0, sizeof(m));
    m[0] = MSG_KEY_EVENT;
    m[1] = down ? 1 : 0;
    wr32(m + 4, ks);
    [self _writeFully:m len:sizeof(m)];
}

@end
