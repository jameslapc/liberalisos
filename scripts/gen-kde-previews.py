#!/usr/bin/env python3
"""Generate the look-and-feel preview images for org.liberalis.desktop
(Global Themes KCM thumbnails) from the Liberalis wallpaper and lockup.
Run from the repo root: python3 scripts/gen-kde-previews.py   (needs Pillow)"""
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

R = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "branding", "rootfs")
WP = os.path.join(R, "usr/share/wallpapers/Liberalis/contents/images/1920x1080.png")
LOCKUP = os.path.join(R, "usr/share/plasma/look-and-feel/org.liberalis.desktop/contents/splash/images/lockup.png")
MARK = os.path.join(R, "usr/share/icons/hicolor/64x64/apps/liberalis-logo.png")
OUT = os.path.join(R, "usr/share/plasma/look-and-feel/org.liberalis.desktop/contents/previews")
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"


def font(size):
    try:
        return ImageFont.truetype(FONT, size)
    except OSError:
        return ImageFont.load_default()


def desktop(w, h):
    im = Image.open(WP).convert("RGB").resize((w, h), Image.LANCZOS)
    d = ImageDraw.Draw(im)
    ph = max(14, h // 22)
    d.rectangle([0, h - ph, w, h], fill=(30, 30, 30))
    mark = Image.open(MARK).convert("RGBA").resize((ph - 4, ph - 4), Image.LANCZOS)
    im.paste(mark, (4, h - ph + 2), mark)
    return im


def lockup(w):
    lk = Image.open(LOCKUP).convert("RGBA")
    return lk.resize((w, round(lk.height * w / lk.width)), Image.LANCZOS)


os.makedirs(OUT, exist_ok=True)
desktop(1024, 576).save(os.path.join(OUT, "fullscreenpreview.jpg"), quality=88)
desktop(512, 288).save(os.path.join(OUT, "preview.png"), optimize=True)

lock = Image.open(WP).convert("RGB").resize((512, 288), Image.LANCZOS).filter(ImageFilter.GaussianBlur(3))
d = ImageDraw.Draw(lock)
d.text((256, 110), "12:00", fill=(239, 240, 241), font=font(48), anchor="mm")
d.rounded_rectangle([176, 170, 336, 192], 4, fill=(45, 45, 45), outline=(224, 33, 138))
lock.save(os.path.join(OUT, "lockscreen.png"), optimize=True)

sp = Image.new("RGB", (512, 288), (21, 21, 21))
lk = lockup(200)
sp.paste(lk, ((512 - lk.width) // 2, (288 - lk.height) // 2), lk)
for i in range(3):
    x = 244 + i * 12
    ImageDraw.Draw(sp).ellipse([x, 220, x + 6, 226], fill=(224, 33, 138))
sp.save(os.path.join(OUT, "splash.png"), optimize=True)
print("wrote", sorted(os.listdir(OUT)))
