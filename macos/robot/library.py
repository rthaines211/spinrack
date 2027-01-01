#!/usr/bin/env python3
"""Made-up comics, and what someone did with them, for the robot tests (start.sh, update.sh):

    library.py make <folder>            writes a few made-up comics
    library.py matching <file>          writes a made-up matching data file with one of them in it
    library.py use <port>               reads some, marks, sorts and matches them over HTTP
    library.py facts <port> <gutter.db> <file>     writes down what must never be lost
    library.py same <file> <file>       says what the second has lost of the first

The password comes from the environment: LCS_ROBOT_PASSWORD. Python only, nothing to install.
"""
import base64
import json
import os
import sqlite3
import struct
import subprocess
import sys
import time
import urllib.request
import zipfile
import zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

SERIES = {"Robot Patrol (2019)": 3, "Moon Diner (2021)": 2, "The Quiet Lighthouse": 2, "Odd Jobs": 2}
PAGES = 6


def page(n, page_no, wide=280, high=427):
    """A comic page: three panels in flat colors, each one another picture."""
    ink, paper = (0x1B, 0x17, 0x20), (0xF8, 0xF0, 0xDD)
    color = lambda k: [(0x0A, 0x84, 0xFF), (0xE8, 0x5D, 0x4A), (0xF2, 0xB7, 0x05), (0x3C, 0xA3, 0x70), (0x7B, 0x5E, 0xA7)][k % 5]
    boxes = [(13, 13, 267, 153), (13, 167, 133, 413), (147, 167, 267, 413)]
    rows = bytearray()
    for y in range(high):
        rows.append(0)
        for x in range(wide):
            c = paper
            for k, (l, t, r, b) in enumerate(boxes):
                if l <= x < r and t <= y < b:
                    edge = min(x - l, r - 1 - x, y - t, b - 1 - y) < 3
                    cx, cy, rad = (l + r) // 2 + 6 * (page_no - 2), (t + b) // 2, 22 + 5 * ((n + page_no + k) % 5)
                    c = ink if edge or abs((x - cx) ** 2 + (y - cy) ** 2 - rad * rad) < 130 else \
                        paper if (x - cx) ** 2 + (y - cy) ** 2 < rad * rad else color(n + k + page_no)
            rows += bytes(c)
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", wide, high, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(rows), 6)) + chunk(b"IEND", b""))


def make(folder):
    n, comics = 0, []
    for name, count in SERIES.items():
        (folder / name).mkdir(parents=True, exist_ok=True)
        for i in range(1, count + 1):
            n += 1
            comics.append((folder / name / f"{name.split(' (')[0]} {i:03}.cbz", n))
    with ThreadPoolExecutor() as many:  # the pages in processes of their own: it is slow work
        list(many.map(draw, comics))


def draw(comic):
    file, n = comic
    pages = subprocess.run([sys.executable, __file__, "pages", str(n)], capture_output=True, check=True).stdout.split(b"\0\0PAGE\0\0")
    with zipfile.ZipFile(file, "w") as z:
        for p, data in enumerate(pages):
            z.writestr(f"{p + 1:02}.png", data)


def matching(file):
    """The smallest file LCS can match with (localcv.db): the series Odd Jobs, two issues."""
    db = sqlite3.connect(file)
    db.executescript("""
        CREATE TABLE cv_publisher (id INTEGER PRIMARY KEY, name TEXT, image_url TEXT, site_detail_url TEXT);
        CREATE TABLE cv_volume (id INTEGER PRIMARY KEY, name TEXT NOT NULL, aliases TEXT, start_year TEXT,
            publisher_id INTEGER, count_of_issues INTEGER, description TEXT, image_url TEXT, site_detail_url TEXT);
        CREATE TABLE cv_issue (id INTEGER PRIMARY KEY, volume_id INTEGER NOT NULL, name TEXT,
            issue_number TEXT, cover_date TEXT, store_date TEXT, description TEXT,
            image_url TEXT, site_detail_url TEXT, character_credits TEXT, person_credits TEXT, team_credits TEXT,
            location_credits TEXT, story_arc_credits TEXT, associated_images TEXT);
        CREATE TABLE comic_covers (id INTEGER PRIMARY KEY, cvid INTEGER, ct_phash TEXT, ct_ahash TEXT, cv_url TEXT);
        CREATE TABLE comic_files (id INTEGER PRIMARY KEY, filename TEXT, file_size INTEGER, md5_hash TEXT,
            first_page_md5 TEXT, tth_hash TEXT, ct_phash TEXT, ct_ahash TEXT, cvid INTEGER);
        CREATE INDEX idx_issue_number ON cv_issue(volume_id, issue_number);
        INSERT INTO cv_publisher(id, name) VALUES (10, 'Made Up Comics');
        INSERT INTO cv_volume(id, name, aliases, start_year, publisher_id, count_of_issues, description)
            VALUES (7700, 'Odd Jobs', '', '2020', 10, 2, 'Work for robots.');
        INSERT INTO cv_issue(id, volume_id, name, issue_number, cover_date, description, person_credits, character_credits)
            VALUES (7701, 7700, 'The First Job', '1', '2020-01-01', '', '[]', '[]'), (7702, 7700, 'The Second Job', '2', '2020-02-01', '', '[]', '[]');
    """)
    db.close()


class Server:
    def __init__(self, port):
        self.at = f"http://127.0.0.1:{port}"
        self.login = "Basic " + base64.b64encode(f"spinrack:{os.environ['LCS_ROBOT_PASSWORD']}".encode()).decode()

    def ask(self, method, path, body=None):
        r = urllib.request.Request(self.at + path, method=method, data=None if body is None else json.dumps(body).encode(),
                                   headers={"Authorization": self.login, "Content-Type": "application/json", "X-Device-ID": "robot"})
        with urllib.request.urlopen(r, timeout=30) as a:
            text = a.read()
        return json.loads(text) if text.strip() else None

    def library(self):
        """{series name: (id, {issue file name: id})}"""
        return {s["name"]: (s["id"], {i["name"]: i["id"] for i in s["issues"]}) for s in self.ask("GET", "/sync?since=0")["series"]}


def use(s):
    lib = s.library()
    series = lambda part: next(v for k, v in lib.items() if part in k)
    comic = lambda part, n: next(i for name, i in series(part)[1].items() if f"{n:03}" in name)
    at = int(time.time() * 1000)  # after what start.sh read a moment ago
    for part, n, place, marks in (("Robot Patrol", 1, PAGES, []), ("Robot Patrol", 2, 3, [{"page_num": 2, "note": "The cat"}]),
                                  ("Moon Diner", 1, 1, []), ("Odd Jobs", 2, 4, [{"page_num": 4, "note": ""}])):
        at += 1
        s.ask("PUT", "/reading/" + comic(part, n), {"current_page": place, "total_pages": PAGES, "read_at": at, "bookmarks": marks})
    made = s.ask("POST", "/collections", {"name": "Favourites", "icon": "star", "color": "#112233"})
    for part in ("Moon Diner", "Robot Patrol"):
        s.ask("POST", f"/collections/{made['id']}/series", {"series_id": series(part)[0]})
    s.ask("PUT", "/queues/next", {"name": "Next up", "icon": "bolt", "color": "#445566", "position": 0,
                                  "series_ids": [series("Odd Jobs")[0], series("Moon Diner")[0]]})
    s.ask("PATCH", f"/series/{series('Quiet Lighthouse')[0]}/metadata", {"publisher": "Robot Press", "description": "My own words", "year": 1997})
    s.ask("POST", f"/review/{series('Odd Jobs')[0]}/volume", {"source": "comicvine", "volume_id": "7700"})


def facts(s, file):
    """What must never be lost, by names, so that two versions can be compared."""
    lib, sync = s.library(), s.ask("GET", "/sync?since=0")
    comics = {i: name for _, issues in lib.values() for name, i in issues.items()}
    series = {v[0]: k for k, v in lib.items()}
    out = {f"comic: {c}": "there" for c in comics.values()}
    for p in sync["progress"]:
        c = comics.get(p["comic_id"], p["comic_id"])
        out[f"place in {c}"] = f"{p['current_page']} of {p['total_pages']}"
    # Older servers take bookmarks and never give them back: from the library file.
    db = sqlite3.connect(f"file:{file}?mode=ro", uri=True)
    for c, at, words in db.execute("SELECT comic_id, page_num, note FROM bookmarks"):
        out[f"bookmark in {comics.get(c, c)} at {at}"] = words or ""
    db.close()
    for c in s.ask("GET", "/collections"):
        out[f"collection {c['name']}"] = sorted(series.get(i, i) for i in c.get("series_ids") or [])
    for q in s.ask("GET", "/queues"):
        out[f"queue {q['name']}"] = [series.get(i, i) for i in q.get("series_ids") or []]
    for x in sync["series"]:
        for k in ("publisher", "description", "year"):
            if x.get(k):
                out[f"{k} of {x['name']}"] = x[k]
    for sid, name in series.items():
        try:
            r = s.ask("GET", f"/review/{sid}")
            if r.get("match"):
                out[f"match of {name}"] = f"{r['match']['source']} {r['match']['volume_id']}"
        except urllib.error.HTTPError:
            pass
    return out


def same(a, b):
    lost = [k for k in a if a[k] != b.get(k)]
    for k in lost:
        print(f"LOST  {k}: was {a[k]}, now {b.get(k, 'nothing')}")
    print(f"{len(a) - len(lost)} of {len(a)} facts are the same.")
    return not lost


if __name__ == "__main__":
    what, *a = sys.argv[1:]
    if what == "make":
        make(Path(a[0]))
    elif what == "matching":
        matching(a[0])
    elif what == "pages":
        sys.stdout.buffer.write(b"\0\0PAGE\0\0".join(page(int(a[0]), p) for p in range(PAGES)))
    elif what == "use":
        use(Server(a[0]))
    elif what == "facts":
        Path(a[2]).write_text(json.dumps(facts(Server(a[0]), a[1]), indent=1, sort_keys=True))
    elif what == "same":
        sys.exit(0 if same(*(json.loads(Path(f).read_text()) for f in a)) else 1)
    else:
        sys.exit(__doc__)
