#!/usr/bin/env python3
"""Draws the window people see when they open LCS.dmg: what to do in words, an arrow from
LCS to Applications, large icons. Run from the repo root after changing it:

    pip install pillow ds_store==1.3.4 mac_alias==2.2.4
    python3 tools/make_dmg_window.py

Writes macos/dmg/window.tiff (the picture, for usual and Retina screens) and
macos/dmg/DS_Store (Finder's own file: the window's size, the picture, where the icons
are). macos/scripts/make-dmg.sh puts both in the disk image, so a release needs neither
Python nor Finder. The disk image must be called LCS: Finder finds the picture by that name.
"""
import datetime
import math
import os

from ds_store import DSStore
from mac_alias import Alias, TargetInfo, VolumeInfo
from mac_alias.alias import ALIAS_FIXED_DISK, ALIAS_KIND_FILE, ALIAS_HFS_VOLUME_SIGNATURE
from PIL import Image, ImageDraw, ImageFont

OUT = "macos/dmg"
W, H, TITLE_BAR = 640, 400, 28
ICON, LCS, APPLICATIONS = 128, (160, 205), (480, 205)
INK, PAPER, BLUE, DOT = (0x1B, 0x17, 0x20), (0xF8, 0xF0, 0xDD), (0x0A, 0x84, 0xFF), (0xEE, 0xE2, 0xC6)


def picture(scale):
    s = scale * 4  # drawn larger, then made small, for smooth edges
    img = Image.new("RGB", (W * s, H * s), PAPER)
    d = ImageDraw.Draw(img)
    # A comic's dots, fading in towards the bottom.
    step = 14
    for j in range(H // step + 2):
        for i in range(W // step + 2):
            r = max(0.0, (j * step - 250) / 150) * 4.2
            if r > 0.4:
                x, y = (i + (j % 2) / 2) * step * s, j * step * s
                d.ellipse((x - r * s, y - r * s, x + r * s, y + r * s), fill=DOT)

    def line(text, y, size, font, fill):
        f = ImageFont.truetype(font, size * s)
        d.text((W * s / 2, y * s), text, font=f, fill=fill, anchor="mm")

    line("Drag LCS onto Applications", 62, 40, "assets/fonts/Bangers-Regular.ttf", INK)
    line("Then open LCS from your Applications folder.", 346, 16, "assets/fonts/Sora-SemiBold.ttf", INK)

    # The arrow: one fat shape with an ink outline, slightly bent as if drawn by hand.
    def along(t):
        return 252 + (380 - 252) * t, LCS[1] + 4 - 16 * math.sin(math.pi * t)
    top, bottom = [], []
    for k in range(41):
        t = 0.74 * k / 40
        (x, y), (x2, y2) = along(t), along(t + 0.01)
        n = math.hypot(x2 - x, y2 - y)
        nx, ny, half = -(y2 - y) / n, (x2 - x) / n, 9 + 3 * t
        top.append((x - nx * half, y - ny * half))
        bottom.append((x + nx * half, y + ny * half))
    (x, y), (tx, ty) = along(0.74), (388, LCS[1] + 6)
    a = math.atan2(ty - y, tx - x)
    side = [(x - math.sin(a) * 27 * k, y + math.cos(a) * 27 * k) for k in (-1, 1)]
    shape = [(px * s, py * s) for px, py in top + [side[0] if side[0][1] < side[1][1] else side[1], (tx, ty),
                                                   side[1] if side[0][1] < side[1][1] else side[0]] + bottom[::-1]]
    d.polygon(shape, fill=BLUE)
    d.line(shape + shape[:2], fill=INK, width=round(3.5 * s), joint="curve")
    return img.resize((W * scale, H * scale), Image.LANCZOS)


def finder_file(path):
    when = datetime.datetime(2026, 1, 1, tzinfo=datetime.timezone.utc)
    # By name and place only: every disk image is a new volume with new dates and numbers.
    alias = Alias(
        volume=VolumeInfo("LCS", when, ALIAS_HFS_VOLUME_SIGNATURE, ALIAS_FIXED_DISK, 0, b"\0\0", posix_path=b"/Volumes/LCS"),
        target=TargetInfo(ALIAS_KIND_FILE, "window.tiff", 0, 0, when, b"\0\0\0\0", b"\0\0\0\0",
                          folder_name=".background", carbon_path=b"LCS:.background:\0window.tiff",
                          posix_path=b"/.background/window.tiff"))
    if os.path.exists(path):
        os.remove(path)
    with DSStore.open(path, "w+") as d:
        d["."]["vSrn"] = ("long", 1)
        d["."]["bwsp"] = {
            "WindowBounds": f"{{{{200, 160}}, {{{W}, {H + TITLE_BAR}}}}}", "ShowStatusBar": False, "ShowTabView": False,
            "ShowToolbar": False, "ShowPathbar": False, "ShowSidebar": False, "ContainerShowSidebar": False,
            "PreviewPaneVisibility": False, "SidebarWidth": 0}
        d["."]["icvp"] = {
            "viewOptionsVersion": 1, "backgroundType": 2, "backgroundImageAlias": alias.to_bytes(),
            "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0,
            "gridOffsetX": 0.0, "gridOffsetY": 0.0, "gridSpacing": 100.0, "arrangeBy": "none",
            "showIconPreview": False, "showItemInfo": False, "labelOnBottom": True, "textSize": 14.0,
            "iconSize": float(ICON), "scrollPositionX": 0.0, "scrollPositionY": 0.0}
        d["."]["icvl"] = (b"type", b"icnv")
        d["LCS.app"]["Iloc"] = LCS
        d["Applications"]["Iloc"] = APPLICATIONS


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    one, two = picture(1), picture(2)
    two.encoderinfo = {"dpi": (144, 144)}  # the same size in points: for Retina screens
    one.save(f"{OUT}/window.tiff", save_all=True, append_images=[two], compression="tiff_lzw", dpi=(72, 72))
    finder_file(f"{OUT}/DS_Store")
    print(f"{OUT}/window.tiff, {OUT}/DS_Store")
