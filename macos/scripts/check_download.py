#!/usr/bin/env python3
"""Downloads LCS the way a visitor does and says whether every way in gives the same file:

    python3 macos/scripts/check_download.py

It follows the download buttons on the LCS page at both site addresses, and the link in the
update feed, and compares each file's fingerprint (SHA-256) with the one GitHub lists for the
newest release, and with the one release.sh wrote down if this Mac made that release.
It changes nothing. Exits with 1 when anything is wrong. Needs only curl and Python.

--expect lcs-v1.3.0 also wants that one to be the newest. --rehearsal http://127.0.0.1:8765 is
for rehearse.sh: everything is asked of the made-up GitHub there, and nothing of the real one.
"""
import argparse
import hashlib
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.parse import urljoin

PAGES = ["https://getspinrack.app/lcs", "https://getgutter.app/lcs"]
RELEASE = "https://api.github.com/repos/rthaines211/spinrack/releases/latest"
FEED = "https://github.com/rthaines211/spinrack/releases/latest/download/appcast.xml"
MADE = Path(__file__).resolve().parents[2] / "build/lcs-release/release.env"


class Bad(Exception):
    pass


REHEARSAL = ""


def fetch(url, to):
    """Saves url's file at to, following redirects; Bad when it isn't there."""
    if REHEARSAL and not url.startswith(REHEARSAL + "/"):
        url = re.sub(r"^https://github\.com(?=/)", REHEARSAL, url)
        if not url.startswith(REHEARSAL + "/"):
            raise Bad(f"{url} isn't part of the rehearsal")
    r = subprocess.run(["curl", "-sSL", "--retry", "2", "--max-time", "900", "-o", str(to), "-w", "%{http_code}", url],
                       text=True, capture_output=True)
    if r.returncode or r.stdout != "200":
        raise Bad(f"{url} answered {r.stdout if r.stdout != '000' else 'nothing'} {r.stderr.strip()}".strip())
    return to


def buttons(html, page):
    """Where the page's links to an LCS.dmg go, each once."""
    found = re.findall(r"""<a\b[^>]*\bhref=["']([^"']*LCS\.dmg[^"']*)["']""", html)
    if not found:
        raise Bad("no download button")
    return list(dict.fromkeys(urljoin(page, f) for f in found))


def check(pages=PAGES, release=RELEASE, feed=FEED, made=MADE, say=print, expect=None):
    """True when all is well. Says one line for each thing looked at."""
    bad = 0
    with tempfile.TemporaryDirectory() as tmp:
        tmp, files = Path(tmp), {}

        def dmg(url):
            """(fingerprint, size) of the file at url, downloaded once."""
            if url not in files:
                f = fetch(url, tmp / "LCS.dmg")
                digest = hashlib.sha256()
                with open(f, "rb") as data:
                    for part in iter(lambda: data.read(1 << 20), b""):
                        digest.update(part)
                files[url] = digest.hexdigest(), f.stat().st_size
            return files[url]

        def line(name, look):
            nonlocal bad
            try:
                say(f"GOOD  {name}: {look()}")
            except Bad as e:
                bad += 1
                say(f"BAD   {name}: {e}")

        want = {}

        def newest():
            r = json.loads(fetch(release, tmp / "release.json").read_text())
            tag = r["tag_name"]
            if not tag.startswith("lcs-v"):
                raise Bad(f"the newest release is {tag}, not LCS")
            if expect and tag != expect:
                raise Bad(f"the newest release is {tag}, not {expect}")
            asset = next((a for a in r["assets"] if a["name"] == "LCS.dmg"), None)
            if not asset or not (asset.get("digest") or "").startswith("sha256:"):
                raise Bad(f"{tag} has no LCS.dmg with a fingerprint")
            want.update(sha=asset["digest"][7:], version=tag[5:])
            mine = dict(l.split("=", 1) for l in made.read_text().splitlines() if "=" in l) if made.exists() else {}
            if mine.get("TAG") == tag and mine.get("MODE") == "make":
                if mine["DMG_SHA256"] != want["sha"]:
                    raise Bad(f"{tag} isn't the file this Mac made")
                return f"{tag}, the file this Mac made"
            return tag

        def same(url):
            sha, size = dmg(url)
            if not want:
                raise Bad("nothing to compare it with")
            if sha != want["sha"]:
                raise Bad(f"{url} is another file ({sha[:12]}, not {want['sha'][:12]})")
            return size

        def button(page):
            html = fetch(page, tmp / "page.html").read_text(errors="replace")
            urls = buttons(html, page)
            for u in urls:
                size = same(u)
            return f"the button gives LCS {want['version']}, {size / 1e6:.0f} MB"

        def updates():
            xml = fetch(feed, tmp / "appcast.xml").read_text()
            box = re.search(r"<enclosure\b[^>]*>", xml)
            url = box and re.search(r'\burl="([^"]+)"', box[0])
            length = box and re.search(r'\blength="(\d+)"', box[0])
            if not url or "sparkle:edSignature=" not in box[0]:
                raise Bad("no signed download in the feed")
            size = same(url[1])
            if length and int(length[1]) != size:
                raise Bad(f"the feed says {length[1]} bytes, the file has {size}")
            return "installed copies get the same file"

        line("Newest release", newest)
        for p in pages:
            line(p, lambda: button(p))
        line("Update feed", updates)
    say("All good." if not bad else f"{bad} wrong. People may not be able to get LCS.")
    return not bad


if __name__ == "__main__":
    args = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    args.add_argument("--expect", metavar="TAG")
    args.add_argument("--rehearsal", metavar="ADDRESS", default="")
    a = args.parse_args()
    where = {}
    if REHEARSAL := a.rehearsal:
        repo = "rthaines211/spinrack"
        where = {"pages": [f"{REHEARSAL}/lcs"], "release": f"{REHEARSAL}/repos/{repo}/releases/latest",
                 "feed": f"{REHEARSAL}/{repo}/releases/latest/download/appcast.xml"}
    sys.exit(0 if check(**where, expect=a.expect) else 1)
