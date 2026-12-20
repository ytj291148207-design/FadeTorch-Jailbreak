#!/usr/bin/env python3
"""Generate the Preferences icon for FadeTorch (96x96 PNG)."""
from PIL import Image, ImageDraw, ImageFilter
import os

S = 512
OUT = os.path.join(os.path.dirname(__file__), "..", "layout", "Library", "PreferenceLoader", "Preferences", "FadeTorch.png")


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def rounded_mask(size, radius):
    m = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(m)
    d.rounded_rectangle((0, 0, size - 1, size - 1), radius=radius, fill=255)
    return m


def main():
    # Vertical background gradient.
    bg = Image.new("RGB", (S, S))
    top, bottom = (26, 33, 62), (6, 7, 15)
    px = bg.load()
    for y in range(S):
        c = lerp(top, bottom, y / (S - 1))
        for x in range(S):
            px[x, y] = c

    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse((70, 20, 442, 392), fill=(255, 172, 64, 90))
    glow = glow.filter(ImageFilter.GaussianBlur(80))
    img = bg.convert("RGBA")
    img.alpha_composite(glow)

    # Light beam (stacked, blurred cones).
    for top_w, top_y, alpha, blur in ((150, 20, 95, 26), (100, 40, 120, 16), (62, 58, 140, 9)):
        beam = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        bd = ImageDraw.Draw(beam)
        bd.polygon(
            [(226, 212), (286, 212), (256 + top_w, top_y), (256 - top_w, top_y)],
            fill=(255, 214, 120, alpha),
        )
        beam = beam.filter(ImageFilter.GaussianBlur(blur))
        img.alpha_composite(beam)

    # Hot core near the lens.
    core = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    cd = ImageDraw.Draw(core)
    cd.ellipse((176, 128, 336, 286), fill=(255, 237, 170, 150))
    core = core.filter(ImageFilter.GaussianBlur(38))
    img.alpha_composite(core)

    # Torch head.
    head = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    hd = ImageDraw.Draw(head)
    hd.rounded_rectangle((196, 184, 316, 252), radius=22, fill=(92, 104, 140, 255))
    hd.polygon([(196, 236), (316, 236), (292, 258), (220, 258)], fill=(66, 76, 108, 255))
    # subtle vertical sheen on head
    hd.rounded_rectangle((208, 192, 236, 244), radius=10, fill=(140, 154, 196, 120))
    img.alpha_composite(head)

    # Lens bar (bright).
    lens = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ld = ImageDraw.Draw(lens)
    ld.rounded_rectangle((208, 172, 304, 200), radius=12, fill=(255, 226, 130, 255))
    ld.rounded_rectangle((224, 180, 288, 190), radius=5, fill=(255, 248, 214, 255))
    lens_glow = lens.filter(ImageFilter.GaussianBlur(7))
    img.alpha_composite(lens_glow)
    img.alpha_composite(lens)

    # Body.
    body = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    bd = ImageDraw.Draw(body)
    bd.rounded_rectangle((222, 244, 290, 436), radius=28, fill=(47, 55, 86, 255))
    bd.rounded_rectangle((228, 250, 252, 430), radius=12, fill=(90, 103, 146, 90))
    bd.rounded_rectangle((222, 244, 290, 436), radius=28, outline=(130, 145, 190, 110), width=3)
    # accent button
    bd.rounded_rectangle((242, 292, 270, 322), radius=10, fill=(255, 179, 64, 255))
    bd.rounded_rectangle((248, 298, 264, 316), radius=6, fill=(255, 224, 150, 255))
    bd.rounded_rectangle((236, 352, 276, 360), radius=4, fill=(120, 134, 178, 140))
    img.alpha_composite(body)

    # Mask to rounded square.
    mask = rounded_mask(S, 112)
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)

    # Crisp inner border.
    border = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    bd2 = ImageDraw.Draw(border)
    bd2.rounded_rectangle((3, 3, S - 4, S - 4), radius=110, outline=(255, 255, 255, 40), width=3)
    out.alpha_composite(border)

    small = out.resize((96, 96), Image.LANCZOS)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    small.save(OUT)
    print("saved", os.path.normpath(OUT), small.size)


if __name__ == "__main__":
    main()
