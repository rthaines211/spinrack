#!/usr/bin/env python3
"""LCS's silent ten second clip and its pictures, drawn by LCS's own reader.

    python3 tools/lcs_clip/make_clip.py <folder for the results>

Needs Flutter, ffmpeg and Pillow. Works on Linux and a Mac; no LCS has to run.
Makes lcs-reading.mp4 (1440 x 972, H.264, no sound), its still lcs-reading.webp,
and the download page's lcs-two-pages.webp and lcs-guided-view.webp.

The comic is the bundled Pepper&Carrot by David Revoy, CC BY 4.0: where the clip
is shown, say so.
"""
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import zipfile

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[2]
DRAWN = (1920, 1200)  # what clip_test.dart draws
WINDOW = (1440, 900)
STRIP = 72  # the caption under the window
PAPER, INK, CAPTION = '#F4ECD8', '#1B1720', '#FFD23F'
KEYS = {'Turn the page': ['right'], 'Two Pages': ['cmd', '2'], 'Panel by panel': []}


def font(size):
    return ImageFont.truetype(str(ROOT / 'assets/fonts/Bangers-Regular.ttf'), size)


def key(draw, x, y, name):
    """One key of the keyboard, 48 points square. The signs are drawn: Bangers
    has neither."""
    draw.rounded_rectangle((x, y, x + 48, y + 48), 9, fill='white', outline=INK, width=3)
    cx, cy = x + 24, y + 24
    if name == 'right':
        draw.line((cx - 11, cy, cx + 9, cy), fill=INK, width=4)
        draw.line((cx + 2, cy - 8, cx + 10, cy, cx + 2, cy + 8), fill=INK, width=4, joint='curve')
    elif name == 'cmd':
        draw.rectangle((cx - 5, cy - 5, cx + 5, cy + 5), outline=INK, width=3)
        for dx in (-1, 1):
            for dy in (-1, 1):
                ox, oy = cx + dx * 9, cy + dy * 9
                draw.ellipse((ox - 5.5, oy - 5.5, ox + 5.5, oy + 5.5), outline=INK, width=3)
    else:
        draw.text((cx, cy), name, font=font(32), fill=INK, anchor='mm')
    return x + 56


def caption(says):
    strip = Image.new('RGB', (WINDOW[0], STRIP), CAPTION)
    draw = ImageDraw.Draw(strip)
    draw.rectangle((0, 0, WINDOW[0], 4), fill=INK)
    x = 24
    for k in KEYS[says]:
        x = key(draw, x, 14, k)
    draw.text((x + 12, STRIP // 2 + 2), says, font=font(40), fill=INK, anchor='lm')
    return strip


def drawn(path):
    return Image.frombytes('RGBA', DRAWN, path.read_bytes()).convert('RGB').resize(
        WINDOW, Image.LANCZOS)


def main():
    out = pathlib.Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        tmp = pathlib.Path(tmp)
        pages, frames = tmp / 'pages', tmp / 'frames'
        frames.mkdir()
        with zipfile.ZipFile(ROOT / 'assets/sample/pepper_carrot_001.cbz') as z:
            z.extractall(pages)
        subprocess.run(
            ['flutter', 'test', 'tools/lcs_clip/clip_test.dart'], cwd=ROOT, check=True,
            env={**os.environ, 'CLIP_PAGES': str(pages), 'CLIP_OUT': str(frames)})
        told = json.loads((frames / 'scenes.json').read_text())
        if sorted(told['asked']) not in ([1, 2, 3], [0, 1, 2, 3]):
            sys.exit('the panel stand-in took one page for another: %s' % told['asked'])
        captions = [(s['at'], caption(s['says'])) for s in told['scenes']]

        def whole(path, at):
            image = Image.new('RGB', (WINDOW[0], WINDOW[1] + STRIP))
            image.paste(drawn(path), (0, 0))
            image.paste([c for since, c in captions if since <= at][-1], (0, WINDOW[1]))
            return image

        video = out / 'lcs-reading.mp4'
        ffmpeg = subprocess.Popen(
            ['ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgb24',
             '-s', '%dx%d' % (WINDOW[0], WINDOW[1] + STRIP), '-r', str(told['fps']), '-i', '-',
             '-an', '-c:v', 'libx264', '-preset', 'slow', '-crf', '24', '-pix_fmt', 'yuv420p',
             '-movflags', '+faststart', str(video)], stdin=subprocess.PIPE)
        for i in range(told['frames']):
            ffmpeg.stdin.write(whole(frames / f'f{i:04d}.rgba', i / told['fps']).tobytes())
        ffmpeg.stdin.close()
        if ffmpeg.wait():
            sys.exit('ffmpeg failed')
        whole(frames / 'guided-view.rgba', 9).save(out / 'lcs-reading.webp', quality=86, method=6)
        for name in ('two-pages', 'guided-view'):
            drawn(frames / f'{name}.rgba').save(out / f'lcs-{name}.webp', quality=86, method=6)


if __name__ == '__main__':
    main()
