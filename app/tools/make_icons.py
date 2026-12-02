#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
make_icons.py — tvOS 아이콘 자산을 그린다.

tvOS 아이콘은 평면 이미지가 아니라 레이어드(패럴랙스) 구조다. 리모컨으로 아이콘을
움직이면 겹이 서로 다른 속도로 밀린다. 그래서 깊이를 설계에 넣는다.

  뒤  : 심연 그라디언트 + 왼쪽 원점에서 퍼지는 소나 링
  중간: 접촉한 '화면' — 청록 테두리의 둥근 사각형
  앞  : 커서. 화면 위에 떠 보인다.

앱 화면과 같은 색을 쓴다(RDTheme.m). 어느 회사의 상표도 쓰지 않는다.
"""
import json
import math
import os
import random
import shutil

from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "Assets.xcassets")

ABYSS  = (5, 10, 18)
DEPTH  = (11, 26, 43)
SIGNAL = (127, 212, 255)
BEACON = (255, 182, 92)
INK    = (242, 249, 255)

SS = 4  # 수퍼샘플링 배율. 곡선과 사선이 깨지지 않게.


def _new(w, h, rgba=(0, 0, 0, 0)):
    return Image.new("RGBA", (w * SS, h * SS), rgba)


def _done(img, w, h):
    return img.resize((w, h), Image.LANCZOS)


def layer_back(w, h):
    """심연 그라디언트 + 소나 링. 유일하게 불투명한 겹이다."""
    img = _new(w, h, ABYSS + (255,))
    d = ImageDraw.Draw(img)
    W, H = w * SS, h * SS
    ox, oy = W * 0.16, H * 0.5

    # 방사형 그라디언트를 동심원으로 근사한다. 바깥에서 안으로 그려 덮는다.
    maxr = math.hypot(W - ox, H * 0.6) * 1.15
    steps = 64
    for i in range(steps, 0, -1):
        t = i / steps
        r = maxr * t
        f = (1.0 - t) ** 1.35
        c = tuple(int(ABYSS[k] + (DEPTH[k] - ABYSS[k]) * f) for k in range(3))
        d.ellipse([ox - r, oy - r, ox + r, oy + r], fill=c + (255,))

    # 소나 링 세 겹. 바깥으로 갈수록 옅어진다 — 신호가 멀어진다는 뜻이다.
    rings = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    rd = ImageDraw.Draw(rings)
    for idx, (rel, alpha) in enumerate([(0.26, 170), (0.48, 110), (0.72, 70), (0.96, 42)]):
        r = maxr * rel
        rd.ellipse([ox - r, oy - r, ox + r, oy + r],
                   outline=SIGNAL + (alpha,), width=int(3.0 * SS))
    rings = rings.filter(ImageFilter.GaussianBlur(1.2 * SS))
    img.alpha_composite(rings)

    # 원점. 작고 밝게, 번져 보이게.
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gr = 8.5 * SS
    gd.ellipse([ox - gr * 3, oy - gr * 3, ox + gr * 3, oy + gr * 3],
               fill=SIGNAL + (70,))
    glow = glow.filter(ImageFilter.GaussianBlur(3.5 * SS))
    img.alpha_composite(glow)
    d = ImageDraw.Draw(img)
    d.ellipse([ox - gr, oy - gr, ox + gr, oy + gr], fill=SIGNAL + (255,))

    # 맨 아래 겹은 완전 불투명이어야 한다. 알파 채널 자체를 없애 의심을 지운다.
    return _done(img, w, h).convert("RGB")


def layer_middle(w, h):
    """접촉한 '화면'. 청록 테두리의 둥근 사각형과 옅은 내부."""
    img = _new(w, h)
    W, H = w * SS, h * SS
    bw, bh = W * 0.40, H * 0.44
    bx, by = W * 0.555, H * 0.44
    box = [bx - bw / 2, by - bh / 2, bx + bw / 2, by + bh / 2]
    rad = int(min(bw, bh) * 0.14)

    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(glow).rounded_rectangle(box, radius=rad, fill=SIGNAL + (60,))
    glow = glow.filter(ImageFilter.GaussianBlur(7 * SS))
    img.alpha_composite(glow)

    d = ImageDraw.Draw(img)
    d.rounded_rectangle(box, radius=rad, fill=(14, 34, 56, 215),
                        outline=SIGNAL + (255,), width=int(3.2 * SS))
    # 받침 — 데스크톱 실루엣. 상표가 아닌 일반 형태다.
    sx = bx
    d.line([sx, box[3], sx, box[3] + H * 0.075],
           fill=SIGNAL + (200,), width=int(3.0 * SS))
    d.line([sx - W * 0.058, box[3] + H * 0.075, sx + W * 0.058, box[3] + H * 0.075],
           fill=SIGNAL + (200,), width=int(3.0 * SS))
    return _done(img, w, h)


def layer_front(w, h):
    """커서. 앱에서 그리는 것과 같은 모양이라 아이콘과 화면이 이어진다."""
    img = _new(w, h)
    W, H = w * SS, h * SS
    cw, ch = W * 0.082, H * 0.215
    cx, cy = W * 0.585, H * 0.345
    pts = [
        (cx, cy),
        (cx, cy + ch),
        (cx + cw * 0.30, cy + ch * 0.74),
        (cx + cw * 0.50, cy + ch * 1.02),
        (cx + cw * 0.70, cy + ch * 0.92),
        (cx + cw * 0.50, cy + ch * 0.64),
        (cx + cw, cy + ch * 0.62),
    ]
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).polygon([(x + 2.5 * SS, y + 3.5 * SS) for x, y in pts],
                                   fill=(0, 0, 0, 170))
    shadow = shadow.filter(ImageFilter.GaussianBlur(3.0 * SS))
    img.alpha_composite(shadow)

    d = ImageDraw.Draw(img)
    d.polygon(pts, fill=INK + (255,), outline=(8, 14, 22, 255))
    d.line(list(pts) + [pts[0]], fill=(8, 14, 22, 255), width=int(2.2 * SS),
           joint="curve")
    return _done(img, w, h)


def top_shelf(w, h, wide=False):
    """상단 선반. 가로로 길어 원점을 더 왼쪽에 두고 링을 넓게 편다."""
    img = Image.new("RGBA", (w * 2, h * 2), ABYSS + (255,))
    W, H = w * 2, h * 2
    d = ImageDraw.Draw(img)
    ox, oy = W * 0.13, H * 0.52
    maxr = math.hypot(W - ox, H * 0.6) * 1.1
    for i in range(72, 0, -1):
        t = i / 72
        r = maxr * t
        f = (1.0 - t) ** 1.7
        c = tuple(int(ABYSS[k] + (DEPTH[k] - ABYSS[k]) * f) for k in range(3))
        d.ellipse([ox - r, oy - r, ox + r, oy + r], fill=c + (255,))
    rings = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    rd = ImageDraw.Draw(rings)
    for rel, a in [(0.22, 140), (0.42, 95), (0.64, 62), (0.88, 38)]:
        r = maxr * rel
        rd.ellipse([ox - r, oy - r, ox + r, oy + r], outline=SIGNAL + (a,), width=5)
    img.alpha_composite(rings.filter(ImageFilter.GaussianBlur(2.0)))
    gr = 9
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([ox - gr * 4, oy - gr * 4, ox + gr * 4, oy + gr * 4],
                                 fill=SIGNAL + (60,))
    img.alpha_composite(glow.filter(ImageFilter.GaussianBlur(9)))
    ImageDraw.Draw(img).ellipse([ox - gr, oy - gr, ox + gr, oy + gr],
                                fill=SIGNAL + (255,))
    return img.resize((w, h), Image.LANCZOS)


def backdrop(w, h):
    """연결 화면 배경.

    원점이 아래 가운데에 있으므로 빛도 거기서 올라온다. 글자가 얹히는 위쪽은
    어둡게 둬서 대비를 지킨다 — 배경이 예뻐도 읽히지 않으면 소용없다.
    """
    img = Image.new("RGB", (w, h), ABYSS)
    d = ImageDraw.Draw(img)
    ox, oy = w * 0.5, h * 1.02          # 화면 아래 바깥. 위로 퍼지는 빛이 된다.
    maxr = math.hypot(w * 0.62, h * 1.15)
    for i in range(96, 0, -1):
        t = i / 96
        r = maxr * t
        f = (1.0 - t) ** 2.1
        c = tuple(int(ABYSS[k] + (DEPTH[k] - ABYSS[k]) * f * 1.25) for k in range(3))
        d.ellipse([ox - r, oy - r * 0.78, ox + r, oy + r * 0.78], fill=c)

    # 아주 희미한 별. 화면이 비어 보이지 않게만 한다.
    rnd = random.Random(20261202)
    stars = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    sd = ImageDraw.Draw(stars)
    for _ in range(int(w * h / 26000)):
        x = rnd.uniform(0, w)
        y = rnd.uniform(0, h * 0.82)     # 아래쪽은 빛이 밝아 별이 묻힌다
        a = rnd.randint(18, 70)
        rr = rnd.choice([0.6, 0.6, 0.9, 1.3])
        sd.ellipse([x - rr, y - rr, x + rr, y + rr], fill=(200, 226, 255, a))
    img = Image.alpha_composite(img.convert("RGBA"),
                                stars.filter(ImageFilter.GaussianBlur(0.4)))

    # 원점 바로 위의 은은한 수평 띠. 지평선처럼 보여 '멀리' 라는 느낌을 준다.
    band = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    bd = ImageDraw.Draw(band)
    bd.ellipse([-w * 0.3, h * 0.80, w * 1.3, h * 1.30], fill=SIGNAL + (26,))
    img = Image.alpha_composite(img, band.filter(ImageFilter.GaussianBlur(w / 36)))
    return img.convert("RGB")


# ---------------------------------------------------------------- 자산 카탈로그

def write_json(path, obj):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(obj, f, indent=2, ensure_ascii=False)


def imageset(dirpath, entries):
    """entries: [(filename, scale, PIL.Image or None)]"""
    images = []
    for name, scale, img in entries:
        if img is not None:
            os.makedirs(dirpath, exist_ok=True)
            img.save(os.path.join(dirpath, name))
        images.append({"idiom": "tv", "filename": name, "scale": scale})
    write_json(os.path.join(dirpath, "Contents.json"),
               {"images": images, "info": {"version": 1, "author": "xcode"}})


def imagestack(stack_dir, w, h, layers):
    # Contents.json 의 layers 는 '위에서 아래' 순서다. 마지막 항목이 맨 아래 겹이고,
    # actool 은 그 겹이 완전 불투명하기를 요구한다("must be a fully opaque bitmap").
    # 호출부는 뒤->앞 순으로 넘기므로 여기서 뒤집는다.
    ordered = list(reversed(layers))
    write_json(os.path.join(stack_dir, "Contents.json"),
               {"layers": [{"filename": "%s.imagestacklayer" % n} for n, _ in ordered],
                "info": {"version": 1, "author": "xcode"}})
    for name, fn in layers:
        ld = os.path.join(stack_dir, "%s.imagestacklayer" % name)
        write_json(os.path.join(ld, "Contents.json"),
                   {"info": {"version": 1, "author": "xcode"}})
        cs = os.path.join(ld, "Content.imageset")
        imageset(cs, [
            ("%s_1x.png" % name.lower(), "1x", fn(w, h)),
            ("%s_2x.png" % name.lower(), "2x", fn(w * 2, h * 2)),
        ])


def main():
    if os.path.isdir(OUT):
        shutil.rmtree(OUT)
    write_json(os.path.join(OUT, "Contents.json"),
               {"info": {"version": 1, "author": "xcode"}})

    brand = os.path.join(OUT, "App Icon & Top Shelf Image.brandassets")
    write_json(os.path.join(brand, "Contents.json"), {
        "assets": [
            {"filename": "App Icon.imagestack", "idiom": "tv", "role": "primary-app-icon",
             "size": "400x240"},
            {"filename": "Top Shelf Image.imageset", "idiom": "tv",
             "role": "top-shelf-image", "size": "1920x720"},
            {"filename": "Top Shelf Image Wide.imageset", "idiom": "tv",
             "role": "top-shelf-image-wide", "size": "2320x720"},
        ],
        "info": {"version": 1, "author": "xcode"},
    })

    layers = [("Back", layer_back), ("Middle", layer_middle), ("Front", layer_front)]
    imagestack(os.path.join(brand, "App Icon.imagestack"), 400, 240, layers)
    # App Store(tv-marketing) 아이콘은 만들지 않는다. 앱스토어에 올리지 않고,
    # actool 이 그 자산을 처리하려고 tvOS 시뮬레이터 런타임을 찾다가 CI 에서 깨진다.

    imageset(os.path.join(brand, "Top Shelf Image.imageset"), [
        ("top_1x.png", "1x", top_shelf(1920, 720)),
        ("top_2x.png", "2x", top_shelf(3840, 1440)),
    ])
    imageset(os.path.join(brand, "Top Shelf Image Wide.imageset"), [
        ("topwide_1x.png", "1x", top_shelf(2320, 720, wide=True)),
        ("topwide_2x.png", "2x", top_shelf(4640, 1440, wide=True)),
    ])

    # 연결 화면 배경
    imageset(os.path.join(OUT, "Backdrop.imageset"), [
        ("backdrop_1x.png", "1x", backdrop(1920, 1080)),
        ("backdrop_2x.png", "2x", backdrop(3840, 2160)),
    ])

    n = sum(len(f) for _, _, f in os.walk(OUT))
    print("자산 %d개를 %s 에 썼다" % (n, os.path.relpath(OUT, HERE)))


if __name__ == "__main__":
    main()
