#!/usr/bin/env python3
"""Generate LiberalisOS branding art into branding/rootfs/.

Run on any machine with Python 3 + cairosvg + Pillow. The wordmark is
precomputed as outlined paths (Exo 2 weight 500), so the font does not
need to be installed at render time. The PNGs are committed, so the
Fedora build host does not need any of this. Re-run after changing the
logo or colors.

    pip install cairosvg pillow
    python3 scripts/gen-branding.py
    python3 scripts/gen-branding.py --skip-wallpapers
"""
import importlib.util
import io, json, os, shutil, sys
from pathlib import Path
import cairosvg
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
# Mark sources (slash + wind streaks, no text) live in the repo so a clone builds
# without any path outside it. LIBERALIS_LOGO_DIR can still override.
LOGO = Path(os.environ.get("LIBERALIS_LOGO_DIR", str(ROOT / "branding" / "src" / "logo")))
SRC = ROOT / "branding" / "src"
FS = ROOT / "branding" / "rootfs"

MAGENTA, BG, PURPLE, CYAN = "#E0218A", "#151515", "#7B2FF7", "#00C2E0"
# Official wordmark face, locked in 2026-11-14: Exo 2 weight 500,
# letter-spacing 18. CSS/web text fallbacks: Orbitron, then DejaVu Sans.
# Shipped lockups use outlined paths (branding/src/wordmark_paths.py).
WORDMARK_FONT = "Exo 2, Orbitron, DejaVu Sans, sans-serif"  # CSS/web text only
WORDMARK_X, WORDMARK_Y = 600, 345

# The mark geometry (from mark.svg): magenta slash + three wind streaks.
SLASH = "644,208 738,208 302,806 208,806"
STREAKS = [(752, 236, 948, 238), (727, 268, 914, 270), (702, 300, 880, 302)]


def _load_wordmark_paths():
    path = SRC / "wordmark_paths.py"
    spec = importlib.util.spec_from_file_location("wordmark_paths", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod.WORDMARK_D, mod.WORDMARK_OS_D, mod.WORDMARK_LIBERALISOS_D


WORDMARK_D, WORDMARK_OS_D, WORDMARK_LIBERALISOS_D = _load_wordmark_paths()


def _load_split():
    path = SRC / "wordmark_paths.py"
    spec = importlib.util.spec_from_file_location("wordmark_paths_split", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod.WORDMARK_LIBERALIS_D, mod.WORDMARK_OS_ONLY_D, mod.OS_DX


WORDMARK_LIBERALIS_D, WORDMARK_OS_ONLY_D, OS_DX = _load_split()
OS_CYAN = CYAN  # "OS" in brand cyan #00C2E0; "LIBERALIS" stays white


def wordmark_el(d=None, fill="#FFFFFF"):
    """Outlined 'LIBERALISOS' wordmark: LIBERALIS in white, OS in brand cyan.

    d is accepted for compatibility; the split outlines are always used.
    A non-white fill (a single-colour variant) colours both parts.
    """
    os_fill = OS_CYAN if fill == "#FFFFFF" else fill
    return (f'<path transform="translate({WORDMARK_X},{WORDMARK_Y})" fill="{fill}" d="{WORDMARK_LIBERALIS_D}"/>'
            f'<path transform="translate({WORDMARK_X + OS_DX:.2f},{WORDMARK_Y})" fill="{os_fill}" d="{WORDMARK_OS_ONLY_D}"/>')


def mark_group(streak_color="#E6E6E6", width=7, slash=MAGENTA):
    lines = "".join(f'<line x1="{a}" y1="{b}" x2="{c}" y2="{d}" stroke-width="{width}"/>' for a, b, c, d in STREAKS)
    return (f'<polygon points="{SLASH}" fill="{slash}"/>'
            f'<g stroke="{streak_color}" stroke-linecap="round">{lines}</g>')


def render(svg, out, w, h):
    out = Path(out); out.parent.mkdir(parents=True, exist_ok=True)
    cairosvg.svg2png(bytestring=svg.encode(), write_to=str(out), output_width=w, output_height=h)
    return out


def save_svg(svg, out):
    out = Path(out); out.parent.mkdir(parents=True, exist_ok=True); out.write_text(svg)
    return out


def wallpaper_svg(w, h, mark_corner=True):
    """Dark #151515 field, one large faint magenta slash, soft wind streaks."""
    s = h / 2160.0
    streaks = []
    # (y, x_start, length, opacity, color, thickness)
    spec = [(560, 1650, 1500, .55, MAGENTA, 6), (640, 1560, 1250, .35, MAGENTA, 4),
            (720, 1470, 1050, .22, MAGENTA, 3), (1480, 300, 900, .14, PURPLE, 3),
            (1540, 240, 700, .10, CYAN, 2), (1820, 2300, 1200, .12, MAGENTA, 2)]
    for i, (y, x, ln, op, col, t) in enumerate(spec):
        streaks.append(
            f'<linearGradient id="g{i}" x1="0" x2="1" y1="0" y2="0">'
            f'<stop offset="0" stop-color="{col}" stop-opacity="{op}"/>'
            f'<stop offset="1" stop-color="{col}" stop-opacity="0"/></linearGradient>'
            f'<rect x="{x*s:.1f}" y="{y*s:.1f}" width="{ln*s:.1f}" height="{max(1,t*s):.1f}" rx="{t*s/2:.1f}" fill="url(#g{i})"/>')
    # big slash, parallelogram leaning like the mark
    slash = (f'<polygon points="{1720*s:.0f},{180*s:.0f} {1960*s:.0f},{180*s:.0f} '
             f'{1000*s:.0f},{1980*s:.0f} {760*s:.0f},{1980*s:.0f}" fill="url(#sl)"/>')
    corner = ""
    if mark_corner:
        k = 0.16 * s
        corner = (f'<g transform="translate({w-260*s:.0f},{h-200*s:.0f}) scale({k:.4f}) translate(-208,-208)" opacity="0.55">'
                  f'{mark_group("#9A9A9A", 9)}</g>')
    # streaks need x offset relative to width (spec is for 3840 wide)
    sx = w / 3840.0
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">
<defs>
 <radialGradient id="vig" cx="0.5" cy="0.45" r="0.75">
  <stop offset="0" stop-color="#1c1c1f"/><stop offset="1" stop-color="{BG}"/></radialGradient>
 <linearGradient id="sl" x1="0" y1="0" x2="0" y2="1">
  <stop offset="0" stop-color="{MAGENTA}" stop-opacity="0.20"/>
  <stop offset="0.6" stop-color="{MAGENTA}" stop-opacity="0.07"/>
  <stop offset="1" stop-color="{MAGENTA}" stop-opacity="0.0"/></linearGradient>
</defs>
<rect width="{w}" height="{h}" fill="url(#vig)"/>
{slash}
<g transform="scale({sx/s if s else 1:.4f},1)">{''.join(streaks)}</g>
{corner}
</svg>'''


def lockup_transparent(text_fill="#FFFFFF"):
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 2000 600">
  <!-- Wordmark: Exo 2 weight 500, letter-spacing 18, outlined. See FONT.md. -->
  <g transform="translate(60,40) scale(0.5)">{mark_group("#E6E6E6", 12)}</g>
  {wordmark_el(WORDMARK_LIBERALISOS_D, text_fill)}
</svg>'''


def grub_bg_svg(w=1920, h=1080):
    """Calm background: menu sits in the middle, so keep the center clean."""
    k = 0.30  # lockup scale -> ~600px wide
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">
<defs>
 <radialGradient id="vig" cx="0.5" cy="0.5" r="0.8"><stop offset="0" stop-color="#1b1b1e"/><stop offset="1" stop-color="{BG}"/></radialGradient>
 <linearGradient id="sl" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{MAGENTA}" stop-opacity="0.16"/><stop offset="1" stop-color="{MAGENTA}" stop-opacity="0"/></linearGradient>
 <linearGradient id="st" x1="0" x2="1"><stop offset="0" stop-color="{MAGENTA}" stop-opacity="0"/><stop offset="1" stop-color="{MAGENTA}" stop-opacity="0.45"/></linearGradient>
</defs>
<rect width="{w}" height="{h}" fill="url(#vig)"/>
<polygon points="1840,0 1920,0 1920,120 1560,1080 1440,1080" fill="url(#sl)"/>
<rect x="1100" y="1000" width="700" height="3" rx="1.5" fill="url(#st)"/>
<rect x="1250" y="1020" width="520" height="2" rx="1" fill="url(#st)"/>
<g transform="translate({(w - 2000*k)/2:.0f},40) scale({k})">
 <g transform="translate(60,40) scale(0.5)">{mark_group("#E6E6E6", 12)}</g>
 {wordmark_el(WORDMARK_LIBERALISOS_D)}
</g>
</svg>'''


def solid_png(out, w, h, rgba):
    out = Path(out); out.parent.mkdir(parents=True, exist_ok=True)
    Image.new("RGBA", (w, h), rgba).save(out)


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    skip_wallpapers = "--skip-wallpapers" in argv
    if FS.exists():
        # only wipe generated art dirs, keep hand-written config files
        pass
    # ---------- logos / icons ----------
    share = FS / "usr/share/liberalis/logos"
    share.mkdir(parents=True, exist_ok=True)
    # Copy the text-free mark files only. The lockups are generated below
    # from the outlined LiberalisOS wordmark, so no old lockup is copied in.
    for f in sorted(LOGO.iterdir()):
        if f.name.startswith("mark-") or f.name == "mark.svg":
            shutil.copy2(f, share / f.name)
    lt_svg = lockup_transparent()
    lo_svg = lockup_transparent().replace(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 2000 600">',
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 2000 600">\n  <rect width="2000" height="600" fill="#151515"/>', 1)
    lt = save_svg(lt_svg, SRC / "lockup-transparent.svg")
    for name, svg in (("lockup-transparent.svg", lt_svg), ("lockup-outlined-transparent.svg", lt_svg),
                      ("lockup.svg", lo_svg), ("lockup-outlined.svg", lo_svg)):
        save_svg(svg, share / name)
    render(lt_svg, share / "lockup-transparent.png", 2000, 600)
    render(lo_svg, share / "lockup.png", 2000, 600)

    # Splash (KSplash) lockup and Plymouth watermark: tight crop of the
    # transparent lockup, centred on a transparent canvas of the old size.
    from PIL import Image as _I
    lk = _I.open(share / "lockup-transparent.png").convert("RGBA")
    lk = lk.crop(lk.getchannel("A").point(lambda v: 255 if v > 8 else 0).getbbox())
    for out, (cw, ch), margin in (
            (FS / "usr/share/plasma/look-and-feel/org.liberalis.desktop/contents/splash/images/lockup.png", (900, 161), 6),
            (FS / "usr/share/liberalis/plymouth/watermark.png", (400, 120), 28)):
        k = min((cw - 2 * margin) / lk.width, (ch - 2 * margin) / lk.height)
        rs = lk.resize((max(1, round(lk.width * k)), max(1, round(lk.height * k))), _I.LANCZOS)
        canvas = _I.new("RGBA", (cw, ch), (0, 0, 0, 0))
        canvas.alpha_composite(rs, ((cw - rs.width) // 2, (ch - rs.height) // 2))
        out.parent.mkdir(parents=True, exist_ok=True)
        canvas.save(out)

    mark_svg = (LOGO / "mark.svg").read_text()
    for sz in (16, 22, 24, 32, 48, 64, 96, 128, 256, 512, 1024):
        render(mark_svg, FS / f"usr/share/icons/hicolor/{sz}x{sz}/apps/liberalis-logo.png", sz, sz)
    save_svg(mark_svg, FS / "usr/share/icons/hicolor/scalable/apps/liberalis-logo.svg")
    render(mark_svg, FS / "usr/share/pixmaps/liberalis-logo.png", 256, 256)
    render(lockup_transparent(), FS / "usr/share/pixmaps/liberalis-logo-white.png", 600, 180)

    # ---------- fastfetch logo (mark only, tight crop, transparent) ----------
    # The ASCII art in logo.txt is hand-tuned; this only regenerates the PNG
    # used by /etc/fastfetch/image.jsonc (kitty / sixel). viewBox 790x640.
    ff = FS / "usr/share/liberalis/fastfetch"
    ff.mkdir(parents=True, exist_ok=True)
    trans = (LOGO / "mark-transparent.svg").read_text()
    render(trans, ff / "logo.png", 632, 512)

    # ---------- wallpapers ----------
    # These do not contain the wordmark; skip with --skip-wallpapers to
    # avoid rewriting large PNGs when only the lockup changed.
    if skip_wallpapers:
        print("skipping wallpaper regeneration")
    else:
        for (w, h) in ((3840, 2160), (1920, 1080)):
            svg = wallpaper_svg(w, h)
            save_svg(svg, SRC / f"wallpaper-{w}x{h}.svg")
            render(svg, FS / f"usr/share/backgrounds/liberalis/liberalis-dark-{w}x{h}.png", w, h)
            img = FS / f"usr/share/wallpapers/Liberalis/contents/images/{w}x{h}.png"
            img.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(FS / f"usr/share/backgrounds/liberalis/liberalis-dark-{w}x{h}.png", img)
        render(wallpaper_svg(1920, 1080), FS / "usr/share/wallpapers/Liberalis/contents/screenshot.png", 400, 225)
        (FS / "usr/share/wallpapers/Liberalis/metadata.json").write_text(json.dumps({
            "KPlugin": {"Id": "Liberalis", "Name": "Liberalis",
                        "Authors": [{"Name": "LiberalisOS project"}],
                        "License": "GPL-3.0-or-later"}}, indent=2) + "\n")

    # ---------- anaconda (GTK UI) pixmaps ----------
    ap = FS / "usr/share/anaconda/pixmaps/liberalis"
    side = f'''<svg xmlns="http://www.w3.org/2000/svg" width="406" height="767">
<rect width="406" height="767" fill="{BG}"/>
<polygon points="330,0 406,0 406,40 120,767 20,767" fill="{MAGENTA}" opacity="0.10"/>
<rect x="0" y="0" width="6" height="767" fill="{MAGENTA}"/></svg>'''
    render(side, ap / "sidebar-bg.png", 406, 767)
    logo_small = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="180 190 790 640">{mark_group("#E6E6E6", 9)}</svg>'''
    # sidebar-logo: 150x69 (same box as Fedora's)
    sb = io.BytesIO(cairosvg.svg2png(bytestring=logo_small.encode(), output_width=80, output_height=65))
    canvas = Image.new("RGBA", (150, 69), (0, 0, 0, 0)); canvas.alpha_composite(Image.open(sb).convert("RGBA"), (35, 2))
    canvas.save(ap / "sidebar-logo.png")
    top = f'''<svg xmlns="http://www.w3.org/2000/svg" width="1040" height="132">
<defs><linearGradient id="t" x1="0" x2="1"><stop offset="0" stop-color="{MAGENTA}" stop-opacity="0.35"/><stop offset="1" stop-color="{MAGENTA}" stop-opacity="0"/></linearGradient></defs>
<rect width="1040" height="132" fill="{BG}"/>
<rect x="0" y="40" width="700" height="3" fill="url(#t)"/><rect x="0" y="60" width="520" height="2" fill="url(#t)"/>
<rect x="0" y="128" width="1040" height="4" fill="{MAGENTA}"/></svg>'''
    render(top, ap / "topbar-bg.png", 1040, 132)
    # Anaconda Web UI header logo: white mark, square, served by cockpit from
    # branding/liberalis/ (branding.css: .anaconda .logo). F45 fedora-logos has no
    # anaconda/pixmaps/webui-header-logo.png any more, so nothing goes there.
    webui_logo = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="180 115 790 790">{mark_group("#FFFFFF", 9, "#FFFFFF")}</svg>'''
    render(webui_logo, FS / "usr/share/cockpit/branding/liberalis/webui-header-logo.png", 128, 128)
    # cockpit branding logo used by anaconda-webui's #badge (225x80 box)
    render(lockup_transparent(), FS / "usr/share/cockpit/branding/liberalis/logo.png", 450, 135)

    # ---------- GRUB theme ----------
    gt = FS / "usr/share/liberalis/grub-theme/liberalis"
    svg = grub_bg_svg(); save_svg(svg, SRC / "grub-background.svg")
    render(svg, gt / "background.png", 1920, 1080)
    # 9-slice selected-item box: translucent magenta with a solid left bar
    fill = (0xE0, 0x21, 0x8A, 70)
    for piece, (w, h) in {"c": (8, 8), "n": (8, 2), "s": (8, 2), "e": (2, 8), "ne": (2, 2),
                          "se": (2, 2), "nw": (6, 2), "sw": (6, 2)}.items():
        solid_png(gt / f"select_{piece}.png", w, h, fill)
    solid_png(gt / "select_w.png", 6, 8, (0xE0, 0x21, 0x8A, 255))
    # menu frame (very subtle)
    for piece in ("c", "n", "s", "e", "w", "ne", "nw", "se", "sw"):
        solid_png(gt / f"menu_{piece}.png", 4, 4, (0x15, 0x15, 0x15, 150))
    # scrollbar thumb
    for piece in ("c", "n", "s"):
        solid_png(gt / f"slider_{piece}.png", 4, 4, (0xE0, 0x21, 0x8A, 200))
    print("branding art written under", FS)


if __name__ == "__main__":
    sys.exit(main())
