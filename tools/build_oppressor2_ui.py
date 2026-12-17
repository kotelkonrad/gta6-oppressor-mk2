"""Procedural GTA VI weapon-wheel UI texture & font pack builder.

Generates anti-aliased RGBA8 PNG sprites for Oppressor Mk II's Lazer-style
weapon & items wheel using only the Python standard library (zero Pillow dep).
"""

from __future__ import annotations

import argparse
import math
import os
import shutil
import struct
import zlib
from pathlib import Path
from typing import Callable

WINDOWS_FONT_CANDIDATES = (
    Path(r"C:\Windows\Fonts\FRAMDCN.TTF"),
    Path(r"C:\Windows\Fonts\bahnschrift.ttf"),
    Path(r"C:\Windows\Fonts\arialbd.ttf"),
    Path(r"C:\Windows\Fonts\segoeuib.ttf"),
)


def clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else (hi if v > hi else v)


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    t = clamp((x - edge0) / max(1e-6, edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def mix(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def write_png_rgba(path: Path, width: int, height: int, pixels: bytearray) -> None:
    stride = width * 4
    raw = bytearray((stride + 1) * height)
    for y in range(height):
        raw[y * (stride + 1)] = 0
        src0 = y * stride
        dst0 = y * (stride + 1) + 1
        raw[dst0 : dst0 + stride] = pixels[src0 : src0 + stride]

    def chunk(tag: bytes, data: bytes) -> bytes:
        body = tag + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    idat = zlib.compress(bytes(raw), level=6)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")
    path.write_bytes(png)


def set_px(buf: bytearray, w: int, x: int, y: int, r: float, g: float, b: float, a: float) -> None:
    idx = (y * w + x) * 4
    buf[idx] = int(clamp(r, 0.0, 255.0) + 0.5)
    buf[idx + 1] = int(clamp(g, 0.0, 255.0) + 0.5)
    buf[idx + 2] = int(clamp(b, 0.0, 255.0) + 0.5)
    buf[idx + 3] = int(clamp(a, 0.0, 255.0) + 0.5)


def blend_over(dst: bytearray, dw: int, dh: int, src: bytearray, sw: int, sh: int, dx: int, dy: int, alpha_mul: float = 1.0) -> None:
    for sy in range(sh):
        ty = dy + sy
        if ty < 0 or ty >= dh:
            continue
        for sx in range(sw):
            tx = dx + sx
            if tx < 0 or tx >= dw:
                continue
            si = (sy * sw + sx) * 4
            sa = (src[si + 3] / 255.0) * alpha_mul
            if sa <= 0.002:
                continue
            di = (ty * dw + tx) * 4
            inv = 1.0 - sa
            dst[di] = int(clamp(src[si] * sa + dst[di] * inv, 0.0, 255.0))
            dst[di + 1] = int(clamp(src[si + 1] * sa + dst[di + 1] * inv, 0.0, 255.0))
            dst[di + 2] = int(clamp(src[si + 2] * sa + dst[di + 2] * inv, 0.0, 255.0))
            out_a = sa + (dst[di + 3] / 255.0) * inv
            dst[di + 3] = int(clamp(out_a * 255.0, 0.0, 255.0))


def blend_scaled(dst: bytearray, dw: int, dh: int, src: bytearray, sw: int, sh: int, rx: int, ry: int, rw: int, rh: int, alpha_mul: float = 1.0) -> None:
    for y in range(max(0, ry), min(dh, ry + rh)):
        v = (y - ry + 0.5) / max(1, rh) * sh - 0.5
        sy0 = int(clamp(math.floor(v), 0, sh - 1))
        for x in range(max(0, rx), min(dw, rx + rw)):
            u = (x - rx + 0.5) / max(1, rw) * sw - 0.5
            sx0 = int(clamp(math.floor(u), 0, sw - 1))
            si = (sy0 * sw + sx0) * 4
            sa = (src[si + 3] / 255.0) * alpha_mul
            if sa <= 0.002:
                continue
            di = (y * dw + x) * 4
            inv = 1.0 - sa
            dst[di] = int(clamp(src[si] * sa + dst[di] * inv, 0.0, 255.0))
            dst[di + 1] = int(clamp(src[si + 1] * sa + dst[di + 1] * inv, 0.0, 255.0))
            dst[di + 2] = int(clamp(src[si + 2] * sa + dst[di + 2] * inv, 0.0, 255.0))
            dst[di + 3] = int(clamp((sa + (dst[di + 3] / 255.0) * inv) * 255.0, 0.0, 255.0))


# --- Signed-Distance-Field Primitives ---
def sd_box(px: float, py: float, cx: float, cy: float, hx: float, hy: float, r: float = 0.0) -> float:
    dx = abs(px - cx) - (hx - r)
    dy = abs(py - cy) - (hy - r)
    qx = max(dx, 0.0)
    qy = max(dy, 0.0)
    return math.hypot(qx, qy) + min(max(dx, dy), 0.0) - r


def sd_circle(px: float, py: float, cx: float, cy: float, r: float) -> float:
    return math.hypot(px - cx, py - cy) - r


def sd_ring(px: float, py: float, cx: float, cy: float, r: float, half_t: float) -> float:
    return abs(math.hypot(px - cx, py - cy) - r) - half_t


def sd_segment(px: float, py: float, ax: float, ay: float, bx: float, by: float, r: float) -> float:
    pax, pay = px - ax, py - ay
    bax, bay = bx - ax, by - ay
    denom = bax * bax + bay * bay
    h = clamp((pax * bax + pay * bay) / denom, 0.0, 1.0) if denom > 1e-9 else 0.0
    return math.hypot(pax - bax * h, pay - bay * h) - r


def sd_poly(px: float, py: float, pts: list[tuple[float, float]]) -> float:
    n = len(pts)
    d2 = 1e18
    s = 1.0
    j = n - 1
    for i in range(n):
        ix, iy = pts[i]
        jx, jy = pts[j]
        ex, ey = jx - ix, jy - iy
        wx, wy = px - ix, py - iy
        proj = clamp((wx * ex + wy * ey) / max(1e-9, ex * ex + ey * ey), 0.0, 1.0)
        bx, by = wx - ex * proj, wy - ey * proj
        cur = bx * bx + by * by
        if cur < d2:
            d2 = cur
        c1 = py >= iy
        c2 = py < jy
        c3 = ex * wy > ey * wx
        if (c1 and c2 and c3) or ((not c1) and (not c2) and (not c3)):
            s = -s
        j = i
    return s * math.sqrt(d2)


def make_vignette(w: int = 256, h: int = 144) -> bytearray:
    buf = bytearray(w * h * 4)
    for y in range(h):
        ny = (y / (h - 1)) * 2.0 - 1.0
        for x in range(w):
            nx = (x / (w - 1)) * 2.0 - 1.0
            rad = clamp(math.hypot(nx * 0.85, ny * 0.95) / 1.25, 0.0, 1.0)
            t = rad * rad
            r = mix(36.0, 12.0, t)
            g = mix(40.0, 15.0, t)
            b = mix(50.0, 22.0, t)
            a = mix(105.0, 205.0, smoothstep(0.0, 1.0, rad))
            set_px(buf, w, x, y, r, g, b, a)
    return buf


def make_wheel_ring(size: int = 768) -> bytearray:
    buf = bytearray(size * size * 4)
    cx = (size - 1) * 0.5
    cy = (size - 1) * 0.5
    radius = size * 0.486
    half_t = 1.25
    for y in range(size):
        dy = y - cy
        for x in range(size):
            dx = x - cx
            d = abs(math.hypot(dx, dy) - radius) - half_t
            cov = clamp(0.65 - d / 1.35, 0.0, 1.0)
            if cov > 0.002:
                set_px(buf, size, x, y, 22.0, 26.0, 36.0, cov * 168.0)
    return buf


def make_card(w: int, h: int, active: bool) -> bytearray:
    buf = bytearray(w * h * 4)
    border = 4.0 if active else 2.0
    for y in range(h):
        ty = y / max(1, h - 1)
        for x in range(w):
            dx_edge = min(x, w - 1 - x)
            dy_edge = min(y, h - 1 - y)
            edge = min(dx_edge, dy_edge)
            if edge < border:
                if active:
                    set_px(buf, w, x, y, 250.0, 252.0, 255.0, 245.0)
                else:
                    set_px(buf, w, x, y, 42.0, 48.0, 60.0, 165.0)
                continue
            if not active and edge < border + 1.0:
                set_px(buf, w, x, y, 195.0, 205.0, 220.0, 42.0)
                continue
            if active:
                top_glow = 1.0 - smoothstep(0.0, 0.65, ty)
                r = mix(118.0, 220.0, top_glow)
                g = mix(128.0, 228.0, top_glow)
                b = mix(148.0, 240.0, top_glow)
                a = mix(168.0, 212.0, top_glow)
            else:
                v = 1.0 - ty
                r = mix(106.0, 148.0, v)
                g = mix(116.0, 158.0, v)
                b = mix(132.0, 174.0, v)
                a = mix(54.0, 76.0, v)
            set_px(buf, w, x, y, r, g, b, a)
    return buf


def make_accent_glow(w: int = 320, h: int = 200) -> bytearray:
    buf = bytearray(w * h * 4)
    for y in range(h):
        ty = y / max(1, h - 1)
        if ty > 0.42:
            continue
        vy = math.exp(-((ty / 0.14) ** 2))
        for x in range(w):
            nx = (x / max(1, w - 1)) * 2.0 - 1.0
            vx = math.exp(-((nx / 0.52) ** 2))
            g = vx * vy
            if g > 0.004:
                set_px(buf, w, x, y, 245.0, 78.0, 118.0, g * 185.0)
    return buf


def render_metallic_sdf(
    w: int,
    h: int,
    sdf_fn: Callable[[float, float], tuple[float, float, str]],
) -> bytearray:
    """Render an SDF icon with soft drop shadow, dark bezel outline, and metallic shading."""
    buf = bytearray(w * h * 4)
    for y in range(h):
        py = float(y)
        for x in range(w):
            px = float(x)
            d_main, spec_bias, tone = sdf_fn(px, py)
            d_shadow, _, _ = sdf_fn(px - 2.0, py - 4.0)

            out_r, out_g, out_b, out_a = 0.0, 0.0, 0.0, 0.0

            # Soft drop shadow underneath
            sh_cov = clamp(1.0 - (d_shadow + 1.0) / 7.0, 0.0, 1.0)
            if sh_cov > 0.0:
                out_a = (sh_cov * sh_cov) * 0.46

            # Crisp dark gunmetal outer rim (2.3px around shape)
            rim_cov = clamp(0.5 - (d_main - 2.2) / 1.3, 0.0, 1.0)
            if rim_cov > 0.002:
                inv = 1.0 - rim_cov
                out_r = 22.0 * rim_cov + out_r * inv
                out_g = 25.0 * rim_cov + out_g * inv
                out_b = 32.0 * rim_cov + out_b * inv
                out_a = rim_cov * 0.96 + out_a * inv

            # Metallic body fill
            fill_cov = clamp(0.5 - d_main / 1.25, 0.0, 1.0)
            if fill_cov > 0.002:
                sheen = clamp(0.58 + spec_bias * 0.42, 0.05, 1.0)
                if tone == "brass":
                    br = mix(96.0, 214.0, sheen)
                    bg = mix(88.0, 202.0, sheen)
                    bb = mix(74.0, 174.0, sheen)
                elif tone == "cyan_glow":
                    br, bg, bb = 72.0, 218.0, 255.0
                elif tone == "amber":
                    br, bg, bb = 255.0, mix(155.0, 245.0, sheen), 72.0
                elif tone == "white":
                    br, bg, bb = 248.0, 250.0, 255.0
                else:
                    br = mix(88.0, 232.0, sheen)
                    bg = mix(94.0, 238.0, sheen)
                    bb = mix(106.0, 246.0, sheen)
                inv = 1.0 - fill_cov
                out_r = br * fill_cov + out_r * inv
                out_g = bg * fill_cov + out_g * inv
                out_b = bb * fill_cov + out_b * inv
                out_a = fill_cov * 0.98 + out_a * inv

            if out_a > 0.003:
                set_px(buf, w, x, y, out_r, out_g, out_b, out_a * 255.0)
    return buf


def sdf_missile(px: float, py: float, homing_brackets: bool) -> tuple[float, float, str]:
    cy = 72.0
    # Slender horizontal rocket body + pointed nose
    body = sd_box(px, py, 114.0, cy, 46.0, 5.5, 1.5)
    nose = sd_poly(px, py, [(156.0, cy - 6.0), (190.0, cy), (156.0, cy + 6.0)])
    # Tail swept fins
    fin_top = sd_poly(px, py, [(62.0, cy - 3.5), (78.0, cy - 19.0), (92.0, cy - 19.0), (84.0, cy - 3.5)])
    fin_bot = sd_poly(px, py, [(62.0, cy + 3.5), (78.0, cy + 19.0), (92.0, cy + 19.0), (84.0, cy + 3.5)])
    # Mid collar fin
    collar = sd_box(px, py, 146.0, cy, 4.0, 9.0, 1.0)
    d = min(body, nose, fin_top, fin_bot, collar)
    sheen = 1.0 - smoothstep(cy - 10.0, cy + 8.0, py)

    if homing_brackets:
        # Four crisp corner brackets framing the missile
        bx0, bx1, by0, by1 = 50.0, 206.0, 42.0, 102.0
        leg, th = 14.0, 1.8
        br_list = [
            sd_segment(px, py, bx0, by0, bx0 + leg, by0, th),
            sd_segment(px, py, bx0, by0, bx0, by0 + leg, th),
            sd_segment(px, py, bx1 - leg, by0, bx1, by0, th),
            sd_segment(px, py, bx1, by0, bx1, by0 + leg, th),
            sd_segment(px, py, bx0, by1, bx0 + leg, by1, th),
            sd_segment(px, py, bx0, by1 - leg, bx0, by1, th),
            sd_segment(px, py, bx1 - leg, by1, bx1, by1, th),
            sd_segment(px, py, bx1, by1 - leg, bx1, by1, th),
        ]
        d_br = min(br_list)
        if d_br < d:
            return d_br, 0.9, "cyan_glow"

    tone = "steel"
    if px >= 154.0 and d < 1.5:
        sheen *= 0.85
    return d, sheen, tone


def sdf_cannon(px: float, py: float) -> tuple[float, float, str]:
    cy = 72.0
    # Left receiver/breech housing (brass-gunmetal look from screenshot)
    breech = sd_box(px, py, 90.0, cy, 32.0, 11.5, 2.5)
    top_rail = sd_box(px, py, 86.0, cy - 11.0, 14.0, 3.0, 1.0)
    shroud = sd_box(px, py, 134.0, cy - 2.0, 18.0, 7.0, 1.5)
    barrel = sd_box(px, py, 168.0, cy - 2.5, 26.0, 3.8, 1.0)
    lower_tube = sd_box(px, py, 146.0, cy + 5.5, 24.0, 3.5, 1.0)
    muzzle = sd_box(px, py, 190.0, cy - 2.5, 5.0, 5.0, 1.0)
    d = min(breech, top_rail, shroud, barrel, lower_tube, muzzle)
    sheen = 1.0 - smoothstep(cy - 13.0, cy + 12.0, py)
    tone = "brass" if px < 123.0 else "steel"
    return d, sheen, tone


def sdf_mg(px: float, py: float) -> tuple[float, float, str]:
    cy = 72.0
    receiver = sd_box(px, py, 88.0, cy + 1.0, 28.0, 11.0, 2.5)
    drum = sd_circle(px, py, 92.0, cy + 16.0, 9.5)
    b_top = sd_box(px, py, 152.0, cy - 4.0, 38.0, 3.2, 1.0)
    b_bot = sd_box(px, py, 148.0, cy + 5.0, 34.0, 3.2, 1.0)
    brace = sd_box(px, py, 166.0, cy + 0.5, 4.0, 8.5, 1.0)
    d = min(receiver, drum, b_top, b_bot, brace)
    sheen = 1.0 - smoothstep(cy - 10.0, cy + 14.0, py)
    return d, sheen, "steel"


def sdf_unarmed(px: float, py: float) -> tuple[float, float, str]:
    cx, cy = 128.0, 72.0
    ring = sd_ring(px, py, cx, cy, 31.0, 5.2)
    slash = sd_segment(px, py, cx - 22.0, cy - 22.0, cx + 22.0, cy + 22.0, 4.8)
    d = min(ring, slash)
    sheen = 1.0 - smoothstep(cy - 34.0, cy + 34.0, py)
    return d, sheen, "steel"


def sdf_flares(px: float, py: float) -> tuple[float, float, str]:
    pod = sd_box(px, py, 82.0, 52.0, 16.0, 9.0, 3.0)
    trail1 = sd_segment(px, py, 98.0, 56.0, 168.0, 94.0, 3.5)
    trail2 = sd_segment(px, py, 94.0, 62.0, 140.0, 108.0, 3.5)
    orb1 = sd_circle(px, py, 174.0, 96.0, 9.5)
    orb2 = sd_circle(px, py, 146.0, 111.0, 8.0)
    d_glow = min(trail1, trail2, orb1, orb2)
    sheen = 1.0 - smoothstep(40.0, 112.0, py)
    if d_glow < pod:
        return d_glow, sheen, "amber"
    return pod, sheen, "steel"


def sdf_chaff(px: float, py: float) -> tuple[float, float, str]:
    cx, cy = 128.0, 72.0
    core = sd_poly(px, py, [(cx, cy - 24.0), (cx + 22.0, cy), (cx, cy + 24.0), (cx - 22.0, cy)])
    c1 = sd_box(px, py, cx - 36.0, cy - 18.0, 8.0, 3.0, 1.0)
    c2 = sd_box(px, py, cx + 36.0, cy - 18.0, 8.0, 3.0, 1.0)
    c3 = sd_box(px, py, cx - 38.0, cy + 16.0, 8.0, 3.0, 1.0)
    c4 = sd_box(px, py, cx + 38.0, cy + 16.0, 8.0, 3.0, 1.0)
    d = min(core, c1, c2, c3, c4)
    sheen = 1.0 - smoothstep(cy - 28.0, cy + 28.0, py)
    return d, sheen, "cyan_glow" if d > core and min(c1, c2, c3, c4) < core else "steel"


def sdf_reload(px: float, py: float) -> tuple[float, float, str]:
    cx, cy = 128.0, 72.0
    # Circular arc missing top-right gap + arrow head
    ang = math.atan2(py - cy, px - cx)
    arc = sd_ring(px, py, cx, cy, 33.0, 4.5)
    if -0.95 < ang < -0.15:
        arc = max(arc, 12.0)
    head = sd_poly(px, py, [(158.0, 56.0), (171.0, 68.0), (147.0, 71.0)])
    # Miniature upright missile in center
    mini_body = sd_box(px, py, cx, cy + 4.0, 4.5, 13.0, 1.5)
    mini_nose = sd_poly(px, py, [(cx - 5.0, cy - 8.0), (cx, cy - 20.0), (cx + 5.0, cy - 8.0)])
    d = min(arc, head, mini_body, mini_nose)
    sheen = 1.0 - smoothstep(cy - 34.0, cy + 34.0, py)
    return d, sheen, "steel"


def sdf_flight(px: float, py: float) -> tuple[float, float, str]:
    cx, cy = 128.0, 74.0
    fuselage = sd_poly(px, py, [(cx, cy - 34.0), (cx + 12.0, cy + 24.0), (cx - 12.0, cy + 24.0)])
    wing_l = sd_poly(px, py, [(cx - 8.0, cy - 8.0), (cx - 54.0, cy + 16.0), (cx - 46.0, cy + 24.0), (cx - 6.0, cy + 14.0)])
    wing_r = sd_poly(px, py, [(cx + 8.0, cy - 8.0), (cx + 54.0, cy + 16.0), (cx + 46.0, cy + 24.0), (cx + 6.0, cy + 14.0)])
    thruster = sd_circle(px, py, cx, cy + 26.0, 7.5)
    if thruster < min(fuselage, wing_l, wing_r):
        return thruster, 0.85, "cyan_glow"
    d = min(fuselage, wing_l, wing_r)
    sheen = 1.0 - smoothstep(cy - 34.0, cy + 26.0, py)
    return d, sheen, "steel"


def build_all(out_dir: Path) -> dict[str, tuple[int, int, bytearray]]:
    out_dir.mkdir(parents=True, exist_ok=True)
    sprites: dict[str, tuple[int, int, bytearray]] = {
        "vignette": (256, 144, make_vignette(256, 144)),
        "wheel_ring": (768, 768, make_wheel_ring(768)),
        "card_idle": (320, 200, make_card(320, 200, False)),
        "card_active": (320, 200, make_card(320, 200, True)),
        "card_accent_glow": (320, 200, make_accent_glow(320, 200)),
        "icon_missile_homing": (256, 144, render_metallic_sdf(256, 144, lambda x, y: sdf_missile(x, y, True))),
        "icon_missile_free": (256, 144, render_metallic_sdf(256, 144, lambda x, y: sdf_missile(x, y, False))),
        "icon_cannon": (256, 144, render_metallic_sdf(256, 144, sdf_cannon)),
        "icon_mg": (256, 144, render_metallic_sdf(256, 144, sdf_mg)),
        "icon_unarmed": (256, 144, render_metallic_sdf(256, 144, sdf_unarmed)),
        "icon_flares": (256, 144, render_metallic_sdf(256, 144, sdf_flares)),
        "icon_chaff": (256, 144, render_metallic_sdf(256, 144, sdf_chaff)),
        "icon_reload": (256, 144, render_metallic_sdf(256, 144, sdf_reload)),
        "icon_flight": (256, 144, render_metallic_sdf(256, 144, sdf_flight)),
    }
    for name, (w, h, data) in sprites.items():
        write_png_rgba(out_dir / f"{name}.png", w, h, data)

    font_dst = out_dir / "wheel_font.ttf"
    for cand in WINDOWS_FONT_CANDIDATES:
        if cand.is_file():
            shutil.copy2(cand, font_dst)
            break

    return sprites


def render_preview(preview_path: Path, sprites: dict[str, tuple[int, int, bytearray]]) -> None:
    vw, vh = 1280, 720
    canvas = bytearray(vw * vh * 4)
    # Simulated warm dusk sky + jet blur backdrop
    for y in range(vh):
        ty = y / (vh - 1)
        for x in range(vw):
            nx = x / (vw - 1)
            r = mix(118.0, 78.0, ty) + 25.0 * math.exp(-(((nx - 0.5) * 3.0) ** 2 + ((ty - 0.6) * 3.0) ** 2))
            g = mix(126.0, 82.0, ty)
            b = mix(138.0, 92.0, ty)
            set_px(canvas, vw, x, y, r, g, b, 255.0)

    blend_scaled(canvas, vw, vh, sprites["vignette"][2], 256, 144, 0, 0, vw, vh, 1.0)
    cx, cy = vw // 2, int(vh * 0.53)
    ring_r = 165
    blend_scaled(canvas, vw, vh, sprites["wheel_ring"][2], 768, 768, cx - ring_r, cy - ring_r, ring_r * 2, ring_r * 2, 1.0)

    slots = [
        ("icon_missile_homing", 0.0, -1.0, True, False),
        ("icon_cannon", -1.0, 0.0, False, False),
        ("icon_unarmed", 1.0, 0.0, False, True),
        ("icon_mg", -0.7071, 0.7071, False, False),
        ("icon_missile_free", 0.7071, 0.7071, False, False),
    ]
    cw, ch = 128, 76
    for icon_name, dx, dy, active, accent in slots:
        sx = int(cx + dx * ring_r - cw * 0.5)
        sy = int(cy + dy * ring_r - ch * 0.5)
        card_key = "card_active" if active else "card_idle"
        blend_scaled(canvas, vw, vh, sprites[card_key][2], 320, 200, sx, sy, cw, ch, 1.0)
        if accent and not active:
            blend_scaled(canvas, vw, vh, sprites["card_accent_glow"][2], 320, 200, sx, sy, cw, ch, 1.0)
        iw, ih = int(cw * 0.80), int(ch * 0.80)
        blend_scaled(
            canvas, vw, vh,
            sprites[icon_name][2], 256, 144,
            sx + (cw - iw) // 2, sy + (ch - ih) // 2, iw, ih, 1.0,
        )

    preview_path.parent.mkdir(parents=True, exist_ok=True)
    write_png_rgba(preview_path, vw, vh, canvas)


def main() -> None:
    parser = argparse.ArgumentParser(description="Build GTA VI weapon-wheel UI assets.")
    parser.add_argument("--out", type=Path, default=Path("oppressor_mk2_ui"), help="Output directory")
    parser.add_argument("--preview", type=Path, default=None, help="Optional preview PNG path")
    args = parser.parse_args()

    sprites = build_all(args.out)
    print(f"Generated {len(sprites)} UI PNG sprites in {args.out}")
    if args.preview is not None:
        render_preview(args.preview, sprites)
        print(f"Wrote wheel preview to {args.preview}")


if __name__ == "__main__":
    main()
