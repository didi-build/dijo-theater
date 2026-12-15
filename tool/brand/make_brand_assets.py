"""Draws Dijo Theater's icon and Android TV banner (Golden Hour colours, the Horizon D).

    python3 tool/brand/make_brand_assets.py OUT_DIR FONT_DIR

FONT_DIR holds Anton.ttf and Inter700.ttf (Google Fonts, OFL). Needs cairosvg and Pillow.
Writes the SVG sources and PNGs to OUT_DIR, and OUT_DIR/android/ with the launcher icons
(legacy, adaptive foreground, monochrome) per density and the 320x180 tv_banner.png; copy those
into android/app/src/main/res/. The guide is branding/README.md.
"""
import cairosvg, io, os, sys
from PIL import Image, ImageDraw, ImageFont
OUT = sys.argv[1]; FONTS = sys.argv[2]
BG = "#0D0A0A"
GRAD = '<defs><linearGradient id="sun" x1="0" y1="22" x2="0" y2="86" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#FFC24B"/><stop offset=".55" stop-color="#FF7A45"/><stop offset="1" stop-color="#F0457A"/></linearGradient></defs>'
def glyph(cut):
    # The Horizon D: a half-sun on a stem, cut by three widening bands of ground (or transparent).
    d = '<path d="M30 22 H50 A32 32 0 0 1 50 86 H30 Z" fill="url(#sun)"/>'
    bands = [(60, 3), (68, 4.5), (77, 6)]
    if cut is None:  # transparent cuts: the sun's visible bands, clipped to the D
        clip = '<clipPath id="dclip"><path d="M30 22 H50 A32 32 0 0 1 50 86 H30 Z"/></clipPath>'
        edges = [22] + [e for y, h in bands for e in (y, y + h)] + [86]
        rects = "".join(f'<rect x="28" y="{a}" width="58" height="{b - a}" fill="url(#sun)"/>' for a, b in zip(edges[::2], edges[1::2]))
        return f'<defs>{clip}</defs><g clip-path="url(#dclip)">{rects}</g>'
    return d + "".join(f'<rect x="20" y="{y}" width="70" height="{h}" fill="{cut}"/>' for y, h in bands)
def svg(body, w=108, h=108, vb="0 0 108 108"):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="{vb}">{GRAD}{body}</svg>'
# centre the D (x 30..82 -> centre 56; y centre 54)
CENTER = 'translate(-2 0)'
icon_svg = svg(f'<rect width="108" height="108" rx="22" fill="{BG}"/><g transform="{CENTER}">{glyph(BG)}</g>')
square_svg = svg(f'<rect width="108" height="108" fill="{BG}"/><g transform="{CENTER}">{glyph(BG)}</g>')
fg_svg = svg(f'<g transform="translate(54 54) scale(0.76) translate(-56 -54)">{glyph(None)}</g>')
mark_svg = svg(glyph(None), vb="28 20 56 68", w=56, h=68)
mono_svg = fg_svg.replace('fill="url(#sun)"', 'fill="#FFFFFF"')
def png(s, w, h=None):
    return Image.open(io.BytesIO(cairosvg.svg2png(bytestring=s.encode(), output_width=w, output_height=h or w))).convert("RGBA")
os.makedirs(OUT, exist_ok=True)
for name, s in [("dijo_icon.svg", icon_svg), ("dijo_icon_square.svg", square_svg), ("dijo_icon_foreground.svg", fg_svg), ("dijo_mark.svg", mark_svg), ("dijo_icon_monochrome.svg", mono_svg)]:
    open(f"{OUT}/{name}", "w").write(s)
png(icon_svg, 1024).save(f"{OUT}/dijo_icon.png")
png(square_svg, 1024).save(f"{OUT}/dijo_icon_square.png")
png(fg_svg, 1024).save(f"{OUT}/dijo_icon_foreground.png")
png(mono_svg, 1024).save(f"{OUT}/dijo_icon_monochrome.png")
dens = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
for k, m in dens.items():
    d = f"{OUT}/android/mipmap-{k}"; os.makedirs(d, exist_ok=True)
    png(icon_svg, int(48*m)).save(f"{d}/ic_launcher.png")
    png(fg_svg, int(108*m)).save(f"{d}/ic_launcher_foreground.png")
    png(mono_svg, int(108*m)).save(f"{d}/ic_launcher_monochrome.png")
# TV banner, drawn at 4x then reduced to 320x180
W, H = 1280, 720
b = Image.new("RGBA", (W, H), BG)
gh = 380; gw = int(gh * 56 / 68)
g = png(mark_svg, gw, gh)
anton = ImageFont.truetype(f"{FONTS}/Anton.ttf", 300)
inter = ImageFont.truetype(f"{FONTS}/Inter700.ttf", 54)
dr = ImageDraw.Draw(b)
word = "DIJO"; sub = "THEATER"; track = 0.42 * 54
wb = dr.textbbox((0, 0), word, font=anton)
ww, wh = wb[2] - wb[0], wb[3] - wb[1]
sub_w = sum(dr.textlength(c, font=inter) for c in sub) + track * (len(sub) - 1)
textw = max(ww, sub_w); gap = 90
x0 = (W - (gw + gap + textw)) // 2
b.alpha_composite(g, (x0, (H - gh) // 2))
tx = x0 + gw + gap
block_h = wh + 34 + 54
ty = (H - block_h) // 2
dr.text((tx - wb[0], ty - wb[1]), word, font=anton, fill="#FFF4EC")
x = tx; sy = ty + wh + 34
for c in sub:
    dr.text((x, sy), c, font=inter, fill="#FF7A45"); x += dr.textlength(c, font=inter) + track
b.save(f"{OUT}/dijo_tv_banner_1280.png")
b.convert("RGB").resize((320, 180), Image.LANCZOS).save(f"{OUT}/android/tv_banner.png")
b.convert("RGB").resize((640, 360), Image.LANCZOS).save(f"{OUT}/tv_banner_preview.png")
print("ok", textw, ww, sub_w)
