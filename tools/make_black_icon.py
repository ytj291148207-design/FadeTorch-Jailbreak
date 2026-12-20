#!/usr/bin/env python3
"""Build the black rounded-square FadeTorch icons from the supplied artwork.

Source: tools/icon_sources/flashlight_black.jpg (user-supplied).
Outputs:
  tools/icon_masters/FadeTorchBlack_1024.png (master)
  icon.png                                    (Sileo, 512)
  PrefsResources/FadeTorchHero.png            (settings hero, 512)
  PrefsResources/FadeTorchIcon.png            (Settings, 29px)
  PrefsResources/FadeTorchIcon@2x.png         (Settings, 58px)
  PrefsResources/FadeTorchIcon@3x.png         (Settings, 87px)
  layout/.../Preferences/FadeTorchIcon*.png   (same icons, fallback copy)
"""
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "tools", "icon_sources", "flashlight_black.jpg")
MASTER = os.path.join(ROOT, "tools", "icon_masters", "FadeTorchBlack_1024.png")
PREFS_DIR = os.path.join(ROOT, "layout", "Library", "PreferenceLoader", "Preferences")
BUNDLE_RES = os.path.join(ROOT, "PrefsResources")
S = 1024
SCALE = 1.30
Y_OFFSET = -10


def rounded_mask(size, radius):
    big = Image.new("L", (size * 4, size * 4), 0)
    ImageDraw.Draw(big).rounded_rectangle((0, 0, size * 4 - 1, size * 4 - 1), radius=radius * 4, fill=255)
    return big.resize((size, size), Image.LANCZOS)


def main():
    src = Image.open(SRC).convert("RGB")
    sw, sh = src.size
    rw, rh = int(round(sw * SCALE)), int(round(sh * SCALE))
    resized = src.resize((rw, rh), Image.LANCZOS)
    arr = np.asarray(resized)
    x0 = (S - rw) // 2
    y0 = Y_OFFSET

    yy = np.clip(np.arange(S) - y0, 0, rh - 1)
    xx = np.clip(np.arange(S) - x0, 0, rw - 1)
    canvas = arr[yy[:, None], xx[None, :]].astype(np.float32)

    bottom_y = y0 + rh
    if bottom_y < S:
        gap = S - bottom_y
        bottom_row = resized.crop((0, rh - 1, rw, rh))
        strip = bottom_row.resize((rw, gap), Image.NEAREST)
        full_strip = Image.new("RGB", (S, gap), (8, 8, 10))
        full_strip.paste(strip, (x0, 0))
        full_strip = full_strip.filter(ImageFilter.GaussianBlur(radius=24))
        strip_arr = np.asarray(full_strip).astype(np.float32)
        edge_color = np.array([8.0, 8.0, 10.0], dtype=np.float32)
        for i in range(gap):
            t = i / max(1, gap - 1)
            fade = (1.0 - t) ** 1.6
            canvas[bottom_y + i, :, :] = edge_color + (strip_arr[i] - edge_color) * fade

    img = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB").convert("RGBA")
    mask = rounded_mask(S, 236)
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)

    os.makedirs(os.path.dirname(MASTER), exist_ok=True)
    os.makedirs(PREFS_DIR, exist_ok=True)
    out.save(MASTER)
    out.resize((512, 512), Image.LANCZOS).save(os.path.join(ROOT, "icon.png"))
    out.resize((512, 512), Image.LANCZOS).save(os.path.join(ROOT, "PrefsResources", "FadeTorchHero.png"))
    os.makedirs(BUNDLE_RES, exist_ok=True)
    for directory in (BUNDLE_RES, PREFS_DIR):
        out.resize((29, 29), Image.LANCZOS).save(os.path.join(directory, "FadeTorchIcon.png"))
        out.resize((58, 58), Image.LANCZOS).save(os.path.join(directory, "FadeTorchIcon@2x.png"))
        out.resize((87, 87), Image.LANCZOS).save(os.path.join(directory, "FadeTorchIcon@3x.png"))
    print("black icons built", out.size)


if __name__ == "__main__":
    main()
