#!/usr/bin/env python3
"""Generate the selectable toolbox icon set (PNG + multi-size ICO + preview sheet)."""
from __future__ import annotations

import math
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "frontend" / "icons"
OUT.mkdir(parents=True, exist_ok=True)
S = 1024


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def diagonal_gradient(size: int, stops: list[tuple[float, tuple[int, int, int]]]) -> Image.Image:
    small = 256
    data = []
    for y in range(small):
        for x in range(small):
            t = (x + y) / (2 * (small - 1))
            for i in range(len(stops) - 1):
                t0, c0 = stops[i]
                t1, c1 = stops[i + 1]
                if t0 <= t <= t1 or i == len(stops) - 2:
                    u = 0.0 if t1 == t0 else max(0.0, min(1.0, (t - t0) / (t1 - t0)))
                    data.append(lerp(c0, c1, u))
                    break
    img = Image.new("RGB", (small, small))
    img.putdata(data)
    return img.resize((size, size), Image.Resampling.BICUBIC).convert("RGBA")


def make_tile(stops) -> Image.Image:
    grad = diagonal_gradient(S, stops)
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([32, 32, S - 32, S - 32], radius=228, fill=255)
    tile = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    tile.paste(grad, (0, 0), mask)
    return tile


def add_glow(tile: Image.Image, box, color, alpha=110, blur=120) -> Image.Image:
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(layer).ellipse(box, fill=color + (alpha,))
    layer = layer.filter(ImageFilter.GaussianBlur(blur))
    clipped = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([32, 32, S - 32, S - 32], radius=228, fill=255)
    clipped.paste(layer, (0, 0), mask)
    tile.alpha_composite(clipped)
    return tile


def finish(tile: Image.Image) -> Image.Image:
    # Subtle inner border + top highlight for a glassy edge.
    d = ImageDraw.Draw(tile)
    d.rounded_rectangle([32, 32, S - 32, S - 32], radius=228, outline=(255, 255, 255, 64), width=7)
    hi = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(hi).rounded_rectangle([64, 54, S - 64, 420], radius=200, fill=(255, 255, 255, 22))
    hi = hi.filter(ImageFilter.GaussianBlur(40))
    tile.alpha_composite(hi)
    return tile


def rrect_outline(box, radius, width, color):
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.rounded_rectangle(box, radius=radius, fill=color)
    inner = [box[0] + width, box[1] + width, box[2] - width, box[3] - width]
    d.rounded_rectangle(inner, radius=max(1, radius - width), fill=(0, 0, 0, 0))
    return layer


def screen_glyph(front=True, back=True) -> Image.Image:
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    if back:
        b = rrect_outline([168, 176, 704, 524], 62, 34, (255, 255, 255, 150))
        layer.alpha_composite(b)
    if front:
        f = rrect_outline([308, 296, 856, 644], 66, 50, (255, 255, 255, 255))
        layer.alpha_composite(f)
        d = ImageDraw.Draw(layer)
        d.rounded_rectangle([552, 640, 612, 720], radius=16, fill=(255, 255, 255, 255))
        d.rounded_rectangle([458, 706, 706, 768], radius=31, fill=(255, 255, 255, 255))
    return layer


def make_aurora():
    tile = make_tile([(0.0, (46, 107, 255)), (0.55, (123, 92, 255)), (1.0, (34, 211, 238))])
    add_glow(tile, [120, 80, 620, 560], (125, 211, 252), 130, 140)
    add_glow(tile, [560, 520, 980, 940], (167, 139, 250), 110, 150)
    tile.alpha_composite(screen_glyph(front=True, back=True))
    d = ImageDraw.Draw(tile)
    # status dot + small spark on the virtual screen
    d.ellipse([706, 650, 838, 782], fill=(18, 185, 129, 255), outline=(255, 255, 255, 235), width=14)
    d.line([(742, 718), (768, 744), (806, 694)], fill=(255, 255, 255, 255), width=20, joint="curve")
    d.rounded_rectangle([388, 356, 536, 388], radius=16, fill=(255, 255, 255, 220))
    d.rounded_rectangle([388, 416, 686, 444], radius=14, fill=(255, 255, 255, 130))
    d.rounded_rectangle([388, 472, 620, 500], radius=14, fill=(255, 255, 255, 95))
    return finish(tile)


def make_prism():
    tile = make_tile([(0.0, (9, 14, 28)), (0.55, (20, 28, 52)), (1.0, (36, 24, 64))])
    # Conic rainbow ring drawn as small arcs.
    ring = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    rd = ImageDraw.Draw(ring)
    colors = [(45, 212, 191), (56, 189, 248), (99, 102, 241), (168, 85, 247), (236, 72, 153), (251, 146, 60), (45, 212, 191)]
    cx = cy = S // 2
    r = 360
    box = [cx - r, cy - r, cx + r, cy + r]
    steps = 180
    for i in range(steps):
        a0 = i * 360 / steps
        a1 = a0 + 360 / steps + 1.2
        pos = i / (steps - 1)
        seg = pos * (len(colors) - 1)
        idx = min(int(seg), len(colors) - 2)
        col = lerp(colors[idx], colors[idx + 1], seg - idx)
        rd.arc(box, start=a0, end=a1, fill=col + (255,), width=92)
    glow = ring.filter(ImageFilter.GaussianBlur(54))
    tile.alpha_composite(glow)
    tile.alpha_composite(ring)
    # dark inner disc so the display glyph reads crisply
    inner = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(inner).ellipse([cx - 280, cy - 280, cx + 280, cy + 280], fill=(10, 16, 30, 245))
    tile.alpha_composite(inner)
    glyph = rrect_outline([362, 346, 662, 566], 46, 38, (255, 255, 255, 255))
    tile.alpha_composite(glyph)
    d = ImageDraw.Draw(tile)
    d.rounded_rectangle([486, 562, 538, 628], radius=14, fill=(255, 255, 255, 255))
    d.rounded_rectangle([414, 616, 610, 664], radius=24, fill=(255, 255, 255, 255))
    # prism triangle highlight inside the screen
    d.polygon([(512, 390), (574, 498), (450, 498)], fill=(125, 211, 252, 255))
    d.polygon([(512, 430), (546, 490), (478, 490)], fill=(30, 41, 59, 255))
    return finish(tile)


def make_orbit():
    tile = make_tile([(0.0, (13, 110, 105)), (0.55, (16, 185, 129)), (1.0, (52, 211, 153))])
    add_glow(tile, [80, 100, 640, 660], (110, 231, 183), 120, 140)
    add_glow(tile, [540, 500, 980, 960], (20, 184, 166), 100, 150)
    d = ImageDraw.Draw(tile)
    # Orbit ellipse (outline) behind the U.
    orbit = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    od = ImageDraw.Draw(orbit)
    od.ellipse([136, 310, 888, 714], outline=(255, 255, 255, 150), width=34)
    od.ellipse([770, 300, 890, 420], fill=(255, 255, 255, 255))
    orbit = orbit.rotate(-22, resample=Image.Resampling.BICUBIC, center=(S // 2, S // 2))
    tile.alpha_composite(orbit)
    # Bold rounded U monogram.
    u = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ud = ImageDraw.Draw(u)
    ud.rounded_rectangle([312, 252, 424, 640], radius=56, fill=(255, 255, 255, 255))
    ud.rounded_rectangle([600, 252, 712, 640], radius=56, fill=(255, 255, 255, 255))
    ud.rounded_rectangle([312, 520, 712, 704], radius=110, fill=(255, 255, 255, 255))
    ud.rounded_rectangle([424, 500, 600, 590], radius=36, fill=(0, 0, 0, 0))
    tile.alpha_composite(u)
    # re-draw orbit front segment over the U tail to feel dimensional
    front = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    fd = ImageDraw.Draw(front)
    fd.arc([136, 310, 888, 714], start=15, end=165, fill=(255, 255, 255, 190), width=26)
    front = front.rotate(-22, resample=Image.Resampling.BICUBIC, center=(S // 2, S // 2))
    tile.alpha_composite(front)
    return finish(tile)


def make_sunset():
    tile = make_tile([(0.0, (255, 122, 89)), (0.55, (244, 63, 94)), (1.0, (147, 51, 234))])
    add_glow(tile, [100, 80, 620, 600], (253, 186, 116), 120, 140)
    add_glow(tile, [500, 480, 980, 960], (192, 132, 252), 110, 150)
    d = ImageDraw.Draw(tile)
    # Display adapter chip body with pins.
    body = [252, 252, 772, 772]
    for i in range(5):
        p = 302 + i * 100
        d.rounded_rectangle([p, 158, p + 40, 262], radius=16, fill=(255, 255, 255, 225))
        d.rounded_rectangle([p, 762, p + 40, 866], radius=16, fill=(255, 255, 255, 225))
        d.rounded_rectangle([158, p, 262, p + 40], radius=16, fill=(255, 255, 255, 225))
        d.rounded_rectangle([762, p, 866, p + 40], radius=16, fill=(255, 255, 255, 225))
    d.rounded_rectangle(body, radius=96, fill=(255, 255, 255, 245))
    d.rounded_rectangle([296, 296, 728, 728], radius=64, fill=(24, 24, 48, 235))
    # inner virtual screen + play mark
    d.rounded_rectangle([350, 376, 674, 604], radius=42, fill=(255, 255, 255, 240))
    d.polygon([(468, 428), (588, 490), (468, 552)], fill=(244, 63, 94, 255))
    d.rounded_rectangle([466, 630, 558, 662], radius=16, fill=(255, 255, 255, 200))
    return finish(tile)


def save_icon(name: str, img: Image.Image):
    png = img.resize((256, 256), Image.Resampling.LANCZOS)
    png.save(OUT / f"{name}-256.png", "PNG")
    (OUT / f"{name}-256.rgba").write_bytes(png.convert("RGBA").tobytes())
    png.save(OUT / f"{name}.ico", format="ICO", sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
    return png


def main():
    save_icon("aurora", make_aurora())
    print("generated aurora (default icon)")


if __name__ == "__main__":
    main()
