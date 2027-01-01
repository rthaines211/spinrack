#!/usr/bin/env python3
"""Compares what the LCS download page says with the app, and names every line that is wrong:

    python3 macos/scripts/check_claims.py                         the page people see
    python3 macos/scripts/check_claims.py ../spinrack-site/lcs.html   one that isn't out yet

It looks at the kinds of comics, the oldest macOS, the chip, the SpinRack and the iOS it asks
for, and the version, date and size. The app's side comes from this checkout: Info.plist, the
Xcode project, release.sh and the release notes. GitHub says what the newest release is, and the
App Store which iOS SpinRack needs. Run it from the code of the release the page is about.
It changes nothing. Exits with 1 when a line is wrong or can't be checked.
"""
import argparse
import json
import plistlib
import re
import subprocess
import sys
from datetime import datetime
from html import unescape
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PAGE = "https://getspinrack.app/lcs"
RELEASES = "https://api.github.com/repos/rthaines211/spinrack/releases?per_page=30"
STORE = "https://itunes.apple.com/lookup?id=6831270255"
# What a page could call a comic file, right or wrong.
KINDS = r"\b(CB[A-Z0-9]|PDF|EPUB|RAR|ZIP|7Z|TAR|MOBI|AZW3?|KFX|DJVU|FB2)s?\b"


def fetch(url):
    r = subprocess.run(["curl", "-fsSL", "--retry", "2", "--max-time", "60", url], text=True, capture_output=True)
    if r.returncode:
        sys.exit(f"{url} can't be read: {r.stderr.strip()}")
    return r.stdout


def number(text):
    """"13.0" and "13" are one version: (13,)."""
    n = [int(x) for x in text.split(".")]
    while len(n) > 1 and not n[-1]:
        n.pop()
    return tuple(n)


def the_app(root=ROOT):
    """What is true, as the code says it."""
    info = plistlib.loads((root / "macos/Runner/Info.plist").read_bytes())
    endings = {t["UTTypeIdentifier"]: t["UTTypeTagSpecification"]["public.filename-extension"]
               for t in info["UTImportedTypeDeclarations"]}
    endings |= {"com.adobe.pdf": ["pdf"], "org.idpf.epub-container": ["epub"]}
    opens = [t for d in info["CFBundleDocumentTypes"] for t in d["LSItemContentTypes"]]
    project = (root / "macos/Runner.xcodeproj/project.pbxproj").read_text()
    oldest = set(re.findall(r"MACOSX_DEPLOYMENT_TARGET = ([\d.]+);", project))
    if len(oldest) != 1:
        sys.exit(f"the Xcode project names more than one oldest macOS: {sorted(oldest)}")
    version = re.search(r"^version: *([\d.]+)", (root / "pubspec.yaml").read_text(), re.M)[1]
    notes = (root / f"docs/lcs/releases/{version}.md").read_text()
    # Guided view needs the macOS its Core ML model needs: the file starts with the kind it is.
    model = (root / "ios/Runner/PanelDetector.mlpackage/Data/com.apple.CoreML/model.mlmodel").read_bytes()[:2]
    panels = {7: "13", 8: "14", 9: "15", 10: "26"}[model[1]]
    return {
        "kinds": {e.upper() for t in opens for e in endings.get(t, [])},
        "macos": oldest.pop(),
        "panels": panels,
        "intel": "x86_64" in re.search(r'^ARCHS="\$\{LCS_ARCHS:-([^}]*)\}"', (root / "macos/scripts/release.sh").read_text(), re.M)[1],
        "version": version,
        "spinrack": re.search(r"SpinRack (\d+(?:\.\d+)+) or later", notes)[1],
    }


def the_release(releases):
    """The newest published LCS as GitHub lists it, or None before the first."""
    for r in releases:
        tag = re.fullmatch(r"lcs-v([\d.]+)", r["tag_name"])
        if tag and not r["draft"]:
            size = next((a["size"] for a in r["assets"] if a["name"] == "LCS.dmg"), None)
            day = datetime.fromisoformat(r["published_at"].replace("Z", "+00:00"))
            return {"version": tag[1], "mb": size and round(size / 1_000_000), "day": f"{day:%B} {day.day}, {day.year}"}
    return None


def lines_of(html):
    """(line number, its words) without tags, scripts' code, comments and links' addresses."""
    blank = lambda m: re.sub(r"[^\n]", " ", m[0])
    html = re.sub(r"<!--.*?-->|<style.*?</style>|<script(?![^>]*ld\+json).*?</script>|<svg.*?</svg>", blank, html, flags=re.S)
    for n, line in enumerate(html.split("\n"), 1):
        said = " ".join(re.findall(r'(?:content|alt|title|aria-label)="([^"]*)"', line))
        words = unescape(re.sub(r"<[^>]*>", " ", line) + " " + said)
        words = " ".join(words.replace("\u00a0", " ").split())
        if words:
            yield n, words


def wrong(html, app, store_ios=None, release=None):
    """Every wrong claim as "line N: why: the line", and what was never said at all."""
    bad, seen, kinds_named = [], set(), set()
    now = release or {"version": app["version"], "mb": None, "day": None}

    def say(n, why, words):
        bad.append(f"line {n}: {why}\n      {words[:160]}")

    for n, words in lines_of(html):
        for v in re.findall(r"macOS (\d+(?:\.\d+)*)", words):
            seen.add("macOS")
            # Guided view needs a newer macOS than LCS does, and the page says so.
            want = app["panels"] if re.search(r"\bpanels?\b", words, re.I) else app["macos"]
            if number(v) != number(want):
                say(n, f"says macOS {v}, and it is macOS {want}", words)
        if re.search(r"\bM\d\b|Apple silicon", words):
            seen.add("the chip")
            if app["intel"]:
                say(n, "says Apple silicon only, and LCS runs on Intel too", words)
            for chip in re.findall(r"\bM(\d) or later", words):
                if chip != "1":
                    say(n, f"says M{chip}, and LCS runs on every M1", words)
        if not app["intel"] and re.search(r"Intel (Macs? )?(and|or|too)|(and|or) Intel|any Mac\b|every Mac\b", words):
            say(n, "promises every Mac, and LCS needs Apple silicon", words)
        # A list of SpinRack's own kinds is about another app.
        kinds = [] if words.startswith("SpinRack ") else re.findall(KINDS, words)
        kinds_named |= set(kinds)
        for k in dict.fromkeys(kinds):
            if k not in app["kinds"]:
                say(n, f"names {k}, which LCS doesn't open", words)
        if "EPUB" in kinds and not re.search(r"picture|comic E|EPUB comic", words):
            say(n, "promises every EPUB, and LCS opens only those made of pictures", words)
        for v in re.findall(r"SpinRack (\d+(?:\.\d+)+)", words):
            if "was called Gutter" in words:
                continue
            seen.add("the SpinRack it needs")
            if number(v) != number(app["spinrack"]):
                say(n, f"asks for SpinRack {v}, and the release notes say {app['spinrack']}", words)
        for v in re.findall(r"\b(?:iOS|iPadOS) (\d+(?:\.\d+)*)", words):
            seen.add("the iOS it needs")
            if store_ios and number(v) != number(store_ios):
                say(n, f"asks for iOS {v}, and the App Store says {store_ios}", words)
        for v in re.findall(r'\bVersion (\d+(?:\.\d+)+)|"softwareVersion": "([\d.]+)"', words):
            seen.add("the version")
            if (v[0] or v[1]) != now["version"]:
                say(n, f"says version {v[0] or v[1]}, and the newest is {now['version']}", words)
        if re.match(r"Version \d", words):
            for mb in re.findall(r"\b(\d+) MB", words):
                if now["mb"] and int(mb) != now["mb"]:
                    say(n, f"says {mb} MB, and LCS.dmg is {now['mb']} MB", words)
            for day in re.findall(r"\b[A-Z][a-z]+ \d{1,2}, \d{4}", words):
                if now["day"] and day != now["day"]:
                    say(n, f"says {day}, and it came out on {now['day']}", words)
    for what in ("macOS", "the chip", "the SpinRack it needs", "the iOS it needs", "the version"):
        if what not in seen:
            bad.append(f"no line says {what}, or this check no longer understands it")
    if missing := app["kinds"] - kinds_named:
        bad.append(f"no line names {', '.join(sorted(missing))}, which LCS opens")
    return bad


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("page", nargs="?", default=PAGE, help="a file or an address")
    page = p.parse_args().page
    html = fetch(page) if re.match(r"https?://", page) else Path(page).read_text(encoding="utf-8")
    app = the_app()
    ios = json.loads(fetch(STORE))["results"][0]["minimumOsVersion"]
    release = the_release(json.loads(fetch(RELEASES)))
    bad = wrong(html, app, ios, release)
    for b in bad:
        print("WRONG", b)
    if not release:
        print(f"No LCS is published yet, so the version was compared with this code's ({app['version']}), and date and size weren't.")
    elif release["version"] != app["version"]:
        print(f"Careful: this code is {app['version']} and the newest release {release['version']}. Run it from that release's code: git switch --detach lcs-v{release['version']}")
    print(f"{len(bad)} to fix in {page}." if bad else
          f"GOOD: {page} says what LCS does: {', '.join(sorted(app['kinds']))}; macOS {app['macos']}; "
          f"{'any Mac' if app['intel'] else 'Apple silicon'}; SpinRack {app['spinrack']}; iOS {ios}.")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
