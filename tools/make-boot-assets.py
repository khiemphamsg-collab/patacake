#!/usr/bin/env python3
"""Vẽ logo pizza ĐƠN GIẢN (phẳng, ít chi tiết) và các ảnh cho màn hình khởi động.

Chỉ dùng Pillow. Chạy:  python3 tools/make-boot-assets.py
Sửa màu / hình ở khối THAM SỐ bên dưới rồi chạy lại. Kết quả nằm ở assets/ và assets/boot/.
"""
import math, os
from PIL import Image, ImageDraw

# ---------------------------------------------------------------- THAM SỐ
CRUST   = (229, 162, 59, 255)    # vỏ bánh
CHEESE  = (255, 209, 92, 255)    # phô mai
PEPPER  = (214, 63, 45, 255)     # xúc xích pepperoni
ACCENT  = (242, 169, 59, 255)    # màu thanh tiến trình
BG_DARK = (28, 18, 16, 255)      # nền tối của màn hình khởi động
TIP     = (256, 450)             # đỉnh miếng bánh (trên khung 512x512)
R_OUT, R_IN, HALF = 400, 348, 30  # bán kính vỏ, bán kính phô mai, nửa góc miếng bánh (độ)
PEPPERONI = [(256, 170, 40), (206, 270, 32), (322, 245, 30), (270, 345, 26)]  # x, y, bán kính
# ----------------------------------------------------------------------------

OUT = os.path.join(os.path.dirname(__file__), "..", "assets")
S = 4  # siêu lấy mẫu để mép mịn

def sector(d, cx, cy, r, a0, a1, fill, k):
    d.pieslice([(cx - r) * k, (cy - r) * k, (cx + r) * k, (cy + r) * k], a0, a1, fill=fill)

def logo(size):
    k = S * size / 512
    im = Image.new("RGBA", (int(size * S), int(size * S)), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    tx, ty = TIP
    sector(d, tx, ty, R_OUT, 270 - HALF, 270 + HALF, CRUST, k)
    sector(d, tx, ty, R_IN, 270 - HALF, 270 + HALF, CHEESE, k)
    for x, y, r in PEPPERONI:
        d.ellipse([(x - r) * k, (y - r) * k, (x + r) * k, (y + r) * k], fill=PEPPER)
    return im.resize((size, size), Image.LANCZOS)

def svg():
    tx, ty = TIP
    def pt(r, deg):
        return tx + r * math.cos(math.radians(deg)), ty + r * math.sin(math.radians(deg))
    lo, hi = 270 - HALF, 270 + HALF
    (x0, y0), (x1, y1) = pt(R_OUT, lo), pt(R_OUT, hi)
    (a0, b0), (a1, b1) = pt(R_IN, lo), pt(R_IN, hi)
    hx = lambda c: "#%02X%02X%02X" % c[:3]
    pep = "\n".join(f'  <circle cx="{x}" cy="{y}" r="{r}" fill="{hx(PEPPER)}"/>' for x, y, r in PEPPERONI)
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="512" height="512">
  <title>Pat A Cake (logo đơn giản)</title>
  <path d="M{tx},{ty} L{x0:.1f},{y0:.1f} A{R_OUT},{R_OUT} 0 0 1 {x1:.1f},{y1:.1f} Z" fill="{hx(CRUST)}"/>
  <path d="M{tx},{ty} L{a0:.1f},{b0:.1f} A{R_IN},{R_IN} 0 0 1 {a1:.1f},{b1:.1f} Z" fill="{hx(CHEESE)}"/>
{pep}
</svg>
'''

def rounded_bar(w, h, color):
    im = Image.new("RGBA", (w * S, h * S), (0, 0, 0, 0))
    ImageDraw.Draw(im).rounded_rectangle([0, 0, w * S - 1, h * S - 1], radius=h * S // 2, fill=color)
    return im.resize((w, h), Image.LANCZOS)

def grub_select_pieces(outdir, color, r=8):
    """9 mảnh cho 'selected_item_pixmap_style = select_*.png' (thanh chọn bo góc)."""
    def quarter(corner):
        im = Image.new("RGBA", (r * S, r * S), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        full = r * S
        # vẽ hình tròn rồi cắt lấy một góc
        big = Image.new("RGBA", (full * 2, full * 2), (0, 0, 0, 0))
        ImageDraw.Draw(big).ellipse([0, 0, full * 2 - 1, full * 2 - 1], fill=color)
        box = {"nw": (0, 0), "ne": (full, 0), "sw": (0, full), "se": (full, full)}[corner]
        im = big.crop((box[0], box[1], box[0] + full, box[1] + full))
        return im.resize((r, r), Image.LANCZOS)
    for c in ("nw", "ne", "sw", "se"):
        quarter(c).save(os.path.join(outdir, f"select_{c}.png"))
    Image.new("RGBA", (1, r), color).save(os.path.join(outdir, "select_n.png"))
    Image.new("RGBA", (1, r), color).save(os.path.join(outdir, "select_s.png"))
    Image.new("RGBA", (r, 1), color).save(os.path.join(outdir, "select_e.png"))
    Image.new("RGBA", (r, 1), color).save(os.path.join(outdir, "select_w.png"))
    Image.new("RGBA", (1, 1), color).save(os.path.join(outdir, "select_c.png"))

if __name__ == "__main__":
    boot = os.path.join(OUT, "boot")
    os.makedirs(boot, exist_ok=True)
    with open(os.path.join(OUT, "patacake-logo-simple.svg"), "w", encoding="utf-8") as f:
        f.write(svg())
    for s in (512, 256, 192, 128, 96, 64, 48, 32):
        logo(s).save(os.path.join(boot, f"logo-{s}.png"))
    rounded_bar(240, 6, (255, 255, 255, 46)).save(os.path.join(boot, "bar-bg.png"))
    rounded_bar(240, 6, ACCENT).save(os.path.join(boot, "bar-fg.png"))
    grub_select_pieces(boot, (242, 169, 59, 70))
    # ảnh xem thử: logo trên nền tối ở nhiều cỡ
    prev = Image.new("RGBA", (860, 300), BG_DARK)
    x = 20
    for s in (256, 128, 64, 32):
        im = Image.open(os.path.join(boot, f"logo-{s}.png"))
        prev.alpha_composite(im, (x, 20)); x += s + 30
    prev.convert("RGB").save("/tmp/logo-preview.png")
    print("ok")
