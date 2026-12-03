#import "RDShots.h"
#import "DiagLog.h"

static NSString *const kShotsKey = @"rd.shots";   // uuid -> NSData(JPEG)
static const CGFloat kShotWidth  = 320;           // 타일이 400pt 라 이 정도면 충분하다
static const CGFloat kShotQuality = 0.55;
static const NSUInteger kShotMaxCount = 24;       // 환경설정이 커지지 않게 상한을 둔다

@implementation RDShots

+ (NSMutableDictionary<NSString *, NSData *> *)_load {
    NSDictionary *d = [NSUserDefaults.standardUserDefaults dictionaryForKey:kShotsKey];
    return d ? [d mutableCopy] : [NSMutableDictionary dictionary];
}

+ (void)_store:(NSDictionary *)d {
    [NSUserDefaults.standardUserDefaults setObject:d forKey:kShotsKey];
}

+ (void)saveShot:(CGImageRef)image forHostUUID:(NSString *)uuid {
    if (!image || uuid.length == 0) return;

    size_t iw = CGImageGetWidth(image), ih = CGImageGetHeight(image);
    if (iw == 0 || ih == 0) return;

    CGFloat scale = kShotWidth / (CGFloat)iw;
    CGSize out = CGSizeMake(kShotWidth, round(ih * scale));

    // 화면 비율을 그대로 유지한다. 타일에서는 가운데를 채워 보여 준다.
    UIGraphicsBeginImageContextWithOptions(out, YES, 1.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) { UIGraphicsEndImageContext(); return; }
    // CGImage 는 좌하원점이라 그대로 그리면 뒤집힌다. UIImage 로 감싸 그린다.
    UIImage *src = [UIImage imageWithCGImage:image];
    [src drawInRect:CGRectMake(0, 0, out.width, out.height)];
    UIImage *small = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (!small) return;

    NSData *jpg = UIImageJPEGRepresentation(small, kShotQuality);
    if (jpg.length == 0) return;

    NSMutableDictionary *all = [self _load];
    all[uuid] = jpg;
    // 기기를 지우기 전에 미리보기만 남는 일이 있다. 상한을 넘으면 오래된 쪽을 버린다.
    if (all.count > kShotMaxCount) {
        NSArray *keys = all.allKeys;
        for (NSUInteger i = kShotMaxCount; i < keys.count; i++) {
            if (![keys[i] isEqualToString:uuid]) [all removeObjectForKey:keys[i]];
        }
    }
    [self _store:all];
    DLogI(DLCatStorage, @"shot saved host=%@ %zux%zu -> %.0fx%.0f %luKB",
          uuid, iw, ih, out.width, out.height,
          (unsigned long)(jpg.length / 1024));
}

+ (UIImage *)shotForHostUUID:(NSString *)uuid {
    if (uuid.length == 0) return nil;
    NSData *d = [self _load][uuid];
    return d ? [UIImage imageWithData:d] : nil;
}

+ (void)removeShotForHostUUID:(NSString *)uuid {
    if (uuid.length == 0) return;
    NSMutableDictionary *all = [self _load];
    if (!all[uuid]) return;
    [all removeObjectForKey:uuid];
    [self _store:all];
    DLogI(DLCatStorage, @"shot removed host=%@", uuid);
}

@end
