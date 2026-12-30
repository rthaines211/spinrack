#!/usr/bin/env python3
"""Makes the ePUBs the tests read, one per way comics are packed, and
expected.json. SpinRack's tests use a copy of the folder (test/fixtures/epub):
make both the same. Needs Pillow. All art is drawn here.

    python3 make_epubs.py
"""
import io, json, os, random, zipfile
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
expected = {}


def art(seed, w=60, h=90, fmt="JPEG", copy=False):
    r = random.Random(seed)
    im = Image.new("RGB", (w, h), tuple(r.randrange(256) for _ in range(3)))
    d = ImageDraw.Draw(im)
    for _ in range(6):
        x, y = r.randrange(w), r.randrange(h)
        d.rectangle([x, y, x + r.randrange(10, w), y + r.randrange(10, h)],
                    fill=tuple(r.randrange(256) for _ in range(3)))
    if copy:  # smaller, gray, paler
        im = im.resize((w * 2 // 3, h * 2 // 3)).convert("L").point(lambda v: 30 + v * 3 // 4)
    out = io.BytesIO()
    im.save(out, fmt)
    return out.getvalue()


def blank():
    out = io.BytesIO()
    Image.new("L", (60, 90), 255).save(out, "PNG")
    return out.getvalue()


def container(opf):
    return ('<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
            f'<rootfiles><rootfile full-path="{opf}" media-type="application/oebps-package+xml"/></rootfiles></container>')


def write(name, files, want, mimetype=True):
    def put(z, n, data, how=zipfile.ZIP_DEFLATED):
        z.writestr(zipfile.ZipInfo(n, (2026, 1, 1, 0, 0, 0)), data, how)
    with zipfile.ZipFile(os.path.join(HERE, name), "w") as z:
        if mimetype:
            put(z, "mimetype", "application/epub+zip", zipfile.ZIP_STORED)
        for n, data in files:
            put(z, n, data)
    expected[name] = want


def package(metadata, manifest, spine, attrs="", extra="", version="3.0"):
    items = "".join(f'<item id="{i}" href="{h}" media-type="{m}"{p}/>' for i, h, m, p in manifest)
    refs = "".join(f'<itemref idref="{s}"/>' for s in spine)
    return ('<?xml version="1.0" encoding="UTF-8"?>\n'
            f'<package xmlns="http://www.idpf.org/2007/opf" version="{version}" unique-identifier="uid">'
            '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:opf="http://www.idpf.org/2007/opf">'
            f'<dc:identifier id="uid">x</dc:identifier>{metadata}</metadata>'
            f'<manifest>{items}</manifest><spine{attrs}>{refs}</spine>{extra}</package>')


XHTML = "application/xhtml+xml"
JPEG = "image/jpeg"


def page(body, title="Page", head=""):
    return ('<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE html>'
            f'<html xmlns="http://www.w3.org/1999/xhtml"><head><title>{title}</title>{head}</head><body>{body}</body></html>')


def svg(href):
    return ('<div class="main"><svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" '
            f'width="100%" height="100%" viewBox="0 0 60 90"><title>art</title><image width="60" height="90" xlink:href="{href}"/></svg></div>')


# A store's manga: right to left, SVG wrappers, a wide spread kept as one
# picture, a white page used twice, page files whose names are not in reading
# order, a page of text, scrambled fonts (which is no lock).
files, manifest, spine = [], [("nav", "navigation.xhtml", XHTML, ' properties="nav"')], []
order = ["cover", "z-01", "white", "a-02", "wide", "white", "m-03"]
for i, pic in enumerate(order):
    pid = f"p{i:03}"
    ext = "png" if pic == "white" else "jpg"
    files.append((f"item/xhtml/{pid}.xhtml", page(svg(f"../image/{pic}.{ext}"), title="A very long title " * 20)))
    manifest.append((pid, f"xhtml/{pid}.xhtml", XHTML, ' properties="svg"'))
    spine.append(pid)
    if i == 1:
        files.append(("item/xhtml/legal.xhtml", page("<p>" + "All rights reserved. " * 40 + "</p>")))
        manifest.append(("legal", "xhtml/legal.xhtml", XHTML, ""))
        spine.append("legal")
for i, pic in enumerate(dict.fromkeys(order)):
    data = blank() if pic == "white" else art(i, w=120 if pic == "wide" else 60)
    ext, mt = ("png", "image/png") if pic == "white" else ("jpg", JPEG)
    files.append((f"item/image/{pic}.{ext}", data))
    manifest.append((f"i-{pic}", f"image/{pic}.{ext}", mt, ' properties="cover-image"' if pic == "cover" else ""))
files.append(("item/navigation.xhtml", page('<nav><ol><li><a href="xhtml/p000.xhtml">Cover</a></li></ol></nav>')))
files.insert(0, ("META-INF/container.xml", container("item/standard.opf")))
files.insert(1, ("META-INF/encryption.xml",
                 '<encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><enc:EncryptedData xmlns:enc="http://www.w3.org/2001/04/xmlenc#">'
                 '<enc:EncryptionMethod Algorithm="http://www.idpf.org/2008/embedding"/><enc:CipherData><enc:CipherReference URI="item/a.otf"/></enc:CipherData></enc:EncryptedData></encryption>'))
files.append(("item/standard.opf", package(
    '<dc:title>Star Bakers, Vol. 3</dc:title>'
    '<dc:creator id="c1">Aiko Mori</dc:creator><meta refines="#c1" property="role" scheme="marc:relators">aut</meta>'
    '<dc:creator id="c2">Ren Ito</dc:creator><meta refines="#c2" property="role" scheme="marc:relators">ill</meta>'
    '<dc:publisher>Test Press</dc:publisher><dc:date>2024-05-14</dc:date><dc:language>en</dc:language>'
    '<dc:description>&lt;p&gt;Bread &amp;amp; stars.&lt;/p&gt;</dc:description>'
    '<dc:subject>COMICS &amp; GRAPHIC NOVELS / Manga / Fantasy</dc:subject><dc:subject>CGN004050</dc:subject>'
    '<meta property="belongs-to-collection" id="s1">Star Bakers</meta>'
    '<meta refines="#s1" property="collection-type">series</meta><meta refines="#s1" property="group-position">3</meta>'
    '<meta property="rendition:layout">pre-paginated</meta><meta property="dcterms:modified">2025-01-01T00:00:00Z</meta>',
    manifest, spine, ' page-progression-direction="rtl"')))
write("store_manga.epub", files, {
    "pages": [f"item/image/{p}.{'png' if p == 'white' else 'jpg'}" for p in order], "rtl": True,
    "series": "Star Bakers", "number": "3", "title": "", "writer": "Aiko Mori", "penciller": "Ren Ito",
    "publisher": "Test Press", "genre": "Fantasy", "date": "2024-05", "summary": "Bread & stars."})

# Kindle Comic Converter: each picture again in every zoom panel, and a cover
# that is a small gray copy of page 1 and no page of its own.
files, manifest, spine = [("META-INF/container.xml", container("OEBPS/content.opf"))], [("cover", "Images/cover.jpg", JPEG, ' properties="cover-image"')], []
files.append(("OEBPS/Images/cover.jpg", art(100, copy=True)))
for i in range(4):
    n = f"kcc-000{i}-kcc"
    img = f'<img width="60" height="90" src="../Images/my%20book/{n}.jpg"/>'
    files.append((f"OEBPS/Text/{n}.xhtml", page(f'<div style="text-align:center;">{img}</div><div id="PV">' + f'<div class="PV-P">{img}</div>' * 4 + "</div>", n)))
    files.append((f"OEBPS/Images/my book/{n}.jpg", art(100 + i)))
    manifest += [(f"page{i}", f"Text/{n}.xhtml", XHTML, ""), (f"img{i}", f"Images/my%20book/{n}.jpg", JPEG, "")]
    spine.append(f"page{i}")
files.append(("OEBPS/content.opf", package(
    '<dc:title>Moon Dogs v02</dc:title><dc:creator>A. Person</dc:creator><meta name="cover" content="cover"/>'
    '<meta name="fixed-layout" content="true"/><meta name="primary-writing-mode" content="horizontal-rl"/><meta name="book-type" content="comic"/>',
    manifest, spine, ' page-progression-direction="default"')))
write("kcc.epub", files, {
    "pages": [f"OEBPS/Images/my book/kcc-000{i}-kcc.jpg" for i in range(4)], "rtl": True,
    "title": "Moon Dogs v02", "writer": "A. Person"})

# calibre, ePUB 2: a cover page, then one long web page with every picture,
# the cover first again.
files = [("META-INF/container.xml", container("content.opf")),
         ("titlepage.xhtml", page(svg("cover.jpeg"), "Cover")), ("cover.jpeg", art(200)),
         ("index.html", page('<p class="calibre1"><img src="cover.jpeg" alt="a > b" class="calibre2"/></p>'
                             + "".join(f'<p class="calibre1"><IMG SRC="images/{i:05}.png"/></p>' for i in (2, 1, 10))))]
manifest = [("titlepage", "titlepage.xhtml", XHTML, ""), ("cover", "cover.jpeg", JPEG, ""), ("html", "index.html", XHTML, "")]
for i in (1, 2, 10):
    files.append((f"images/{i:05}.png", art(200 + i, fmt="PNG")))
    manifest.append((f"added{i}", f"images/{i:05}.png", "image/png", ""))
files.append(("content.opf", package(
    '<dc:title>The Long Way</dc:title><dc:creator opf:role="aut" opf:file-as="Doe, Jo">Jo Doe</dc:creator>'
    '<dc:date>0101-01-01T00:00:00+00:00</dc:date><meta name="calibre:series" content="Roads &amp; Rails"/>'
    '<meta name="calibre:series_index" content="2.0"/><meta name="cover" content="cover"/>',
    manifest, ["titlepage", "html"], ' toc="ncx"', '<guide><reference type="cover" href="titlepage.xhtml" title="Cover"/></guide>', "2.0")))
write("calibre.epub", files, {
    "pages": ["cover.jpeg", "images/00002.png", "images/00001.png", "images/00010.png"], "rtl": False,
    "series": "Roads & Rails", "number": "2", "title": "The Long Way", "writer": "Jo Doe"})

# A cover that no page shows, and web pages that aren't well-formed.
files = [("META-INF/container.xml", container("OPS/book.opf")), ("OPS/front.jpg", art(300))]
manifest, spine = [("cv", "front.jpg", JPEG, ' properties="cover-image"')], []
for i in (1, 2):
    files.append((f"OPS/P{i}.HTML", f"<html><head><title>x<body><br>&nbsp;<!-- <img src='front.jpg'> --></title></head><body><p>&nbsp;<img src=\"pic{i}.jpg\"><br><b>{i}</p>"))
    files.append((f"OPS/Pic{i}.JPG", art(300 + i)))
    manifest += [(f"p{i}", f"p{i}.html", XHTML, ""), (f"i{i}", f"pic{i}.jpg", JPEG, "")]
    spine.append(f"p{i}")
files.append(("OPS/book.opf", package("<dc:title>Loose Ends</dc:title>", manifest, spine)))
write("cover_apart.epub", files, {"pages": ["OPS/front.jpg", "OPS/Pic1.JPG", "OPS/Pic2.JPG"], "rtl": False, "title": "Loose Ends"},
      mimetype=False)

# Pictures right in the reading order, an SVG page, a picture whose name has
# no extension, one painted as a background, and a link that leads nowhere.
files = [("META-INF/container.xml", container("b/p.opf")),
         ("b/1.jpg", art(400)), ("b/2.svg", '<svg xmlns="http://www.w3.org/2000/svg"><image href="two.webp"/></svg>'),
         ("b/two.webp", art(401, fmt="WEBP")), ("b/three", art(402)),
         ("b/3.xhtml", page('<object data="three" type="image/jpeg">Page 3</object>')),
         ("b/4.xhtml", page('<div class="pg"></div>', head="<style>.pg{background-image:url('four.gif')}</style>")),
         ("b/four.gif", art(403, fmt="GIF")), ("b/5.xhtml", page('<img src="missing.jpg"/><img src="https://example.com/x.jpg"/>'))]
write("mixed_wrappers.epub", files + [("b/p.opf", package("<dc:title>Odds</dc:title>", [
    ("a", "1.jpg", JPEG, ""), ("b", "2.svg", "image/svg+xml", ""), ("t", "two.webp", "image/webp", ""), ("h", "three", JPEG, ""),
    ("c", "3.xhtml", XHTML, ""), ("d", "4.xhtml", XHTML, ""), ("f", "four.gif", "image/gif", ""), ("e", "5.xhtml", XHTML, "")],
    ["a", "b", "c", "gone", "d", "e"]))], {
    "pages": ["b/1.jpg", "b/two.webp", "b/three", "b/four.gif"], "rtl": False, "title": "Odds"})

# A novel with a cover and three pictures.
files, manifest, spine = [("META-INF/container.xml", container("o.opf"))], [], []
for i in range(4):
    files += [(f"i{i}.jpg", art(500 + i)), (f"i{i}.xhtml", page(f'<img src="i{i}.jpg"/>'))]
    manifest += [(f"j{i}", f"i{i}.jpg", JPEG, ""), (f"x{i}", f"i{i}.xhtml", XHTML, "")]
    spine.append(f"x{i}")
for i in range(5):
    files.append((f"c{i}.xhtml", page("<p>" + "It was a dark and stormy night. " * 200 + "</p>")))
    manifest.append((f"c{i}", f"c{i}.xhtml", XHTML, ""))
    spine.append(f"c{i}")
write("novel.epub", files + [("o.opf", package("<dc:title>Night</dc:title>", manifest, spine))], {"error": "text"})

# A picture book with its words over the pictures as real text.
files, manifest, spine = [("META-INF/container.xml", container("o.opf"))], [], []
for i in range(12):
    words = "Then the bear went up the hill to see what it could see. " * 3 if i % 2 else ""
    files += [(f"i{i}.jpg", art(600 + i)), (f"x{i}.xhtml", page(f'<img src="i{i}.jpg"/><p>{words}</p>'))]
    manifest += [(f"j{i}", f"i{i}.jpg", JPEG, ""), (f"x{i}", f"x{i}.xhtml", XHTML, "")]
    spine.append(f"x{i}")
write("lettered.epub", files + [("o.opf", package("<dc:title>Bear</dc:title>", manifest, spine))], {"error": "text"})

# A store's copy lock: everything but the package file is scrambled.
write("locked.epub", [
    ("META-INF/container.xml", container("o.opf")),
    ("META-INF/encryption.xml",
     '<encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><EncryptedData xmlns="http://www.w3.org/2001/04/xmlenc#">'
     '<EncryptionMethod Algorithm="http://www.w3.org/2001/04/xmlenc#aes128-cbc"/><CipherData><CipherReference URI="p.jpg"/></CipherData></EncryptedData></encryption>'),
    ("p.jpg", bytes(range(256)) * 4),
    ("o.opf", package("<dc:title>Locked</dc:title>", [("a", "p.jpg", JPEG, "")], ["a"]))], {"error": "locked"})

# Nothing to show, and a plain zip of pictures with the wrong name.
write("empty.epub", [("META-INF/container.xml", container("o.opf")), ("o.opf", package("<dc:title>E</dc:title>", [], []))], {"error": "empty"})
write("really_a_cbz.epub", [("10.jpg", art(700)), ("2.jpg", art(701))], {"pages": ["2.jpg", "10.jpg"], "rtl": False}, mimetype=False)

with open(os.path.join(HERE, "expected.json"), "w") as f:
    json.dump(expected, f, indent=1)
    f.write("\n")
