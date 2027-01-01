#!/usr/bin/env python3
"""Draws the LCS mark (comic house) and writes the Mac app's icons from it.

LCS: Local Comic Server is the Mac app; its icon is its own, not the SpinRack
rack (Ryan's pick, Dec 16 2026: option L7, "comic house"). Same colours and
line style as tools/make_spinrack_icons.py, on the 120x120 grid. Run from the
repo root after changing it:

    python3 tools/make_lcs_icons.py

Writes:
  assets/brand/lcs-icon.svg                               app icon (source of truth)
  assets/brand/lcs-menubar.svg                            menu bar template image
  macos/Runner/Assets.xcassets/AppIcon.appiconset/*.png   macOS rounded square, transparent corners
  macos/Runner/AppIcon.icon                               the same in layers, for macOS 26: light, dark, clear, tinted
  macos/Runner/Assets.xcassets/MenuBarIcon.imageset/*.png black on transparent, template rendering

Needs Pillow only.
"""
import json
import math
import os
import shutil

from PIL import Image, ImageDraw

INK = (0x1B, 0x17, 0x20)
PAPER = (0xF8, 0xF0, 0xDD)
BLUE = (0x0A, 0x84, 0xFF)
BLACK = (0, 0, 0)

# macOS tile on the 120 grid, and where the art sits inside it.
TILE = (10, 10, 100, 100, 22.5)
ART_OFFSET, ART_SCALE = 15.0, 0.75

ROOF = [(18, 56), (60, 20), (102, 56)]
WALLS = [(28, 48), (28, 102), (92, 102), (92, 48)]
SIDE_COMICS = [(36, 64, 9, 24, 1.5), (75, 64, 9, 24, 1.5)]
DOOR_COMIC = (49, 58, 22, 30, 2.2)
FLOOR = [(36, 94), (84, 94)]
LIGHT = (60, 42, 4)
# Arc from (52,34) to (68,34) over the top, radius 11.
ARC_R = 11.0
ARC_CY = 34 + math.sqrt(ARC_R ** 2 - 8 ** 2)

# The two smallest sizes (Finder's lists, 16 and 32 pixels), on the same grid: only the
# house and one comic. At 4.5 wide the walls are less than half a pixel there, which is a
# grey blur, so each size has edges that fall on whole pixels (7.5 of the grid is one at 16,
# 3.75 one at 32).
SMALL = {
    16: dict(tile=(7.5, 7.5, 105, 105, 24), stroke=11.25,
             roof=[(22.5, 56), (60, 24), (97.5, 56)], walls=[(28.125, 56), (28.125, 95.625), (91.875, 95.625), (91.875, 56)],
             comic=(45, 52.5, 30, 30, 0)),
    32: dict(tile=(11.25, 11.25, 97.5, 97.5, 22), stroke=7.5,
             roof=[(26.25, 58), (60, 28), (93.75, 58)], walls=[(33.75, 54), (33.75, 93.75), (86.25, 93.75), (86.25, 54)],
             comic=(48.75, 56.25, 22.5, 30, 2)),
}

# Menu bar: heavier strokes, fewer parts.
MB_STROKE = 6
MB_COMIC = (48, 60, 24, 34, 2.5)
MB_LIGHT = (60, 42, 5)


def _arc_points():
    a0 = math.atan2(34 - ARC_CY, 52 - 60)
    a1 = math.atan2(34 - ARC_CY, 68 - 60)
    if a1 < a0:
        a1 += 2 * math.pi
    pts = []
    for i in range(25):
        a = a0 + (a1 - a0) * i / 24
        pts.append((60 + ARC_R * math.cos(a), ARC_CY + ARC_R * math.sin(a)))
    return pts


def svg_icon():
    def pl(pts):
        return ' '.join(f'{x} {y}' for x, y in pts)
    hexc = lambda c: '#%02X%02X%02X' % c
    p, b = hexc(PAPER), hexc(BLUE)
    x, y, w, h, r = TILE
    parts = [
        f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{hexc(INK)}"/>',
        f'<g transform="translate({ART_OFFSET} {ART_OFFSET}) scale({ART_SCALE})">',
        f'<polyline points="{pl(ROOF)}" fill="none" stroke="{p}" stroke-width="4.5" stroke-linecap="round" stroke-linejoin="round"/>',
        f'<polyline points="{pl(WALLS)}" fill="none" stroke="{p}" stroke-width="4.5" stroke-linecap="round" stroke-linejoin="round"/>',
    ]
    for cx, cy, cw, ch, cr in SIDE_COMICS:
        parts.append(f'<rect x="{cx}" y="{cy}" width="{cw}" height="{ch}" rx="{cr}" fill="{p}" opacity="0.5"/>')
    cx, cy, cw, ch, cr = DOOR_COMIC
    parts.append(f'<rect x="{cx}" y="{cy}" width="{cw}" height="{ch}" rx="{cr}" fill="{b}"/>')
    parts.append(f'<polyline points="{pl(FLOOR)}" fill="none" stroke="{p}" stroke-width="3" stroke-linecap="round" opacity="0.35"/>')
    parts.append(f'<circle cx="{LIGHT[0]}" cy="{LIGHT[1]}" r="{LIGHT[2]}" fill="{p}"/>')
    parts.append(f'<path d="M52 34 A{ARC_R} {ARC_R} 0 0 1 68 34" fill="none" stroke="{p}" stroke-width="3" stroke-linecap="round" opacity="0.5"/>')
    parts.append('</g>')
    return _wrap(parts, 1024, 'LCS app icon: comic house on an Ink rounded square.')


def svg_menubar():
    def pl(pts):
        return ' '.join(f'{x} {y}' for x, y in pts)
    parts = [
        f'<polyline points="{pl(ROOF)}" fill="none" stroke="#000000" stroke-width="{MB_STROKE}" stroke-linecap="round" stroke-linejoin="round"/>',
        f'<polyline points="{pl(WALLS)}" fill="none" stroke="#000000" stroke-width="{MB_STROKE}" stroke-linecap="round" stroke-linejoin="round"/>',
    ]
    x, y, w, h, r = MB_COMIC
    parts.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="#000000"/>')
    parts.append(f'<circle cx="{MB_LIGHT[0]}" cy="{MB_LIGHT[1]}" r="{MB_LIGHT[2]}" fill="#000000"/>')
    return _wrap(parts, 36, 'LCS menu bar template image: black on transparent, macOS tints it.')


def _wrap(parts, size, note):
    return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 120" '
            f'width="{size}" height="{size}">\n  <!-- {note}\n'
            '       Generated by tools/make_lcs_icons.py. -->\n  '
            + '\n  '.join(parts) + '\n</svg>\n')


class _Canvas:
    """Draws on a supersampled RGBA image in 120-grid units."""

    def __init__(self, px, ss=8):
        self.ss = ss
        self.size = px * ss
        self.k = self.size / 120.0
        self.img = Image.new('RGBA', (self.size, self.size), (0, 0, 0, 0))
        self.off, self.scale = 0.0, 1.0

    def _p(self, x, y):
        return ((self.off + x * self.scale) * self.k, (self.off + y * self.scale) * self.k)

    def _u(self, v):
        return v * self.scale * self.k

    def _layer(self, color, opacity, fn):
        layer = Image.new('RGBA', self.img.size, (0, 0, 0, 0))
        fn(ImageDraw.Draw(layer), color + (255,))
        if opacity < 1:
            a = layer.getchannel('A').point(lambda v: int(v * opacity))
            layer.putalpha(a)
        self.img = Image.alpha_composite(self.img, layer)

    def rrect(self, x, y, w, h, r, color, opacity=1.0):
        x0, y0 = self._p(x, y)
        x1, y1 = self._p(x + w, y + h)
        self._layer(color, opacity, lambda d, c: d.rounded_rectangle((x0, y0, x1, y1), radius=self._u(r), fill=c))

    def circle(self, cx, cy, r, color, opacity=1.0):
        x, y = self._p(cx, cy)
        rr = self._u(r)
        self._layer(color, opacity, lambda d, c: d.ellipse((x - rr, y - rr, x + rr, y + rr), fill=c))

    def polyline(self, pts, width, color, opacity=1.0):
        P = [self._p(x, y) for x, y in pts]
        w = self._u(width)

        def draw(d, c):
            d.line(P, fill=c, width=max(1, round(w)))
            for x, y in P:  # round caps and joins
                d.ellipse((x - w / 2, y - w / 2, x + w / 2, y + w / 2), fill=c)
        self._layer(color, opacity, draw)

    def result(self, px, how=Image.LANCZOS):
        return self.img.resize((px, px), how)


def render_small(px):
    d = SMALL[px]
    c = _Canvas(px, ss=64)
    c.rrect(*d['tile'], INK)
    c.polyline(d['roof'], d['stroke'], PAPER)
    c.polyline(d['walls'], d['stroke'], PAPER)
    c.rrect(*d['comic'], BLUE)
    return c.result(px, Image.BOX)  # edges on whole pixels stay sharp


def render_icon(px):
    if px in SMALL:
        return render_small(px)
    c = _Canvas(px)
    x, y, w, h, r = TILE
    c.rrect(x, y, w, h, r, INK)
    c.off, c.scale = ART_OFFSET, ART_SCALE
    c.polyline(ROOF, 4.5, PAPER)
    c.polyline(WALLS, 4.5, PAPER)
    for cx, cy, cw, ch, cr in SIDE_COMICS:
        c.rrect(cx, cy, cw, ch, cr, PAPER, 0.5)
    c.rrect(*DOOR_COMIC, BLUE)
    c.polyline(FLOOR, 3, PAPER, 0.35)
    c.circle(*LIGHT, PAPER)
    c.polyline(_arc_points(), 3, PAPER, 0.5)
    return c.result(px)


def write_layers(folder):
    """The icon macOS 26 draws itself (Icon Composer's format): the tile is macOS's own, so
    these are only the parts on it. They are fewer, larger and heavier than the plain icon's,
    because macOS makes the small sizes from them too (nothing else can be given for those): at
    16 pixels the house's walls are then one pixel wide and lie on one."""
    def svg(parts):
        # The tile of 100 is macOS's whole square of 1024.
        k = 10.24 * ART_SCALE
        at = (ART_OFFSET - TILE[0]) * 10.24
        return ('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n'
                f'<g transform="translate({at:g} {at:g}) scale({k:g})">\n' + '\n'.join(parts) + '\n</g>\n</svg>\n')

    def line(pts, width):
        # Xcode fills every shape and knows no strokes: a line is a bar with round ends.
        out = []
        for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
            n = math.hypot(x1 - x0, y1 - y0)
            out.append(f'<rect transform="translate({x0:g} {y0:g}) rotate({math.degrees(math.atan2(y1 - y0, x1 - x0)):g})" '
                       f'x="{-width / 2:g}" y="{-width / 2:g}" width="{n + width:g}" height="{width:g}" rx="{width / 2:g}" fill="#FFFFFF"/>')
        return '\n'.join(out)

    def box(x, y, w, h, r):
        return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="#FFFFFF"/>'

    def colour(c, alpha=1.0):
        return {'solid': 'srgb:' + ','.join(f'{v / 255:.5f}' for v in c) + f',{alpha:.5f}'}

    def looks(normal, dark=None, tinted=None):
        out = [{'value': normal}]
        if dark:
            out.append({'appearance': 'dark', 'value': dark})
        if tinted:
            out.append({'appearance': 'tinted', 'value': tinted})
        return out

    files = {
        'comic.svg': [box(46, 55, 28, 36, 2.5)],
        'house.svg': [line([(14, 58), (60, 18), (106, 58)], 8.5), line([(24, 50), (24, 104), (96, 104), (96, 50)], 8.5),
                      '<circle cx="60" cy="40" r="5" fill="#FFFFFF"/>'],
        'shelf.svg': [box(33, 63, 9.5, 28, 1.5), box(77.5, 63, 9.5, 28, 1.5)],
    }
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(f'{folder}/Assets')
    for name, parts in files.items():
        with open(f'{folder}/Assets/{name}', 'w') as f:
            f.write(svg(parts))
    white = (255, 255, 255)
    fills = {
        # Tinted is one colour in several strengths: the comic is the brightest there.
        'comic': looks(colour(BLUE), colour((0x3D, 0xA0, 0xFF)), colour(white)),
        'house': looks(colour(PAPER), colour(PAPER), colour(white, 0.8)),
        'shelf': looks(colour(PAPER, 0.45), colour(PAPER, 0.4), colour(white, 0.35)),
    }
    icon = {
        'fill-specializations': looks(colour(INK), colour((0x0D, 0x0B, 0x10)), colour((0x1A, 0x1A, 0x1A))),
        'groups': [{
            'layers': [{'name': n, 'image-name': f'{n}.svg', 'glass': False, 'fill-specializations': f}
                       for n, f in fills.items()],
            'shadow': {'kind': 'neutral', 'opacity': 0.4},
            'translucency': {'enabled': False, 'value': 0.5},
        }],
        'supported-platforms': {'squares': ['macOS']},
    }
    with open(f'{folder}/icon.json', 'w') as f:
        json.dump(icon, f, indent=2)
        f.write('\n')


def render_menubar(px):
    c = _Canvas(px)
    c.polyline(ROOF, MB_STROKE, BLACK)
    c.polyline(WALLS, MB_STROKE, BLACK)
    c.rrect(*MB_COMIC, BLACK)
    c.circle(*MB_LIGHT, BLACK)
    return c.result(px)


def main():
    os.makedirs('assets/brand', exist_ok=True)
    with open('assets/brand/lcs-icon.svg', 'w') as f:
        f.write(svg_icon())
    with open('assets/brand/lcs-menubar.svg', 'w') as f:
        f.write(svg_menubar())

    iconset = 'macos/Runner/Assets.xcassets/AppIcon.appiconset'
    for px in (16, 32, 64, 128, 256, 512, 1024):
        render_icon(px).save(f'{iconset}/app_icon_{px}.png', optimize=True)

    write_layers('macos/Runner/AppIcon.icon')

    menubar = 'macos/Runner/Assets.xcassets/MenuBarIcon.imageset'
    os.makedirs(menubar, exist_ok=True)
    render_menubar(18).save(f'{menubar}/menubar_icon_18.png', optimize=True)
    render_menubar(36).save(f'{menubar}/menubar_icon_36.png', optimize=True)
    contents = {
        'images': [
            {'idiom': 'mac', 'filename': 'menubar_icon_18.png', 'scale': '1x'},
            {'idiom': 'mac', 'filename': 'menubar_icon_36.png', 'scale': '2x'},
        ],
        'info': {'version': 1, 'author': 'xcode'},
        'properties': {'template-rendering-intent': 'template'},
    }
    with open(f'{menubar}/Contents.json', 'w') as f:
        json.dump(contents, f, indent=2)
        f.write('\n')
    print('wrote LCS icons')


if __name__ == '__main__':
    main()
