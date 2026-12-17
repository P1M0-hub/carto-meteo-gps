"""Génère les icônes Android de Spot (soleil « I16 »).

Mêmes proportions que SpotLogo (lib/src/spot_brand.dart) : 16 rayons en
coins, disque jaune, anneau et cœur noirs, centre décalé vers le bas à
gauche, rayons dégradés du jaune (haut) à l'orangé (bas).

    python3 tool/make_icon.py
"""
import math
import os

from PIL import Image, ImageDraw

YELLOW = (0xFF, 0xD4, 0x00)
ORANGE = (0xFF, 0x8A, 0x00)
CX, CY = 0.44, 0.56  # centre du soleil, en fraction du côté
RING, DISC, CORE = 0.19, 0.175, 0.055
CORNER = 0.2
SS = 4  # suréchantillonnage

RES = os.path.join(os.path.dirname(__file__), '..', 'android', 'app', 'src', 'main', 'res')
DENS = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}


def ray_color(t):
    """Couleur des rayons à la hauteur t (0 = haut, 1 = bas)."""
    k = min(1.0, max(0.0, (t - 0.3) / 0.7))
    return tuple(round(a + (b - a) * k) for a, b in zip(YELLOW, ORANGE))


def sun(size, unit, ox, oy, rounded):
    """Soleil sur un carré de [size] px ; [unit] = côté de référence du
    logo, (ox, oy) = son coin haut-gauche."""
    s = size * SS
    u, x0, y0 = unit * SS, ox * SS, oy * SS
    cx, cy = x0 + CX * u, y0 + CY * u
    # Rayons : masque, puis dégradé vertical.
    mask = Image.new('L', (s, s), 0)
    d = ImageDraw.Draw(mask)
    far = 2 * s
    half = math.pi / 32
    for i in range(16):
        a = -math.pi / 2 + i * 2 * math.pi / 16
        d.polygon([(cx, cy),
                   (cx + far * math.cos(a - half), cy + far * math.sin(a - half)),
                   (cx + far * math.cos(a + half), cy + far * math.sin(a + half))], fill=255)
    grad = Image.new('RGB', (1, s))
    for y in range(s):
        grad.putpixel((0, y), ray_color((y - y0) / u))
    grad = grad.resize((s, s))
    im = Image.new('RGBA', (s, s), (0, 0, 0, 255))
    im.paste(grad, (0, 0), mask)
    d = ImageDraw.Draw(im)
    for r, c in ((RING, (0, 0, 0)), (DISC, YELLOW), (CORE, (0, 0, 0))):
        d.ellipse([cx - r * u, cy - r * u, cx + r * u, cy + r * u], fill=c)
    if rounded:
        m = Image.new('L', (s, s), 0)
        ImageDraw.Draw(m).rounded_rectangle([0, 0, s - 1, s - 1], radius=CORNER * s, fill=255)
        im.putalpha(m)
    return im.resize((size, size), Image.LANCZOS)


def main():
    for name, k in DENS.items():
        d = os.path.join(RES, f'mipmap-{name}')
        n = round(48 * k)
        sun(n, n, 0, 0, True).save(os.path.join(d, 'ic_spot.png'))
        # Avant-plan adaptatif : 108 dp, dont 72 dp visibles au centre.
        f = round(108 * k)
        v = f * 72 / 108
        sun(f, v, (f - v) / 2, (f - v) / 2, False).save(
            os.path.join(d, 'ic_spot_foreground.png'))
        # Icône de notification : soleil blanc sur fond transparent.
        n = round(24 * k)
        a = sun(n, n * 1.15, -n * 0.075, -n * 0.075, False).convert('L')
        stat = Image.new('RGBA', (n, n), (255, 255, 255, 0))
        stat.putalpha(a.point(lambda x: 255 if x > 110 else int(x * 255 / 110)))
        d = os.path.join(RES, f'drawable-{name}')
        os.makedirs(d, exist_ok=True)
        stat.save(os.path.join(d, 'ic_stat_spot.png'))
    sun(512, 512, 0, 0, True).save('/tmp/spot-icon-512.png')


if __name__ == '__main__':
    main()
