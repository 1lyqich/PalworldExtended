"""Generate app.ico (multi-size) for PWE_Setup: gradient tile + glowing 'P' + sparkle."""
import math, os, sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter

OUT_ICO = r"C:/tmp/pwe_setup/app.ico"
OUT_PNG = r"C:/tmp/pwe_setup/icon_preview.png"
S = 1024  # supersampled canvas


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(len(a)))


def diag_gradient(size, c_tl, c_br, mid=None):
    img = Image.new("RGB", (size, size))
    px = img.load()
    for y in range(size):
        for x in range(size):
            t = (x + y) / (2.0 * (size - 1))
            if mid is not None:
                if t < 0.5:
                    c = lerp(c_tl, mid, t / 0.5)
                else:
                    c = lerp(mid, c_br, (t - 0.5) / 0.5)
            else:
                c = lerp(c_tl, c_br, t)
            px[x, y] = c
    return img


def rounded_mask(size, radius):
    m = Image.new("L", (size * 4, size * 4), 0)
    d = ImageDraw.Draw(m)
    d.rounded_rectangle([0, 0, size * 4 - 1, size * 4 - 1], radius=radius * 4, fill=255)
    return m.resize((size, size), Image.LANCZOS)


def make_icon():
    img = diag_gradient(S, (24, 96, 255), (146, 72, 255), mid=(58, 132, 255))
    # soft radial glow top-left
    glow = Image.new("RGB", (S, S), (0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse([-S * 0.25, -S * 0.35, S * 0.75, S * 0.55], fill=(120, 220, 255))
    glow = glow.filter(ImageFilter.GaussianBlur(S * 0.18))
    img = Image.blend(img, Image.blend(img, glow, 0.55), 0.35)

    d = ImageDraw.Draw(img)
    # subtle darker bottom vignette
    vig = Image.new("L", (S, S), 0)
    vd = ImageDraw.Draw(vig)
    for i in range(S // 2):
        a = int(64 * (1.0 - i / (S // 2)) ** 1.8)
        vd.line([(0, S - 1 - i), (S, S - 1 - i)], fill=a)
    img = Image.composite(Image.new("RGB", (S, S), (10, 12, 40)), img, vig)

    # letter P with soft shadow + white fill
    font = ImageFont.truetype(r"C:/Windows/Fonts/seguibl.ttf", 690)
    text = "P"
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    bbox = ld.textbbox((0, 0), text, font=font)
    tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
    tx = (S - tw) // 2 - bbox[0] - 36
    ty = (S - th) // 2 - bbox[1] - 6
    # shadow
    sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(sh).text((tx + 16, ty + 26), text, font=font, fill=(10, 14, 60, 150))
    sh = sh.filter(ImageFilter.GaussianBlur(22))
    img = Image.alpha_composite(img.convert("RGBA"), sh)
    # gradient-filled P: white -> pale cyan
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).text((tx, ty), text, font=font, fill=255)
    fill = diag_gradient(S, (255, 255, 255), (196, 240, 255))
    img.paste(fill, (0, 0), mask)

    # sparkle (4-point star) top-right
    def star(cx, cy, r_out, r_in, color, alpha=255):
        pts = []
        for k in range(8):
            ang = math.pi / 4 * k - math.pi / 2
            r = r_out if k % 2 == 0 else r_in
            pts.append((cx + r * math.cos(ang), cy + r * math.sin(ang)))
        lay = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        ImageDraw.Draw(lay).polygon(pts, fill=color + (alpha,))
        return lay

    sp_glow = star(S * 0.775, S * 0.235, S * 0.15, S * 0.055, (170, 240, 255), 255).filter(ImageFilter.GaussianBlur(18))
    img = Image.alpha_composite(img, sp_glow)
    img = Image.alpha_composite(img, star(S * 0.775, S * 0.235, S * 0.115, S * 0.034, (255, 255, 255), 255))
    img = Image.alpha_composite(img, star(S * 0.845, S * 0.33, S * 0.045, S * 0.014, (220, 245, 255), 235))

    # rounded corners mask
    mask = rounded_mask(S, 220)
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    out.paste(img.convert("RGB"), (0, 0), mask)
    return out


def main():
    icon = make_icon()
    sizes = [256, 128, 64, 48, 32, 24, 16]
    frames = []
    for sz in sizes:
        frames.append(icon.resize((sz, sz), Image.LANCZOS))
    frames[0].save(OUT_ICO, format="ICO", sizes=[(s, s) for s in sizes], append_images=frames[1:])
    # preview sheet on dark + light backgrounds
    sheet = Image.new("RGB", (256 * 3 + 80, 256 + 80), (30, 32, 44))
    for i, bg in enumerate([(30, 32, 44), (235, 238, 245), (120, 60, 160)]):
        tile = Image.new("RGB", (256 + 24, 256 + 24), bg)
        tile.paste(frames[0], (12, 12), frames[0])
        sheet.paste(tile, (16 + i * 272, 16))
    # small sizes row
    y = 296
    x = 16
    for f in frames[1:]:
        sheet.paste(f, (x, y + (48 - f.size[1]) // 2), f)
        x += f.size[0] + 14
    sheet.save(OUT_PNG)
    print("ico bytes:", os.path.getsize(OUT_ICO))


if __name__ == "__main__":
    main()
