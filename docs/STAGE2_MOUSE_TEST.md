# 2단계 시험 절차 — 실제 1679 마우스 중계

펌웨어 `x1bridge 0.2.0`. 1단계(가상 델타)는 2026-11-30 실기기 통과.

## 0. 굽기

`x1bridge-merged.bin` → 주소 `0x0`. BOOT 를 누른 채 USB 연결 → Connect → Program →
Disconnect → USB 재삽입. 네이티브 USB Serial/JTAG 는 자동 리셋이 없다.

## 1. 부팅 확인 (콘솔)

```
boot x1bridge 0.2.0 ...
x1 profile registered (...)
host synced addr_type=... addr=9c:96:d5:b1:36:78
advertising name='X1 Mouse' ...
본딩 없음 — 페어링 창을 계속 열어 둔다. 마우스 바닥 버튼 5초 길게 누름
scan start bonds=0 pair_window=1
```

마지막 두 줄이 2단계의 시작점이다. 안 나오면 central 이 안 떴다.

## 2. 마우스 페어링

마우스 바닥 버튼을 5초 길게 눌러 페어링 모드로 넣는다. 콘솔에 순서대로 나와야 한다.

| 로그 | 뜻 | 안 나오면 |
|---|---|---|
| `candidate addr=... bonded=0` | 광고를 봤다 | 마우스가 페어링 모드가 아니다. `s` 로 `adv_seen` 이 늘는지 본다 |
| `mouse connected handle=N` | 연결됐다 | RSSI 가 낮다. 보드를 가까이 |
| `encrypted bonds=1` | 본딩 성공, NVS 저장 | **여기서 막히면 `enc_fail` 이 올라간다.** `u` 로 본딩을 지우고 다시 |
| `hid svc handles=A..B` | 0x1812 발견 | 이 마우스가 HOGP 가 아니다 |
| `report-ref handle=H id=I type=1` | 입력 리포트 식별 | type 이 1 이 아니면 입력이 아니다 |
| `report map len=L parsed=1 reports=N` | 서술자 파싱 성공 | `parsed=0` 이면 `map_skipped` 를 본다 |
| `map id=.. x=OFF/BITS y=OFF/BITS` | 레이아웃 확정 | `usable=0` 이면 X·Y 를 못 찾았다 |
| `protocol mode = report(0x01)` | 보고 모드 | 없어도 진행된다(기본값) |
| `running subscribed=K/M` | **완성** | `K=0` 이면 CCCD 쓰기가 막혔다 |

`running` 까지 가면 LED 가 0.1초 점멸(애플TV 미연결) 또는 계속 켜짐(양쪽 연결)이 된다.

## 3. 중계 확인

마우스를 움직이고 콘솔에서 `s`:

- `relay rx=` 가 늘어난다 → 리포트가 들어온다
- `fwd_xy=` 가 같이 늘어난다 → X1 으로 나간다
- `unmapped=` 가 늘어나면 레이아웃이 틀렸다. `i` 로 input TRACE 를 켜고 원시 값을 본다
- `clamp=` 가 크면 1800 DPI 델타가 12비트를 넘긴다. 감도를 낮추거나 펌웨어에서 분주한다

애플TV 에서 Moonlight TV 스트림을 열고 마우스를 움직이면 커서가 따라와야 한다.

## 4. 재접속 확인 (IRK 가 실제로 저장됐는가)

마우스 전원을 끄고 10초 뒤 다시 켠다. **페어링 버튼을 누르지 않고** 붙어야 한다.

```
candidate addr=... bonded=1
mouse connected ...
encrypted bonds=1
...
running subscribed=K/M
```

여기서 `bonded=0` 으로 나오거나 붙지 않으면 IRK/RPA 해석이 안 된 것이다 —
이것이 "처음엔 되는데 전원 끄면 다시 안 붙는" 증상이고, 2단계의 핵심 확인 항목이다.

보드 전원도 끊어 보고 같은 시험을 반복한다. NVS 보존을 보는 것이다.

## 5. 콘솔 명령

`s` 상태  `d` 로그 덤프  `i` input TRACE 토글  `m` 페어링 창 120초
`u` 본딩 전체 삭제  `b` 버튼·휠 중계 토글  `p` 가상 패턴  `R` 재부팅

## 되돌리기

문제가 생기면 1단계 펌웨어(커밋 `cbf7744` 이전의 `x1bridge 0.1.0`)로 되돌린다.
2단계는 1단계 코드를 고치지 않고 모듈만 추가했으므로 `hidparse.c`·`hidcent.c` 를
빼고 `x1_init()`/`x1_start()` 를 다시 합치면 1단계와 같아진다.
