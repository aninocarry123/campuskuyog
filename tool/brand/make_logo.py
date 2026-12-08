"""CampusKuyog logo generator.

Draws the symbol (a location pin whose head holds two clasped hands) as
SVG, and renders every PNG the app and the Android launcher need with
headless Chrome (no extra Python packages).

    python tool/brand/make_logo.py            # writes branding/ and assets/
    python tool/brand/make_logo.py --preview  # symbol preview only

The wordmark reuses the Plus Jakarta Sans ExtraBold outlines saved in the
previous logo (SIL Open Font License 1.1), so no font has to be installed.
"""
import os
import re
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CHROME = r'C:\Program Files\Google\Chrome\Application\chrome.exe'

# Brand colours
DEEP = '#0F6F65'      # deep teal: pin left half, "Campus"
TURQ = '#1FB5A3'      # turquoise: pin right half, "Kuyog"
YELLOW = '#F9C23C'    # warm yellow: the helping hand
WHITE = '#FFFFFF'
MINT = '#E6F6F3'      # launcher background
NIGHT = '#0B2F2B'     # dark-background version

# ------------------------------------------------------------------ symbol
# Drawn on a 512 x 512 grid. Pin head: circle centre (256, 214), r 176;
# tail tip at (256, 492).


def pin_path(cx=256, cy=214, r=176, tip=492):
    # Tangent points from the tip to the circle.
    import math
    d = tip - cy
    a = math.asin(r / d)              # half-angle at the tip
    t = math.pi / 2 - a               # angle of tangent point from centre
    x = r * math.cos(t)
    y = r * math.sin(t)
    lx, ly = cx - x, cy + y
    rx, ry = cx + x, cy + y
    # Slightly rounded tip.
    k = 14
    return (f'M{lx:.2f} {ly:.2f} A{r} {r} 0 1 1 {rx:.2f} {ry:.2f} '
            f'L{cx + k * 0.55:.2f} {tip - k:.2f} '
            f'Q{cx} {tip} {cx - k * 0.55:.2f} {tip - k:.2f} Z')


def handshake():
    """Side view of a handshake: the teal hand reaches in from the lower
    left, the yellow (helping) hand from the lower right and wraps its four
    fingers over the teal hand; the teal thumb rests on top."""
    return f'''
  <clipPath id="inner"><circle cx="256" cy="214" r="122"/></clipPath>
  <g clip-path="url(#inner)"><g transform="translate(-22,4)"
     stroke-linecap="round" stroke-linejoin="round">
    <!-- forearms with cuffs -->
    <path d="M118 360 L214 252" stroke="{DEEP}" stroke-width="58" fill="none"/>
    <path d="M420 352 L312 256" stroke="{YELLOW}" stroke-width="58" fill="none"/>
    <path d="M170 318 L196 290" stroke="{WHITE}" stroke-width="8" fill="none"/>
    <path d="M364 322 L340 300" stroke="{WHITE}" stroke-width="8" fill="none"/>
    <!-- teal palm, pointing right -->
    <path d="M196 226 L300 208 L314 250 L214 276 Z" fill="{DEEP}"
          stroke="{DEEP}" stroke-width="22"/>
    <!-- yellow fingers wrapped over it (white gaps between) -->
    <g fill="none">
      <path d="M318 200 L250 200" stroke="{WHITE}" stroke-width="30"/>
      <path d="M318 200 L252 200" stroke="{YELLOW}" stroke-width="20"/>
      <path d="M322 224 L236 224" stroke="{WHITE}" stroke-width="30"/>
      <path d="M322 224 L238 224" stroke="{YELLOW}" stroke-width="20"/>
      <path d="M320 248 L238 248" stroke="{WHITE}" stroke-width="30"/>
      <path d="M320 248 L240 248" stroke="{YELLOW}" stroke-width="20"/>
      <path d="M314 272 L250 272" stroke="{WHITE}" stroke-width="30"/>
      <path d="M314 272 L252 272" stroke="{YELLOW}" stroke-width="20"/>
      <!-- teal thumb on top of the yellow fingers -->
      <path d="M218 212 L258 186" stroke="{WHITE}" stroke-width="36"/>
      <path d="M218 212 L256 187" stroke="{DEEP}" stroke-width="26"/>
    </g>
  </g></g>'''


def symbol_group(white_inner=WHITE):
    return f'''<g>
  <clipPath id="pinclip"><path d="{pin_path()}"/></clipPath>
  <g clip-path="url(#pinclip)">
    <rect x="0" y="0" width="256" height="512" fill="{DEEP}"/>
    <rect x="256" y="0" width="256" height="512" fill="{TURQ}"/>
  </g>
  <circle cx="256" cy="214" r="122" fill="{white_inner}"/>
  {handshake()}
</g>'''


def symbol_svg():
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" '
            f'width="512" height="512">{symbol_group()}</svg>')


# ------------------------------------------------------------- rendering

def render(svg, out_png, w, h, bg='00000000'):
    html = ('<html><body style="margin:0;background:transparent">'
            f'<div style="width:{w}px;height:{h}px">'
            + svg.replace('<svg ', f'<svg style="display:block;width:{w}px;height:{h}px" ', 1)
            + '</div></body></html>')
    with tempfile.TemporaryDirectory() as d:
        f = os.path.join(d, 'logo.html')
        open(f, 'w', encoding='utf-8').write(html)
        subprocess.run([
            CHROME, '--headless=new', '--disable-gpu', '--hide-scrollbars',
            f'--default-background-color={bg}', f'--window-size={w},{h}',
            f'--screenshot={os.path.abspath(out_png)}', 'file:///' + f.replace('\\', '/'),
        ], check=True, capture_output=True)


# ------------------------------------------------------------- wordmark

def wordmark_paths():
    """"Campus" and "Kuyog" outlines (font units, baseline y = 0) taken
    from the previous logo file."""
    old = open(os.path.join(ROOT, 'branding', '_wordmark-source.svg'),
               encoding='utf-8').read()
    paths = re.findall(r'<path d="([^"]+)"', old)
    # [0] pin, [1] handshake, [2] "Campus", [3] "Kuyog"
    return paths[2], paths[3]


def full_logo_svg(campus=DEEP, kuyog=TURQ, inner=WHITE):
    c, k = wordmark_paths()
    # Symbol 512 tall; letters 0.27 scale, caps centred on the pin head.
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 2500 512" '
            f'width="2500" height="512">{symbol_group(inner)}'
            f'<g transform="translate(560,316) scale(0.27)">'
            f'<path d="{c}" fill="{campus}"/>'
            f'<g transform="translate(3989,0)"><path d="{k}" fill="{kuyog}"/></g>'
            f'</g></svg>')


def placed(svg_inner_group, size, box, bg=None, radius=0):
    """The symbol scaled to fit `box` (0-1 of the canvas height), centred
    on a size x size canvas, optionally on a background."""
    scale = box
    off = (1 - scale) / 2 * 512
    back = ''
    if bg:
        back = (f'<rect width="512" height="512" rx="{radius}" fill="{bg}"/>')
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" '
            f'width="{size}" height="{size}">{back}'
            f'<g transform="translate({off:.2f},{off:.2f}) scale({scale})">'
            f'{svg_inner_group}</g></svg>')


def crop(png, pad):
    from PIL import Image
    im = Image.open(png).convert('RGBA')
    l, t, r, b = im.getbbox()
    out = Image.new('RGBA', (r - l + 2 * pad, b - t + 2 * pad), (0, 0, 0, 0))
    out.paste(im.crop((l, t, r, b)), (pad, pad))
    out.save(png)


def export():
    br = os.path.join(ROOT, 'branding')
    assets = os.path.join(ROOT, 'assets', 'branding')
    os.makedirs(assets, exist_ok=True)
    sym = symbol_group()

    def save_svg(name, svg):
        open(os.path.join(br, name), 'w', encoding='utf-8').write(svg)

    # 1. Icon-only symbol (transparent)
    save_svg('campuskuyog-icon.svg', symbol_svg())
    render(symbol_svg(), os.path.join(br, 'campuskuyog-icon-1024.png'), 1024, 1024)
    render(symbol_svg(), os.path.join(assets, 'logo_symbol.png'), 512, 512)
    crop(os.path.join(assets, 'logo_symbol.png'), 4)

    # 2. Full logo, light backgrounds
    light = full_logo_svg()
    save_svg('campuskuyog-logo-light.svg', light)
    for out, w in [(os.path.join(br, 'campuskuyog-logo-light.png'), 2500),
                   (os.path.join(assets, 'logo_full.png'), 1250)]:
        render(light, out, w, w * 512 // 2500)
        crop(out, 8)

    # 3. Full logo, dark backgrounds: white "Campus", bright turquoise
    dark = full_logo_svg(campus=WHITE, kuyog='#5EE3D0')
    save_svg('campuskuyog-logo-dark.svg', dark)
    for out, w in [(os.path.join(br, 'campuskuyog-logo-dark.png'), 2500),
                   (os.path.join(assets, 'logo_full_dark.png'), 1250)]:
        render(dark, out, w, w * 512 // 2500)
        crop(out, 8)
    # Previews on their intended backgrounds
    render(light.replace('<g>', f'<rect x="-40" y="-40" width="2600" height="600" fill="{WHITE}"/><g>', 1),
           os.path.join(br, 'preview-logo-on-light.png'), 1250, 256, bg='FFFFFFFF')
    render(dark.replace('<g>', f'<rect x="-40" y="-40" width="2600" height="600" fill="{NIGHT}"/><g>', 1),
           os.path.join(br, 'preview-logo-on-dark.png'), 1250, 256, bg='0B2F2BFF')

    # 4. App icon: square, full bleed, mint background (Android/iOS mask it)
    icon = placed(sym, 1024, 0.74, bg=MINT)
    save_svg('campuskuyog-app-icon.svg', icon)
    render(icon, os.path.join(br, 'campuskuyog-app-icon-1024.png'), 1024, 1024, bg='E6F6F3FF')
    # Rounded preview for slides
    render(placed(sym, 1024, 0.74, bg=MINT, radius=112),
           os.path.join(br, 'campuskuyog-app-icon-rounded-1024.png'), 1024, 1024)

    # 5. Android adaptive icon foreground: transparent, symbol inside the
    # 66/108 safe zone so no launcher mask (circle, squircle) cuts it.
    render(placed(sym, 1024, 0.56), os.path.join(br, 'android-adaptive-foreground.png'), 1024, 1024)

    # 6. Splash: transparent, symbol inside the central circle Android 12+
    # keeps (2/3 of the icon), on any background.
    render(placed(sym, 1152, 0.58), os.path.join(br, 'campuskuyog-splash.png'), 1152, 1152)
    # 7. Android start-up screens (drawable-xxxhdpi = 4 px per dp):
    # launch_logo 160 dp for Android 7-11 (launch_background.xml),
    # splash_icon 288 dp with the symbol inside the 192 dp circle that
    # Android 12+ keeps (values-v31/styles.xml).
    res = os.path.join(ROOT, 'android', 'app', 'src', 'main', 'res', 'drawable-xxxhdpi')
    os.makedirs(res, exist_ok=True)
    render(placed(sym, 640, 0.94), os.path.join(res, 'launch_logo.png'), 640, 640)
    render(placed(sym, 1152, 0.58), os.path.join(res, 'splash_icon.png'), 1152, 1152)
    print('exported to', br, 'and', assets)


if __name__ == '__main__':
    if '--preview' in sys.argv:
        out = sys.argv[sys.argv.index('--preview') + 1]
        render(symbol_svg(), out, 512, 512, bg='FFFFFFFF')
        print('preview', out)
    else:
        export()
