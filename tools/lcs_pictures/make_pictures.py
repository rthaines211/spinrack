#!/usr/bin/env python3
"""The pictures of LCS and SpinRack on GitHub, drawn by the apps themselves.

    python3 tools/lcs_pictures/make_pictures.py <folder for the results>

Needs Flutter, ffmpeg and Pillow, and takes about a minute. Works on Linux and a Mac; no LCS
has to run. Makes

    lcs-window.png         LCS's shelves, in its window
    spinrack-ipad.png      the same library in SpinRack
    lcs-moving.gif         the shelves, a series, its first comic (silent, under 3 MB)
    share-app.png          1280 x 640, for the app's repository on GitHub
    share-server.png       1280 x 640, for the server's

Every comic in them is made up (comic.dart). GitHub takes a share picture only by hand: the
repository's Settings, General, Social preview.
"""
import json
import math
import os
import pathlib
import re
import subprocess
import sys
import tempfile

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[2]
INK, CREAM, YELLOW, RAY = '#1B1720', '#F8F0DD', '#FFC52E', '#FFD34A'
BAR = 28  # a Mac window's title bar, in points
MOST = 3_000_000


def font(name, size):
    return ImageFont.truetype(str(ROOT / 'assets/fonts' / name), size)


def drawn(folder, name):
    path, = folder.glob(name + '.*x*.rgba')
    size = tuple(map(int, re.search(r'\.(\d+)x(\d+)\.', path.name).groups()))
    return Image.frombytes('RGBA', size, path.read_bytes()).convert('RGB')


def rounded(picture, radius, edge=None):
    """Round corners, transparent outside them, and a thin line round it."""
    k = 4
    w, h = picture.size
    mask = Image.new('L', (w * k, h * k))
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, w * k - 1, h * k - 1), radius * k, fill=255)
    out = picture.convert('RGBA')
    out.putalpha(mask.resize((w, h), Image.LANCZOS))
    if edge:
        line = Image.new('RGBA', (w * k, h * k))
        ImageDraw.Draw(line).rounded_rectangle((0, 0, w * k - 1, h * k - 1), radius * k, outline=edge, width=k * 2)
        out.alpha_composite(line.resize((w, h), Image.LANCZOS))
    return out


def window(page, scale):
    """The page under a title bar, which has the page's own colours as on a Mac."""
    bar, w = BAR * scale, page.width
    out = Image.new('RGB', (w, page.height + bar))
    split = next((x for x in range(1, w) if page.getpixel((x, 1)) != page.getpixel((1, 1))), w)
    draw = ImageDraw.Draw(out)
    draw.rectangle((0, 0, w, bar), fill=page.getpixel((w - 2, 1)))
    draw.rectangle((0, 0, split - 1, bar), fill=page.getpixel((1, 1)))
    out.paste(page, (0, bar))
    k = 8
    lights = Image.new('RGBA', (80 * scale * k, bar * k))
    for i, color in enumerate(('#FF5F57', '#FEBC2E', '#28C840')):
        x, y, r = (20 + i * 20) * scale * k, bar * k / 2 + 2 * scale * k, 6 * scale * k
        ImageDraw.Draw(lights).ellipse((x - r, y - r, x + r, y + r), fill=color)
    lights = lights.resize((80 * scale, bar), Image.LANCZOS)
    out.paste(lights, (0, 0), lights)
    return out


def tablet(screen, scale):
    """The screen in a plain black edge, as an iPad's."""
    edge = 20 * scale
    out = Image.new('RGBA', (screen.width + 2 * edge, screen.height + 2 * edge), INK)
    inside = rounded(screen, 16 * scale)
    out.paste(inside, (edge, edge), inside)
    return rounded(out.convert('RGB'), 34 * scale)


def small(picture, width, to, colors=256):
    """Saved with few colours, which these flat pictures don't miss."""
    picture = picture.resize((width, round(picture.height * width / picture.width)), Image.LANCZOS)
    picture.quantize(colors, method=Image.Quantize.FASTOCTREE).save(to, optimize=True)


def pointer(frame, x, y):
    k = 4
    shape = [(0, 0), (0, 17), (4, 13.4), (6.6, 19.4), (9.4, 18.2), (6.8, 12.4), (12, 12)]
    at = Image.new('RGBA', (26 * k, 34 * k))
    ImageDraw.Draw(at).polygon([((2 + a * 1.4) * k, (2 + b * 1.4) * k) for a, b in shape], fill='black', outline='white', width=2 * k)
    at = at.resize((26, 34), Image.LANCZOS)
    frame.paste(at, (round(x) - 2, round(y) - 2), at)


def moving(folder, tmp, to):
    told = json.loads((folder / 'moves.json').read_text())
    for i, (x, y, _) in enumerate(told['track']):
        page = drawn(folder, f'f{i:03d}')
        frame = window(page, 1)
        if i < told['reading']:
            pointer(frame, x, y + BAR)
        frame.save(tmp / f'{i:03d}.png', compress_level=1)
    # The last page stays a moment before it starts again.
    subprocess.run(
        ['ffmpeg', '-v', 'error', '-y', '-framerate', str(told['fps']), '-i', str(tmp / '%03d.png'), '-vf',
         "tpad=stop_mode=clone:stop_duration=0.8,fps=12.5,scale=880:-2:flags=lanczos,split[a][b];"
         '[a]palettegen=max_colors=160:stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle',
         '-loop', '0', str(to)], check=True)
    if to.stat().st_size > MOST:
        sys.exit(f'{to} is {to.stat().st_size / 1e6:.1f} MB: GitHub would be slow with it.')


def share(name, mark, words, picture, to):
    """A poster as the site's: ink on top, a burst of yellow, and the app itself."""
    k, w, h, top = 2, 1280, 640, 112
    out = Image.new('RGB', (w * k, h * k), YELLOW)
    draw = ImageDraw.Draw(out)
    cx, cy = 900 * k, 380 * k
    for i in range(0, 48, 2):
        a, b = (2 * math.pi * (i + j) / 48 for j in (0, 1))
        draw.polygon([(cx, cy), (cx + 3000 * math.cos(a), cy + 3000 * math.sin(a)),
                      (cx + 3000 * math.cos(b), cy + 3000 * math.sin(b))], fill=RAY)
    draw.rectangle((0, 0, w * k, top * k), fill=INK)
    mark = mark.convert('RGBA').resize((76 * k, 76 * k), Image.LANCZOS)
    out.paste(mark, (56 * k, 18 * k), mark)
    draw.text((152 * k, top * k // 2), name, font=font('Sora-SemiBold.ttf', 42 * k), fill=CREAM, anchor='lm')
    face, lines = font('Bangers-Regular.ttf', 88 * k), words.split('\n')
    for i, line in enumerate(lines):
        draw.text((56 * k, (376 + (i - (len(lines) - 1) / 2) * 92) * k), line, font=face, fill=INK, anchor='lm')
    width = 640 * k
    picture = picture.resize((width, round(picture.height * width / picture.width)), Image.LANCZOS)
    x, y = (w - 56) * k - width, 376 * k - picture.height // 2
    shade = Image.new('RGBA', picture.size, INK)
    shade.putalpha(picture.getchannel('A'))
    out.paste(shade, (x + 12 * k, y + 12 * k), shade)
    out.paste(picture, (x, y), picture)
    small(out, w, to)


def main():
    out = pathlib.Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        folder, frames = pathlib.Path(tmp, 'drawn'), pathlib.Path(tmp, 'frames')
        folder.mkdir()
        frames.mkdir()
        subprocess.run(['flutter', 'test', 'tools/lcs_pictures/draw_test.dart'], cwd=ROOT, check=True,
                       env={**os.environ, 'PICTURES_OUT': str(folder)})
        mac = rounded(window(drawn(folder, 'mac-light'), 2), 22, '#00000055')
        ipad = tablet(drawn(folder, 'ipad'), 2)
        small(mac, 1600, out / 'lcs-window.png')
        small(ipad, 1600, out / 'spinrack-ipad.png')
        moving(folder, frames, out / 'lcs-moving.gif')
        icons = ROOT / 'macos/Runner/Assets.xcassets/AppIcon.appiconset'
        share('LCS: Local Comic Server', Image.open(icons / 'app_icon_512.png'),
              'Your comics,\nfrom your Mac,\nNAS or Docker', mac, out / 'share-server.png')
        share('SpinRack and LCS', Image.open(ROOT / 'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png'),
              'Your comics,\non iPad,\niPhone and Mac', ipad, out / 'share-app.png')
    for f in sorted(out.iterdir()):
        print(f'{f}  {f.stat().st_size / 1000:.0f} kB')


if __name__ == '__main__':
    main()
