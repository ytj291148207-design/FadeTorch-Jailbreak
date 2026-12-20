#!/usr/bin/env python3
"""Generate FadeTorch icon concepts inspired by the reference photo.

Scene: dark rounded-square card, centered torch pointing up, soft light cone,
dotted arc + thin arc, brightness (sun) glyph and slider glyph on the right.
Outputs 512px masters, 96px Settings icons, and 256px previews.
"""
import math
import os
from PIL import Image, ImageDraw, ImageFilter

S = 512
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ATTACH_DIR = "/var/minis/attachments/fadetorch_icons"
MASTER_DIR = os.path.join(ROOT, "tools", "icon_masters")


def lerp(c1, c2, t):
    return tuple(int(round(c1[i] + (c2[i] - c1[i]) * t)) for i in range(3))


def alpha(c, a):
    return (c[0], c[1], c[2], a)


def rounded_mask(size, radius):
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, size - 1, size - 1), radius=radius, fill=255)
    return m


def vertical_gradient(size, top, bottom):
    img = Image.new("RGB", (size, size))
    px = img.load()
    for y in range(size):
        c = lerp(top, bottom, y / (size - 1))
        for x in range(size):
            px[x, y] = c
    return img


def cone_gradient(size, top_color, bottom_color, y0, y1):
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = img.load()
    for y in range(size):
        t = (y - y0) / max(1, (y1 - y0))
        t = max(0.0, min(1.0, t))
        c = lerp(top_color, bottom_color, t)
        for x in range(size):
            px[x, y] = (c[0], c[1], c[2], 255)
    return img


def polygon_mask(size, points):
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).polygon(points, fill=255)
    return m


def paste_glow(img, layer, blur):
    if blur > 0:
        layer = layer.filter(ImageFilter.GaussianBlur(blur))
    img.alpha_composite(layer)


def draw_arc_dots(layer, center, radius, start_deg, end_deg, step_deg, dot_r, fill):
    d = ImageDraw.Draw(layer)
    a = start_deg
    while a <= end_deg + 0.001:
        rad = math.radians(a)
        x = center[0] + radius * math.cos(rad)
        y = center[1] - radius * math.sin(rad)
        d.ellipse((x - dot_r, y - dot_r, x + dot_r, y + dot_r), fill=fill)
        a += step_deg


def draw_arc(layer, center, radius, start_deg, end_deg, width, fill):
    d = ImageDraw.Draw(layer)
    x0 = center[0] - radius
    y0 = center[1] - radius
    x1 = center[0] + radius
    y1 = center[1] + radius
    d.arc((x0, y0, x1, y1), start=-end_deg, end=-start_deg, fill=fill, width=width)


def draw_sun(layer, center, r, ray_len, ray_count, width, fill):
    d = ImageDraw.Draw(layer)
    cx, cy = center
    d.ellipse((cx - r, cy - r, cx + r, cy + r), outline=fill, width=width)
    for i in range(ray_count):
        ang = 2 * math.pi * i / ray_count
        x1 = cx + (r + 6) * math.cos(ang)
        y1 = cy + (r + 6) * math.sin(ang)
        x2 = cx + (r + 6 + ray_len) * math.cos(ang)
        y2 = cy + (r + 6 + ray_len) * math.sin(ang)
        d.line((x1, y1, x2, y2), fill=fill, width=width)


def draw_slider(layer, x, top, bottom, knob_y, knob_r, width, fill):
    d = ImageDraw.Draw(layer)
    d.line((x, top, x, bottom), fill=fill, width=width)
    d.ellipse((x - width / 2, top - width / 2, x + width / 2, top + width / 2), fill=fill)
    d.ellipse((x - width / 2, bottom - width / 2, x + width / 2, bottom + width / 2), fill=fill)
    d.ellipse((x - knob_r, knob_y - knob_r, x + knob_r, knob_y + knob_r), outline=fill, width=width)
    d.ellipse((x - knob_r * 0.32, knob_y - knob_r * 0.32, x + knob_r * 0.32, knob_y + knob_r * 0.32), fill=fill)


def rect_gradient(w, h, top, bottom):
    img = Image.new("RGB", (w, h))
    px = img.load()
    for y in range(h):
        c = lerp(top, bottom, y / max(1, h - 1))
        for x in range(w):
            px[x, y] = c
    return img


def draw_torch(img, pal):
    light_top = pal["torch_top"]
    light_bottom = pal["torch_bottom"]

    def grad_rect(box, radius, top_c, bottom_c):
        x0, y0, x1, y1 = box
        w, h = x1 - x0, y1 - y0
        g = rect_gradient(w, h, top_c, bottom_c).convert("RGBA")
        mask = Image.new("L", (w, h), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, w - 1, h - 1), radius=radius, fill=255)
        layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        layer.paste(g, (x0, y0), mask)
        img.alpha_composite(layer)

    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).ellipse((178, 430, 334, 510), fill=(0, 0, 0, 130))
    paste_glow(img, shadow, 22)

    grad_rect((208, 316, 304, 334), 9, light_top, light_bottom)
    grad_rect((198, 332, 314, 364), 8, light_top, light_bottom)
    grad_rect((236, 364, 276, 378), 4, pal["torch_neck_top"], pal["torch_neck_bottom"])
    grad_rect((220, 376, 292, 474), 22, pal["torch_top"], pal["torch_bottom"])

    hl = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(hl).rounded_rectangle((232, 388, 246, 458), radius=7, fill=(255, 255, 255, 40))
    img.alpha_composite(hl)


def build_icon(pal):
    img = vertical_gradient(S, pal["bg_top"], pal["bg_bottom"]).convert("RGBA")

    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(glow)
    d.ellipse((36, 20, 476, 420), fill=alpha(pal["glow"], pal["glow_alpha"]))
    paste_glow(img, glow, 70)

    for (top_w, top_y, alpha_val, blur) in (
        (pal.get("cone_w_outer", 190), 56, pal.get("cone_alpha_outer", 56), 30),
        (146, 96, pal.get("cone_alpha_mid", 80), 20),
        (98, 136, pal.get("cone_alpha_inner", 96), 12),
    ):
        if pal.get("rainbow"):
            points = [(210, 322), (302, 322), (256 + top_w, top_y), (256 - top_w, top_y)]
            grad = cone_gradient(S, pal["rainbow_top"], pal["rainbow_bottom"], top_y, 322)
            mask = polygon_mask(S, points).filter(ImageFilter.GaussianBlur(blur * 0.8))
            grad.putalpha(Image.composite(Image.new("L", (S, S), alpha_val), Image.new("L", (S, S), 0), mask))
            beam = grad.filter(ImageFilter.GaussianBlur(blur * 0.55))
        else:
            beam = Image.new("RGBA", (S, S), (0, 0, 0, 0))
            bd = ImageDraw.Draw(beam)
            bd.polygon(
                [(210, 322), (302, 322), (256 + top_w, top_y), (256 - top_w, top_y)],
                fill=alpha(pal["beam"], alpha_val),
            )
            beam = beam.filter(ImageFilter.GaussianBlur(blur))
        img.alpha_composite(beam)

    core = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    cd = ImageDraw.Draw(core)
    cd.ellipse((176, 176, 336, 352), fill=alpha(pal["core"], pal.get("core_alpha", 150)))
    paste_glow(img, core, 40)

    arc_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    accent_soft = alpha(pal["accent"], 215)
    draw_arc_dots(arc_layer, (256, 366), 196, 24, 156, 7.4, 4.4, accent_soft)
    draw_arc(arc_layer, (256, 366), 124, 36, 144, 5, alpha(pal["accent"], 225))
    glow_arc = arc_layer.filter(ImageFilter.GaussianBlur(6))
    img.alpha_composite(glow_arc)
    img.alpha_composite(arc_layer)

    glyph = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    g_accent = alpha(pal["glyph"], 235)
    draw_sun(glyph, (366, 232), 11, 9, 8, 4, g_accent)
    draw_slider(glyph, 405, 258, 326, 304, 16, 5, g_accent)
    img.alpha_composite(glyph.filter(ImageFilter.GaussianBlur(4)))
    img.alpha_composite(glyph)

    draw_torch(img, pal)

    sheen = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(sheen).ellipse((-120, -300, 520, 150), fill=(255, 255, 255, 16))
    img.alpha_composite(sheen.filter(ImageFilter.GaussianBlur(30)))

    mask = rounded_mask(S, 112)
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    border = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(border).rounded_rectangle((3, 3, S - 4, S - 4), radius=110, outline=alpha(pal["accent"], 46), width=3)
    out.alpha_composite(border)
    return out


def main():
    os.makedirs(ATTACH_DIR, exist_ok=True)
    os.makedirs(MASTER_DIR, exist_ok=True)
    palettes = {
        "A": {
            "name": "A 冷白原图风",
            "bg_top": (22, 22, 36), "bg_bottom": (5, 5, 10),
            "beam": (190, 214, 255), "core": (240, 246, 255),
            "glow": (110, 142, 255), "glow_alpha": 70,
            "accent": (232, 238, 255), "glyph": (232, 238, 255),
            "torch_top": (226, 230, 242), "torch_bottom": (131, 137, 159),
            "torch_neck_top": (112, 118, 138), "torch_neck_bottom": (82, 86, 104),
        },
        "B": {
            "name": "B 暖光琥珀",
            "bg_top": (28, 18, 14), "bg_bottom": (7, 4, 5),
            "beam": (255, 190, 96), "core": (255, 236, 190),
            "glow": (255, 142, 40), "glow_alpha": 85,
            "accent": (255, 218, 150), "glyph": (255, 222, 160),
            "torch_top": (252, 232, 210), "torch_bottom": (160, 116, 88),
            "torch_neck_top": (134, 96, 70), "torch_neck_bottom": (94, 64, 44),
        },
        "C": {
            "name": "C 冰蓝",
            "bg_top": (6, 24, 38), "bg_bottom": (2, 6, 12),
            "beam": (120, 226, 255), "core": (220, 248, 255),
            "glow": (0, 160, 255), "glow_alpha": 85,
            "accent": (170, 238, 255), "glyph": (175, 240, 255),
            "torch_top": (214, 236, 248), "torch_bottom": (104, 136, 160),
            "torch_neck_top": (86, 114, 136), "torch_neck_bottom": (60, 82, 100),
        },
        "D": {
            "name": "D 紫霞",
            "bg_top": (22, 12, 36), "bg_bottom": (6, 4, 12),
            "beam": (206, 156, 255), "core": (240, 226, 255),
            "glow": (146, 72, 255), "glow_alpha": 85,
            "accent": (232, 204, 255), "glyph": (236, 210, 255),
            "torch_top": (230, 220, 246), "torch_bottom": (124, 112, 156),
            "torch_neck_top": (104, 94, 132), "torch_neck_bottom": (76, 68, 100),
        },
        "E": {
            "name": "E 薄荷青",
            "bg_top": (6, 26, 22), "bg_bottom": (2, 8, 9),
            "beam": (140, 255, 206), "core": (220, 255, 240),
            "glow": (32, 210, 144), "glow_alpha": 80,
            "accent": (190, 255, 230), "glyph": (196, 255, 232),
            "torch_top": (220, 244, 234), "torch_bottom": (106, 148, 134),
            "torch_neck_top": (88, 124, 112), "torch_neck_bottom": (62, 90, 82),
        },
        "F": {
            "name": "F 彩虹渐变",
            "bg_top": (16, 12, 28), "bg_bottom": (4, 4, 10),
            "beam": (220, 220, 255), "core": (255, 255, 255),
            "glow": (120, 110, 255), "glow_alpha": 75,
            "accent": (240, 235, 255), "glyph": (240, 235, 255),
            "torch_top": (235, 232, 246), "torch_bottom": (126, 122, 156),
            "torch_neck_top": (104, 100, 132), "torch_neck_bottom": (76, 72, 100),
            "rainbow": True,
            "rainbow_top": (255, 140, 110),
            "rainbow_bottom": (120, 190, 255),
            "cone_alpha_outer": 92, "cone_alpha_mid": 115, "cone_alpha_inner": 135,
        },
    }

    for key, pal in palettes.items():
        icon = build_icon(pal)
        master_path = os.path.join(MASTER_DIR, f"FadeTorchIcon_{key}.png")
        icon.save(master_path)
        icon.resize((96, 96), Image.LANCZOS).save(os.path.join(ATTACH_DIR, f"fadetorch_icon_{key}.png"))
        icon.resize((256, 256), Image.LANCZOS).save(os.path.join(ATTACH_DIR, f"fadetorch_icon_{key}_preview.png"))
        print("wrote", key, pal["name"])


if __name__ == "__main__":
    main()
