#!/usr/bin/env python3
"""Generate Questmeister neon textures (uncompressed 32-bit TGA, bottom-left origin).

Rim and glow use the same recipe as tools/traymeister_media.py so the art matches
the tray. Extra textures (fill, wash, inset, underline, scroll, and 12x12 lane
glyphs) are for Questmeister only. Does not write into Traymeister/media.

Usage: python3 tools/questmeister_media.py
"""
import importlib.util
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
MEDIA = os.path.join(REPO, "Questmeister", "media")
TRAY_PY = os.path.join(HERE, "traymeister_media.py")

spec = importlib.util.spec_from_file_location("tray_media", TRAY_PY)
tray = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tray)

CYAN = tray.CYAN
STEEL = np.array([74, 85, 96], float)
CORE = np.array([215, 243, 255], float)
INK = np.array([16, 22, 28], float)


def make_fill():
    """Rounded dark well, no punched hole. Vertex colour and alpha are set in game."""
    img = tray.canvas(64, 64)
    w_px, h_px = 48, 48
    x, y = tray.grid_1x(w_px, h_px)
    d = tray.rrect_sdf(x, y, 0, 0, 24, 24, 8)
    cover = np.clip(0.5 - d * tray.S, 0, 1)
    piece = np.dstack([np.broadcast_to(INK, (h_px, w_px, 3)), cover * 255.0])
    img[:h_px, :w_px] = piece
    return tray.bleed(img, list(INK))


def make_wash():
    """Soft cyan wash for tab and row hover. Used with a low vertex alpha."""
    img = tray.canvas(32, 32)
    img[..., 0:3] = CYAN
    img[..., 3] = 255
    return img


def make_inset():
    """1 px cyan ring on a 32x32 tile, for a selected-row inset line."""
    img = tray.canvas(32, 32)
    img[0, :, 0:3] = CYAN
    img[0, :, 3] = 255
    img[-1, :, 0:3] = CYAN
    img[-1, :, 3] = 255
    img[:, 0, 0:3] = CYAN
    img[:, 0, 3] = 255
    img[:, -1, 0:3] = CYAN
    img[:, -1, 3] = 255
    return img


def make_underline():
    """2 px cyan bar for the active tab underline."""
    img = tray.canvas(16, 8)
    img[3:5, :, 0:3] = CYAN
    img[3:5, :, 3] = 255
    return img


def make_scroll_track():
    """5 px steel track, stored in an 8x32 tile."""
    img = tray.canvas(8, 32)
    img[:, 1:6, 0:3] = STEEL
    img[:, 1:6, 3] = 255
    return img


def make_scroll_thumb():
    """#87CCFF thumb at rest."""
    img = tray.canvas(8, 32)
    img[:, 1:6, 0:3] = CYAN
    img[:, 1:6, 3] = 255
    return img


def make_scroll_thumb_hot():
    """#D7F3FF thumb plus a short additive bloom for hover (texture swap)."""
    img = tray.canvas(16, 32)
    # core column
    img[:, 5:11, 0:3] = CORE
    img[:, 5:11, 3] = 255
    # short bloom either side
    xx = np.arange(16)
    dist = np.minimum(np.abs(xx - 7.5), np.abs(xx - 8.5))
    fade = np.clip(1.0 - (dist - 2.5) / 4.0, 0, 1)
    for x in range(16):
        if 5 <= x < 11:
            continue
        img[:, x, 0:3] = CORE
        img[:, x, 3] = fade[x] * 140.0
    return img


def _aa_disk(h, w, cx, cy, r, fill=1.0):
    yy, xx = np.mgrid[0:h, 0:w]
    d = np.sqrt((xx + 0.5 - cx) ** 2 + (yy + 0.5 - cy) ** 2)
    cover = np.clip(r + 0.5 - d, 0, 1)
    return cover * fill


def _stamp(img, mask):
    """White art, alpha from mask (0..1). TGA origin is bottom-left; we draw in
    top-left image space and flip at write if the writer expects that."""
    a = np.clip(mask, 0, 1) * 255.0
    img[..., 0:3] = 255
    img[..., 3] = np.maximum(img[..., 3], a)
    return img


def make_glyph_pick():
    """12x12 exclamation drawn on a 16x16 tile (power of two)."""
    img = tray.canvas(16, 16)
    yy, xx = np.mgrid[0:16, 0:16]
    # Vertical stroke, slightly rounded, then a dot under it.
    # Tile is 16; the 12x12 glyph sits in the centre (offsets 2).
    cx = 8.0
    # Bar: x 6.5..9.5, y 2.5..10.5 (top-left origin in this array; write_tga flips).
    bar = np.clip(2.0 - np.maximum(np.abs(xx + 0.5 - cx) - 0.7, 0) * 2, 0, 1)
    bar *= np.clip((10.6 - (yy + 0.5)) / 1.0, 0, 1) * np.clip(((yy + 0.5) - 2.2) / 1.0, 0, 1)
    # Soften the ends
    bar *= np.clip(1.2 - np.abs((yy + 0.5) - 6.4) / 5.2, 0, 1) * 0 + 1
    # cap the bar so it does not reach the dot
    bar *= (yy + 0.5) <= 10.3
    bar *= (yy + 0.5) >= 2.4
    # thickness
    t = np.exp(-0.5 * ((xx + 0.5 - cx) / 1.05) ** 2)
    bar = np.clip(bar * t * 1.8, 0, 1)
    dot = _aa_disk(16, 16, 8.0, 13.0, 1.35)
    mask = np.maximum(bar, dot)
    return _stamp(img, mask)


def make_glyph_quest():
    """Half-filled disc (questing): ring plus a filled left half."""
    img = tray.canvas(16, 16)
    yy, xx = np.mgrid[0:16, 0:16]
    cx, cy, r = 8.0, 8.0, 5.2
    d = np.sqrt((xx + 0.5 - cx) ** 2 + (yy + 0.5 - cy) ** 2)
    ring = np.clip(1.15 - np.abs(d - r), 0, 1)
    half = np.clip(r + 0.5 - d, 0, 1) * (xx + 0.5 <= cx)
    mask = np.maximum(ring, half)
    return _stamp(img, mask)


def make_glyph_turn():
    """Check mark, 12x12 art on a 16x16 tile."""
    img = tray.canvas(16, 16)
    yy, xx = np.mgrid[0:16, 0:16]
    x = xx + 0.5
    y = yy + 0.5
    # Two segments: down-right then up-right. Stroke width ~1.6.
    def seg(x1, y1, x2, y2, w=1.35):
        vx, vy = x2 - x1, y2 - y1
        L2 = vx * vx + vy * vy
        t = np.clip(((x - x1) * vx + (y - y1) * vy) / L2, 0, 1)
        px, py = x1 + t * vx, y1 + t * vy
        dist = np.sqrt((x - px) ** 2 + (y - py) ** 2)
        return np.clip((w + 0.5 - dist), 0, 1)
    mask = np.maximum(seg(3.2, 8.2, 6.6, 12.0), seg(6.6, 12.0, 13.0, 3.6))
    return _stamp(img, mask)



def make_glyph_wing():
    """Wing badge (16x16, white art) for a flight step, tinted with SetVertexColor."""
    img = tray.canvas(16, 16)
    yy, xx = np.mgrid[0:16, 0:16]
    x = xx + 0.5
    y = yy + 0.5
    # Two lobes from a short body, tip toward the upper right.
    def lobe(cx, cy, rx, ry, rot):
        ca, sa = np.cos(rot), np.sin(rot)
        dx, dy = x - cx, y - cy
        xr, yr = ca * dx + sa * dy, -sa * dx + ca * dy
        # teardrop / ellipse taper
        val = (xr / rx) ** 2 + (yr / ry) ** 2
        return np.clip(1.15 - val, 0, 1)
    mask = np.maximum(lobe(6.2, 9.2, 5.4, 2.4, -0.55), lobe(9.0, 6.4, 5.0, 2.1, -0.85))
    # a thin body
    body = np.exp(-0.55 * ((x - 7.4) ** 2 + (y - 8.6) ** 2) / 2.2)
    mask = np.maximum(mask, np.clip(body * 1.4, 0, 1))
    return _stamp(img, mask)



def main():
    os.makedirs(MEDIA, exist_ok=True)
    pieces = {
        "neon-rim": tray.make_rim(),
        "neon-glow": tray.make_glow(),
        "fill": make_fill(),
        "wash": make_wash(),
        "inset": make_inset(),
        "underline": make_underline(),
        "scroll-track": make_scroll_track(),
        "scroll-thumb": make_scroll_thumb(),
        "scroll-thumb-hot": make_scroll_thumb_hot(),
        "glyph-pick": make_glyph_pick(),
        "glyph-quest": make_glyph_quest(),
        "glyph-turn": make_glyph_turn(),
        "glyph-wing": make_glyph_wing(),
    }
    for name, img in pieces.items():
        path = os.path.join(MEDIA, name + ".tga")
        tray.write_tga(path, img)
        w, h = tray.read_tga_check(path)
        print("wrote", path, w, "x", h)
    return 0


if __name__ == "__main__":
    sys.exit(main())
