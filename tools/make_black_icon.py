#!/usr/bin/env python3
"""Build the new black rounded-square FadeTorch icon from the supplied artwork.

Source: tools/icon_sources/flashlight_black.jpg (676x738, user-supplied).
The artwork is scaled into a 1024 square; left/right/bottom padding is filled
with a soft continuation of the dark background (the torch glow is blurred and
faded instead of copied straight down). Outputs:
  tools/icon_masters/FadeTorchBlack_1024.png  (master)
  icon.png                                    (Sileo, 512)
  PrefsResources/FadeTorchHero.png             (settings hero, 512)
  layout/Library/PreferenceLoader/Preferences/FadeTorch.png (Settings, 96)
"""
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "tools", "icon_sources", "flashlight_black.jpg")
MASTER = os.path.join(ROOT, "tools", "icon_masters", "FadeTorchBlack_1024.png")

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

    # Background: extend the dark left/right edges outwards.
    yy = np.clip(np.arange(S) - y0, 0, rh - 1)
    xx = np.clip(np.arange(S) - x0, 0, rw - 1)
    canvas = arr[yy[:, None], xx[None, :]].astype(np.float32)

    bottom_y = y0 + rh  # first row after the artwork
    if bottom_y < S:
        gap = S - bottom_y
        # Soft, horizontally blurred continuation of the artwork's bottom row.
        bottom_row = resized.crop((0, rh - 1, rw, rh))
        strip = bottom_row.resize((rw, gap), Image.NEAREST)
        # Extend strip to full width and blur so the torch halo spreads naturally.
        full_strip = Image.new("RGB", (S, gap), (8, 8, 10))
        full_strip.paste(strip, (x0, 0))
        full_strip = full_strip.filter(ImageFilter.GaussianBlur(radius=24))
        strip_arr = np.asarray(full_strip).astype(np.float32)
        edge_color = np.array([8.0, 8.0, 10.0], dtype=np.float32)
        for i in range(gap):
            t = i / max(1, gap - 1)
            # Fade the halo out smoothly toward near-black at the bottom edge.
            fade = (1.0 - t) ** 1.6
            row = edge_color + (strip_arr[i] - edge_color) * fade
            canvas[bottom_y + i, :, :] = row

    img = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB").convert("RGBA")
    mask = rounded_mask(S, 236)  # ~23% corner radius, iOS icon style
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)

    os.makedirs(os.path.dirname(MASTER), exist_ok=True)
    out.save(MASTER)
    out.resize((512, 512), Image.LANCZOS).save(os.path.join(ROOT, "icon.png"))
    out.resize((512, 512), Image.LANCZOS).save(os.path.join(ROOT, "PrefsResources", "FadeTorchHero.png"))
    out.resize((96, 96), Image.LANCZOS).save(
        os.path.join(ROOT, "layout", "Library", "PreferenceLoader", "Preferences", "FadeTorch.png")
    )
    print("black icon built", out.size)


if __name__ == "__main__":
    main()
