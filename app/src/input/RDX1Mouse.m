#import "RDX1Mouse.h"
#import "RDInputRouter.h"
#import "DiagLog.h"

#import <CoreBluetooth/CoreBluetooth.h>

// X1 서비스. 중계기 펌웨어(firmware/x1bridge/main/x1_profile.c)와 같은 값이어야 한다.
static NSString *const kX1Service   = @"2B080000-BDB5-F6EB-24AE-9D6AB282AB63";
static NSString *const kCharProto   = @"2A4E";
static NSString *const kCharReport  = @"2A4D";
static NSString *const kDescReportRef = @"2908";

static int16_t sx12(uint16_t v) {
    v &= 0x0FFF;
    return (int16_t)((v & 0x0800) ? (int16_t)(v | 0xF000) : (int16_t)v);
}

@interface RDX1Mouse () <CBCentralManagerDelegate, CBPeripheralDelegate>
@end

@implementation RDX1Mouse {
    CBCentralManager *_central;
    CBPeripheral     *_peer;
    __weak RDInputRouter *_router;
    CBCharacteristic *_xyChar;
    CBCharacteristic *_btnChar;
    CBCharacteristic *_protoChar;
    RDButtonMask      _lastButtons;
    NSUInteger        _xyN, _btnN, _unknownN;
    BOOL              _wantScan;
}

- (instancetype)initWithRouter:(RDInputRouter *)router {
    if ((self = [super init])) {
        _router = router;
        // 백그라운드 복원은 tvOS 에서 지원되지 않는다. 옵션을 주지 않는다.
        _central = [[CBCentralManager alloc] initWithDelegate:self queue:dispatch_get_main_queue()];
    }
    return self;
}

- (void)start {
    _wantScan = YES;
    [self _scanIfPossible];
}

- (void)stop {
    _wantScan = NO;
    if (_central.isScanning) [_central stopScan];
    if (_peer) [_central cancelPeripheralConnection:_peer];
    DLogI(DLCatInput, @"x1 stop xy=%lu btn=%lu unknown=%lu",
          (unsigned long)_xyN, (unsigned long)_btnN, (unsigned long)_unknownN);
}

- (BOOL)scanning { return _central.isScanning; }
- (BOOL)connected { return _peer.state == CBPeripheralStateConnected && _xyChar != nil; }
- (NSString *)deviceName { return _peer.name; }
- (NSUInteger)xyReports { return _xyN; }
- (NSUInteger)btnReports { return _btnN; }

- (NSString *)statusLine {
    if (self.connected) {
        return [NSString stringWithFormat:@"연결됨 (%@)  좌표 %lu  버튼 %lu",
                _peer.name ?: @"X1", (unsigned long)_xyN, (unsigned long)_btnN];
    }
    if (_central.state != CBManagerStatePoweredOn) return @"블루투스가 꺼져 있습니다";
    if (_peer) return @"연결 중…";
    return _central.isScanning ? @"중계기를 찾는 중…" : @"대기";
}

- (void)_scanIfPossible {
    if (!_wantScan || _central.state != CBManagerStatePoweredOn || _peer) return;
    // 이미 붙어 있는(다른 앱이 쓰던) 기기가 있으면 스캔 없이 바로 잡는다.
    NSArray<CBPeripheral *> *known =
        [_central retrieveConnectedPeripheralsWithServices:@[[CBUUID UUIDWithString:kX1Service]]];
    if (known.count > 0) {
        DLogI(DLCatInput, @"x1 already-connected peripheral found n=%lu",
              (unsigned long)known.count);
        [self _connect:known.firstObject];
        return;
    }
    [_central scanForPeripheralsWithServices:@[[CBUUID UUIDWithString:kX1Service]]
                                     options:@{CBCentralManagerScanOptionAllowDuplicatesKey: @NO}];
    DLogI(DLCatInput, @"x1 scan start svc=%@", kX1Service);
}

- (void)_connect:(CBPeripheral *)p {
    if (_central.isScanning) [_central stopScan];
    _peer = p;
    p.delegate = self;
    [_central connectPeripheral:p options:nil];
    DLogI(DLCatInput, @"x1 connecting name=%@ id=%@", p.name ?: @"-", p.identifier.UUIDString);
}

// ---------------------------------------------------------------- central

- (void)centralManagerDidUpdateState:(CBCentralManager *)central {
    DLogI(DLCatInput, @"x1 bluetooth state=%ld", (long)central.state);
    if (central.state == CBManagerStatePoweredOn) {
        [self _scanIfPossible];
    } else {
        [_router noteSource:RDInputSourceX1 available:NO name:nil];
    }
}

- (void)centralManager:(CBCentralManager *)central
 didDiscoverPeripheral:(CBPeripheral *)peripheral
     advertisementData:(NSDictionary<NSString *,id> *)adv
                  RSSI:(NSNumber *)rssi {
    DLogI(DLCatInput, @"x1 found name=%@ rssi=%@", peripheral.name ?: @"-", rssi);
    [self _connect:peripheral];
}

- (void)centralManager:(CBCentralManager *)central
  didConnectPeripheral:(CBPeripheral *)peripheral {
    DLogI(DLCatInput, @"x1 connected — discovering services");
    [peripheral discoverServices:@[[CBUUID UUIDWithString:kX1Service]]];
}

- (void)centralManager:(CBCentralManager *)central
didFailToConnectPeripheral:(CBPeripheral *)peripheral error:(NSError *)error {
    DLogE(DLCatInput, error.domain ?: @"cb", error.code, @"x1 connect failed");
    _peer = nil;
    [self _scanIfPossible];
}

- (void)centralManager:(CBCentralManager *)central
didDisconnectPeripheral:(CBPeripheral *)peripheral error:(NSError *)error {
    DLogW(DLCatInput, @"x1 disconnected err=%@ xy=%lu btn=%lu",
          error.localizedDescription ?: @"-", (unsigned long)_xyN, (unsigned long)_btnN);
    _peer = nil;
    _xyChar = _btnChar = _protoChar = nil;
    [_router noteSource:RDInputSourceX1 available:NO name:nil];
    // 전원이 잠깐 끊겼을 수 있다. 계속 찾는다.
    [self _scanIfPossible];
}

// ---------------------------------------------------------------- peripheral

- (void)peripheral:(CBPeripheral *)peripheral didDiscoverServices:(NSError *)error {
    if (error) {
        DLogE(DLCatInput, error.domain, error.code, @"x1 discover services failed");
        return;
    }
    for (CBService *s in peripheral.services) {
        [peripheral discoverCharacteristics:nil forService:s];
    }
}

- (void)peripheral:(CBPeripheral *)peripheral
didDiscoverCharacteristicsForService:(CBService *)service
             error:(NSError *)error {
    if (error) {
        DLogE(DLCatInput, error.domain, error.code, @"x1 discover chars failed");
        return;
    }
    for (CBCharacteristic *c in service.characteristics) {
        NSString *u = c.UUID.UUIDString.uppercaseString;
        if ([u hasPrefix:kCharProto]) {
            _protoChar = c;
            // 0x00 = Boot Protocol. X1 은 이 write 로 직결 모드에 들어간다.
            uint8_t v = 0x00;
            [peripheral writeValue:[NSData dataWithBytes:&v length:1]
                 forCharacteristic:c
                              type:CBCharacteristicWriteWithResponse];
            DLogI(DLCatInput, @"x1 protocol-mode write 0x00");
        } else if ([u hasPrefix:kCharReport]) {
            // 0x2908 을 읽어야 XY 인지 버튼인지 갈린다. 고정 순서를 가정하지 않는다.
            [peripheral discoverDescriptorsForCharacteristic:c];
        }
    }
}

- (void)peripheral:(CBPeripheral *)peripheral
didDiscoverDescriptorsForCharacteristic:(CBCharacteristic *)characteristic
             error:(NSError *)error {
    if (error) {
        DLogE(DLCatInput, error.domain, error.code, @"x1 discover descriptors failed");
        return;
    }
    for (CBDescriptor *d in characteristic.descriptors) {
        if ([d.UUID.UUIDString.uppercaseString hasPrefix:kDescReportRef]) {
            [peripheral readValueForDescriptor:d];
        }
    }
}

- (void)peripheral:(CBPeripheral *)peripheral
didUpdateValueForDescriptor:(CBDescriptor *)descriptor
             error:(NSError *)error {
    if (error) {
        DLogE(DLCatInput, error.domain, error.code, @"x1 read report-ref failed");
        return;
    }
    NSData *d = nil;
    if ([descriptor.value isKindOfClass:NSData.class]) d = descriptor.value;
    else if ([descriptor.value isKindOfClass:NSNumber.class]) {
        uint16_t v = (uint16_t)[(NSNumber *)descriptor.value unsignedShortValue];
        d = [NSData dataWithBytes:&v length:2];
    }
    if (d.length < 2) return;
    const uint8_t *b = d.bytes;
    CBCharacteristic *c = descriptor.characteristic;
    // 펌웨어가 넣는 값: XY = {0x02,0x01}, 버튼·휠 = {0x01,0x01}
    if (b[0] == 0x02) {
        _xyChar = c;
        [peripheral setNotifyValue:YES forCharacteristic:c];
        DLogI(DLCatInput, @"x1 subscribe XY (report-ref %02x%02x)", b[0], b[1]);
    } else if (b[0] == 0x01) {
        _btnChar = c;
        [peripheral setNotifyValue:YES forCharacteristic:c];
        DLogI(DLCatInput, @"x1 subscribe BTN (report-ref %02x%02x)", b[0], b[1]);
    } else {
        DLogW(DLCatInput, @"x1 unknown report-ref %02x%02x — 무시", b[0], b[1]);
    }
    if (_xyChar) {
        [_router noteSource:RDInputSourceX1 available:YES name:peripheral.name ?: @"X1 Mouse"];
    }
}

- (void)peripheral:(CBPeripheral *)peripheral
didUpdateValueForCharacteristic:(CBCharacteristic *)characteristic
             error:(NSError *)error {
    if (error) {
        DLogE(DLCatInput, error.domain, error.code, @"x1 notify error");
        return;
    }
    NSData *d = characteristic.value;
    const uint8_t *b = d.bytes;

    if (characteristic == _xyChar) {
        if (d.length < 3) { _unknownN++; return; }
        int16_t dx = sx12((uint16_t)(b[0] | ((b[1] & 0x0F) << 8)));
        int16_t dy = sx12((uint16_t)((b[2] << 4) | (b[1] >> 4)));
        _xyN++;
        [_router applyDelta:CGPointMake(dx, dy) from:RDInputSourceX1];
        return;
    }

    if (characteristic == _btnChar) {
        if (d.length < 1) { _unknownN++; return; }
        _btnN++;
        RDButtonMask m = RDButtonNone;
        if (b[0] & 0x01) m |= RDButtonLeft;
        if (b[0] & 0x02) m |= RDButtonRight;
        if (b[0] & 0x04) m |= RDButtonMiddle;

        // 신형 5바이트 리포트는 XY 와 휠을 함께 싣는다. 구형 3바이트는 휠만.
        int wheel = 0;
        if (d.length >= 5) {
            int16_t dx = sx12((uint16_t)(b[1] | ((b[2] & 0x0F) << 8)));
            int16_t dy = sx12((uint16_t)((b[3] << 4) | (b[2] >> 4)));
            if (dx || dy) [_router applyDelta:CGPointMake(dx, dy) from:RDInputSourceX1];
            wheel = (int8_t)b[4];
        } else if (d.length >= 2) {
            wheel = (int8_t)b[1];
        }
        if (m != _lastButtons) {
            _lastButtons = m;
            [_router applyButtons:m from:RDInputSourceX1];
        }
        if (wheel) [_router applyWheel:wheel from:RDInputSourceX1];
        return;
    }
    _unknownN++;
}

@end
