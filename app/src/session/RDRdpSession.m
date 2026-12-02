#import "RDRdpSession.h"
#import "RDHost.h"
#import "RDKeymap.h"
#import "DiagLog.h"

#import <freerdp/freerdp.h>
#import <freerdp/gdi/gdi.h>
#import <freerdp/input.h>
#import <freerdp/settings.h>
#import <freerdp/update.h>
#import <freerdp/codec/color.h>
#import <freerdp/client/channels.h>
#import <freerdp/client/cmdline.h>
#import <freerdp/channels/channels.h>
#import <freerdp/channels/rdpgfx.h>
#import <freerdp/gdi/gfx.h>
#import <freerdp/graphics.h>
#import <winpr/synch.h>

#import <pthread.h>

// 프레임 전달 주기 상한.
// 30fps 로 잡아 뒀던 것은 소프트웨어 디코딩을 전제한 값이다. GFX + H.264 를 켜면
// 디코딩이 VideoToolbox(A15 하드웨어)로 가므로 메인 스레드가 하는 일은
// CGImage 를 레이어에 거는 것뿐이다. 60 으로 올린다.
// 윈도우 쪽도 DWMFRAMEINTERVAL=15 를 넣어야 60 이 나온다 — 서버 기본 상한이 30 이다.
static const NSTimeInterval kMinFrameInterval = 1.0 / 60.0;

typedef struct {
    rdpContext _p;
    void      *owner;          // __bridge RDRdpSession
} RDContext;

// 커서 하나. FreeRDP 가 rdpPointer 를 size 만큼 잡아 주므로 뒤에 우리 필드를 붙인다.
typedef struct {
    rdpPointer  p;
    CGImageRef  img;
} RDPointerEx;

@interface RDRdpSession ()
@property (nonatomic) RDSessionState state;
@property (nonatomic) CGSize remoteSize;
@end

@implementation RDRdpSession {
    RDHost          *_host;
    freerdp         *_instance;
    RDContext       *_ctx;

    NSThread        *_thread;
    volatile BOOL    _stop;

    pthread_mutex_t  _qlock;
    NSMutableArray<dispatch_block_t> *_queue;
    // 입력이 들어오면 이벤트 루프를 즉시 깨운다. 없으면 대기 시간만큼(최대 10ms)
    // 커서가 늦게 움직인다 — 마우스에서는 그 차이가 바로 느껴진다.
    HANDLE           _inputEvent;

    // 프레임 버퍼 — 세션 스레드가 채우고 메인 스레드가 읽는다
    pthread_mutex_t  _fblock;
    uint8_t         *_fb;
    size_t           _fbBytes;
    uint32_t         _fbW, _fbH, _fbStride;
    NSTimeInterval   _lastFrameAt;

    // 통계 — 숫자가 없는 로그는 다음 릴리즈를 부른다
    uint64_t _frames, _framesDropped, _ptrEvents, _keyEvents, _wheelEvents;
    uint32_t _lastError;
    NSString *_traceId;
    NSString *_detail;
    NSMutableSet<NSString *> *_channels;   // 지금 올라와 있는 채널
    RDCursorKind _cursorKind;
    CGImageRef   _cursorImage;             // 소유하지 않는다. rdpPointer 가 들고 있다
    uint64_t     _cursorChanges;
}

@synthesize delegate;

- (instancetype)initWithHost:(RDHost *)host {
    if ((self = [super init])) {
        _host = [host copy];
        _queue = [NSMutableArray array];
        _channels = [NSMutableSet set];
        pthread_mutex_init(&_qlock, NULL);
        pthread_mutex_init(&_fblock, NULL);
        _inputEvent = CreateEvent(NULL, FALSE, FALSE, NULL);   // auto-reset
        _remoteSize = host.effectiveSize;
        _state = RDSessionIdle;
    }
    return self;
}

- (void)dealloc {
    [self disconnect];
    pthread_mutex_destroy(&_qlock);
    pthread_mutex_destroy(&_fblock);
    if (_inputEvent) CloseHandle(_inputEvent);
    if (_fb) free(_fb);
}

- (NSString *)protocolName { return @"RDP"; }

- (NSString *)statusLine {
    NSString *ch = _channels.count
        ? [[_channels.allObjects sortedArrayUsingSelector:@selector(compare:)]
           componentsJoinedByString:@","]
        : @"없음";
    return [NSString stringWithFormat:
            @"%@ %.0fx%.0f  프레임 %llu(드롭 %llu)  포인터 %llu  키 %llu  "
            @"채널 %@  오류 0x%08x",
            [self _stateName], _remoteSize.width, _remoteSize.height,
            _frames, _framesDropped, _ptrEvents, _keyEvents, ch, _lastError];
}

- (void)deliverCursorKind:(RDCursorKind)kind image:(CGImageRef)image
                  hotspot:(CGPoint)hotspot {
    if (kind == _cursorKind && image == _cursorImage) return;
    _cursorKind = kind;
    _cursorImage = image;
    _cursorChanges++;
    DLogI(DLCatRender, @"cursor shape kind=%ld size=%zux%zu hotspot=%.0f,%.0f",
          (long)kind, image ? CGImageGetWidth(image) : 0,
          image ? CGImageGetHeight(image) : 0, hotspot.x, hotspot.y);
    CGImageRef retained = image ? CGImageRetain(image) : NULL;
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(ws) s = ws;
        if (s) [s.delegate session:s didChangeCursorKind:kind image:retained hotspot:hotspot];
        if (retained) CGImageRelease(retained);
    });
}

- (void)noteChannel:(NSString *)name up:(BOOL)up {
    if (!name) return;
    @synchronized (_channels) {
        if (up) [_channels addObject:name]; else [_channels removeObject:name];
    }
    DLogI(DLCatNetwork, @"channel %@ %@", name, up ? @"연결" : @"해제");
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
    DLogI(DLCatNetwork, @"state=%@ %@", [self _stateName], detail ?: @"");
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(ws) s2 = ws;
        if (s2) [s2.delegate session:s2 didChangeState:s2.state detail:detail];
    });
}

- (void)_failWith:(NSString *)msg code:(NSInteger)code {
    DLogE(DLCatNetwork, @"rdp", code, @"%@", msg);
    [self _setState:RDSessionFailed detail:msg];
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(ws) s = ws;
        if (s) [s.delegate session:s didFailWithMessage:msg code:code];
    });
}

// ---------------------------------------------------------------- 수명주기

- (void)connect {
    if (_thread) return;
    _traceId = [DiagLog newTraceId];
    _stop = NO;
    [self _setState:RDSessionConnecting detail:_host.hostname];
    _thread = [[NSThread alloc] initWithTarget:self selector:@selector(_run) object:nil];
    _thread.name = @"rd4tvos.rdp";
    // 기본 512KB 로는 FreeRDP 의 디코더 스택이 빠듯하다.
    _thread.stackSize = 1024 * 1024;
    [_thread start];
}

- (void)disconnect {
    if (!_thread) return;
    _stop = YES;
    DLogI(DLCatNetwork, @"disconnect requested");
}

// ---------------------------------------------------------------- 콜백

static BOOL rd_pre_connect(freerdp *instance) {
    RDRdpSession *self_ = (__bridge RDRdpSession *)(((RDContext *)instance->context)->owner);
    return [self_ _preConnect];
}

// GFX 파이프라인은 채널이 붙는 시점에 gdi 와 연결해야 한다. 이 연결을 빠뜨리면
// 채널은 올라오지만 프레임이 화면에 그려지지 않는다(까만 화면).
static void rd_channel_connected(void *ctx, const ChannelConnectedEventArgs *e) {
    rdpContext *context = (rdpContext *)ctx;
    RDRdpSession *self_ = (__bridge RDRdpSession *)(((RDContext *)context)->owner);
    if (strcmp(e->name, RDPGFX_DVC_CHANNEL_NAME) == 0) {
        gdi_graphics_pipeline_init(context->gdi, (RdpgfxClientContext *)e->pInterface);
        [self_ noteChannel:@"rdpgfx" up:YES];
    } else {
        [self_ noteChannel:[NSString stringWithUTF8String:e->name] up:YES];
    }
}

static void rd_channel_disconnected(void *ctx, const ChannelDisconnectedEventArgs *e) {
    rdpContext *context = (rdpContext *)ctx;
    RDRdpSession *self_ = (__bridge RDRdpSession *)(((RDContext *)context)->owner);
    if (strcmp(e->name, RDPGFX_DVC_CHANNEL_NAME) == 0) {
        gdi_graphics_pipeline_uninit(context->gdi, (RdpgfxClientContext *)e->pInterface);
    }
    [self_ noteChannel:[NSString stringWithUTF8String:e->name] up:NO];
}

// 커서 모양. 원격이 보낸 그림과 핫스팟을 그대로 쓴다.
// 그림의 왼쪽 위를 클릭 지점으로 쓰면 아이콘을 정확히 누르지 못한다.
static BOOL rd_pointer_new(rdpContext *context, rdpPointer *pointer) {
    RDPointerEx *ex = (RDPointerEx *)pointer;
    ex->img = NULL;
    if (pointer->width == 0 || pointer->height == 0) return TRUE;
    if (pointer->width > 512 || pointer->height > 512) return TRUE;

    size_t stride = (size_t)pointer->width * 4;
    size_t bytes = stride * pointer->height;
    BYTE *buf = calloc(1, bytes);
    if (!buf) return FALSE;

    // AND/XOR 마스크를 알파가 있는 BGRA 로 펼친다. FreeRDP 가 1bpp·색상 커서,
    // 반전 픽셀까지 처리해 준다 — 직접 풀면 반전 커서에서 틀린다.
    if (!freerdp_image_copy_from_pointer_data(
            buf, PIXEL_FORMAT_BGRA32, (UINT32)stride, 0, 0,
            pointer->width, pointer->height,
            pointer->xorMaskData, pointer->lengthXorMask,
            pointer->andMaskData, pointer->lengthAndMask,
            pointer->xorBpp, &context->gdi->palette)) {
        free(buf);
        return TRUE;   // 모양만 못 쓰는 것이다. 세션을 끊지 않는다.
    }

    CFDataRef data = CFDataCreate(NULL, buf, (CFIndex)bytes);
    free(buf);
    if (!data) return TRUE;
    CGDataProviderRef prov = CGDataProviderCreateWithCFData(data);
    CFRelease(data);
    if (!prov) return TRUE;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    ex->img = CGImageCreate(pointer->width, pointer->height, 8, 32, stride, cs,
                            kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst,
                            prov, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(cs);
    CGDataProviderRelease(prov);
    return TRUE;
}

static void rd_pointer_free(rdpContext *context, rdpPointer *pointer) {
    (void)context;
    RDPointerEx *ex = (RDPointerEx *)pointer;
    if (ex->img) { CGImageRelease(ex->img); ex->img = NULL; }
}

static BOOL rd_pointer_set(rdpContext *context, rdpPointer *pointer) {
    RDRdpSession *self_ = (__bridge RDRdpSession *)(((RDContext *)context)->owner);
    RDPointerEx *ex = (RDPointerEx *)pointer;
    if (!ex->img) {
        [self_ deliverCursorKind:RDCursorKindDefault image:NULL hotspot:CGPointZero];
        return TRUE;
    }
    [self_ deliverCursorKind:RDCursorKindImage image:ex->img
                     hotspot:CGPointMake(pointer->xPos, pointer->yPos)];
    return TRUE;
}

static BOOL rd_pointer_set_null(rdpContext *context) {
    RDRdpSession *self_ = (__bridge RDRdpSession *)(((RDContext *)context)->owner);
    [self_ deliverCursorKind:RDCursorKindHidden image:NULL hotspot:CGPointZero];
    return TRUE;
}

static BOOL rd_pointer_set_default(rdpContext *context) {
    RDRdpSession *self_ = (__bridge RDRdpSession *)(((RDContext *)context)->owner);
    [self_ deliverCursorKind:RDCursorKindDefault image:NULL hotspot:CGPointZero];
    return TRUE;
}

static BOOL rd_pointer_set_position(rdpContext *context, UINT32 x, UINT32 y) {
    // 서버가 커서를 옮기라고 하는 경우(창 열림 등). 지금은 따르지 않는다 —
    // 로컬 커서가 주인이고, 따라가면 사용자가 움직이던 손과 어긋난다.
    (void)context; (void)x; (void)y;
    return TRUE;
}

static BOOL rd_post_connect(freerdp *instance) {
    RDRdpSession *self_ = (__bridge RDRdpSession *)(((RDContext *)instance->context)->owner);
    return [self_ _postConnect];
}

static void rd_post_disconnect(freerdp *instance) {
    RDRdpSession *self_ = (__bridge RDRdpSession *)(((RDContext *)instance->context)->owner);
    [self_ _postDisconnect];
}

static BOOL rd_begin_paint(rdpContext *context) {
    rdpGdi *gdi = context->gdi;
    if (gdi && gdi->primary && gdi->primary->hdc && gdi->primary->hdc->hwnd) {
        gdi->primary->hdc->hwnd->invalid->null = TRUE;
        gdi->primary->hdc->hwnd->ninvalid = 0;
    }
    return TRUE;
}

static BOOL rd_end_paint(rdpContext *context) {
    RDRdpSession *self_ = (__bridge RDRdpSession *)(((RDContext *)context)->owner);
    [self_ _endPaint];
    return TRUE;
}

static BOOL rd_desktop_resize(rdpContext *context) {
    RDRdpSession *self_ = (__bridge RDRdpSession *)(((RDContext *)context)->owner);
    return [self_ _desktopResize];
}

static DWORD rd_verify_cert(freerdp *instance, const char *host, UINT16 port,
                            const char *common_name, const char *subject,
                            const char *issuer, const char *fingerprint, DWORD flags) {
    // 집 안 LAN 의 자기 PC 가 대상이다. 지문을 로그에 남기고 받아들인다.
    // 바뀌면 로그에서 바로 보인다 — 조용히 넘어가지 않게 하는 것이 요점이다.
    DLogW(DLCatAuth, @"cert host=%s:%u cn=%s issuer=%s fp=%s flags=0x%x",
          host ?: "-", port, common_name ?: "-", issuer ?: "-", fingerprint ?: "-",
          (unsigned)flags);
    return 2;   // 2 = 이번 연결과 이후 모두 수락
}

static BOOL rd_authenticate_ex(freerdp *instance, char **username, char **password,
                               char **domain, rdp_auth_reason reason) {
    // 자격증명은 이미 settings 에 넣었다. 여기서 되물으면 접속이 막힌다.
    // (3.25.0 부터 Authenticate 대신 AuthenticateEx 를 쓴다. reason 으로 어느 단계인지 안다.)
    RDRdpSession *self_ = (__bridge RDRdpSession *)(((RDContext *)instance->context)->owner);
    NSString *why = @"인증";
    switch (reason) {
    case AUTH_NLA: why = @"NLA"; break;
    case AUTH_TLS: why = @"TLS"; break;
    case AUTH_RDP: why = @"RDP 보안"; break;
    default: break;
    }
    DLogI(DLCatAuth, @"auth 요청 reason=%d (%@)", (int)reason, why);
    [self_ _setState:RDSessionAuthenticating detail:why];
    return TRUE;
}

// ---------------------------------------------------------------- 설정

- (BOOL)_preConnect {
    rdpSettings *s = _instance->context->settings;
    RDHost *h = _host;

    freerdp_settings_set_string(s, FreeRDP_ServerHostname, h.hostname.UTF8String);
    freerdp_settings_set_uint32(s, FreeRDP_ServerPort, h.effectivePort);
    if (h.username.length) {
        freerdp_settings_set_string(s, FreeRDP_Username, h.username.UTF8String);
    }
    if (h.domain.length) {
        freerdp_settings_set_string(s, FreeRDP_Domain, h.domain.UTF8String);
    }
    NSString *pw = [h loadPassword];
    if (pw.length) {
        freerdp_settings_set_string(s, FreeRDP_Password, pw.UTF8String);
    }
    // 비밀번호는 길이만 남긴다. 값은 어디에도 남기지 않는다.
    DLogI(DLCatAuth, @"credentials user=%@ domain=%@ pw_len=%lu",
          h.username.length ? h.username : @"-", h.domain.length ? h.domain : @"-",
          (unsigned long)pw.length);

    CGSize sz = h.effectiveSize;
    freerdp_settings_set_uint32(s, FreeRDP_DesktopWidth, (UINT32)sz.width);
    freerdp_settings_set_uint32(s, FreeRDP_DesktopHeight, (UINT32)sz.height);
    freerdp_settings_set_uint32(s, FreeRDP_ColorDepth, h.colorDepth ?: 32);

    // 보안 계층. Auto 는 협상에 맡긴다.
    switch (h.security) {
    case RDSecurityNLA:
        freerdp_settings_set_bool(s, FreeRDP_NlaSecurity, TRUE);
        freerdp_settings_set_bool(s, FreeRDP_TlsSecurity, FALSE);
        freerdp_settings_set_bool(s, FreeRDP_RdpSecurity, FALSE);
        freerdp_settings_set_bool(s, FreeRDP_NegotiateSecurityLayer, FALSE);
        break;
    case RDSecurityTLS:
        freerdp_settings_set_bool(s, FreeRDP_NlaSecurity, FALSE);
        freerdp_settings_set_bool(s, FreeRDP_TlsSecurity, TRUE);
        freerdp_settings_set_bool(s, FreeRDP_RdpSecurity, FALSE);
        break;
    case RDSecurityRDP:
        freerdp_settings_set_bool(s, FreeRDP_NlaSecurity, FALSE);
        freerdp_settings_set_bool(s, FreeRDP_TlsSecurity, FALSE);
        freerdp_settings_set_bool(s, FreeRDP_RdpSecurity, TRUE);
        break;
    case RDSecurityAuto:
    default:
        freerdp_settings_set_bool(s, FreeRDP_NegotiateSecurityLayer, TRUE);
        freerdp_settings_set_bool(s, FreeRDP_NlaSecurity, TRUE);
        freerdp_settings_set_bool(s, FreeRDP_TlsSecurity, TRUE);
        freerdp_settings_set_bool(s, FreeRDP_RdpSecurity, FALSE);
        break;
    }
    freerdp_settings_set_bool(s, FreeRDP_IgnoreCertificate, TRUE);

    // 소프트웨어 GDI 로 받는다. 우리가 프레임버퍼를 직접 읽어 그린다.
    freerdp_settings_set_bool(s, FreeRDP_SoftwareGdi, TRUE);

    // GFX 파이프라인(rdpgfx)과 동적 채널을 켠다.
    //
    // 처음에는 둘 다 꺼 뒀다. 채널 애드인 로딩이 libfreerdp-client 에 있는데 의존을
    // 작게 유지하려고 그것을 빌드하지 않았기 때문이다. 그 대가가 컸다 —
    //   · 소리가 아예 막혔다(rdpsnd 가 채널이다)
    //   · VideoToolbox H.264 디코더가 컴파일돼 있는데도 쓰이지 않았다.
    //     H.264 는 GFX 파이프라인으로만 내려온다. 즉 하드웨어 가속이 놀고 있었다.
    // 그래서 client 를 빌드하는 쪽으로 판단을 뒤집었다.
    freerdp_settings_set_bool(s, FreeRDP_SupportGraphicsPipeline, TRUE);
    freerdp_settings_set_bool(s, FreeRDP_SupportDynamicChannels, TRUE);
    freerdp_settings_set_bool(s, FreeRDP_GfxH264, TRUE);
    freerdp_settings_set_bool(s, FreeRDP_GfxAVC444, TRUE);
    freerdp_settings_set_bool(s, FreeRDP_GfxAVC444v2, TRUE);
    freerdp_settings_set_bool(s, FreeRDP_GfxProgressive, TRUE);
    // 애플TV 는 메모리가 넉넉하다(2GB 상한). 작은 캐시로 줄일 이유가 없다.
    freerdp_settings_set_bool(s, FreeRDP_GfxSmallCache, FALSE);
    freerdp_settings_set_bool(s, FreeRDP_GfxThinClient, FALSE);
    freerdp_settings_set_bool(s, FreeRDP_SurfaceCommandsEnabled, TRUE);
    freerdp_settings_set_bool(s, FreeRDP_RemoteFxCodec, TRUE);
    freerdp_settings_set_bool(s, FreeRDP_NSCodec, TRUE);
    freerdp_settings_set_bool(s, FreeRDP_FastPathOutput, TRUE);
    freerdp_settings_set_bool(s, FreeRDP_FastPathInput, TRUE);
    freerdp_settings_set_bool(s, FreeRDP_BitmapCacheEnabled, TRUE);
    freerdp_settings_set_bool(s, FreeRDP_CompressionEnabled, TRUE);
    freerdp_settings_set_bool(s, FreeRDP_RefreshRect, TRUE);
    freerdp_settings_set_bool(s, FreeRDP_AutoReconnectionEnabled, TRUE);
    freerdp_settings_set_uint32(s, FreeRDP_FrameAcknowledge, 2);

    // 소리. rdpsnd 채널 + iOS 오디오 백엔드(AudioQueue)로 TV 스피커에서 난다.
    freerdp_settings_set_bool(s, FreeRDP_AudioPlayback, h.audio);
    // 녹음은 하지 않는다 — 애플TV 에 마이크가 없다.
    freerdp_settings_set_bool(s, FreeRDP_AudioCapture, FALSE);
    // 서버(PC) 스피커로도 같이 내보낼지. 기본은 아니다 — TV 에서만 들리게 한다.
    freerdp_settings_set_bool(s, FreeRDP_RemoteConsoleAudio, FALSE);
    // 클립보드는 아직 범위 밖이다.
    freerdp_settings_set_bool(s, FreeRDP_RedirectClipboard, FALSE);

    // 연결 프로파일은 주소를 보고 가른다. 같은 네트워크면 LAN, 포트 포워딩이나 DDNS 로
    // 인터넷을 거치면 대역·지연이 전혀 다르므로 WAN 으로 둬야 한다. LAN 고정으로 두면
    // 서버가 화질을 과하게 올려 끊긴다.
    BOOL privateNet = [RDRdpSession isPrivateHost:h.hostname];
    freerdp_settings_set_uint32(s, FreeRDP_ConnectionType,
                                privateNet ? CONNECTION_TYPE_LAN : CONNECTION_TYPE_WAN);
    if (!privateNet) {
        // 인터넷 경유에서는 보내는 양을 줄이는 쪽이 체감이 낫다.
        freerdp_settings_set_bool(s, FreeRDP_DisableWallpaper, TRUE);
        freerdp_settings_set_bool(s, FreeRDP_DisableThemes, TRUE);
        freerdp_settings_set_bool(s, FreeRDP_DisableMenuAnims, TRUE);
        freerdp_settings_set_bool(s, FreeRDP_AllowFontSmoothing, FALSE);
        DLogW(DLCatNetwork, @"외부 주소로 접속한다 — WAN 프로파일, 효과 끔. "
                             @"RDP 를 인터넷에 열어 두는 동안에는 계정 잠금 정책을 켜 두십시오.");
    }
    if (h.disableWallpaper) freerdp_settings_set_bool(s, FreeRDP_DisableWallpaper, TRUE);
    if (h.disableThemes)    freerdp_settings_set_bool(s, FreeRDP_DisableThemes, TRUE);
    freerdp_settings_set_bool(s, FreeRDP_DisableFullWindowDrag, TRUE);

    // 한국어 키보드(103/106). 한/영·한자 키가 제대로 가려면 여기가 맞아야 한다.
    freerdp_settings_set_uint32(s, FreeRDP_KeyboardLayout, 0x00000412);
    freerdp_settings_set_uint32(s, FreeRDP_KeyboardType, 8);
    freerdp_settings_set_uint32(s, FreeRDP_KeyboardSubType, 3);
    freerdp_settings_set_uint32(s, FreeRDP_KeyboardFunctionKey, 12);

    // 설정을 다 넣은 뒤에 부른다. 이 함수가 설정을 보고 어떤 채널을 올릴지 정한다.
    if (!freerdp_client_load_addins(_instance->context->channels, s)) {
        DLogE(DLCatNetwork, @"freerdp", -10, @"채널 로드 실패 — 소리·가속이 빠진다");
        // 치명적이지 않다. 화면은 구형 경로로 계속 간다.
    }

    DLogI(DLCatNetwork,
          @"preconnect %@:%u %.0fx%.0f depth=%u sec=%ld gfx=1 h264=1 audio=%d",
          h.hostname, h.effectivePort, sz.width, sz.height, h.colorDepth,
          (long)h.security, (int)h.audio);
    return TRUE;
}

- (BOOL)_postConnect {
    if (!gdi_init(_instance, PIXEL_FORMAT_BGRX32)) {
        [self _failWith:@"GDI 초기화 실패" code:-1];
        return FALSE;
    }
    rdpGdi *gdi = _instance->context->gdi;
    [self _adoptGdi:gdi];

    // 커서 모양 콜백 등록. gdi_init 뒤라야 graphics·palette 가 준비돼 있다.
    rdpPointer proto;
    memset(&proto, 0, sizeof(proto));
    proto.size = sizeof(RDPointerEx);
    proto.New = rd_pointer_new;
    proto.Free = rd_pointer_free;
    proto.Set = rd_pointer_set;
    proto.SetNull = rd_pointer_set_null;
    proto.SetDefault = rd_pointer_set_default;
    proto.SetPosition = rd_pointer_set_position;
    graphics_register_pointer(_instance->context->graphics, &proto);

    rdpUpdate *u = _instance->context->update;
    u->BeginPaint = rd_begin_paint;
    u->EndPaint = rd_end_paint;
    u->DesktopResize = rd_desktop_resize;

    DLogI(DLCatNetwork, @"postconnect gdi=%ux%u stride=%u",
          gdi->width, gdi->height, gdi->stride);
    [self _setState:RDSessionConnected detail:nil];
    return TRUE;
}

- (void)_postDisconnect {
    DLogI(DLCatNetwork, @"postdisconnect frames=%llu", _frames);
    gdi_free(_instance);
}

- (BOOL)_desktopResize {
    rdpGdi *gdi = _instance->context->gdi;
    rdpSettings *s = _instance->context->settings;
    UINT32 w = freerdp_settings_get_uint32(s, FreeRDP_DesktopWidth);
    UINT32 h = freerdp_settings_get_uint32(s, FreeRDP_DesktopHeight);
    DLogI(DLCatRender, @"desktop resize -> %ux%u", w, h);
    if (!gdi_resize(gdi, w, h)) {
        DLogE(DLCatRender, @"gdi", -1, @"resize 실패");
        return FALSE;
    }
    [self _adoptGdi:gdi];
    return TRUE;
}

- (void)_adoptGdi:(rdpGdi *)gdi {
    pthread_mutex_lock(&_fblock);
    size_t need = (size_t)gdi->stride * gdi->height;
    if (need != _fbBytes) {
        free(_fb);
        _fb = malloc(need);
        _fbBytes = need;
    }
    if (_fb) memset(_fb, 0, _fbBytes);
    _fbW = gdi->width;
    _fbH = gdi->height;
    _fbStride = gdi->stride;
    pthread_mutex_unlock(&_fblock);

    CGSize sz = CGSizeMake(gdi->width, gdi->height);
    _remoteSize = sz;
}

// ---------------------------------------------------------------- 프레임

- (void)_endPaint {
    NSTimeInterval now = CFAbsoluteTimeGetCurrent();
    if (now - _lastFrameAt < kMinFrameInterval) {
        _framesDropped++;
        return;
    }
    _lastFrameAt = now;

    rdpGdi *gdi = _instance->context->gdi;
    if (!gdi || !gdi->primary_buffer || !_fb) return;

    pthread_mutex_lock(&_fblock);
    size_t n = (size_t)gdi->stride * gdi->height;
    if (n > _fbBytes) n = _fbBytes;
    memcpy(_fb, gdi->primary_buffer, n);
    uint32_t w = _fbW, h = _fbH, stride = _fbStride;
    pthread_mutex_unlock(&_fblock);

    _frames++;

    // CGImage 는 여기서 만든다. 메인 스레드는 레이어에 걸기만 한다.
    CGDataProviderRef prov =
        CGDataProviderCreateWithData(NULL, _fb, (size_t)stride * h, NULL);
    if (!prov) return;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGImageRef img = CGImageCreate(w, h, 8, 32, stride, cs,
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
        // traceId 는 connect() 에서 이미 발급했다.

        _instance = freerdp_new();
        if (!_instance) { [self _failWith:@"freerdp_new 실패" code:-1]; goto done; }

        _instance->ContextSize = sizeof(RDContext);
        _instance->PreConnect = rd_pre_connect;
        _instance->PostConnect = rd_post_connect;
        _instance->PostDisconnect = rd_post_disconnect;
        _instance->AuthenticateEx = rd_authenticate_ex;
        _instance->VerifyCertificateEx = rd_verify_cert;

        if (!freerdp_context_new(_instance)) {
            [self _failWith:@"컨텍스트 생성 실패" code:-2];
            goto done;
        }
        _ctx = (RDContext *)_instance->context;
        _ctx->owner = (__bridge void *)self;

        PubSub_SubscribeChannelConnected(_instance->context->pubSub,
                                         rd_channel_connected);
        PubSub_SubscribeChannelDisconnected(_instance->context->pubSub,
                                            rd_channel_disconnected);

        if (!freerdp_connect(_instance)) {
            _lastError = freerdp_get_last_error(_instance->context);
            const char *es = freerdp_get_last_error_string(_lastError);
            NSString *msg = [self _humanError:_lastError raw:es];
            [self _failWith:msg code:(NSInteger)_lastError];
            goto cleanup;
        }

        DLogI(DLCatNetwork, @"connected — entering event loop");

        while (!_stop) {
            @autoreleasepool {
                [self _drainQueue];

                HANDLE handles[64];
                DWORD n = freerdp_get_event_handles(_instance->context, handles, 63);
                if (n == 0) {
                    DLogE(DLCatNetwork, @"rdp", -3, @"이벤트 핸들을 얻지 못했다");
                    break;
                }
                // 입력 이벤트를 같이 기다린다. 입력이 들어오면 대기가 바로 끝나
                // 다음 바퀴에서 전송된다. 폴링 간격만큼 기다리지 않는다.
                if (_inputEvent) handles[n++] = _inputEvent;
                DWORD rc = WaitForMultipleObjects(n, handles, FALSE, 20);
                if (rc == WAIT_FAILED) {
                    DLogE(DLCatNetwork, @"rdp", -4, @"WaitForMultipleObjects 실패");
                    break;
                }
                if (!freerdp_check_event_handles(_instance->context)) {
                    if (freerdp_shall_disconnect_context(_instance->context)) break;
                    _lastError = freerdp_get_last_error(_instance->context);
                    if (_lastError != 0) {
                        DLogE(DLCatNetwork, @"rdp", (NSInteger)_lastError,
                              @"check_event_handles 실패 %s",
                              freerdp_get_last_error_string(_lastError));
                        break;
                    }
                }
                if (freerdp_shall_disconnect_context(_instance->context)) break;
            }
        }

        DLogI(DLCatNetwork, @"event loop end stop=%d frames=%llu drop=%llu",
              (int)_stop, _frames, _framesDropped);
        freerdp_disconnect(_instance);
        [self _setState:RDSessionDisconnected detail:nil];

cleanup:
        freerdp_context_free(_instance);
        freerdp_free(_instance);
        _instance = NULL;
        _ctx = NULL;
done:
        [DiagLog logSessionSummary:@{
            @"frames": @(_frames), @"drop": @(_framesDropped),
            @"ptr": @(_ptrEvents), @"key": @(_keyEvents),
            @"wheel": @(_wheelEvents), @"err": @(_lastError),
        }];
        _thread = nil;
    }
}

/// 사설 대역인가. RFC1918 + 링크로컬 + 루프백 + .local 을 사설로 본다.
/// DDNS 이름(iptime.org 등)은 외부로 본다 — 이름만으로는 안에 있는지 알 수 없다.
+ (BOOL)isPrivateHost:(NSString *)host {
    if (host.length == 0) return YES;
    NSString *h = host.lowercaseString;
    if ([h isEqualToString:@"localhost"] || [h hasSuffix:@".local"]) return YES;

    NSArray<NSString *> *p = [h componentsSeparatedByString:@"."];
    if (p.count != 4) return NO;   // 이름이면 외부로 본다
    int o[4] = {0};
    for (NSUInteger i = 0; i < 4; i++) {
        NSScanner *sc = [NSScanner scannerWithString:p[i]];
        int v = 0;
        if (![sc scanInt:&v] || !sc.isAtEnd || v < 0 || v > 255) return NO;
        o[i] = v;
    }
    if (o[0] == 10) return YES;
    if (o[0] == 127) return YES;
    if (o[0] == 192 && o[1] == 168) return YES;
    if (o[0] == 172 && o[1] >= 16 && o[1] <= 31) return YES;
    if (o[0] == 169 && o[1] == 254) return YES;
    return NO;
}

- (NSString *)_humanError:(uint32_t)code raw:(const char *)raw {
    // 원인별로 다음 수가 다르다. 사용자가 읽고 바로 조치할 수 있게 번역한다.
    switch (code) {
    case 0x00020006: // ERRCONNECT_LOGON_FAILURE
        return @"계정 또는 비밀번호가 맞지 않습니다";
    case 0x00020009: // ERRCONNECT_ACCOUNT_DISABLED
        return @"계정이 비활성화되어 있습니다";
    case 0x0002000D: // ERRCONNECT_PASSWORD_EXPIRED
        return @"비밀번호가 만료되었습니다";
    case 0x00020005: // ERRCONNECT_AUTHENTICATION_FAILED
        return @"인증에 실패했습니다 (NLA). 사용자 이름을 도메인\\계정 형태로 넣어 보십시오";
    case 0x00020014: // ERRCONNECT_CONNECT_FAILED
        return @"접속하지 못했습니다. IP·포트와 PC 의 원격 데스크톱 허용을 확인하십시오";
    case 0x0002000C:
        return @"서버가 연결을 거부했습니다";
    default: break;
    }
    return [NSString stringWithFormat:@"접속 실패 (0x%08x %s)", code, raw ?: "-"];
}

- (void)_drainQueue {
    pthread_mutex_lock(&_qlock);
    NSArray *items = [_queue copy];
    [_queue removeAllObjects];
    pthread_mutex_unlock(&_qlock);
    for (dispatch_block_t b in items) b();
}

- (void)_enqueue:(dispatch_block_t)block {
    if (_state != RDSessionConnected) return;
    pthread_mutex_lock(&_qlock);
    // 입력이 밀리면 최신 것만 남긴다. 커서가 과거를 따라가면 더 나쁘다.
    if (_queue.count > 256) [_queue removeObjectsInRange:NSMakeRange(0, 128)];
    [_queue addObject:[block copy]];
    pthread_mutex_unlock(&_qlock);
    if (_inputEvent) SetEvent(_inputEvent);
}

// ---------------------------------------------------------------- 입력

static UINT16 rd_ptr_flags(RDButtonMask changedDown, RDButtonMask mask) {
    UINT16 f = 0;
    if (mask & RDButtonLeft)   f |= PTR_FLAGS_BUTTON1;
    if (mask & RDButtonRight)  f |= PTR_FLAGS_BUTTON2;
    if (mask & RDButtonMiddle) f |= PTR_FLAGS_BUTTON3;
    return f;
}

- (void)inputPointerMovedTo:(CGPoint)p buttons:(RDButtonMask)buttons {
    _ptrEvents++;
    UINT16 x = (UINT16)MAX(0, MIN(p.x, _remoteSize.width - 1));
    UINT16 y = (UINT16)MAX(0, MIN(p.y, _remoteSize.height - 1));
    __weak typeof(self) ws = self;
    [self _enqueue:^{
        __strong typeof(ws) s = ws;
        if (!s || !s->_instance) return;
        freerdp_input_send_mouse_event(s->_instance->context->input, PTR_FLAGS_MOVE, x, y);
    }];
}

- (void)inputPointerButtons:(RDButtonMask)buttons at:(CGPoint)p {
    _ptrEvents++;
    UINT16 x = (UINT16)MAX(0, MIN(p.x, _remoteSize.width - 1));
    UINT16 y = (UINT16)MAX(0, MIN(p.y, _remoteSize.height - 1));
    static RDButtonMask prev = RDButtonNone;
    RDButtonMask down = buttons & ~prev;
    RDButtonMask up = prev & ~buttons;
    prev = buttons;

    __weak typeof(self) ws = self;
    [self _enqueue:^{
        __strong typeof(ws) s = ws;
        if (!s || !s->_instance) return;
        rdpInput *in = s->_instance->context->input;
        if (down) freerdp_input_send_mouse_event(in, (UINT16)(rd_ptr_flags(down, down) | PTR_FLAGS_DOWN), x, y);
        if (up)   freerdp_input_send_mouse_event(in, rd_ptr_flags(up, up), x, y);
    }];
}

- (void)inputWheel:(NSInteger)delta at:(CGPoint)p {
    _wheelEvents++;
    __weak typeof(self) ws = self;
    [self _enqueue:^{
        __strong typeof(ws) s = ws;
        if (!s || !s->_instance) return;
        // RDP 의 휠 회전량은 하위 9비트에 들어가고 한 노치가 120 이다.
        // 음수는 PTR_FLAGS_WHEEL_NEGATIVE 와 함께 2의 보수를 9비트로 담는다.
        // 노치를 그대로 보낸다 — 부드럽게 굴리는 것은 원격 OS 가 한다.
        NSInteger notches = delta;
        while (notches != 0) {
            NSInteger step = (notches > 0) ? 1 : -1;
            UINT16 flags = PTR_FLAGS_WHEEL;
            if (step < 0) {
                flags |= PTR_FLAGS_WHEEL_NEGATIVE;
                flags |= (UINT16)((-120) & WheelRotationMask);
            } else {
                flags |= (UINT16)(120 & WheelRotationMask);
            }
            freerdp_input_send_mouse_event(s->_instance->context->input, flags, 0, 0);
            notches -= step;
        }
    }];
}

- (void)inputKeyHIDUsage:(uint16_t)usage down:(BOOL)down {
    uint16_t sc = rd_scancode_for_hid_usage(usage);
    if (sc == 0) {
        DLogD(DLCatInput, @"unmapped hid usage 0x%02x", usage);
        return;
    }
    _keyEvents++;
    UINT16 flags = down ? KBD_FLAGS_DOWN : KBD_FLAGS_RELEASE;
    if (sc & RDKEY_EXTENDED) flags |= KBD_FLAGS_EXTENDED;
    UINT8 code = (UINT8)(sc & 0xFF);

    __weak typeof(self) ws = self;
    [self _enqueue:^{
        __strong typeof(ws) s = ws;
        if (!s || !s->_instance) return;
        freerdp_input_send_keyboard_event(s->_instance->context->input, flags, code);
    }];
}

@end
