#!/usr/bin/env python3
"""Generate Questmeister neon textures (uncompressed 32-bit TGA, bottom-left origin).

Rim and glow use the same recipe as tools/traymeister_media.py so the art matches
the tray. Extra textures (fill, wash, inset, underline, scroll) are for
Questmeister only. Does not write into Traymeister/media.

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
    }
    for name, img in pieces.items():
        path = os.path.join(MEDIA, name + ".tga")
        tray.write_tga(path, img)
        w, h = tray.read_tga_check(path)
        print("wrote", path, w, "x", h)
    return 0


if __name__ == "__main__":
    sys.exit(main())
